;;; ~/.emacs.d/init.el --- Emacs 30 configuration  -*- lexical-binding: t; -*-

;; 对照 ~/.vimrc 的 Emacs 版配置（evil 模式，空格 leader 键位与 vimrc 一致）：
;;
;;   文件树 / 查找
;;     SPC e    文件树侧边栏开关（≈ <leader>e）
;;     SPC ce   文件树中定位当前文件（≈ <leader>ce）
;;     SPC ff   模糊查找项目文件（双栏 buffer：左列表右预览，可视模式用选中内容做关键词）
;;     SPC fg   ripgrep 搜索项目内容（同上，输入即搜）（≈ <leader>fg）
;;     SPC p    取光标下的单词、去掉斜杠后查找文件（≈ <leader>p）
;;     SPC r    最近打开的文件/文件夹（欢迎页上按 1-9/0 或 RET 直达）
;;   Git
;;     SPC g    git 状态窗口（左状态列表，右侧暂存区│工作区左右对照 diff，可直接编辑）（≈ <leader>g）
;;     SPC d    查看光标处修改块的 diff（git-signs.el）（≈ <leader>d）
;;     SPC D    当前文件左右对照 diff（ediff：左暂存区右工作区，可直接编辑）
;;     状态栏右侧显示当前行 git blame（光标停留约 1 秒后更新）
;;   其他
;;     SPC b    buffer 管理（左列表右预览，DEL/C-d 关闭选中 buffer，未保存时询问）
;;     SPC l    开关空白字符可视化（≈ <leader>l）
;;     文件 / git 状态变化自动刷新（外部改动自动重读，git 状态窗口、
;;     文件树、git 增删标记在仓库变化时自动刷新）
;;     M-/      当前目录下即时模糊匹配文件名（≥2 字符触发，前 5 条），回车插入路径
;;     C-s      保存（终端需先 stty -ixon 关掉流控）
;;     C-h/j/k/l  在分屏窗口之间移动
;;   fuzzy 选择器：直接打字过滤，C-j/C-k 上下选择，回车打开，TAB 切换
;;   模糊/严格匹配（标题栏显示当前模式），
;;   -/= 水平分屏、\ 垂直分屏，PageUp/PageDown 滚动预览，Esc/C-g 退出
;;   文件树（motion state）：j/k 移动，回车/o 打开，TAB 展开折叠，
;;   -/= 水平分屏、\ 垂直分屏，a 新建文件/目录，d 删除，R 重命名/移动，
;;   r 刷新，q 关闭；git 状态窗口：s/u/r/q 同 vim
;;   补全列表：↑/↓ 或 C-j/C-k 上下选择，TAB/RET 上屏，Esc 关闭
;;   不用 evil 时的等价键位：C-x t / C-x e / C-x f / C-x g / C-c p / C-c g
;;   / C-c d / C-c b / C-c l / C-c r，Shift+方向键切窗口

;;; Code:

;; ===== 包仓库（上海交大 SJTU 镜像：GNU + NonGNU ELPA） =====
;; 注：清华 TUNA 镜像的包文件会 404，换用 SJTU
(require 'package)
(setq package-archives
      '(("gnu" . "https://mirrors.sjtug.sjtu.edu.cn/emacs-elpa/gnu/")
        ("nongnu" . "https://mirrors.sjtug.sjtu.edu.cn/emacs-elpa/nongnu/")))
(package-initialize)

