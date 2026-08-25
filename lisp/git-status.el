;;; git-status.el --- Minimal git status window  -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: lpp

;;; Commentary:

;; `git-status' opens a status window modeled after the hand-rolled
;; Vim version in ~/.vimrc: a porcelain status list on the left and a
;; live diff (diff-mode) in the window on the right.
;;
;; Keys in the status buffer:
;;   RET  open the file at point
;;   s    stage   (git add; works for untracked files/dirs too)
;;   u    unstage (git restore --staged, falls back to git reset)
;;   r    refresh
;;   q    quit
;;
;; No third-party dependencies; shells out to git.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defconst git-status-buffer-name "*git-status*")
(defconst git-status-diff-buffer-name "*git-diff*")

(defvar-local git-status--root nil
  "Git repository root for the current status buffer.")
(defvar-local git-status--entries nil
  "List of (PATH :untracked BOOL :staged BOOL) for each status line.")
(defvar-local git-status--timer nil
  "Debounce timer for diff updates.")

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
          (lines (list "# Changes （回车打开, s=stage, u=unstage, r=刷新, q=关闭）")))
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
      ;; 刷新后尽量把光标留在原来的文件上
      (goto-char (point-min))
      (when at-path
        (let ((pos (cl-position at-path git-status--entries
                                :key #'car :test #'equal)))
          (when pos (forward-line pos)))))
    (git-status--update-diff)))

(defun git-status--entry-at-point ()
  "Return the entry for the current line, or nil on the header."
  (nth (1- (line-number-at-pos)) git-status--entries))

(defun git-status--shell-diff (entry)
  "Return the shell command producing a diff for ENTRY."
  (let ((path (car entry)))
    (cond
     ((plist-get (cdr entry) :untracked)
      ;; 未跟踪文件：/dev/null 对它做 no-index diff，退出码 1 属正常
      (format "git diff --no-index -- /dev/null %s"
              (shell-quote-argument path)))
     ((plist-get (cdr entry) :staged)
      (format "git diff --cached -- %s" (shell-quote-argument path)))
     (t
      (format "git diff -- %s" (shell-quote-argument path))))))

(defun git-status--update-diff ()
  "Refresh the diff window for the entry at point."
  (when git-status--timer
    (cancel-timer git-status--timer)
    (setq git-status--timer nil))
  (let ((entry (git-status--entry-at-point))
        (root git-status--root)
        (buf (get-buffer-create git-status-diff-buffer-name)))
    (with-current-buffer buf
      (let ((inhibit-read-only t)
            (default-directory root))
        (erase-buffer)
        (if (null entry)
            (insert "（无内容）")
          (let ((full (expand-file-name (car entry) root)))
            (if (file-directory-p full)
                (insert "（新增目录）\n"
                        (mapconcat #'identity
                                   (directory-files full nil "^[^.]" t) "\n"))
              (insert (shell-command-to-string
                       (git-status--shell-diff entry)))))
          (when (= (point-min) (point-max))
            (insert "（无差异）")))
        (goto-char (point-min))
        (unless (derived-mode-p 'diff-mode)
          (diff-mode))
        (read-only-mode 1)))))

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
  "Open the git status window (status list left, diff right)."
  (interactive)
  (let ((root (git-status--find-root)))
    (unless root
      (user-error "当前目录不是 git 仓库"))
    (delete-other-windows)
    (switch-to-buffer (get-buffer-create git-status-buffer-name))
    (git-status-mode)
    (setq git-status--root root
          default-directory root)
    (git-status--refresh-list)
    (let ((win (split-window-right)))
      (set-window-buffer win (get-buffer git-status-diff-buffer-name)))
    (enlarge-window-horizontally (- 34 (window-width)))))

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
  "Close the status and diff windows."
  (interactive)
  (dolist (name (list git-status-buffer-name git-status-diff-buffer-name))
    (when-let* ((win (get-buffer-window name)))
      (quit-window t win)))
  (when (get-buffer git-status-buffer-name)
    (kill-buffer git-status-buffer-name))
  (when (get-buffer git-status-diff-buffer-name)
    (kill-buffer git-status-diff-buffer-name)))

(defvar git-status-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'git-status-open-file)
    (define-key map (kbd "s") #'git-status-stage)
    (define-key map (kbd "u") #'git-status-unstage)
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
