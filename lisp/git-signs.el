;;; git-signs.el --- Git add/change signs in the margin + hunk diff preview  -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: lpp

;;; Commentary:

;; 纯 Elisp 实现的 vim GitSigns 那套功能（对应 ~/.vimrc 的同名段落）：
;;
;;   在行号左侧的 margin 用颜色标出当前 buffer 相对 git 暂存区的变化：
;;     绿色 + = 新增行，黄色 ~ = 修改行，红色 - = 删除点（锚定在删除位置前的行）
;;     （未跟踪文件所有行标记为新增）
;;   更新时机：打开文件、保存文件后立即刷新；编辑停止约 0.3 秒后自动刷新
;;   M-x git-signs-show-hunk 在光标所在的修改块显示 diff 预览（q 关闭）
;;
;; 对比基准是暂存区版本（git show :file，未暂存过时即 HEAD 版本），
;; 逐行对比交给外部 diff（与 vim 版一致），hunk 解析和标记都是 Elisp。
;;
;; 开启：(git-signs-mode 1)

;;; Code:

(require 'cl-lib)

(defgroup git-signs nil
  "Git add/change signs in the margin."
  :group 'vc)

(defface git-signs-add
  '((t :foreground "green"))
  "Face for added lines."
  :group 'git-signs)

(defface git-signs-change
  '((t :foreground "yellow"))
  "Face for changed lines."
  :group 'git-signs)

(defface git-signs-delete
  '((t :foreground "red"))
  "Face for deletion anchors."
  :group 'git-signs)

(defvar-local git-signs--hunks nil
  "List of hunks for the current buffer.
Each hunk is a plist (:start N :end N :lines (..diff lines..)).")

(defvar-local git-signs--overlays nil
  "Sign overlays currently placed in the buffer.")

(defvar-local git-signs--timer nil
  "Debounce timer for `git-signs-update'.")

;;; Git helpers

(defun git-signs--root ()
  "Return the repo root for the current buffer, or nil."
  (when buffer-file-name
    (let ((default-directory (file-name-directory buffer-file-name))
          (buf (generate-new-buffer " *git-signs*")))
      (unwind-protect
          (when (zerop (process-file "git" nil buf nil
                                     "rev-parse" "--show-toplevel"))
            (with-current-buffer buf
              (string-trim (buffer-string))))
        (kill-buffer buf)))))

(defun git-signs--tracked-rel (root)
  "Return the repo-relative path of the current file, or nil if untracked."
  (let ((default-directory root)
        (buf (generate-new-buffer " *git-signs*")))
    (unwind-protect
        (when (zerop (process-file "git" nil buf nil
                                   "ls-files" "--full-name" "--"
                                   buffer-file-name))
          (let ((rel (with-current-buffer buf
                       (string-trim (buffer-string)))))
            (unless (string-empty-p rel) rel)))
      (kill-buffer buf))))

(defun git-signs--staged-content (root rel)
  "Return the staged version of REL as a string, or nil."
  (let ((default-directory root)
        (buf (generate-new-buffer " *git-signs*")))
    (unwind-protect
        (when (zerop (process-file "git" nil buf nil "show" (concat ":" rel)))
          (with-current-buffer buf (buffer-string)))
      (kill-buffer buf))))

;;; Diff parsing（vim 版 GitSignsDiff 的移植）

(defun git-signs--diff (base cur)
  "Run external diff -U3 between strings BASE and CUR, return its output."
  (let ((tmp-a (make-temp-file "git-signs-a"))
        (tmp-b (make-temp-file "git-signs-b"))
        (buf (generate-new-buffer " *git-signs-diff*")))
    (unwind-protect
        (progn
          (with-temp-file tmp-a (insert base))
          (with-temp-file tmp-b (insert cur))
          ;; diff 退出码：0 相同，1 有差异，>1 出错
          (call-process "diff" nil buf nil "-U3" tmp-a tmp-b)
          (with-current-buffer buf (buffer-string)))
      (delete-file tmp-a)
      (delete-file tmp-b)
      (kill-buffer buf))))

(defun git-signs--parse-hunks (diff-text)
  "Parse unified DIFF-TEXT into a list of change groups.
Each group is (:first N :last N :type add/change/del :lines (..))."
  (let ((hunks nil) (cur nil))
    (dolist (line (split-string diff-text "\n"))
      (cond
       ((string-match "^@@ -\\([0-9]+\\)\\(?:,\\([0-9]+\\)\\)? \\+\\([0-9]+\\)\\(?:,\\([0-9]+\\)\\)? @@" line)
        (push (list :new-start (string-to-number (match-string 3 line))
                    :new-n (if (match-string 4 line)
                               (string-to-number (match-string 4 line))
                             1)
                    :lines (list line))
              hunks)
        (setq cur (car hunks)))
       ;; cur 非 nil 说明已进入 hunk 内容区（---/+++ 文件头在第一个 @@ 之前，
       ;; 不需要在这里排除），所有行都计入统计，否则增删 "---"/"+++" 开头的
       ;; 内容行（如 markdown 分隔线）会被误丢，导致标记缺失
       (cur
        (plist-put cur :lines (append (plist-get cur :lines) (list line))))))
    ;; hunk 内部按上下文行分隔成若干变化组：
    ;;   只有 '+' 行       = 新增（绿色 +）
    ;;   既有 '-' 又有 '+' = 修改（黄色 ~）
    ;;   只有 '-' 行       = 删除（红色 -），锚定在删除点前的行
    (let ((groups nil))
      (dolist (h (nreverse hunks))
        (let ((new (if (zerop (plist-get h :new-n))
                       (1+ (plist-get h :new-start))
                     (plist-get h :new-start)))
              (minus 0) (plus-first -1) (plus-n 0))
          (cl-flet ((close-group ()
                      (cond
                       ((> plus-n 0)
                        (push (list :first plus-first
                                    :last (+ plus-first plus-n -1)
                                    :type (if (> minus 0) 'change 'add)
                                    :lines (plist-get h :lines))
                              groups))
                       ((> minus 0)
                        (let ((anchor (max 1 (1- new))))
                          (push (list :first anchor :last anchor
                                      :type 'del
                                      :lines (plist-get h :lines))
                                groups))))
                      (setq minus 0 plus-first -1 plus-n 0)))
            (dolist (ln (cdr (plist-get h :lines)))
              (unless (string-prefix-p "\\" ln)
                (pcase (and (> (length ln) 0) (aref ln 0))
                  (?\s (close-group) (cl-incf new))
                  (?- (cl-incf minus))
                  (?+ (when (< plus-first 0) (setq plus-first new))
                      (cl-incf plus-n)
                      (cl-incf new)))))
            (close-group))))
      (nreverse groups))))

;;; Sign rendering

(defun git-signs--set-margin (width)
  "Set `left-margin-width' to WIDTH and force visible windows to pick it up.
设置 left-margin-width 不会立即影响已显示的窗口（elisp 手册 Display
Margins 一节），必须 set-window-buffer 强制刷新，否则在已打开的 buffer
里第一次出现/消失标记时 margin 不会更新，表现为“标记看不到”。"
  (unless (eq left-margin-width width)
    (setq-local left-margin-width width)
    (dolist (win (get-buffer-window-list nil nil t))
      (set-window-buffer win (current-buffer)))))

(defun git-signs--clear ()
  "Remove all sign overlays from the current buffer."
  (mapc #'delete-overlay git-signs--overlays)
  (setq git-signs--overlays nil)
  (git-signs--set-margin 0))

(defun git-signs--place (first last type)
  "Put a margin sign on lines FIRST..LAST; TYPE is `add', `change' or `del'."
  (save-excursion
    (goto-char (point-min))
    (forward-line (1- first))
    (dotimes (_ (1+ (- last first)))
      (unless (eobp)
        (let ((ov (make-overlay (line-beginning-position)
                                (line-beginning-position))))
          (overlay-put ov 'before-string
                       (propertize
                        " " 'display
                        `((margin left-margin)
                          ,(propertize (pcase type
                                         ('add "+")
                                         ('change "~")
                                         ('del "-"))
                                       'face (pcase type
                                               ('add 'git-signs-add)
                                               ('change 'git-signs-change)
                                               ('del 'git-signs-delete))))))
          (push ov git-signs--overlays))
        (forward-line 1)))))

;;;###autoload
(defun git-signs-update ()
  "Recompute git signs for the current buffer."
  (interactive)
  (when git-signs--timer
    (cancel-timer git-signs--timer)
    (setq git-signs--timer nil))
  (when (and buffer-file-name
             (not (file-remote-p buffer-file-name))
             (not (derived-mode-p 'special-mode)))
    (git-signs--clear)
    (setq git-signs--hunks nil)
    (let ((root (git-signs--root)))
      (when root
        (let ((rel (git-signs--tracked-rel root)))
          (if (null rel)
              ;; 未跟踪文件：所有行都标记为新增
              (let ((lines (split-string
                            (buffer-substring-no-properties
                             (point-min) (point-max))
                            "\n")))
                (setq git-signs--hunks
                      (list (list :start 1 :end (line-number-at-pos (point-max))
                                  :lines (mapcar (lambda (l) (concat "+" l))
                                                 lines))))
                (git-signs--place 1 (line-number-at-pos (point-max)) 'add))
            (let* ((base (or (git-signs--staged-content root rel) ""))
                   (cur (buffer-substring-no-properties (point-min)
                                                        (point-max)))
                   (groups (git-signs--parse-hunks
                            (git-signs--diff base cur))))
              (setq git-signs--hunks
                    (mapcar (lambda (g)
                              (list :start (plist-get g :first)
                                    :end (plist-get g :last)
                                    :lines (plist-get g :lines)))
                            groups))
              (dolist (g groups)
                (git-signs--place (plist-get g :first)
                                  (plist-get g :last)
                                  (plist-get g :type)))))
          (when git-signs--hunks
            (git-signs--set-margin 1)))))))

(defun git-signs--schedule (&rest _)
  "Debounce `git-signs-update' after edits (≈ 0.3s)."
  (when git-signs--timer
    (cancel-timer git-signs--timer))
  (setq git-signs--timer
        (run-with-timer 0.3 nil
                        (lambda (buf)
                          (when (buffer-live-p buf)
                            (with-current-buffer buf
                              (git-signs-update))))
                        (current-buffer))))

;;; Hunk diff 预览

;;;###autoload
(defun git-signs-show-hunk ()
  "Show the diff hunk covering the current line in a small window."
  (interactive)
  (git-signs-update)
  (let ((lnum (line-number-at-pos))
        (found nil))
    (dolist (h git-signs--hunks)
      (when (and (>= lnum (plist-get h :start))
                 (<= lnum (plist-get h :end)))
        (setq found h)))
    (if (null found)
        (message "当前行不在任何修改块中")
      (with-current-buffer (get-buffer-create "*git-hunk*")
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert (mapconcat #'identity (plist-get found :lines) "\n"))
          (goto-char (point-min)))
        (diff-mode)
        (read-only-mode 1)
        (let ((win (display-buffer
                    (current-buffer)
                    '((display-buffer-in-side-window)
                      (side . bottom)
                      (window-height . fit-window-to-buffer)))))
          (when win
            (set-window-dedicated-p win t)))))))

;;; Minor mode

;;;###autoload
(define-minor-mode git-signs-mode
  "Global mode showing git add/change signs in the margin."
  :global t
  (if git-signs-mode
      (progn
        (add-hook 'find-file-hook #'git-signs-update)
        (add-hook 'after-save-hook #'git-signs-update)
        (add-hook 'after-revert-hook #'git-signs-update)
        (add-hook 'after-change-functions #'git-signs--schedule))
    (remove-hook 'find-file-hook #'git-signs-update)
    (remove-hook 'after-save-hook #'git-signs-update)
    (remove-hook 'after-revert-hook #'git-signs-update)
    (remove-hook 'after-change-functions #'git-signs--schedule)
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (git-signs--clear)))))

;;;###autoload
(provide 'git-signs)
;;; git-signs.el ends here
