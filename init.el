;;; ~/.emacs.d/init.el --- Emacs 30 configuration  -*- lexical-binding: t; -*-

;; 对照 ~/.vimrc 的 Emacs 版配置（evil 模式，空格 leader 键位与 vimrc 一致）：
;;
;;   文件树 / 查找
;;     SPC e    文件树侧边栏开关（≈ <leader>e）
;;     SPC ce   文件树中定位当前文件（≈ <leader>ce）
;;     SPC ff   模糊查找项目文件（双栏 buffer：左列表右预览，可视模式用选中内容做关键词）
;;     SPC fg   ripgrep 搜索项目内容（同上，输入即搜）（≈ <leader>fg）
;;     SPC p    取光标下的单词、去掉斜杠后查找文件（≈ <leader>p）
;;   Git
;;     SPC g    git 状态窗口（左列表右 diff，s/u stage/unstage）（≈ <leader>g）
;;     SPC d    查看光标处修改块的 diff（git-signs.el）（≈ <leader>d）
;;     状态栏右侧显示当前行 git blame（光标停留约 1 秒后更新）
;;   其他
;;     SPC b    buffer 管理（左列表右预览，DEL/C-d 关闭选中 buffer，未保存时询问）
;;     SPC l    开关空白字符可视化（≈ <leader>l）
;;     C-s      保存（终端需先 stty -ixon 关掉流控）
;;     C-h/j/k/l  在分屏窗口之间移动
;;   fuzzy 选择器：直接打字过滤，C-j/C-k 上下选择，回车打开，
;;   -/= 水平分屏、\ 垂直分屏，PageUp/PageDown 滚动预览，Esc/C-g 退出
;;   文件树（motion state）：j/k 移动，回车/o 打开，TAB 展开折叠，
;;   -/= 水平分屏、\ 垂直分屏，r 刷新，q 关闭；git 状态窗口：s/u/r/q 同 vim
;;   补全列表：C-j/C-k 上下选择
;;   不用 evil 时的等价键位：C-x t / C-x e / C-x f / C-x g / C-c p / C-c g
;;   / C-c d / C-c b / C-c l，Shift+方向键切窗口

;;; Code:

;; ===== 包仓库（上海交大 SJTU 镜像：GNU + NonGNU ELPA） =====
;; 注：清华 TUNA 镜像的包文件会 404，换用 SJTU
(require 'package)
(setq package-archives
      '(("gnu" . "https://mirrors.sjtug.sjtu.edu.cn/emacs-elpa/gnu/")
        ("nongnu" . "https://mirrors.sjtug.sjtu.edu.cn/emacs-elpa/nongnu/")))
(package-initialize)

;; 唯一的第三方包是 evil；clone 本配置到新机器后首次启动时自动安装
;; （需要能访问上面的镜像；装不上也不影响其余功能，evil 相关键位自动跳过）
(unless (package-installed-p 'evil)
  (message "首次启动：正在从镜像安装 evil ...")
  (condition-case err
      (progn
        (package-refresh-contents)
        (package-install 'evil))
    (error (message "evil 安装失败（%s），其余功能不受影响" err))))

(add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))

;; ===== 基础界面 =====
(setq inhibit-startup-screen t)           ; 不显示欢迎页
(global-display-line-numbers-mode 1)      ; set number
(setq indicate-empty-lines nil)
(global-hl-line-mode 1)
;; 每个窗口上方显示文件名（≈ winbar）
(setq-default header-line-format
              '(:eval (concat " " (or (buffer-file-name) (buffer-name))
                              (and (buffer-modified-p) " [+]"))))
;; 搜索高亮（≈ hlsearch + incsearch，Emacs isearch 默认即增量+高亮）
(setq isearch-lazy-count t
      lazy-highlight-initial-delay 0)

;; ===== 欢迎界面（ASCII 字符画，替代默认欢迎页/目录列表） =====
(setq initial-scratch-message nil)        ; scratch 也保持空白

