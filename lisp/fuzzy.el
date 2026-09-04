;;; fuzzy.el --- Buffer-based fuzzy finder with side preview  -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: lpp

;;; Commentary:

;; 双栏选择器（对应 ~/.vimrc 的 Fuzzy 弹窗 + Buffer 切换栏，改成 buffer 实现）：
;;
;;   M-x fuzzy-files    模糊搜索项目文件名
;;   M-x fuzzy-grep     ripgrep 搜索项目内容（输入即搜）
;;   M-x fuzzy-buffers  buffer 管理：预览、切换、快速关闭
;;
;; 布局：文件/内容搜索是整屏双栏；buffer 管理是底部弹出面板（≈ 对话框，
;; 不打乱当前窗口布局）。左侧列表（输入即过滤），右侧实时预览。
;; 按键（列表 buffer 内，直接打字即输入关键词）：
;;   C-j / C-k（或方向键）上下选择，回车当前窗口打开
;;   - / = 水平分屏打开，\ 垂直分屏打开（与 vimrc 一致，因此关键词里打不出 -、= 和 \）
;;   DEL / C-d 关闭选中的 buffer（仅 fuzzy-buffers；有未保存修改时询问是否保存）
;;   PageUp / PageDown 滚动右侧预览，Backspace 删字符，Esc / C-g 退出
;;   TAB 在模糊 / 严格匹配之间切换（标题栏会显示当前模式）
;;
;; 纯 Elisp 实现；文件名列表和内容搜索走 rg，没有 rg 时文件名退回项目扫描。

;;; Code:

