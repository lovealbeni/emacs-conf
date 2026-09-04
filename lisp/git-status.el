;;; git-status.el --- Minimal git status window  -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: lpp

;;; Commentary:

;; `git-status' opens a status window modeled after the hand-rolled
;; Vim version in ~/.vimrc. 布局为三栏：
;;
;;   左：porcelain 状态列表
;;   中：选中文件的暂存区版本（git show :file，只读，整文件+语法高亮）
;;   右：选中文件的工作区版本（真实文件 buffer，可直接编辑保存）
;;
;; 中/右两栏是左右对照 diff：整文件展示，修改过的行段用 diff 配色高亮；
;; 较短一侧的差异块后面会补幻影占位行（overlay 渲染，不是真实文本，
;; 不可编辑也不会被保存），两栏内容逐行对齐并同步滚动。
;; 光标在状态列表里移动时两栏实时切换。右栏编辑保存后高亮自动刷新。
;;
;; Keys in the status buffer:
;;   RET  open the file at point
;;   s    stage   (git add; works for untracked files/dirs too)
;;   u    unstage (git restore --staged, falls back to git reset)
;;   D    另开一个完整 ediff 会话对比该文件
;;   r    refresh
;;   q    quit
;;
;; No third-party dependencies; shells out to git.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'diff-mode)
(require 'git-ediff)

(defconst git-status-buffer-name "*git-status*")
(defconst git-status-diff-buffer-name "*git-diff*")        ; 中栏：暂存区版本
(defconst git-status-diff-work-buffer-name "*git-diff-work*") ; 右栏占位（文件已删除时）

(defface git-status-diff-add
  '((t :inherit diff-added))
  "Face for added/changed lines in the worktree (right) pane."
  :group 'git-status)
(defface git-status-diff-remove
  '((t :inherit diff-removed))
  "Face for removed/changed lines in the staged (middle) pane."
  :group 'git-status)
(defface git-status-diff-pad
  '((t :background "gray25" :extend t))
  "Face for phantom placeholder lines used to align the two panes."
  :group 'git-status)

(defvar-local git-status--root nil
  "Git repository root for the current status buffer.")
(defvar-local git-status--entries nil
  "List of (PATH :untracked BOOL :staged BOOL) for each status line.")
(defvar-local git-status--timer nil
  "Debounce timer for diff updates.")
(defvar-local git-status--base-win nil
  "Window showing the staged (middle) pane.")
(defvar-local git-status--work-win nil
  "Window showing the worktree (right) pane.")
(defvar git-status--diff-file nil
  "Absolute path of the file currently shown in the side-by-side diff.")
(defvar-local git-status--pads nil
  "Alignment pads ((AFTER-LINE . COUNT) ...) of the current diff pane.")

(defun git-status--find-root ()
  "Return the toplevel of the current git repository, or nil."
  (let ((root (string-trim
               (shell-command-to-string
                "git rev-parse --show-toplevel 2>/dev/null"))))
    (unless (string-empty-p root) root)))

(defun git-status--refresh-list ()
  "Regenerate the status list in the current status buffer."
  (let ((at-path (car-safe (git-status--entry-at-point))))
    (setq git-status--entries nil)
    (let ((inhibit-read-only t)
          (default-directory git-status--root)
          (lines (list "# Changes （回车打开, s=stage, u=unstage, D=ediff, r=刷新, q=关闭；右侧=暂存区│工作区对照，可编辑）")))
      (push nil git-status--entries)   ; header line placeholder
      (dolist (line (process-lines "git" "status" "--porcelain"))
        (when (>= (length line) 3)
          (let* ((x (substring line 0 1))
                 (path (substring line 3))
                 (path (if (string-match ".* -> " path)
                           (substring path (match-end 0))
                         path))
                 (path (string-trim path "\"" "\""))
                 (untracked (string= x "?"))
                 (staged (not (string-match-p "[ ?]" x))))
            (push (list path :untracked untracked :staged staged)
                  git-status--entries)
            (push (concat (substring line 0 2) " " path) lines))))
      (setq git-status--entries (nreverse git-status--entries)
            lines (nreverse lines))
      (erase-buffer)
      (insert (mapconcat #'identity lines "\n"))
      ;; 刷新后尽量把光标留在原来的文件上；首次打开停在第一个文件上
      (goto-char (point-min))
      (if at-path
          (let ((pos (cl-position at-path git-status--entries
                                  :key #'car :test #'equal)))
            (when pos (forward-line pos)))
        (when (cdr git-status--entries)
          (forward-line 1))))
    (git-status--update-diff)))

(defun git-status--entry-at-point ()
  "Return the entry for the current line, or nil on the header."
  (nth (1- (line-number-at-pos)) git-status--entries))

(defun git-status--diff-hunks (base cur)
  "Diff strings BASE and CUR with external diff -U0.
Return a list of hunks (OLD-START OLD-N NEW-START NEW-N)."
  (let ((tmp-a (make-temp-file "git-status-a"))
        (tmp-b (make-temp-file "git-status-b"))
        (buf (generate-new-buffer " *git-status-diff*"))
        (hunks nil))
    (unwind-protect
        (progn
          (with-temp-file tmp-a (insert base))
          (with-temp-file tmp-b (insert cur))
          ;; diff 退出码：0 相同，1 有差异，>1 出错
          (call-process "diff" nil buf nil "-U0" tmp-a tmp-b)
          (with-current-buffer buf
            (goto-char (point-min))
            (while (re-search-forward
                    "^@@ -\\([0-9]+\\)\\(?:,\\([0-9]+\\)\\)? \\+\\([0-9]+\\)\\(?:,\\([0-9]+\\)\\)? @@"
                    nil t)
              (push (list (string-to-number (match-string 1))
                          (if (match-string 2)
                              (string-to-number (match-string 2)) 1)
                          (string-to-number (match-string 3))
                          (if (match-string 4)
                              (string-to-number (match-string 4)) 1))
                    hunks))))
      (delete-file tmp-a)
      (delete-file tmp-b)
      (kill-buffer buf))
    (nreverse hunks)))

(defun git-status--hunk-ranges (hunks old-side)
  "Extract changed line ranges from HUNKS.
OLD-SIDE non-nil returns ranges for the base (left) side, nil for worktree."
  (delq nil
        (mapcar (lambda (h)
                  (let ((s (if old-side (nth 0 h) (nth 2 h)))
                        (n (if old-side (nth 1 h) (nth 3 h))))
                    (when (> n 0) (cons s (+ s n -1)))))
                hunks)))

(defun git-status--hunk-pads (hunks left-side)
  "Compute alignment pads from HUNKS; LEFT-SIDE non-nil for the base pane.
Return a list of (AFTER-LINE . COUNT)：该侧在 AFTER-LINE 行之后需要补
COUNT 个占位行，才能和另一侧的更长差异块对齐。"
  (delq nil
        (mapcar (lambda (h)
                  (let ((os (nth 0 h)) (on (nth 1 h))
                        (ns (nth 2 h)) (nn (nth 3 h)))
                    (if left-side
                        (when (> nn on)
                          (cons (if (zerop on) os (+ os on -1)) (- nn on)))
                      (when (> on nn)
                        (cons (if (zerop nn) ns (+ ns nn -1)) (- on nn))))))
                hunks)))

(defun git-status--highlight-ranges (ranges face)
  "Highlight line RANGES ((START . END) ...) in the current buffer with FACE.
Overlays are tagged with `git-status-diff' so they can be removed selectively."
  (save-excursion
    (dolist (r ranges)
      (let ((beg (progn (goto-char (point-min))
                        (forward-line (1- (car r)))
                        (line-beginning-position)))
            (end (progn (goto-char (point-min))
                        (forward-line (cdr r))
                        (point))))
        (let ((ov (make-overlay beg (min end (point-max)))))
          (overlay-put ov 'git-status-diff t)
          (overlay-put ov 'face face))))))

(defun git-status--insert-pads (pads)
  "Render phantom placeholder lines in the current buffer.
PADS 是 (AFTER-LINE . COUNT) 列表：在第 AFTER-LINE 行之后渲染 COUNT 个
空占位行。占位行用零宽 overlay 的 before-string 实现——不是真实文本，
光标进不去、无法编辑、不会被保存，但参与显示高度，从而把两栏的
相同内容逐行对齐。PADS 同时记入 buffer 局部的 `git-status--pads'，
供滚动同步做视觉行号换算。"
  (setq git-status--pads pads)
  (save-excursion
    (dolist (p pads)
      (when (> (cdr p) 0)
        (goto-char (point-min))
        ;; AFTER-LINE 超过末行（差异块在文件末尾）时占位行补在 buffer 末尾
        (if (>= (car p) (line-number-at-pos (point-max)))
            (goto-char (point-max))
          (forward-line (car p)))
        (let ((ov (make-overlay (point) (point))))
          (overlay-put ov 'git-status-diff t)
          (overlay-put ov 'before-string
                       (propertize (make-string (cdr p) ?\n)
                                   'face 'git-status-diff-pad)))))))

;;; 两栏滚动同步
;;; 占位行只保证两栏“视觉高度”一致：行数不等的 hunk 之后，两栏的行号
;;; 会永久错开（中栏第 15 行可能对应右栏第 16 行），所以同步必须按
;;; 视觉行号换算：视觉行 = 行号 + 之前累计的占位行数。

(defun git-status--vrow (line pads)
  "Return the visual row of buffer LINE given PADS."
  (+ line (cl-loop for (al . c) in pads
                   when (< al line) sum c)))

(defun git-status--line-at-vrow (vrow pads)
  "Inverse of `git-status--vrow': the buffer line shown at visual row VROW.
VROW 落在占位行区域时返回占位行之后的第一行真实行。"
  (let ((offset 0)
        (line nil))
    (dolist (p (sort (copy-sequence pads) (lambda (a b) (< (car a) (car b)))))
      (when (null line)
        (let ((al (car p))
              (c (cdr p)))
          (cond
           ((and (>= vrow (+ al offset 1))
                 (<= vrow (+ al offset c)))
            (setq line (1+ al)))
           ((> vrow (+ al offset c))
            (setq offset (+ offset c)))))))
    (or line (max 1 (- vrow offset)))))

(defvar git-status--in-sync nil
  "Non-nil while `git-status--sync-scroll' is mirroring scroll positions.")
(defvar git-status--pane-starts nil
  "Last known (BASE-WINDOW-START . WORK-WINDOW-START) of the diff panes.")

(defun git-status--sync-scroll ()
  "Mirror the vertical scroll position between the two diff panes.
挂在全局 post-command-hook（会话期间）：buffer 局部钩子覆盖不到
“鼠标滚轮滚动未选中窗口”的情况。"
  (when (and (not git-status--in-sync) git-status--diff-file)
    (let ((status-buf (get-buffer git-status-buffer-name)))
      (when (buffer-live-p status-buf)
        (let ((base-win (buffer-local-value 'git-status--base-win status-buf))
              (work-win (buffer-local-value 'git-status--work-win status-buf)))
          (when (and (window-live-p base-win) (window-live-p work-win))
            (let* ((base-start (window-start base-win))
                   (work-start (window-start work-win))
                   ;; 哪栏的位置实际变了就以哪栏为准（优先于选中窗口：
                   ;; 滚轮可以滚动未选中的窗格，若以选中窗口为准会把
                   ;; 刚滚动的窗格弹回原位）；都变了才以选中的为准
                   (src (cond
                         ((and git-status--pane-starts
                               (/= base-start (car git-status--pane-starts))
                               (= work-start (cdr git-status--pane-starts)))
                          base-win)
                         ((and git-status--pane-starts
                               (= base-start (car git-status--pane-starts))
                               (/= work-start (cdr git-status--pane-starts)))
                          work-win)
                         ((eq (selected-window) base-win) base-win)
                         ((eq (selected-window) work-win) work-win)
                         ;; 都没变 / 无法判断方向：不同步
                         (t nil))))
              (when src
                (let* ((dst (if (eq src base-win) work-win base-win))
                       (src-buf (window-buffer src))
                       (dst-buf (window-buffer dst))
                       ;; 按视觉行号换算：源窗口起始行的视觉行 →
                       ;; 目标栏里处于同一视觉行的真实行
                       (vrow (git-status--vrow
                              (with-current-buffer src-buf
                                (line-number-at-pos (window-start src)))
                              (buffer-local-value 'git-status--pads src-buf)))
                       (dst-line
                        (git-status--line-at-vrow
                         vrow (buffer-local-value 'git-status--pads dst-buf)))
                       (pos (with-current-buffer dst-buf
                              (save-excursion
                                (goto-char (point-min))
                                (forward-line
                                 (min (1- dst-line)
                                      (max 0 (1- (line-number-at-pos
                                                  (point-max))))))
                                (point))))
                       (visible-end (with-current-buffer dst-buf
                                      (save-excursion
                                        (goto-char pos)
                                        (forward-line (window-body-height dst))
                                        (point)))))
                  (setq git-status--in-sync t)
                  (set-window-start dst pos)
                  ;; dst 的光标若不在新可视区，redisplay 为保证光标可见
                  ;; 会把窗口滚回去，同步就失效了；这时把光标挪进可视区
                  (let ((pt (window-point dst)))
                    (unless (and (>= pt pos) (< pt visible-end))
                      (set-window-point dst pos)))
                  (set-window-hscroll dst (window-hscroll src))
                  ;; GUI 下平滑滚动可能停在半行处，像素级偏移也同步
                  (set-window-vscroll dst (window-vscroll src))
                  (setq git-status--pane-starts
                        (cons (window-start base-win) (window-start work-win))
                        git-status--in-sync nil))))))))))

(defun git-status--update-diff ()
  "Refresh the side-by-side diff panes for the entry at point.
中栏显示暂存区版本（只读），右栏显示工作区文件（真实 buffer，可编辑）。"
  (when git-status--timer
    (cancel-timer git-status--timer)
    (setq git-status--timer nil))
  (let* ((entry (git-status--entry-at-point))
         (root git-status--root)
         (prev-file git-status--diff-file)
         (base-buf (get-buffer-create git-status-diff-buffer-name))
         (base-win (and (window-live-p git-status--base-win)
                        git-status--base-win))
         (work-win (and (window-live-p git-status--work-win)
                        git-status--work-win))
         (rel (car-safe entry))
         (full (and rel (expand-file-name rel root)))
         (is-dir (and full (file-directory-p full)))
         (is-file (and full (file-exists-p full) (not is-dir)))
         ;; 右栏：真实文件 buffer；文件被删除/目录/无条目时用占位 buffer
         (work-buf (if is-file
                       (find-file-noselect full)
                     (get-buffer-create git-status-diff-work-buffer-name)))
         (base-content "")
         (cur ""))
    (cond
     ((null entry)
      (setq git-status--diff-file nil))
     (is-dir
      (setq base-content
            (format "（新增目录）\n%s"
                    (mapconcat #'identity
                               (directory-files full nil "^[^.]" t) "\n"))
            git-status--diff-file nil))
     (t
      (setq base-content (or (git-ediff--staged-content root rel) "")
            cur (if is-file
                    (with-current-buffer work-buf
                      (buffer-substring-no-properties
                       (point-min) (point-max)))
                  "")
            git-status--diff-file (and is-file full))))
    ;; 中栏：暂存区版本（按真实文件名设置 major mode，拿到语法高亮）
    (with-current-buffer base-buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (if (and (null entry) (string-empty-p base-content))
                    "（无内容）"
                  base-content)))
      (when full
        (let ((buffer-file-name full))
          (delay-mode-hooks (set-auto-mode))))
      (font-lock-mode 1)
      (read-only-mode 1)
      (setq header-line-format
            (if rel (format " 暂存区: %s" rel) " 暂存区")))
    ;; 右栏占位 buffer 的内容
    (unless is-file
      (with-current-buffer work-buf
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert (cond ((null entry) "（无内容）")
                        (is-dir "")
                        (t "（文件已删除）"))))
        (special-mode)
        (setq header-line-format
              (if rel (format " 工作区: %s" rel) " 工作区"))))
    ;; 真实文件保存后的自动刷新由全局 after-save-hook
    ;; （git-status--maybe-refresh-on-save）统一处理
    ;; 把两个 buffer 放进中/右窗口
    (when base-win (set-window-buffer base-win base-buf))
    (when work-win (set-window-buffer work-win work-buf))
    ;; 差异行段高亮 + 对齐占位行（未跟踪文件：暂存区为空，右栏整文件标为新增）
    (let* ((hunks (and entry is-file
                       (git-status--diff-hunks base-content cur)))
           (old-ranges (git-status--hunk-ranges hunks t))
           (new-ranges (git-status--hunk-ranges hunks nil)))
      (with-current-buffer base-buf
        (remove-overlays nil nil 'git-status-diff t)
        (git-status--highlight-ranges old-ranges 'git-status-diff-remove)
        (git-status--insert-pads (git-status--hunk-pads hunks t)))
      (with-current-buffer work-buf
        (remove-overlays nil nil 'git-status-diff t)
        (git-status--highlight-ranges new-ranges 'git-status-diff-add)
        (git-status--insert-pads (git-status--hunk-pads hunks nil)))
      ;; 只有切换到另一个文件时才定位到第一处差异；
      ;; 同一文件保存触发的刷新保持两栏滚动位置和光标不动
      (when (and hunks (or old-ranges new-ranges)
                 (not (equal prev-file git-status--diff-file)))
        (let ((old-line (or (caar old-ranges) 1))
              (new-line (or (caar new-ranges) 1)))
          (when base-win
            (set-window-start
             base-win
             (with-current-buffer base-buf
               (save-excursion (goto-char (point-min))
                               (forward-line (max 0 (- old-line 3)))
                               (point)))))
          (when work-win
            (let ((pos (with-current-buffer work-buf
                         (save-excursion (goto-char (point-min))
                                         (forward-line (max 0 (- new-line 3)))
                                         (point)))))
              (set-window-start work-win pos)
              (set-window-point work-win pos))))))
    ;; 记录两栏起始位置，供滚动同步判断方向
    (when (and base-win work-win)
      (setq git-status--pane-starts
            (cons (window-start base-win) (window-start work-win))))))

(defun git-status--maybe-refresh-on-save ()
  "Refresh the git status window when a file in its repo is saved.
挂在全局 after-save-hook：右栏（工作区）里 C-s 保存后立即重扫状态列表
并刷新两栏 diff，不需要在状态栏手动按 r。文件改回与暂存区一致时
条目会自动从列表里消失。"
  (when-let* ((buf (get-buffer git-status-buffer-name))
              (file buffer-file-name))
    (let ((root (buffer-local-value 'git-status--root buf)))
      (when (and root
                 (ignore-errors
                   (file-in-directory-p (file-truename file)
                                        (file-truename root))))
        (with-current-buffer buf
          (git-status--refresh-list))))))
(add-hook 'after-save-hook #'git-status--maybe-refresh-on-save)

(defun git-status--schedule-diff ()
  "Debounce diff updates while moving in the status buffer."
  (when git-status--timer
    (cancel-timer git-status--timer))
  (setq git-status--timer
        (run-with-timer 0.08 nil
                        (lambda (buf)
                          (when (buffer-live-p buf)
                            (with-current-buffer buf
                              (git-status--update-diff))))
                        (current-buffer))))

;;;###autoload
(defun git-status ()
  "Open the git status window.
三栏布局：左 = 状态列表，中 = 暂存区版本（只读），右 = 工作区（可编辑）。"
  (interactive)
  (let ((root (git-status--find-root)))
    (unless root
      (user-error "当前目录不是 git 仓库"))
    (delete-other-windows)
    (switch-to-buffer (get-buffer-create git-status-buffer-name))
    (git-status-mode)
    (setq git-status--root root
          default-directory root)
    (let* ((status-win (selected-window))
           (base-win (split-window-right)))
      (select-window base-win)
      (let ((work-win (split-window-right)))
        (set-window-buffer work-win
                           (get-buffer-create git-status-diff-work-buffer-name))
        (select-window status-win)
        (setq git-status--base-win base-win
              git-status--work-win work-win)
        ;; 滚动同步挂全局钩子（buffer 局部钩子覆盖不到滚轮滚未选中窗口的情况），
        ;; 函数自身用 git-status--diff-file 判断会话是否活跃，quit 时摘掉
        (add-hook 'post-command-hook #'git-status--sync-scroll)
        (git-status--refresh-list)
        ;; 状态栏固定 34 列，中/右两栏 diff 等宽：直接把中栏调成与右栏同宽
        ;; （窗口分隔条各占 1 列，按 frame 宽度算会差 1-2 列）
        (ignore-errors
          (window-resize status-win (- 34 (window-width status-win)) t)
          (window-resize base-win
                         (/ (- (window-width work-win) (window-width base-win))
                            2)
                         t))))))

;;;###autoload
(defun git-status-toggle ()
  "Toggle the git status window."
  (interactive)
  (if (get-buffer-window git-status-buffer-name)
      (git-status-quit)
    (git-status)))

(defun git-status-open-file ()
  "Open the file at point."
  (interactive)
  (let ((entry (git-status--entry-at-point)))
    (unless entry
      (user-error "请把光标放在文件上"))
    (let ((full (expand-file-name (car entry) git-status--root)))
      (git-status-quit)
      (find-file full))))

(defun git-status-ediff ()
  "Open a side-by-side editable ediff for the entry at point."
  (interactive)
  (let ((entry (git-status--entry-at-point)))
    (unless entry
      (user-error "请把光标放在要对比的文件上"))
    (when (file-directory-p (expand-file-name (car entry) git-status--root))
      (user-error "目录不支持 ediff"))
    (git-ediff-path git-status--root (car entry))))

(defun git-status-stage ()
  "Stage the file at point (git add; untracked files/dirs included)."
  (interactive)
  (let ((entry (git-status--entry-at-point)))
    (unless entry
      (user-error "请把光标放在要 stage 的文件上"))
    (let ((default-directory git-status--root))
      (unless (zerop (call-process "git" nil nil nil "add" "--" (car entry)))
        (user-error "git add 失败: %s" (car entry))))
    (git-status--refresh-list)))

(defun git-status-unstage ()
  "Unstage the file at point (git restore --staged)."
  (interactive)
  (let ((entry (git-status--entry-at-point)))
    (unless (and entry (plist-get (cdr entry) :staged))
      (user-error "请把光标放在已暂存的文件上"))
    (let ((default-directory git-status--root))
      (unless (zerop (call-process "git" nil nil nil
                                   "restore" "--staged" "--" (car entry)))
        ;; 老版本 git 没有 restore，退回 reset
        (call-process "git" nil nil nil "reset" "-q" "HEAD" "--"
                      (car entry))))
    (git-status--refresh-list)))

(defun git-status-refresh ()
  "Refresh the status list."
  (interactive)
  (git-status--refresh-list))

(defun git-status-quit ()
  "Close the status window and the two diff panes."
  (interactive)
  ;; 清掉工作区文件 buffer 里我们打的差异高亮/占位行（真实文件 buffer 不关闭）
  (when-let* ((file git-status--diff-file)
              (buf (and file (find-buffer-visiting file))))
    (with-current-buffer buf
      (remove-overlays nil nil 'git-status-diff t)))
  (remove-hook 'post-command-hook #'git-status--sync-scroll)
  (setq git-status--diff-file nil
        git-status--pane-starts nil)
  (dolist (name (list git-status-buffer-name
                      git-status-diff-buffer-name
                      git-status-diff-work-buffer-name))
    (when-let* ((win (get-buffer-window name)))
      (quit-window t win)))
  (when (get-buffer git-status-buffer-name)
    (kill-buffer git-status-buffer-name))
  (when (get-buffer git-status-diff-buffer-name)
    (kill-buffer git-status-diff-buffer-name))
  (when (get-buffer git-status-diff-work-buffer-name)
    (kill-buffer git-status-diff-work-buffer-name)))

(defvar git-status-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'git-status-open-file)
    (define-key map (kbd "s") #'git-status-stage)
    (define-key map (kbd "u") #'git-status-unstage)
    (define-key map (kbd "D") #'git-status-ediff)
    (define-key map (kbd "r") #'git-status-refresh)
    (define-key map (kbd "g") #'git-status-refresh)
    (define-key map (kbd "q") #'git-status-quit)
    map))

(define-derived-mode git-status-mode special-mode "Git-Status"
  "Major mode for the git status window."
  (setq truncate-lines t)
  (add-hook 'post-command-hook #'git-status--schedule-diff nil t))

;;;###autoload
(provide 'git-status)
;;; git-status.el ends here