(defconst my/welcome-logo
  '("███████╗███╗   ███╗ █████╗  ██████╗███████╗"
    "██╔════╝████╗ ████║██╔══██╗██╔════╝██╔════╝"
    "█████╗  ██╔████╔██║███████║██║     ███████╗"
    "██╔══╝  ██║╚██╔╝██║██╔══██║██║     ╚════██║"
    "███████╗██║ ╚═╝ ██║██║  ██║╚██████╗███████║"
    "╚══════╝╚═╝     ╚═╝╚═╝  ╚═╝ ╚═════╝╚══════╝")
  "ASCII art logo for the welcome buffer.")

(defconst my/welcome-hints
  '("SPC e   文件树        SPC ff  查找文件    SPC fg  搜索内容"
    "SPC b   buffer 管理   SPC g   Git 状态    SPC d   修改块 diff"
    ""
    "q 关闭本页"))

(defvar welcome-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map "q" (lambda () (interactive) (kill-buffer (current-buffer))))
    map)
  "Keymap for `welcome-mode'.")

(define-derived-mode welcome-mode special-mode "Welcome"
  "Major mode for the startup welcome buffer.")

(defun my/welcome--insert-centered (lines &optional face)
  "Insert LINES centered horizontally in the current buffer.
同一组行共用同一个左边距（按组内最长行计算），保证字符画对齐。"
  (let* ((width (window-width))
         (maxw (apply #'max (mapcar #'string-width lines)))
         (pad (max 0 (/ (- width maxw) 2))))
    (dolist (line lines)
      (insert (make-string pad ?\s)
              (if face (propertize line 'face face) line)
              "\n"))))

(defun my/open-welcome ()
  "Show the welcome buffer when Emacs starts without a file argument."
  (when (or (string= (buffer-name) "*scratch*")
            (derived-mode-p 'dired-mode))
    (switch-to-buffer (get-buffer-create "*welcome*"))
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert "\n\n\n")
      (my/welcome--insert-centered my/welcome-logo 'font-lock-keyword-face)
      (insert "\n")
      (my/welcome--insert-centered my/welcome-hints 'font-lock-comment-face))
    (welcome-mode)
    (goto-char (point-min))))
(add-hook 'emacs-startup-hook #'my/open-welcome)

;; ===== 缩进：默认 2 空格（≈ shiftwidth/tabstop=2, expandtab） =====
(setq-default indent-tabs-mode nil
              tab-width 2
              standard-indent 2
              c-basic-offset 2
              js-indent-level 2
              css-indent-offset 2
              sh-basic-offset 2
              python-indent-offset 2)
(electric-indent-mode 1)                  ; ≈ smartindent

;; 打开文件时按前 100 行里最小的空格缩进宽度调整 tab-width（≈ SetIndent）
(defun my/detect-indent ()
  "Detect indentation width from the first 100 lines of the buffer."
  (when (and buffer-file-name (not (derived-mode-p 'special-mode)))
    (let ((indent nil))
      (save-excursion
        (goto-char (point-min))
        (dotimes (_ 100)
          (when (looking-at "^\\( +\\)\\S-")
            (let ((n (length (match-string 1))))
              (when (and (> n 0) (or (null indent) (< n indent)))
                (setq indent n))))
          (forward-line 1)))
      (when indent
        (setq-local tab-width indent)
        (dolist (var '(c-basic-offset js-indent-level css-indent-offset
                       sh-basic-offset python-indent-offset))
          (when (boundp var)
            (set (make-local-variable var) indent)))))))
(add-hook 'find-file-hook #'my/detect-indent)

;; ===== 补全 =====
;; 小窗补全：垂直列表 + flex 模糊匹配（≈ wildmenu / wildmode）
(fido-vertical-mode 1)
(setq completion-styles '(flex basic partial-completion)
      completion-auto-select nil)
;; 补全列表中 C-j/C-k 上下选择（≈ vimrc 弹窗里的 C-j/C-k）
(with-eval-after-load 'icomplete
  (define-key icomplete-minibuffer-map (kbd "C-j") #'icomplete-forward-completions)
  (define-key icomplete-minibuffer-map (kbd "C-k") #'icomplete-backward-completions))
;; 输入即补全：行内预览补全（Emacs 30 内置，≈ 自动触发补全菜单）
(when (fboundp 'global-completion-preview-mode)
  (global-completion-preview-mode 1))

;; ===== 自动重读外部修改（≈ autoread + checktime） =====
;; buffer 未修改时自动加载磁盘最新内容；两边都改了时保留本地，
;; 保存时 Emacs 会询问（等价于 vim 的冲突询问弹窗）
(global-auto-revert-mode 1)
(setq auto-revert-interval 1
      auto-revert-avoid-polling t
      auto-revert-check-vc-info t)

;; ===== 空白字符可视化（≈ listchars，C-c l 开关） =====
(setq whitespace-style '(face tabs tab-mark trailing nbsp nbsp-mark leading)
      whitespace-display-mappings
      '((tab-mark ?\t [?→ ?\t] [?\\ ?\t])
        (nbsp-mark ?\u00A0 [?␣])))
(global-set-key (kbd "C-c l") #'whitespace-mode)

;; ===== 窗口导航：Shift+方向键（≈ C-h/j/k/l） =====
(require 'windmove)
(windmove-default-keybindings)

;; ===== C-s 保存（终端需 stty -ixon） =====
(global-set-key (kbd "C-s") #'save-buffer)

;; ===== 项目文件树（自定义包） =====
(require 'project-tree)
(global-set-key (kbd "C-x t") #'project-tree)             ; 打开/关闭侧边栏
(global-set-key (kbd "C-x e") #'project-tree-reveal)      ; 定位当前文件

(defun my/region-or-symbol ()
  "Return active region text (first line, trimmed) or nil."
  (when (use-region-p)
    (string-trim
     (car (split-string (buffer-substring-no-properties
                         (region-beginning) (region-end))
                        "\n")))))

;; ===== 双栏模糊搜索：文件 / 内容 / buffer 管理（自定义包 fuzzy.el） =====
;; 左侧列表右侧预览，buffer 内直接打字过滤；回车打开，- 水平分屏，\ 垂直分屏
(require 'fuzzy)
(global-set-key (kbd "C-x f") #'fuzzy-files)    ; 模糊查找项目文件
(global-set-key (kbd "C-x g") #'fuzzy-grep)     ; ripgrep 搜索项目内容
(global-set-key (kbd "C-c b") #'fuzzy-buffers)  ; buffer 管理（C-d 关闭）

;; C-c p：取光标下的单词、去掉斜杠后模糊查找文件（≈ <leader>p）
(defun my/find-without-slashes ()
  "Fuzzy-find the symbol at point with all slashes stripped."
  (interactive)
  (let ((word (or (thing-at-point 'symbol t)
                  (user-error "光标下没有单词"))))
    (fuzzy-files (string-replace "/" "" word))))
(global-set-key (kbd "C-c p") #'my/find-without-slashes)

;; ===== Git 状态窗口（自定义包，C-c g 开关） =====
(require 'git-status)
(global-set-key (kbd "C-c g") #'git-status-toggle)

;; ===== Git 增删标记 + hunk 预览（纯 Elisp 实现，lisp/git-signs.el） =====
(require 'git-signs)
(git-signs-mode 1)
(global-set-key (kbd "C-c d") #'git-signs-show-hunk)

;; ===== 状态栏显示当前行 git blame（光标停留约 1 秒后更新） =====
(defvar-local my/blame-info ""
  "Git blame text for the current line, shown in the mode line.")
(defvar-local my/blame-last nil
  "Cache of (LINE . MTIME) of the last blame lookup.")

(defun my/blame-update ()
  "Query git blame for the current line into `my/blame-info'."
  (setq my/blame-info "")
  (when (and buffer-file-name
             (file-exists-p buffer-file-name)
             (not buffer-read-only)
             (not (derived-mode-p 'special-mode)))
    (let ((lnum (line-number-at-pos))
          (mtime (visited-file-modtime))
          (file buffer-file-name))
      ;; 同一行且文件未变时不重复查询
      (unless (equal my/blame-last (cons lnum mtime))
        (setq my/blame-last (cons lnum mtime))
        (let ((default-directory (file-name-directory file))
              (result nil))
          (with-temp-buffer
            (when (zerop (process-file
                          "git" nil t nil "blame" "-L"
                          (format "%d,%d" lnum lnum)
                          "--porcelain" "--" file))
              (goto-char (point-min))
              (let ((author (and (re-search-forward "^author \\(.*\\)" nil t)
                                 (match-string 1)))
                    (time (and (progn (goto-char (point-min))
                                      (re-search-forward "^author-time \\([0-9]+\\)" nil t))
                               (string-to-number (match-string 1))))
                    (summary (and (progn (goto-char (point-min))
                                         (re-search-forward "^summary \\(.*\\)" nil t))
                                  (match-string 1))))
                (setq result
                      (if (and author (string-match-p "Not Committed" author))
                          "  [Not committed]"
                        (let* ((info (format "  [%s %s"
                                             author
                                             (format-time-string "%Y-%m-%d" time)))
                               (room (- 50 (length info))))
                          (when (and (> room 1) summary)
                            (setq info (concat info " "
                                               (truncate-string-to-width
                                                summary room nil nil "…"))))
                          (concat info "]")))))))
          (setq my/blame-info result))))))

(defun my/blame-idle-update ()
  "Update blame info for the current buffer when Emacs is idle."
  (when (buffer-file-name)
    (my/blame-update)))
(run-with-idle-timer 1 t #'my/blame-idle-update)

;; 挂到 mode-line 右侧杂项区
(add-to-list 'mode-line-misc-info '(:eval my/blame-info))

;; ===== 注释 / 取消注释 =====
;; 内置操作：M-; comment-dwim（行尾注释/注释当前行或选中区），
;;           M-x comment-region / uncomment-region
;; 这里包一层：有选中区注释选中区，否则注释当前行；再按一次取消注释
(defun my/toggle-comment ()
  "Toggle comment for the active region, or the current line."
  (interactive)
  (if (use-region-p)
      (comment-or-uncomment-region (region-beginning) (region-end))
    (comment-or-uncomment-region (line-beginning-position)
                                 (line-beginning-position 2))))
(global-set-key (kbd "C-c ;") #'my/toggle-comment)

;; ===== evil：Vim 按键 + 空格 leader =====
;; 以下 evil-want-* 必须在 (require 'evil) 之前设置
(setq evil-want-C-u-scroll t        ; C-u 上翻半页
      evil-want-C-i-jump nil        ; 终端里把 TAB 留给补全/缩进
      evil-search-module 'isearch)  ; / 搜索用 isearch（增量+高亮，≈ hlsearch+incsearch）
(setq evil-undo-system 'undo-redo)  ; 用 Emacs 28+ 自带的 undo-redo

(when (require 'evil nil t)
  (evil-mode 1)

  ;; 自定义侧边栏/状态窗口用 motion state：j/k 移动 + 各自的 vim 式键位
  (evil-set-initial-state 'project-tree-mode 'motion)
  (evil-set-initial-state 'git-status-mode 'motion)
  ;; fuzzy 选择器靠直接打字输入关键词，用 emacs state
  (evil-set-initial-state 'fuzzy-mode 'emacs)
  ;; 欢迎页只读展示，motion state（q 关闭）
  (evil-set-initial-state 'welcome-mode 'motion)
  (with-eval-after-load 'project-tree
    (evil-define-key* 'motion project-tree-mode-map
      (kbd "RET") #'project-tree-open
      "o"         #'project-tree-open
      (kbd "TAB") #'project-tree-toggle
      "-"         #'project-tree-open-other-window
      "="         #'project-tree-open-other-window
      "\\"        #'project-tree-open-other-window-vertical
      "r"         #'project-tree-refresh
      "q"         #'quit-window))
  (with-eval-after-load 'git-status
    (evil-define-key* 'motion git-status-mode-map
      (kbd "RET") #'git-status-open-file
      "s"         #'git-status-stage
      "u"         #'git-status-unstage
      "r"         #'git-status-refresh
      "q"         #'git-status-quit))

  ;; C-h/j/k/l 在分屏窗口之间移动（≈ vimrc 的 <C-w>h/j/k/l 映射）
  (define-key evil-normal-state-map (kbd "C-h") #'windmove-left)
  (define-key evil-normal-state-map (kbd "C-j") #'windmove-down)
  (define-key evil-normal-state-map (kbd "C-k") #'windmove-up)
  (define-key evil-normal-state-map (kbd "C-l") #'windmove-right)
  (define-key evil-motion-state-map (kbd "C-h") #'windmove-left)
  (define-key evil-motion-state-map (kbd "C-j") #'windmove-down)
  (define-key evil-motion-state-map (kbd "C-k") #'windmove-up)
  (define-key evil-motion-state-map (kbd "C-l") #'windmove-right)
  ;; 插入模式下 C-s 保存（≈ vimrc 的 inoremap）
  (define-key evil-insert-state-map (kbd "C-s") #'save-buffer)

  ;; gc 注释/解注释（支持 gc{motion}、可视模式 gc、gcc 注释当前行）
  (evil-define-operator my/evil-comment (beg end)
    "Toggle comment for the motion or selection."
    (comment-or-uncomment-region beg end))
  (define-key evil-normal-state-map (kbd "g c") #'my/evil-comment)
  (define-key evil-visual-state-map (kbd "g c") #'my/evil-comment)

  ;; 可视模式下的 <leader>ff / <leader>fg：把选中内容作为搜索关键词
  (defun my/leader-find-file ()
    "Fuzzy-find file; in visual mode use the selection as initial input."
    (interactive)
    (let ((initial (my/region-or-symbol)))
      (when initial (deactivate-mark))
      (fuzzy-files initial)))

  (defun my/leader-grep ()
    "Grep project contents; in visual mode use the selection as initial input."
    (interactive)
    (let ((initial (my/region-or-symbol)))
      (when initial (deactivate-mark))
      (fuzzy-grep initial)))

  ;; 空格 leader，键位与 ~/.vimrc 一致
  (defvar my/leader-map (make-sparse-keymap) "空格 leader 键映射")
  (defvar my/leader-f-map (make-sparse-keymap))
  (defvar my/leader-c-map (make-sparse-keymap))
  (define-key my/leader-map (kbd "f") my/leader-f-map)
  (define-key my/leader-map (kbd "c") my/leader-c-map)
  (define-key my/leader-map (kbd "e") #'project-tree)            ; 文件树
  (define-key my/leader-c-map (kbd "e") #'project-tree-reveal)   ; 树中定位当前文件
  (define-key my/leader-c-map (kbd "c") #'my/toggle-comment)     ; 注释/取消注释
  (define-key my/leader-f-map (kbd "f") #'my/leader-find-file)   ; 模糊找文件
  (define-key my/leader-f-map (kbd "g") #'my/leader-grep)        ; rg 搜内容
  (define-key my/leader-map (kbd "p") #'my/find-without-slashes) ; 去斜杠查找
  (define-key my/leader-map (kbd "g") #'git-status-toggle)       ; git 状态窗口
  (define-key my/leader-map (kbd "b") #'fuzzy-buffers)           ; buffer 管理
  (define-key my/leader-map (kbd "l") #'whitespace-mode)         ; 空白字符显示
  (define-key my/leader-map (kbd "d") #'git-signs-show-hunk)    ; hunk diff 预览
  (define-key evil-normal-state-map (kbd "SPC") my/leader-map)
  (define-key evil-visual-state-map (kbd "SPC") my/leader-map))

;;; init.el ends here
(custom-set-variables
 ;; custom-set-variables was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 '(package-selected-packages '(evil)))
(custom-set-faces
 ;; custom-set-faces was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 )