;; 第三方包只有 evil 和 corfu；clone 本配置到新机器后首次启动时自动安装
;; （需要能访问上面的镜像；装不上也不影响其余功能，evil 相关键位自动跳过，
;; corfu 装不上时退回内置的行内补全预览）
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
(setq make-backup-files nil)              ; 不生成 foo~ 备份文件
(load-theme 'tsdh-dark t)                 ; 内置暗色主题（t = 不再确认安全性）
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

;; ===== 欢迎界面（红熊猫像素画 logo，替代默认欢迎页/目录列表） =====
(setq initial-scratch-message nil)        ; scratch 也保持空白

;; 红熊猫（小熊猫）像素头像的三种颜色
(defface my/welcome-panda-rust
  '((t :foreground "#c05f27"))
  "Rusty fur color of the red panda logo.")
(defface my/welcome-panda-cream
  '((t :foreground "#f4e8d8"))
  "Cream white patches of the red panda logo.")
(defface my/welcome-panda-dark
  '((t :foreground "#3a281e"))
  "Dark parts (ears/eyes/nose) of the red panda logo.")

;; 红熊猫头像像素图：R=锈红毛色 W=奶白斑纹 D=深色（耳朵/眼睛/鼻子） 空格=透明
(defconst my/welcome-panda-pixels
  '("    DD              DD    "
    "   DWWD            DWWD   "
    "  DWWWD            DWWWD  "
    "  DWWRRRRRRRRRRRRRRRRWWD  "
    " RRRRRRRRRRRRRRRRRRRRRRRR "
    "RRRRRRWWRRRRRRRRRRWWRRRRRR"
    "RRRRDDDDDDRRRRRRDDDDDDRRRR"
    "RRRRDDWDDDRRRRRRDDDWDDRRRR"
    "RRRRRDDRRRWWWWWWRRRDDRRRRR"
    "RRRRRDDRRWWWWWWWWRRDDRRRRR"
    "RRRRRRDRWWWDDDDWWWRDRRRRRR"
    "RRRRRRRRWWWWDDWWWWRRRRRRRR"
    "  RRRRRRRWWWWWWWWRRRRRRR  "
    "    RRRRRRWWWWWWRRRRRR    "
    "      RRRRRRRRRRRRRR      "
    "        RRRRRRRRRR        ")
  "Pixel-art red panda head.")

(defun my/welcome--pixel-line (row)
  "Render pixel ROW (chars R/W/D/space) as a propertized string of blocks."
  (mapconcat (lambda (ch)
               (pcase ch
                 (?R (propertize "█" 'face 'my/welcome-panda-rust))
                 (?W (propertize "█" 'face 'my/welcome-panda-cream))
                 (?D (propertize "█" 'face 'my/welcome-panda-dark))
                 (_  " ")))
             row ""))

(defconst my/welcome-wordmark
  '(" ▄▄▄▄▄▄"
    " █      ▄▄▄▄▄   ▄▄▄    ▄▄▄    ▄▄▄"
    " █▄▄▄▄▄ █ █ █  ▀   █  █▀  ▀  █   ▀"
    " █      █ █ █  ▄▀▀▀█  █       ▀▀▀▄"
    " █▄▄▄▄▄ █ █ █  ▀▄▄▀█  ▀█▄▄▀  ▀▄▄▄▀")
  "figlet mono9 \"Emacs\" wordmark.")

;; 头像在左、字标在右（垂直居中），拼成完整 logo
(defconst my/welcome-logo
  (let* ((panda (mapcar #'my/welcome--pixel-line my/welcome-panda-pixels))
         (word (mapcar (lambda (l) (propertize l 'face 'font-lock-keyword-face))
                       my/welcome-wordmark))
         (height (length panda))
         (offset (/ (- height (length word)) 2))
         (lines nil))
    (dotimes (i height (nreverse lines))
      (let ((j (- i offset)))
        (push (string-trim-right
               (concat (nth i panda) "  "
                       (if (and (>= j 0) (< j (length word))) (nth j word) "")))
              lines))))
  "Red panda head + Emacs wordmark logo for the welcome buffer.")

(defconst my/welcome-hints
  '("SPC e   文件树        SPC ff  查找文件    SPC fg  搜索内容"
    "SPC b   buffer 管理   SPC g   Git 状态    SPC d   修改块 diff"
    "SPC r   最近打开（下方列表按 1-9/0 或 RET 直达）"
    ""
    "q 关闭本页"))

(defvar welcome-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map "q" (lambda () (interactive) (kill-buffer (current-buffer))))
    ;; RET 打开光标处的“最近打开”条目
    (define-key map (kbd "RET") #'push-button)
    ;; 数字键 1-9/0 直达最近打开的第 1-10 条（定义见下方“最近打开”一节）
    (dotimes (i 10)
      (let ((n i))
        (define-key map (kbd (format "%d" (mod (1+ n) 10)))
                    (lambda () (interactive) (my/welcome-open-recent n)))))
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
      (insert "\n")
      ;; logo 自带配色，不再统一套 face
      (my/welcome--insert-centered my/welcome-logo)
      (insert "\n")
      (my/welcome--insert-centered my/welcome-hints 'font-lock-comment-face)
      (my/welcome--insert-recent))
    (welcome-mode)
    (goto-char (point-min))))
