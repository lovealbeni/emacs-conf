;;; git-ediff.el --- 左右对照、可编辑的 git diff（内置 ediff 封装）  -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; Author: lpp

;;; Commentary:

;; 用内置 ediff 做的 git 分屏对比（≈ lazygit / IDE 的 side-by-side diff）：
;;
;;   左侧 = 暂存区版本（git show :file，只读）
;;   右侧 = 工作区文件（普通文件 buffer，可直接编辑、保存）
;;
;; 整文件左右对照（ediff 自动把差异行对齐），两侧按文件类型语法高亮。
;; ediff 控制窗口常用键：
;;   n / p   下一个 / 上一个差异
;;   !       编辑过右侧之后重新计算差异高亮
;;   q       退出对比，恢复之前的窗口布局
;;
;; 入口：
;;   M-x git-ediff-file    当前文件 vs 暂存区
;;   git-status 窗口按 D    对比光标处文件（*git-diff* 预览窗里同样可按 D）

;;; Code:

(require 'ediff)
(require 'subr-x)

;; ediff 默认弹新 frame 且上下分屏；改成单 frame 内左右分屏
(setq ediff-window-setup-function 'ediff-setup-windows-plain
      ediff-split-window-function 'split-window-horizontally
      ediff-merge-split-window-function 'split-window-horizontally)

(defvar git-ediff--base-buf nil
  "当前 ediff 会话左侧的暂存区版本 buffer（退出会话时关闭）。")

(defun git-ediff--staged-content (root rel)
  "Return the staged version of REL (git show :REL) as a string, or nil."
  (let ((default-directory root)
        (buf (generate-new-buffer " *git-ediff*")))
    (unwind-protect
        (when (zerop (process-file "git" nil buf nil "show" (concat ":" rel)))
          (with-current-buffer buf (buffer-string)))
      (kill-buffer buf))))

(defun git-ediff--quit-cleanup ()
  "Kill the temporary staged-version buffer after the ediff session."
  (when (buffer-live-p git-ediff--base-buf)
    (kill-buffer git-ediff--base-buf))
  (setq git-ediff--base-buf nil))
(add-hook 'ediff-quit-hook #'git-ediff--quit-cleanup)

;;;###autoload
(defun git-ediff-path (root rel)
  "Ediff REL under ROOT: left = staged version, right = working tree.
右侧是正常的文件 buffer（含未保存的修改），可直接编辑；未跟踪文件
左侧为空，整个文件显示为新增。"
  (let* ((full (expand-file-name rel root))
         (base (get-buffer-create (format "*git-base: %s*" rel)))
         (work (find-file-noselect full)))
    (with-current-buffer base
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (or (git-ediff--staged-content root rel) "")))
      ;; 借真实文件名设置 major mode，拿到对应语言的语法高亮
      (let ((buffer-file-name full))
        (delay-mode-hooks (set-auto-mode)))
      (font-lock-mode 1)
      (set-buffer-modified-p nil)
      (read-only-mode 1))
    (setq git-ediff--base-buf base)
    (ediff-buffers base work)))

;;;###autoload
(defun git-ediff-file ()
  "Ediff the current file against its staged version (side by side)."
  (interactive)
  (unless buffer-file-name
    (user-error "当前 buffer 没有对应文件"))
  (let* ((file (expand-file-name buffer-file-name))
         (default-directory (file-name-directory file))
         (root (string-trim
                (shell-command-to-string
                 "git rev-parse --show-toplevel 2>/dev/null"))))
    (when (or (string-empty-p root)
              (not (file-in-directory-p file root)))
      (user-error "当前文件不在 git 仓库中"))
    (git-ediff-path root (file-relative-name file root))))

;;;###autoload
(provide 'git-ediff)
;;; git-ediff.el ends here
