# emacs-conf

我的 Emacs 配置，对照 ~/.vimrc 实现。除 evil 外无第三方依赖，
文件树、双栏模糊搜索、git 状态窗口、git 增删标记、buffer 管理等均为自写 Elisp。

## 在新机器上使用

```sh
# 1. 安装 emacs（30+ 最佳）和 ripgrep（rg，用于内容搜索）
# 2. clone 到 ~/.emacs.d
git clone https://github.com/lovealbeni/emacs-conf.git ~/.emacs.d
# 3. 直接打开 emacs
emacs
```

首次启动会自动从 SJTU 镜像安装 evil（需要能访问 mirrors.sjtug.sjtu.edu.cn）。
装不上也不影响其余功能，只是没有 vim 键位。

## 结构

- `init.el` — 全部配置入口（基础界面、缩进、补全、自动重读、evil、键位、欢迎页）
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
| `SPC g` | git 状态窗口（`s` stage / `u` unstage / `r` 刷新 / `q` 关闭） |
| `SPC d` | 光标处修改块的 diff 预览 |
| `SPC b` | buffer 管理（`DEL` 关闭，未保存时询问） |
| `SPC l` | 空白字符显示开关 |
| `SPC c c` | 注释/取消注释当前行（也可用 `gcc`、`gc{motion}`、可视模式 `gc`） |
| `C-s` / `C-h j k l` | 保存 / 窗口移动（终端需 `stty -ixon`） |

fuzzy 选择器内：直接打字过滤，`C-j`/`C-k` 选择，回车打开，
`-`/`=` 水平分屏、`\` 垂直分屏，`PageUp`/`PageDown` 滚动预览，`Esc`/`C-g` 退出。

不用 evil 时的等价键位见 init.el 文件头注释。