(add-hook 'emacs-startup-hook #'my/open-welcome)

;; ===== 最近打开（≈ VSCode 最近列表，C-c r 或欢迎页数字键直达） =====
(recentf-mode 1)
(setq recentf-max-saved-items 20)  ; 多存几条，界面上只显示前 10 个
;; dired 打开过的目录也记入最近列表（≈ 最近打开的文件夹/工程）
(add-hook 'dired-mode-hook
          (lambda () (recentf-add-file (expand-file-name default-directory))))

(defun my/recent-entries ()
  "Return up to 10 recent files/dirs that still exist on disk."
  (seq-take (seq-filter #'file-exists-p recentf-list) 10))

(defun my/open-recent ()
  "Fuzzy-pick a recent file/dir in the minibuffer and open it."
  (interactive)
  (find-file (completing-read "最近打开: " recentf-list nil t)))
(global-set-key (kbd "C-c r") #'my/open-recent)

(defun my/welcome-open-recent (n)
  "Open the Nth (0-based) entry of `my/recent-entries'."
  (interactive)
  (when-let* ((f (nth n (my/recent-entries))))
    (find-file f)))

(defun my/welcome--insert-recent ()
  "Insert the recent files/dirs list (1-9/0 shortcuts + RET buttons)."
  (let ((recent (my/recent-entries)))
    (when recent
      (insert "\n")
      (let* ((i 0)
             (items (mapcar (lambda (f)
                              (cons (format "%d" (mod (setq i (1+ i)) 10))
                                    (abbreviate-file-name f)))
                            recent))
             (maxw (apply #'max (mapcar (lambda (it) (+ 4 (string-width (cdr it))))
                                        items)))
             (pad (max 0 (/ (- (window-width) maxw) 2))))
        (my/welcome--insert-centered
         (list (propertize "── 最近打开 " 'face 'font-lock-comment-face)))
        (dolist (it items)
          (insert (make-string pad ?\s)
                  (propertize (car it) 'face 'font-lock-keyword-face) "  ")
          (insert-text-button (cdr it)
                              'action (lambda (b) (find-file (button-get b 'path)))
                              'path (cdr it)
                              'follow-link t)
          (insert "\n"))))))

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
                       sh-basic-offset python-indent-offset
                       typescript-ts-mode-indent-offset))
          (when (boundp var)
            (set (make-local-variable var) indent)))))))
(add-hook 'find-file-hook #'my/detect-indent)

;; ===== TS / TSX / JSX 高亮 =====
;; tree-sitter 语法树高亮（Emacs 31 自带 typescript-ts-mode / tsx-ts-mode，
;; 语法文件由 treesit-install-language-grammar 编译安装在 ~/.emacs.d/tree-sitter/）
(add-to-list 'auto-mode-alist '("\\.ts\\'"  . typescript-ts-mode))
(add-to-list 'auto-mode-alist '("\\.tsx\\'" . tsx-ts-mode))
(add-to-list 'auto-mode-alist '("\\.jsx\\'" . tsx-ts-mode))

;; ===== 补全 =====
;; 小窗补全：垂直列表 + flex 模糊匹配（≈ wildmenu / wildmode）
(fido-vertical-mode 1)
(setq completion-styles '(flex basic partial-completion)
      completion-auto-select nil)