(require 'cl-lib)
(require 'project-tree)

(defconst fuzzy--buffer-name "*fuzzy*")
(defconst fuzzy--preview-name "*fuzzy-preview*")
(defconst fuzzy--max 300
  "Maximum number of matches shown.")

(defvar-local fuzzy--kind nil        ; 'files / 'grep / 'buffers
  "Kind of the current fuzzy session.")
(defvar-local fuzzy--query ""
  "Current query string.")
(defvar-local fuzzy--items nil
  "All candidates, a list of (DISPLAY . DATA).")
(defvar-local fuzzy--matches nil
  "Filtered candidates, same shape as `fuzzy--items'.")
(defvar-local fuzzy--root nil
  "Project root for the current session.")
(defvar-local fuzzy--config nil
  "Window configuration to restore on quit.")
(defvar-local fuzzy--grep-timer nil
  "Debounce timer for rg searches.")
(defvar-local fuzzy--strict nil
  "Non-nil means strict matching: substring for files, fixed-string for rg.
Nil means fuzzy matching: subsequence scoring for files, rg regex for grep.")

;;; Candidate collection

(defun fuzzy--collect (kind root)
  "Collect candidates for KIND under ROOT as (DISPLAY . DATA) entries."
  (pcase kind
    ('files
     (let ((files (if (executable-find "rg")
                      (let ((default-directory root))
                        (process-lines "rg" "--files" "--hidden"
                                       "--glob" "!.git"))
                    (mapcar (lambda (f) (file-relative-name f root))
                            (project-tree--all-files root)))))
       (mapcar (lambda (f) (cons f f)) (sort files #'string<))))
    ('grep nil)
    ('buffers
     (delq nil
           (mapcar (lambda (b)
                     (let ((name (buffer-name b)))
                       (unless (or (string-prefix-p " " name)
                                   (member name (list fuzzy--buffer-name
                                                      fuzzy--preview-name)))
                         (cons (format "%s%s  %s"
                                       name
                                       (if (buffer-modified-p b) "[+]" "")
                                       (or (buffer-file-name b)
                                           (symbol-name
                                            (buffer-local-value
                                             'major-mode b))))
                               b))))
                   (buffer-list))))))

;;; Matching

(defun fuzzy--filter (query items)
  "Filter ITEMS by QUERY.
模糊模式用 project-tree 的子序列打分排序；严格模式按子串过滤
（忽略大小写），保持原有顺序。"
  (if (string-empty-p query)
      (seq-take items fuzzy--max)
    (if fuzzy--strict
        (let ((case-fold-search t)
              (re (regexp-quote query)))
          (seq-take (seq-filter (lambda (item) (string-match-p re (car item)))
                                items)
                    fuzzy--max))
      (let (scored)
        (dolist (item items)
          (let ((s (project-tree--fuzzy-score query (car item))))
            (when s (push (cons s item) scored))))
        (seq-take
         (mapcar #'cdr (sort scored (lambda (a b) (> (car a) (car b)))))
         fuzzy--max)))))

(defun fuzzy--run-grep (query)
  "Run rg for QUERY, return (DISPLAY . (FILE . LINE)) entries.
严格模式加 --fixed-strings 按字面量匹配；模糊模式用 rg 默认正则。"
  (if (or (< (length query) 2) (not (executable-find "rg")))
      nil
    (let ((default-directory fuzzy--root)
          (out nil))
      (dolist (line (apply #'process-lines
                           "rg" "--vimgrep" "--no-heading" "--smart-case"
                           "--hidden" "--glob" "!.git"
                           "--max-count" (number-to-string fuzzy--max)
                           (append (and fuzzy--strict '("--fixed-strings"))
                                   (list "--" query))))
        (when (string-match "^\\([^:]+\\):\\([0-9]+\\):\\([0-9]+\\):\\(.*\\)$"
                            line)
          (push (cons (format "%s:%s: %s"
                              (match-string 1 line)
                              (match-string 2 line)
                              (match-string 4 line))
                      (cons (match-string 1 line)
                            (string-to-number (match-string 2 line))))
                out)))
      (nreverse out))))

;;; Rendering

(defun fuzzy--title ()
  "Return the header line text for the current session."
  (format " %s [%s]: %s "
          (pcase fuzzy--kind
            ('files "文件")
            ('grep "内容")
            ('buffers "Buffer"))
          (if fuzzy--strict "严格" "模糊")
          fuzzy--query))

(defun fuzzy--render ()
  "Redraw the list buffer."
  (let ((inhibit-read-only t))
    (erase-buffer)
    (insert (propertize (fuzzy--title) 'face 'bold) "\n")
    (if fuzzy--matches
        (dolist (m fuzzy--matches)
          (insert "  " (car m) "\n"))
      (insert "  （无结果）\n")))
  (goto-char (point-min))
  (forward-line 1))

(defun fuzzy--current ()
  "Return the (DISPLAY . DATA) entry on the current line, or nil."
  (let ((idx (- (line-number-at-pos) 2)))
    (and (>= idx 0) (< idx (length fuzzy--matches))
         (nth idx fuzzy--matches))))

;;; Preview

(defun fuzzy--fontify-as (file)
  "Set the preview buffer's major mode based on FILE's name."
  (kill-all-local-variables)
  (let ((buffer-file-name file))
    (delay-mode-hooks (set-auto-mode)))
  (font-lock-mode 1)
  (font-lock-ensure))

(defun fuzzy--preview ()
  "Refresh the preview window for the current entry."
  ;; kind/root 是列表 buffer 的局部变量，进预览 buffer 前先取出来
  (let ((entry (fuzzy--current))
        (kind fuzzy--kind)
        (root fuzzy--root)
        (buf (get-buffer-create fuzzy--preview-name)))
    (with-current-buffer buf
      (read-only-mode -1)
      (erase-buffer)
      (when entry
        (pcase kind
          ('files
           (fuzzy--preview-file (cdr entry) nil root))
          ('grep
           (fuzzy--preview-file (cadr entry) (cddr entry) root))
          ('buffers
           (fuzzy--preview-buffer (cdr entry)))))
      (setq buffer-read-only t)
      ;; 预览窗口有独立的 window-point/起始位置，需要显式同步：
      ;; 让当前点（grep 时是匹配行）显示在预览窗口靠上的位置
      (when-let* ((win (get-buffer-window buf)))
        (let ((pos (point))
              (start (save-excursion (forward-line -5) (point))))
          (set-window-point win pos)
          (set-window-start win start))))))

(defun fuzzy--preview-file (rel line root)
  "Preview file REL (under ROOT), centered on LINE if given."
  (let ((file (expand-file-name rel root)))
    (if (not (file-readable-p file))
        (insert "（无法预览）")
      (insert-file-contents file)
      (fuzzy--fontify-as file)
      (if line
          (progn
            (goto-char (point-min))
            (forward-line (1- line))
            ;; 高亮匹配行
            (let ((ov (make-overlay (line-beginning-position)
                                    (min (point-max) (1+ (line-end-position))))))
              (overlay-put ov 'face 'highlight)))
        (goto-char (point-min))))))

(defun fuzzy--preview-buffer (src)
  "Preview the contents of buffer SRC."
  (if (not (buffer-live-p src))
      (insert "（buffer 已关闭）")
    (insert (with-current-buffer src (buffer-string)))
    (when (buffer-file-name src)
      (fuzzy--fontify-as (buffer-file-name src))))
  (goto-char (point-min)))

(defun fuzzy--preview-scroll (direction)
  "Scroll the preview window one page in DIRECTION (1 down, -1 up)."
  (when-let* ((win (get-buffer-window fuzzy--preview-name)))
    (with-selected-window win
      (condition-case nil
          (if (> direction 0) (scroll-up) (scroll-down))
        (error nil)))))

;;; Update

(defun fuzzy--update ()
  "Recompute matches, re-render, and refresh the preview."
  (setq fuzzy--matches
        (pcase fuzzy--kind
          ('grep (fuzzy--run-grep fuzzy--query))
          (_ (fuzzy--filter fuzzy--query fuzzy--items))))
  (fuzzy--render)
  (fuzzy--preview))

(defun fuzzy--schedule-update ()
  "Update immediately, except grep which is debounced (rg per keystroke)."
  (if (eq fuzzy--kind 'grep)
      (progn
        (when fuzzy--grep-timer (cancel-timer fuzzy--grep-timer))
        (setq fuzzy--grep-timer
              (run-with-timer 0.15 nil
                              (lambda (buf)
                                (when (buffer-live-p buf)
                                  (with-current-buffer buf (fuzzy--update))))
                              (current-buffer))))
    (fuzzy--update)))

;;; Key handlers

(defun fuzzy--self-insert ()
  "Append the typed character to the query (-, = and \\ are open actions)."
  (interactive)
  (let ((ch last-command-event))
    (cond
     ((memq ch '(?- ?=)) (fuzzy-accept-split))
     ((eq ch ?\\) (fuzzy-accept-vsplit))
     ((characterp ch)
      (setq fuzzy--query (concat fuzzy--query (string ch)))
      (fuzzy--schedule-update)))))

(defun fuzzy--backspace ()
  "Delete the last query character."
  (interactive)
  (unless (string-empty-p fuzzy--query)
    (setq fuzzy--query (substring fuzzy--query 0 -1))
    (fuzzy--schedule-update)))

(defun fuzzy-toggle-strict ()
  "Toggle between fuzzy and strict matching, then re-run the search."
  (interactive)
  (setq fuzzy--strict (not fuzzy--strict))
  (fuzzy--schedule-update)
  (message "匹配模式：%s" (if fuzzy--strict "严格" "模糊")))

(defun fuzzy-next ()
  "Move selection down."
  (interactive)
  (when (< (line-number-at-pos) (1+ (length fuzzy--matches)))
    (forward-line 1)
    (fuzzy--preview)))

(defun fuzzy-prev ()
  "Move selection up."
  (interactive)
  (when (> (line-number-at-pos) 2)
    (forward-line -1)
    (fuzzy--preview)))

(defun fuzzy-kill-entry ()
  "Kill the selected buffer (fuzzy-buffers only).
Modified buffers ask whether to save first: y=保存并关闭 n=不保存直接关闭."
  (interactive)
  (if (not (eq fuzzy--kind 'buffers))
      (message "该键只在 buffer 管理中可用")
    (let ((entry (fuzzy--current)))
      (when entry
        (let ((buf (cdr entry))
              (close nil))
          (cond
           ((not (buffer-live-p buf))
            (message "buffer 已关闭"))
           ((buffer-modified-p buf)
            (pcase (read-char-choice
                    (format "%s 有未保存的修改。[y] 保存并关闭 [n] 不保存直接关闭 [C-g] 取消 "
                            (buffer-name buf))
                    '(?y ?n))
              (?y (with-current-buffer buf (save-buffer))
                  (setq close t))
              (?n (setq close t))))
           (t (setq close t)))
          (when close
            (kill-buffer buf)
            (setq fuzzy--items (fuzzy--collect 'buffers fuzzy--root))
            (fuzzy--update)))))))

(defun fuzzy--del ()
  "In buffer management DEL kills the selected buffer; elsewhere backspace."
  (interactive)
  (if (eq fuzzy--kind 'buffers)
      (fuzzy-kill-entry)
    (fuzzy--backspace)))

;;; Open / quit

(defun fuzzy--accept (how)
  "Accept the current entry.  HOW is `same', `below' or `right'."
  (let ((entry (fuzzy--current)))
    (when entry
      (let ((kind fuzzy--kind)
            (data (cdr entry))
            (root fuzzy--root))
        (fuzzy-quit)
        ;; 分屏对所有类型生效（buffer 管理也支持 - / = / \）
        (pcase how
          ('below (select-window (split-window-below)))
          ('right (select-window (split-window-right))))
        (pcase kind
          ('buffers
           (switch-to-buffer data))
          (_
           (let ((file (expand-file-name
                        (if (eq kind 'grep) (car data) data) root)))
             (find-file file)
             (when (eq kind 'grep)
               (goto-char (point-min))
               (forward-line (1- (cdr data)))
               (recenter)))))))))

(defun fuzzy-accept ()
  "Open the selection in the current window."
  (interactive)
  (fuzzy--accept 'same))

(defun fuzzy-accept-split ()
  "Open the selection in a horizontal split (below)."
  (interactive)
  (fuzzy--accept 'below))

(defun fuzzy-accept-vsplit ()
  "Open the selection in a vertical split (right)."
  (interactive)
  (fuzzy--accept 'right))

(defun fuzzy-quit ()
  "Close the selector and restore the previous window configuration."
  (interactive)
  (let ((config fuzzy--config))
    (when fuzzy--grep-timer
      (cancel-timer fuzzy--grep-timer)
      (setq fuzzy--grep-timer nil))
    (when (get-buffer fuzzy--preview-name)
      (kill-buffer fuzzy--preview-name))
    (when (get-buffer fuzzy--buffer-name)
      (kill-buffer fuzzy--buffer-name))
    (when config
      (set-window-configuration config))))

;;; Mode

(defvar fuzzy-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map [remap self-insert-command] #'fuzzy--self-insert)
    ;; special-mode 父 map 里 q/g/z/h 占了可打印键，改回输入字符
    (define-key map "q" #'fuzzy--self-insert)
    (define-key map "g" #'fuzzy--self-insert)
    (define-key map "z" #'fuzzy--self-insert)
    (define-key map "h" #'fuzzy--self-insert)
    (define-key map (kbd "DEL") #'fuzzy--del)
    (define-key map (kbd "TAB") #'fuzzy-toggle-strict)
    (define-key map (kbd "<deletechar>") #'fuzzy--del)  ; Del 键（向前删除）同 Backspace
    (define-key map (kbd "RET") #'fuzzy-accept)
    (define-key map (kbd "C-j") #'fuzzy-next)
    (define-key map (kbd "C-n") #'fuzzy-next)
    (define-key map (kbd "<down>") #'fuzzy-next)
    (define-key map (kbd "C-k") #'fuzzy-prev)
    (define-key map (kbd "C-p") #'fuzzy-prev)
    (define-key map (kbd "<up>") #'fuzzy-prev)
    (define-key map (kbd "C-d") #'fuzzy-kill-entry)
    (define-key map (kbd "<next>") (lambda () (interactive) (fuzzy--preview-scroll 1)))
    (define-key map (kbd "<prior>") (lambda () (interactive) (fuzzy--preview-scroll -1)))
    (define-key map (kbd "C-g") #'fuzzy-quit)
    (define-key map (kbd "<escape>") #'fuzzy-quit)
    map))

(define-derived-mode fuzzy-mode special-mode "Fuzzy"
  "Major mode for the fuzzy selector list buffer."
  (setq truncate-lines t))

;;; Entry points

(defun fuzzy--start (kind &optional initial)
  "Start a fuzzy selector of KIND, optionally with INITIAL query.
buffer 管理用底部弹出面板（≈ 对话框，不打乱当前窗口布局），
文件/内容搜索用整屏双栏。"
  (let ((config (current-window-configuration))
        (root (project-tree--detect-root)))
    (when (get-buffer fuzzy--buffer-name)
      (kill-buffer fuzzy--buffer-name))
    (if (eq kind 'buffers)
        ;; buffer 管理：底部弹出面板（≈ 对话框，不打乱当前布局，退出时
        ;; set-window-configuration 恢复）。不用 side window——side window
        ;; 及其父窗口不允许再分裂，放不下右侧预览窗
        (select-window (split-window (frame-root-window)
                                     (- (floor (* 0.4 (frame-height))))
                                     'below))
      (delete-other-windows))
    (switch-to-buffer (get-buffer-create fuzzy--buffer-name))
    (fuzzy-mode)
    (setq fuzzy--kind kind
          fuzzy--query (or initial "")
          fuzzy--strict nil
          fuzzy--config config
          fuzzy--root root
          default-directory root
          fuzzy--items (fuzzy--collect kind root))
    (hl-line-mode 1)
    (let ((win (split-window-right)))
      (set-window-buffer win (get-buffer-create fuzzy--preview-name)))
    (fuzzy--update)))

;;;###autoload
(defun fuzzy-files (&optional initial)
  "Fuzzy-find a project file in a two-pane buffer with live preview."
  (interactive)
  (fuzzy--start 'files initial))

;;;###autoload
(defun fuzzy-grep (&optional initial)
  "Grep project contents (rg) in a two-pane buffer with live preview."
  (interactive)
  (fuzzy--start 'grep initial))

;;;###autoload
(defun fuzzy-buffers ()
  "Manage buffers in a two-pane buffer: preview, switch, kill with DEL/C-d."
  (interactive)
  (fuzzy--start 'buffers))

;;;###autoload
(provide 'fuzzy)
;;; fuzzy.el ends here
