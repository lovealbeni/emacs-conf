;;; project-tree.el --- Minimal project file tree and fuzzy finder  -*- lexical-binding: t; -*-

;; Copyright (C) 2025
;; Author: lpp
;; Version: 0.3.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: files, convenience

;;; Commentary:

;; Three commands:
;;
;;   M-x project-tree             Open sidebar with recursive project tree
;;   M-x project-tree-find-file   Fuzzy-find any file in the project
;;   M-x project-tree-reveal      Reveal the current file in the tree
;;
;; In the tree buffer: RET/o opens, TAB/SPC toggles a directory,
;; - opens in a horizontal split, \\ in a vertical split, r refreshes,
;; a creates a file/dir, d deletes, R renames/moves, q quits.
;;
;; No third-party dependencies. Project root detection falls back through
;; project.el -> vc -> projectile -> default-directory.

;;; Code:

(require 'cl-lib)

;;; Customization

(defgroup project-tree nil
  "Minimal project file tree and fuzzy finder."
  :group 'files)

(defcustom project-tree-ignored-dirs
  '(".git" ".hg" ".svn" ".bzr"
    "node_modules" ".npm" ".next" ".nuxt" ".cache"
    ".idea" ".vscode" ".DS_Store"
    "target" "build" "dist" "out" "__pycache__"
    ".venv" "venv" "env" ".tox" ".mypy_cache" ".pytest_cache"
    ".direnv" ".terraform" ".gradle" ".dart_tool")
  "Directory/file names to ignore in the tree."
  :type '(repeat string)
  :group 'project-tree)

(defcustom project-tree-ignored-extensions
  '(".elc" ".pyc" ".o" ".so" ".a" ".dylib" ".dll" ".exe"
    ".class" ".jar" ".war" ".zip" ".tar" ".gz" ".bz2" ".xz" ".7z"
    ".swp" ".swo" ".swn")
  "File extensions to ignore."
  :type '(repeat string)
  :group 'project-tree)

(defcustom project-tree-max-depth 6
  "Maximum recursion depth when scanning the tree."
  :type 'integer
  :group 'project-tree)

(defcustom project-tree-width 35
  "Width of the tree side window in columns."
  :type 'integer
  :group 'project-tree)

;;; Project root detection

(defun project-tree--detect-root ()
  "Return the project root for the current buffer.
Falls back to `default-directory' when no project backend is bound."
  (cond
   ((and (fboundp 'project-current)
         (fboundp 'project-root)
         (ignore-errors (project-current)))
    (project-root (project-current)))
   ((and (fboundp 'vc-root-dir) (vc-root-dir))
    (vc-root-dir))
   ((and (fboundp 'projectile-project-root)
         (ignore-errors (projectile-project-root)))
    (projectile-project-root))
   (t default-directory)))

;;; Scanning

(defun project-tree--ignored-p (name)
  "Return non-nil if NAME (dir or file) should be ignored."
  (or (member name project-tree-ignored-dirs)
      (let ((ext (file-name-extension name)))
        (and ext (member (concat "." ext) project-tree-ignored-extensions)))))

(defun project-tree--scan (dir depth &optional root)
  "Recursively scan DIR to DEPTH, return ((rel . type) ...).
REL paths are relative to ROOT (defaults to DIR on the outer call).
返回顺序为前序遍历：每个目录的子孙紧跟在该目录之后。"
  (let ((root (or root dir))
        (result '())
        (files (directory-files dir 'full nil 'nosort)))
    (setq files
          (sort files
                (lambda (a b)
                  (let ((da (file-directory-p a))
                        (db (file-directory-p b)))
                    (cond ((and da db)
                           (string< (file-name-nondirectory a)
                                    (file-name-nondirectory b)))
                          (da t)
                          (db nil)
                          (t (string< (file-name-nondirectory a)
                                      (file-name-nondirectory b))))))))
    (dolist (full files)
      (let ((name (file-name-nondirectory full)))
        (unless (or (string= name ".") (string= name "..")
                    (project-tree--ignored-p name))
          (let* ((rel (file-relative-name full root))
                 (type (if (file-directory-p full) 'dir 'file)))
            (push (cons rel type) result)
            (when (and (eq type 'dir) (> depth 0))
              (dolist (child (project-tree--scan full (1- depth) root))
                (push child result)))))))
    (nreverse result)))

(defun project-tree--all-files (root)
  "Return absolute paths of all files under ROOT (excluding ignored)."
  (let ((result '())
        (stack (list (cons root project-tree-max-depth))))
    (while stack
      (let* ((top (pop stack))
             (dir (car top))
             (depth (cdr top))
             (files (and (>= depth 0)
                         (directory-files dir 'full nil 'nosort))))
        (when files
          (dolist (f files)
            (let ((name (file-name-nondirectory f)))
              (unless (or (string= name ".") (string= name "..")
                          (project-tree--ignored-p name))
                (if (file-directory-p f)
                    (when (> depth 0)
                      (push (cons f (1- depth)) stack))
                  (push f result))))))))
    (sort result #'string<)))

;;; Tree state (in the tree buffer)

(defvar-local project-tree--root nil
  "Absolute path of the project root the current tree buffer shows.")
(defvar-local project-tree--entries nil
  "List of (RELATIVE-PATH . TYPE) entries for the current tree.")
(defvar-local project-tree--expanded nil
  "List of absolute paths of directories currently expanded.")

(defconst project-tree-buffer-name "*project-tree*")

;;; Rendering

(defun project-tree--indent (depth)
  "Return the leading branch glyph for DEPTH levels of nesting."
  (make-string (* depth 2) ?\s))

(defun project-tree--depth-of (rel)
  "Return nesting depth of REL relative to its root."
  (if (string= rel "") 0
    (1+ (cl-count ?/ rel))))

(defun project-tree--render ()
  "Build the displayed lines for the current tree buffer."
  (let* ((root project-tree--root)
         (entries project-tree--entries)
         (root-name (file-name-nondirectory (directory-file-name root)))
         (lines
          (list (propertize (concat root-name "/")
                            'face 'font-lock-keyword-face
                            'project-tree-root t
                            'project-tree-rel ""))))
    (let ((idx 0))
      (while (< idx (length entries))
        (let* ((pair (nth idx entries))
               (rel (car pair))
               (type (cdr pair))
               (full (expand-file-name rel root))
               (depth (project-tree--depth-of rel))
               (collapsed (and (eq type 'dir)
                               (not (member full project-tree--expanded))))
               (indent (project-tree--indent depth))
               (glyph (cond
                       ((eq type 'dir)
                        (propertize (if collapsed "[+] " "[−] ")
                                    'face 'font-lock-comment-face))
                       (t "    ")))
               (name (concat (file-name-nondirectory rel)
                             (if (eq type 'dir) "/" "")))
               (face (if (eq type 'dir)
                         'font-lock-function-name-face
                       'font-lock-variable-name-face))
               (line-text (concat indent glyph name))
               (line (propertize line-text
                                 'face face
                                 'project-tree-rel rel
                                 'project-tree-type type
                                 'project-tree-full full)))
          (push line lines)
          (if (and (eq type 'dir) collapsed)
              ;; 折叠的目录：跳过后续所有以 "rel/" 开头的子孙条目
              (let ((prefix (concat rel "/"))
                    (j (1+ idx)))
                (while (and (< j (length entries))
                            (string-prefix-p prefix (car (nth j entries))))
                  (setq j (1+ j)))
                (setq idx j))
            (setq idx (1+ idx))))))
    (nreverse lines)))

;;; Tree buffer

(defun project-tree--refresh (&optional jump-rel)
  "Re-render the tree buffer, keeping the cursor on the same node.
JUMP-REL non-nil 时改为把光标移到该相对路径所在的行。"
  (with-current-buffer (get-buffer-create project-tree-buffer-name)
    (let ((inhibit-read-only t)
          ;; 记下光标所在节点，重绘后跳回同一行
          (rel (or jump-rel
                   (and (derived-mode-p 'project-tree-mode)
                        (get-text-property (line-beginning-position)
                                           'project-tree-rel)))))
      (erase-buffer)
      (insert (mapconcat #'identity (project-tree--render) "\n"))
      (goto-char (point-min))
      (when rel
        (while (and (not (equal (get-text-property (line-beginning-position)
                                                   'project-tree-rel)
                                rel))
                    (not (eobp)))
          (forward-line 1)))
      ;; erase+insert 会把各窗口的 window-point 重置到开头，显式同步回当前行
      (dolist (win (get-buffer-window-list (current-buffer) nil t))
        (set-window-point win (line-beginning-position))))))

(defun project-tree--node-at-point ()
  "Return (FULL-PATH . TYPE) for the node at point."
  (save-excursion
    (let ((type nil)
          (full nil))
      (goto-char (line-beginning-position))
      (unless (get-text-property (point) 'project-tree-rel)
        (error "No project-tree node on this line"))
      (setq type (get-text-property (point) 'project-tree-type)
            full (get-text-property (point) 'project-tree-full))
      (cons full (or type 'root)))))
(defvar project-tree-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'project-tree-open)
    (define-key map (kbd "TAB") #'project-tree-toggle)
    (define-key map (kbd "SPC") #'project-tree-toggle)
    (define-key map (kbd "n") #'next-line)
    (define-key map (kbd "p") #'previous-line)
    (define-key map (kbd "j") #'next-line)
    (define-key map (kbd "k") #'previous-line)
    (define-key map (kbd "g") #'project-tree-refresh)
    (define-key map (kbd "r") #'project-tree-refresh)
    (define-key map (kbd "a") #'project-tree-add)
    (define-key map (kbd "d") #'project-tree-delete)
    (define-key map (kbd "R") #'project-tree-rename)
    (define-key map (kbd "q") #'quit-window)
    (define-key map (kbd "C-x f") #'project-tree-find-file)
    (define-key map (kbd "-") #'project-tree-open-other-window)
    (define-key map (kbd "=") #'project-tree-open-other-window)
    (define-key map (kbd "\\") #'project-tree-open-other-window-vertical)
    map))

(define-derived-mode project-tree-mode special-mode "Project-Tree"
  "Major mode for the project file tree."
  (setq buffer-read-only t)
  (setq truncate-lines t))

;;; Interactive commands

(defun project-tree-open ()
  "Open the file or directory at point."
  (interactive)
  (let* ((node (project-tree--node-at-point))
         (full (car node))
         (type (cdr node)))
    (when (eq type 'root)
      (user-error "Cannot open the project root itself"))
    (project-tree--open-node full type)))

(defun project-tree--open-split (how)
  "Open the node at point with HOW (`below' or `right'), always splitting."
  (let* ((node (project-tree--node-at-point))
         (full (car node))
         (type (cdr node)))
    (when (eq type 'root)
      (user-error "Cannot open the project root itself"))
    (if (eq type 'dir)
        (project-tree-toggle)
      ;; 基准窗口取树右侧的主窗口，没有就用当前窗口；总是 split 出新窗口
      (let* ((base (or (and (fboundp 'windmove-find-other-window)
                            (windmove-find-other-window 'right))
                       (selected-window)))
             (win (split-window base nil how)))
        (select-window win)
        (find-file full)))))

(defun project-tree-open-other-window ()
  "Open the file at point in a horizontal split (below)."
  (interactive)
  (project-tree--open-split 'below))

(defun project-tree-open-other-window-vertical ()
  "Open the file at point in a vertical split (right)."
  (interactive)
  (project-tree--open-split 'right))

(defun project-tree--open-node (full type)
  "Open FULL node of TYPE in the right-side window."
  (let* ((target (if (eq type 'dir) (file-name-as-directory full) full))
         (tree-window (selected-window))
         (other (and (fboundp 'windmove-find-other-window)
                     (windmove-find-other-window 'right))))
    (if other
        (progn (select-window other) (find-file target))
      (let ((new-win (split-window tree-window
                                   (- (window-width) project-tree-width) 'left)))
        (select-window new-win)
        (find-file target)))
    (select-window tree-window)))

(defun project-tree-toggle ()
  "Toggle expansion of the directory at point."
  (interactive)
  (let* ((node (project-tree--node-at-point))
         (full (car node))
         (type (cdr node)))
    (unless (eq type 'dir)
      (user-error "Not a directory"))
    (if (member full project-tree--expanded)
        (setq project-tree--expanded
              (cl-remove full project-tree--expanded :test #'string=))
      (push full project-tree--expanded))
    (project-tree--refresh)))

(defun project-tree--rescan ()
  "Rescan the tree entries, keeping the expansion state."
  (setq project-tree--entries
        (project-tree--scan project-tree--root project-tree-max-depth)))

(defun project-tree--parent-rel (full)
  "Return the relative path of FULL's parent (\"\" when it is the root)."
  (let ((parent (directory-file-name (file-name-directory full))))
    (if (string= parent (directory-file-name project-tree--root))
        ""
      (file-relative-name parent project-tree--root))))

(defun project-tree-add ()
  "Create a new file or directory next to the node at point.
光标在目录上时建到该目录里，在文件上时建到同级；输入以 / 结尾创建目录，
中间的目录层级会自动创建。"
  (interactive)
  (let* ((node (project-tree--node-at-point))
         (full (car node))
         (type (cdr node))
         (base (if (eq type 'dir)
                   (file-name-as-directory full)
                 (if (eq type 'root)
                     (file-name-as-directory project-tree--root)
                   (file-name-directory full))))
         (name (read-string
                (format "新建（相对 %s，以 / 结尾为目录）: "
                        (directory-file-name
                         (file-relative-name base project-tree--root))))))
    (when (string-empty-p (string-trim name))
      (user-error "名称不能为空"))
    (let ((target (expand-file-name name base)))
      (if (string-suffix-p "/" name)
          (make-directory target t)
        (make-directory (file-name-directory target) t)
        (make-empty-file target))
      ;; 展开从根到目标的所有祖先目录，让新条目可见
      (let ((dir (file-name-directory target)))
        (while (and dir (file-in-directory-p dir project-tree--root)
                    (not (string= (directory-file-name dir)
                                  (directory-file-name project-tree--root))))
          (unless (member (directory-file-name dir) project-tree--expanded)
            (push (directory-file-name dir) project-tree--expanded))
          (setq dir (file-name-directory (directory-file-name dir)))))
      (project-tree--rescan)
      (project-tree--refresh
       (file-relative-name (directory-file-name target) project-tree--root))
      (message "已创建 %s" (file-relative-name target project-tree--root)))))

(defun project-tree-delete ()
  "Delete the file or directory at point (asks for confirmation)."
  (interactive)
  (let* ((node (project-tree--node-at-point))
         (full (car node))
         (type (cdr node)))
    (when (eq type 'root)
      (user-error "不能删除项目根目录"))
    (when (y-or-n-p (if (eq type 'dir)
                        (format "删除目录 %s 及其全部内容？" full)
                      (format "删除文件 %s？" full)))
      (if (eq type 'dir)
          (delete-directory full t)
        (delete-file full))
      ;; 清理指向已删除目录的展开状态
      (let ((prefix (concat full "/")))
        (setq project-tree--expanded
              (cl-remove-if (lambda (d) (or (string= d full)
                                            (string-prefix-p prefix d)))
                            project-tree--expanded)))
      (project-tree--rescan)
      ;; 光标移到被删节点的父级
      (project-tree--refresh (project-tree--parent-rel full))
      (message "已删除 %s" full))))

(defun project-tree-rename ()
  "Rename/move the node at point (like mv); creates missing target parents."
  (interactive)
  (let* ((node (project-tree--node-at-point))
         (full (car node))
         (type (cdr node)))
    (when (eq type 'root)
      (user-error "不能重命名项目根目录"))
    (let* ((default-directory (file-name-directory full))
           (new-full (expand-file-name
                      (read-file-name
                       (format "移动/重命名 %s → " (file-name-nondirectory full))
                       default-directory nil nil
                       (file-name-nondirectory full)))))
      (when (string= (directory-file-name new-full) (directory-file-name full))
        (user-error "路径没有变化"))
      (when (file-exists-p new-full)
        (user-error "目标已存在: %s" new-full))
      (make-directory (file-name-directory new-full) t)
      (rename-file full new-full)
      ;; 目录移动后，同步展开状态里的旧路径
      (when (eq type 'dir)
        (let ((old (directory-file-name full))
              (new (directory-file-name new-full)))
          (setq project-tree--expanded
                (mapcar (lambda (d)
                          (cond ((string= d old) new)
                                ((string-prefix-p (concat old "/") d)
                                 (concat new "/" (substring d (1+ (length old)))))
                                (t d)))
                        project-tree--expanded))))
      (project-tree--rescan)
      (project-tree--refresh (file-relative-name new-full project-tree--root))
      (message "已移动 %s → %s" full new-full))))

(defun project-tree-refresh ()
  "Rescan the project and re-render."
  (interactive)
  (let ((root (or (and (derived-mode-p 'project-tree-mode)
                       project-tree--root)
                  (project-tree--detect-root))))
    (setq project-tree--root root
          project-tree--entries (project-tree--scan root project-tree-max-depth)
          project-tree--expanded nil)
    (project-tree--refresh)))

;;; Fuzzy finder

(defvar project-tree-find-file-history nil
  "History for `project-tree-find-file'.")

(defun project-tree--fuzzy-score (query candidate)
  "Score CANDIDATE against fuzzy QUERY. Higher is better, or nil."
  (if (string= query "")
      0
    (let* ((q query)
           (c candidate)
           (score 0)
           (last-match nil)
           (ok t))
      (while (and ok (not (string= q "")))
        (let* ((qc (aref q 0))
               (rest-q (substring q 1))
               (found nil)
               (pos 0))
          (while (and (not found) (< pos (length c)))
            (when (char-equal qc (aref c pos))
              (setq found t)
              (let ((bonus (cond
                            ((and last-match (memq (aref c pos) '(?_ ?\s ?- ?/ ?.)))
                             10)
                            (t 1))))
                (setq score (+ score bonus (max 0 (- 5 pos))))))
            (setq pos (1+ pos)))
          (if found
              (progn (setq c (substring c pos))
                     (setq q rest-q)
                     (setq last-match t))
            (setq ok nil))))
      (when ok (- score (length candidate))))))

(defun project-tree--candidates (root)
  "Build completion table for fuzzy-finding files under ROOT."
  (let* ((abs-files (project-tree--all-files root))
         (rel-files (mapcar (lambda (f) (file-relative-name f root)) abs-files)))
    (lambda (string pred action)
      (if (eq action 'metadata)
          '(metadata (display-sort-function . identity))
        (let ((matched
               (if (string= string "")
                   rel-files
                 (let (hits)
                   (dolist (cand rel-files)
                     (let ((s (project-tree--fuzzy-score string cand)))
                       (when s (push (cons s cand) hits))))
                   (mapcar #'cdr (sort hits
                                       (lambda (a b) (> (car a) (car b)))))))))
          (complete-with-action action matched string pred))))))

;;;###autoload
(defun project-tree-find-file (&optional initial)
  "Fuzzy-find any file in the current project and open it.
INITIAL, when non-nil, pre-fills the minibuffer input."
  (interactive)
  (let* ((root (project-tree--detect-root))
         (table (project-tree--candidates root))
         (choice (completing-read "Find file: " table nil 'confirm initial
                                  'project-tree-find-file-history))
         (full (expand-file-name choice root)))
    (find-file full)))

;;;###autoload
(defun project-tree-reveal ()
  "Open the project tree sidebar and move point to the current file."
  (interactive)
  (unless (buffer-file-name)
    (user-error "Current buffer is not visiting a file"))
  (let* ((file (expand-file-name (buffer-file-name)))
         (root (project-tree--detect-root)))
    (unless (file-in-directory-p file root)
      (user-error "Current file is not inside the project root"))
    (let ((buf (get-buffer-create project-tree-buffer-name))
          (pos nil))
      (unless (get-buffer-window buf)
        (project-tree))
      (with-current-buffer buf
        ;; 展开从根目录到文件之间的所有祖先目录
        (let ((dir (file-name-directory file)))
          (while (and dir (file-in-directory-p dir root)
                      (not (string= (directory-file-name dir)
                                    (directory-file-name root))))
            (push (directory-file-name dir) project-tree--expanded)
            (setq dir (file-name-directory (directory-file-name dir)))))
        (project-tree--refresh)
        ;; 找到文件所在行
        (goto-char (point-min))
        (let ((found nil))
          (while (and (not found) (not (eobp)))
            (if (equal (get-text-property (point) 'project-tree-full) file)
                (setq found t)
              (forward-line 1))))
        (setq pos (point)))
      ;; pop-to-buffer 会用 window point 覆盖 buffer point，位置要在跳转后再设
      (pop-to-buffer buf)
      (goto-char pos)
      (recenter))))

;;;###autoload
(defun project-tree ()
  "Open the project file tree in a side window.
If the buffer is already shown, hide it."
  (interactive)
  (let* ((root (project-tree--detect-root))
         (buf (get-buffer-create project-tree-buffer-name))
         (win (get-buffer-window buf)))
    (with-current-buffer buf
      (unless (derived-mode-p 'project-tree-mode)
        (project-tree-mode))
      (setq default-directory root)
      (setq project-tree--root root)
      (unless project-tree--entries
        (setq project-tree--entries
              (project-tree--scan root project-tree-max-depth))))
    (if win
        (quit-window nil win)
      (let ((new-win (display-buffer-in-side-window
                      buf
                      `((side . left)
                        (window-width . ,project-tree-width)
                        (preserve-size . t)
                        (no-other-window . t)))))
        (with-selected-window new-win
          (project-tree--refresh))))))

;;;###autoload
(provide 'project-tree)
;;; project-tree.el ends here