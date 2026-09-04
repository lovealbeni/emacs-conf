# emacs-conf

我的 Emacs 配置，对照 ~/.vimrc 实现。第三方依赖只有 evil（vim 键位）和
corfu（VSCode 式补全弹窗），文件树、双栏模糊搜索、git 状态窗口、
git 增删标记、buffer 管理等均为自写 Elisp。

## 在新机器上使用

```sh
# 1. 安装 emacs（30+ 最佳）和 ripgrep（rg，用于内容搜索）
# 2. clone 到 ~/.emacs.d
git clone https://github.com/lovealbeni/emacs-conf.git ~/.emacs.d
# 3. 直接打开 emacs
emacs
```

首次启动会自动从 SJTU 镜像安装 evil 和 corfu（需要能访问 mirrors.sjtug.sjtu.edu.cn）。
evil 装不上只是没有 vim 键位；corfu 装不上时退回内置的行内补全预览。

## 补全

光标处弹出补全列表（corfu，终端下用 overlay 显示）：输入 2 个字符自动触发，
`↑`/`↓` 或 `C-j`/`C-k` 选择，`TAB`/`RET` 上屏，`Esc` 关闭。
markdown 等没有语言服务器的模式会扫描打开的 buffer 里出现过的单词作为候选
（≈ VSCode 的 word-based suggestions）。

## 结构

- `init.el` — 全部配置入口（基础界面、缩进、补全、自动重读、evil、键位、欢迎页）
  - 自动重读：文件被外部修改时自动重载；空闲时轮询 git status，
    仓库变化时自动刷新 git 状态窗口、文件树和 git 增删标记
- `lisp/project-tree.el` — 项目文件树侧边栏 + 定位当前文件
- `lisp/fuzzy.el` — 双栏模糊搜索：文件 / rg 内容 / buffer 管理，右侧实时预览
- `lisp/git-status.el` — git 状态窗口（左列表右 diff，stage/unstage）
- `lisp/git-signs.el` — 行号旁 git 增删标记 + 修改块 diff 预览

## 键位（evil normal state，空格为 leader）

| 键位 | 功能 |
|---|---|
| `SPC e` / `SPC c e` | 文件树开关 / 定位当前文件 |
| `SPC f f` | 模糊查找项目文件（可视模式用选中内容做关键词） |
| `SPC f g` | ripgrep 搜索项目内容（同上） |
| `SPC p` | 光标下单词去斜杠后查找文件 |
| `SPC r` | 最近打开的文件/文件夹（欢迎页列表可按 `1`-`9`/`0` 或 `RET` 直达） |
| `SPC g` | git 状态窗口（`s` stage / `u` unstage / `r` 刷新 / `q` 关闭） |
| `SPC d` | 光标处修改块的 diff 预览 |
| `SPC b` | buffer 管理（`DEL` 关闭，未保存时询问） |
| `SPC l` | 空白字符显示开关 |
| `SPC c c` | 注释/取消注释当前行（也可用 `gcc`、`gc{motion}`、可视模式 `gc`） |
| `C-s` / `C-h j k l` | 保存 / 窗口移动（终端需 `stty -ixon`） |
| `M-/` | 当前目录下即时模糊匹配文件名（输入 ≥2 个字符触发，最多 5 条），回车把相对路径插入光标处 |

fuzzy 选择器内：直接打字过滤，`C-j`/`C-k` 选择，回车打开，
`-`/`=` 水平分屏、`\` 垂直分屏，`PageUp`/`PageDown` 滚动预览，`Esc`/`C-g` 退出。

不用 evil 时的等价键位见 init.el 文件头注释。