;; 补全列表中 C-j/C-k 上下选择（≈ vimrc 弹窗里的 C-j/C-k）
(with-eval-after-load 'icomplete
  (define-key icomplete-minibuffer-map (kbd "C-j") #'icomplete-forward-completions)
  (define-key icomplete-minibuffer-map (kbd "C-k") #'icomplete-backward-completions))

;; corfu：光标处弹出 VSCode 式补全列表（方向键/C-j/C-k 选择，TAB/RET 上屏，
;; Esc 关闭），终端下用 overlay 显示；装不上时退回内置的行内补全预览
(unless (package-installed-p 'corfu)
  (message "首次启动：正在从镜像安装 corfu ...")
  (condition-case err
      (progn
        (unless package-archive-contents (package-refresh-contents))
        (package-install 'corfu))
    (error (message "corfu 安装失败（%s），退回行内补全预览" err))))

(if (require 'corfu nil t)
    (progn
      (setq corfu-auto t               ; 输入即弹出补全列表
            corfu-auto-delay 0.1
            corfu-auto-prefix 2        ; 输入 2 个字符后触发
            corfu-cycle t              ; 列表循环选择
            corfu-preselect 'first)    ; 预选第一项（VSCode 行为）
      (global-corfu-mode 1)
      ;; corfu-map 自带上下方向键；补 C-j/C-k（≈ vimrc 弹窗键位）和 TAB/RET 上屏
      (keymap-set corfu-map "C-j" #'corfu-next)
      (keymap-set corfu-map "C-k" #'corfu-previous)
      (keymap-set corfu-map "TAB" #'corfu-insert)
      (keymap-set corfu-map "RET" #'corfu-insert))
  ;; corfu 不可用时的后备：行内预览补全（Emacs 30 内置）
  (when (fboundp 'global-completion-preview-mode)
    (global-completion-preview-mode 1)
    (with-eval-after-load 'completion-preview
      (keymap-set completion-preview-active-mode-map "C-j" #'completion-preview-next-candidate)
      (keymap-set completion-preview-active-mode-map "C-k" #'completion-preview-prev-candidate))))

;; markdown / 纯文本没有语言服务器，扫描各打开 buffer 里出现过的单词做补全
;; （≈ VSCode 的 word-based suggestions），排在各模式自带的补全源之后做兜底，
;; 这样写 .md 时补全列表也有候选
(defun my/words-capf ()
  "Complete words seen in open buffers.
候选来自所有小于 1MB 的普通编辑 buffer（跳过内部/只读 buffer）。"
  (when-let* ((bounds (bounds-of-thing-at-point 'symbol))
              ((> (cdr bounds) (car bounds))))
    (list (car bounds) (cdr bounds)
          (completion-table-dynamic
           (lambda (prefix)
             (let ((re (concat "\\_<" (regexp-quote prefix) "\\(\\sw\\|\\s_\\)+"))
                   (words nil))
               (dolist (buf (buffer-list))
                 (with-current-buffer buf
                   (when (and (< (buffer-size) 1000000)
                              (not (string-prefix-p " " (buffer-name)))
                              (not (derived-mode-p 'special-mode)))
                     (save-excursion
                       (goto-char (point-min))
                       (while (re-search-forward re nil t)
                         (push (match-string-no-properties 0) words))))))
               (delete-dups words)))))))

(add-hook 'completion-at-point-functions #'my/words-capf t)

;; ===== 自动重读外部修改（≈ autoread + checktime） =====
;; buffer 未修改时自动加载磁盘最新内容；两边都改了时保留本地，
;; 保存时 Emacs 会询问（等价于 vim 的冲突询问弹窗）
(global-auto-revert-mode 1)
(setq auto-revert-interval 1
      auto-revert-avoid-polling t            ; 优先用文件系统通知（inotify）
      auto-revert-check-vc-info t            ; git 分支/状态变化也刷新
      auto-revert-verbose nil                ; 重读时不在 echo area 刷屏
      global-auto-revert-non-file-buffers t) ; dired 等非文件 buffer 也自动刷新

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

;; M-/：在当前 buffer 所在目录下即时模糊搜索文件，不预扫文件；
;; 在 minibuffer 输入至少 my/insert-file-min-chars 个字符后才用
;; rg + grep 做即时模糊匹配，只取匹配度最高的前 5 条，
;; 回车把路径插入光标处。
;; （走 fido-vertical-mode，底部弹出补全列表，C-j/C-k 选择）
(defcustom my/insert-file-min-chars 2
  "M-/ 搜索文件时，至少输入这么多个字符才开始匹配。"
  :type 'integer)

(defun my/fuzzy-file-matches (dir input)
  "Return at most 5 files under DIR whose paths fuzzily match INPUT.
大小写不敏感。 INPUT 不足 my/insert-file-min-chars 个字符时不搜索。
匹配分两步：先用 grep -F 找路径中连续包含 INPUT 的文件（最相关），
没有命中再退化为模糊匹配（INPUT 的每个字符按顺序出现即可）。
命中后按路径长度升序（短路径优先）取前 5 条。
注意不能在 grep 后接 head 截断：大目录下前 N 条只是 rg 遍历顺序的
前 N 个，目标文件很可能根本进不了候选。"
  (when (>= (length input) my/insert-file-min-chars)
    (let* ((default-directory (file-name-as-directory (expand-file-name dir)))
           (run (lambda (args)
                  (split-string
                   (shell-command-to-string
                    (format "rg --files 2>/dev/null | grep -i %s" args))
                   "\n" t)))
           (files (or (funcall run (format "-F -- %s"
                                           (shell-quote-argument input)))
                      (funcall run (format "-E -- %s"
                                           (shell-quote-argument
                                            (mapconcat
                                             (lambda (c) (regexp-quote (string c)))
                                             (string-to-list input) ".*"))))))
           (files (sort files (lambda (a b) (< (length a) (length b))))))
      (if (> (length files) 5)
          (list (nth 0 files) (nth 1 files) (nth 2 files)
                (nth 3 files) (nth 4 files))
        files))))

(defun my/insert-project-file ()
  "在当前 buffer 所在目录下即时模糊搜索文件，回车把路径插入光标处。
不预先遍历文件列表；输入至少 my/insert-file-min-chars 个字符后
才开始匹配，最多列 5 条。 插入的路径相对当前目录。"
  (interactive)
  (unless (executable-find "rg")
    (user-error "需要安装 ripgrep (rg)"))
  (let* ((dir (expand-file-name default-directory))
         ;; 不能用 completion-table-dynamic：它会把 rg 的结果包装成列表再
         ;; 交给 all-completions 过滤，Emacs 31 起列表候选只保留
         ;; “以输入开头”的，子目录文件会被全部丢掉。
         ;; 这里直接写“编程式补全表”（函数表），候选原样受信任。
         (table (lambda (string pred action)
                  (cond
                   ((eq action 'metadata)
                    ;; display/cycle-sort-function 设为 identity，
                    ;; 保留 my/fuzzy-file-matches 排好的相关度顺序，
                    ;; 不让 flex 按自己的分数重排。
                    '(metadata (category . file)
                               (display-sort-function . identity)
                               (cycle-sort-function . identity)))
                   ((eq (car-safe action) 'boundaries) nil) ; 默认边界 (0 . 0)
                   (t
                    ;; 关键：fido 的补全风格只有 flex，flex 会先按
                    ;; completion-boundaries 切出前缀（默认边界 → 空前缀），
                    ;; 再拿空前缀调 all-completions 要候选、自己打分。
                    ;; 也就是说本表收到的 string 永远是 ""，真实输入只能
                    ;; 自己从 minibuffer 里取。 取到后交给 rg 匹配，
                    ;; 返回的少数候选再由 flex 打分排序，完全兼容标准
                    ;; 补全流程（base-size=0，RET 才能正确替换输入退出）。
                    (let* ((query (if (minibufferp (current-buffer))
                                      (minibuffer-contents)
                                    string))
                           (matches (my/fuzzy-file-matches dir query)))
                      (cond
                       ((null action) (or (try-completion query matches)
                                          query))
                       ((eq action t) matches)
                       (t (and (member query matches) t))))))))
         (choice (completing-read "插入文件: " table)))
    (when (and choice (not (string-empty-p choice)))
      (insert choice))))
(global-set-key (kbd "M-/") #'my/insert-project-file)

;; C-c p：取光标下的单词、去掉斜杠后模糊查找文件（≈ <leader>p）
(defun my/find-without-slashes ()
  "Fuzzy-find the symbol at point with all slashes stripped."
  (interactive)
  (let ((word (or (thing-at-point 'symbol t)
                  (user-error "光标下没有单词"))))
    (fuzzy-files (string-replace "/" "" word))))
(global-set-key (kbd "C-c p") #'my/find-without-slashes)

;; ===== Git 状态窗口（自定义包，C-c g 开关） =====
(require 'git-ediff)
(require 'git-status)
(global-set-key (kbd "C-c g") #'git-status-toggle)

;; ===== Git 增删标记 + hunk 预览（纯 Elisp 实现，lisp/git-signs.el） =====
(require 'git-signs)
(git-signs-mode 1)
(global-set-key (kbd "C-c d") #'git-signs-show-hunk)

;; ===== 监听 git / 文件变化，自动刷新 =====
;; 文件内容本身由上面的 global-auto-revert-mode 重读；
;; 这里负责“仓库状态”层面的刷新：Emacs 空闲时每 2 秒对当前打开的仓库
;; 跑一次 git status，输出指纹变了才刷新，避免无意义地重绘：
;;   - git 状态窗口（lisp/git-status.el）
;;   - 文件树（保留已展开的目录）
;;   - 可见 buffer 的 git 增删标记（stage/unstage 会改变对比基准）
(defvar my/watch-status-hash (make-hash-table :test #'equal)
  "仓库根目录 -> 上次 git status 输出的 md5 指纹。")

(defun my/watch-repo-root ()
  "Return the normalized git root for the current buffer, or nil."
  (when-let* ((file buffer-file-name)
              (root (vc-git-root file)))
    (directory-file-name (expand-file-name root))))

(defun my/watch-refresh-repo (root)
  "Refresh git status window / file tree / git signs for repo ROOT."
  ;; 1. git 状态窗口（只在该窗口正显示这个仓库时）
  (when-let* ((buf (get-buffer git-status-buffer-name)))
    (with-current-buffer buf
      (when (equal git-status--root root)
        (git-status--refresh-list))))
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      ;; 2. 文件树：project-tree-refresh 会清空展开状态，刷新后恢复
      (when (and (derived-mode-p 'project-tree-mode)
                 (equal project-tree--root root)
                 (get-buffer-window buf))
        (let ((expanded project-tree--expanded))
          (project-tree-refresh)
          (setq project-tree--expanded expanded)
          (project-tree--refresh)))))
  ;; 3. 可见 buffer 的 git 增删标记
  (dolist (win (window-list))
    (with-current-buffer (window-buffer win)
      (when-let* ((file buffer-file-name)
                  (broot (my/watch-repo-root)))
        (when (equal broot root)
          (git-signs-update))))))

(defun my/watch-check ()
  "Check watched repos; refresh when `git status' output changed."
  ;; minibuffer 正在用时跳过，避免刷新打断正在输入的命令
  (unless (active-minibuffer-window)
    (let ((roots nil))
      (when-let* ((buf (get-buffer git-status-buffer-name)))
        (when (buffer-live-p buf)
          (with-current-buffer buf
            (when git-status--root (push git-status--root roots)))))
      (dolist (buf (buffer-list))
        (with-current-buffer buf
          (when (and (derived-mode-p 'project-tree-mode)
                     project-tree--root
                     (get-buffer-window buf))
            (push project-tree--root roots))))
      (when-let* ((root (my/watch-repo-root)))
        (push root roots))
      (dolist (root (delete-dups roots))
        (condition-case nil
            (let* ((default-directory root)
                   (out (with-temp-buffer
                          (when (zerop (process-file "git" nil t nil
                                                     "status" "--porcelain"))
                            (buffer-string))))
                   (new (and out (md5 out)))
                   (old (gethash root my/watch-status-hash)))
              (when (and new (not (equal new old)))
                (puthash root new my/watch-status-hash)
                (my/watch-refresh-repo root)))
          (error nil))))))
(run-with-idle-timer 2 t #'my/watch-check)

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
  ;; 欢迎页“最近打开”：motion 状态下数字键默认被 evil 当 count 前缀，
  ;; RET 是 evil-ret，这里显式覆盖为打开第 1-10 条 / 打开光标处条目
  (evil-define-key* 'motion welcome-mode-map (kbd "RET") #'push-button)
  (dotimes (i 10)
    (let ((n i))
      (evil-define-key* 'motion welcome-mode-map
        (kbd (format "%d" (mod (1+ n) 10)))
        (lambda () (interactive) (my/welcome-open-recent n)))))
  (with-eval-after-load 'project-tree
    (evil-define-key* 'motion project-tree-mode-map
      (kbd "RET") #'project-tree-open
      "o"         #'project-tree-open
      (kbd "TAB") #'project-tree-toggle
      "-"         #'project-tree-open-other-window
      "="         #'project-tree-open-other-window
      "\\"        #'project-tree-open-other-window-vertical
      "r"         #'project-tree-refresh
      "a"         #'project-tree-add
      "d"         #'project-tree-delete
      "R"         #'project-tree-rename
      "q"         #'quit-window))
  (with-eval-after-load 'git-status
    (evil-define-key* 'motion git-status-mode-map
      (kbd "RET") #'git-status-open-file
      "s"         #'git-status-stage
      "u"         #'git-status-unstage
      "D"         #'git-status-ediff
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
  ;; 插入模式下 M-/ 模糊找文件并插入路径（覆盖 evil 的补全键位）
  (define-key evil-insert-state-map (kbd "M-/") #'my/insert-project-file)

  ;; + / _ 调整当前窗口大小（≈ vimrc 的 resize）：优先调整高度，
  ;; 高度不可调（只有左右分屏）时调整宽度；支持数字前缀如 5+
  (defun my/window-resize (delta)
    "Resize the selected window by DELTA, height first, width as fallback."
    (cond ((window-resizable-p nil delta)
           (enlarge-window delta))
          ((window-resizable-p nil delta t)
           (enlarge-window delta t))
          (t (message "当前窗口大小无法调整"))))
  (defun my/window-larger (&optional n)
    "Enlarge the selected window by N (default 1)."
    (interactive "p")
    (my/window-resize (or n 1)))
  (defun my/window-smaller (&optional n)
    "Shrink the selected window by N (default 1)."
    (interactive "p")
    (my/window-resize (- (or n 1))))
  (define-key evil-normal-state-map (kbd "+") #'my/window-larger)
  (define-key evil-normal-state-map (kbd "_") #'my/window-smaller)
  (define-key evil-motion-state-map (kbd "+") #'my/window-larger)
  (define-key evil-motion-state-map (kbd "_") #'my/window-smaller)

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
  (define-key my/leader-map (kbd "r") #'my/open-recent)          ; 最近打开
  (define-key my/leader-map (kbd "g") #'git-status-toggle)       ; git 状态窗口
  (define-key my/leader-map (kbd "b") #'fuzzy-buffers)           ; buffer 管理
  (define-key my/leader-map (kbd "l") #'whitespace-mode)         ; 空白字符显示
  (define-key my/leader-map (kbd "d") #'git-signs-show-hunk)    ; hunk diff 预览
  (define-key my/leader-map (kbd "D") #'git-ediff-file)         ; 左右对照 diff
  (define-key evil-normal-state-map (kbd "SPC") my/leader-map)
  (define-key evil-visual-state-map (kbd "SPC") my/leader-map))

;;; init.el ends here
(custom-set-variables
 ;; custom-set-variables was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 '(package-selected-packages '(corfu evil markdown-mode typescript-mode)))
(custom-set-faces
 ;; custom-set-faces was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 )
