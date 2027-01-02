# Git 事故救援实验室 (git-rescue-lab)

不教「Git 是什么」，专门练「Git 搞砸了怎么救」——**案发现场推理破案 + 平行宇宙提交图透视，让你一眼看懂被 `reset --hard` 丢弃和被 `rebase` 替换的提交去了哪。**

在线演示（零安装直接体验）：https://1806726369.github.io/git-rescue-lab/

基于 **MoonBit** 编写的纯状态机 Git 事故救援模拟器：每个场景给出一个已经搞砸的仓库，用户敲真实 Git 命令把仓库救回来；系统用中文实时解释每条命令的影响和危险，并通过语义谓词自动判定是否救回。

## 与同类工具的差异

国外已有成熟的 Learn Git Branching（偏关卡式命令教学）。本项目不做复刻，差异在四点：

1. **案发现场推理模式**：默认隐藏题目说明，只给你一句队友的崩溃求助消息和烂掉的仓库，自己敲 `git log` / `git reflog` / `git status` 查出真凶再救场，支持三级线索渐进解锁与通关「真相揭晓」复盘（也可随时一键切换回普通练习模式）。
2. **平行宇宙提交图**：被 `reset --hard` 丢弃、被 `rebase` 替换的旧提交永远不从 SVG 图里消失，而是常驻显示为半透明虚线的「平行宇宙」，直接挂出 `reflog` 时间坐标（如 `HEAD@{1} · 可找回`）。
3. **中文实时诊断**：每条命令附带中文影响解释与危险警告，支持 Damerau-Levenshtein 拼写纠错（如 `gti`、`stauts`、`brnach`）。
4. **语义目标判定**：不绑死固定提交 ID，自动兼容多种合法解法（如场景六用 `merge` 或 `rebase` 均可通过），同时拦截破坏性操作（如 `push --force`）。

## 网页版功能与演示

- **双模式切换**：顶部支持「案发现场推理」与「普通练习模式」随时切换，互不丢失进度。
- **三栏响应式界面**：左侧终端 + 快捷命令、中间平行宇宙 SVG 提交图 + 时间旅行滑杆、右侧诊断/线索/冲突一键解决面板。
- **步数挑战回放链接**：通关后一键复制带通关步数的挑战链接，打开即可发起步数挑战或自动重演命令序列。

> 截图展示位（可将浏览器三栏界面截图保存至 `docs/screenshot.png` 后启用）：
>
> `![Git 事故救援实验室网页版](docs/screenshot.png)`

## 支持命令一览

| 命令 | 模拟范围 |
| --- | --- |
| `git add <文件\|.>` | 将工作区改动或已解决的冲突文件加入暂存区 |
| `git commit -m "信息"` / `--amend [--no-edit]` | 从暂存区创建新提交；`--amend` 原地替换最近一次提交（旧提交进入平行宇宙）；合并态生成双父提交 |
| `git stash` / `push` / `apply` / `pop` / `drop` / `list` | 暂存未提交的工作区与暂存区改动；`pop` 支持三方合并与冲突解决闭环 |
| `git branch [名称] [起点]` / `-a` / `-d` / `-D` | 列出本地/远程分支、基于指定提交新建分支、安全或强制删除分支 |
| `git checkout / git switch` | 切分支、切提交（进入 detached HEAD）、`-b` / `-c` 新建并切换 |
| `git reset --soft/--mixed/--hard <目标>` | 三种模式对指针、暂存区和工作区的不同影响 |
| `git merge <分支>` / `--abort` | 快进合并、双父合并提交、同行冲突检测与安全中止 |
| `git rebase <分支>` / `--continue` / `--abort` | 提交重放、冲突暂停、解决后续跑与完整回滚 |
| `git cherry-pick [-m <n>] <提交>` | 复制单个提交到当前分支；合并提交需用 `-m 1/2` 指定主线父提交 |
| `git revert [-m <n>] <提交>` | 生成反向提交撤销改动，不改写既有历史；合并提交需用 `-m 1/2` 指定主线 |
| `git status` / `git log [--all]` / `git reflog` | 中文状态汇总、当前或全分支提交图、HEAD 移动历史 |
| `git fsck` | 只读教学版对象检查：列出不可达（dangling）提交、原因与恢复命令（不模拟 GC 回收） |
| `git fetch` / `git push` | 场景六内置模拟远程（区分远端分支与 `origin/main` 追踪分支） |
| `edit <文件> <内容>` / `resolve <文件> ours\|theirs\|both` | 实验室虚拟文件编辑与 CLI 冲突解决辅助命令 |

引用解析支持：分支名、`origin/main`、提交编号（`C1`、`C2`）、`HEAD`、`HEAD~n`、`HEAD@{n}`、`分支^n`。

## 快速开始

### 1. 检查、测试与 CLI 演示

```bash
# 类型与警告检查（适配 moonc 1.0.0-rc3+）
moon check

# 运行全部 144 个单元测试与场景测试
moon test

# 运行 CLI 演示（自动演练场景一并打印文字提交图）
moon run cmd/cli
```

### 2. 构建并运行零安装网页版

```bash
# 编译 cmd/web 为 JS ES Module（web/lab.js 已加入 .gitignore，本地预览生成即可，不要提交入仓）
moon build --target js --release
cp _build/js/release/build/cmd/web/web.js web/lab.js

# 启动静态服务器（ES Module 需通过 HTTP 访问；线上演示由 GitHub Actions 自动构建并压缩 web/lab.js）
python3 -m http.server 8000
# 浏览器打开 http://localhost:8000（根目录 index.html；访问 /web/ 会自动重定向回根目录）
```

### 3. 发布到 mooncakes.io

```bash
moon login
moon check && moon test
moon publish
```

## 目录结构

```
git-rescue-lab/
  moon.mod
  .gitignore         // 忽略 web/lab.js、_build/、_site/ 等构建产物
  index.html         // 唯一前端入口（加载 ./web/styles.css 与 ./web/app.js）
  README.md
  LICENSE
  docs/
    设计说明.md
  examples/
    01_wrong_branch.txt
    02_lost_reset.txt
    03_merge_conflict.txt
    04_detached_head.txt
    05_rebase_abort.txt
    06_push_rejected.txt
    07-amend-forgot.txt
    08-stash-hotfix.txt
    09-deleted-branch.txt
    10-gc-purged.txt
  src/
    moon.pkg
    types.mbt
    parse.mbt
    execute.mbt
    rebase.mbt
    explain.mbt
    scenarios.mbt
    render_text.mbt
    lab_test.mbt
  cmd/
    cli/
      moon.pkg
      main.mbt
    web/
      moon.pkg
      main.mbt
  web/
    index.html       // 重定向页（自动跳转至 ../ 并保留查询参数与 hash）
    styles.css       // 终末地风格双主题样式表
    app.js           // 网页版主交互与平行宇宙 SVG 提交图
    tutorial.js      // 6 节交互式新手教程（web/lab.js 由 Actions 构建压缩，不入仓）
```

## 设计文档与 AI 辅助开发说明

- 详细架构、平行宇宙透视原理与取舍请见 [docs/设计说明.md](docs/设计说明.md)，版本演进记录见 [CHANGELOG.md](CHANGELOG.md)。
- 10 个救援场景的完整参考解法与替代解法命令序列见 `examples/` 目录。
- **AI 辅助范围说明**：本项目在项目规划评审、MoonBit 状态机实现、144 个自动化测试用例编写与网页版三栏 SVG 界面开发中借助了 AI 辅助编程；所有版本均通过 `moonc 1.0.0-rc3` 本地实跑 `moon check`、`moon test`、`moon build --target js` 与浏览器全流程交互验收，所有核心语义和架构取舍均可在 [docs/设计说明.md](docs/设计说明.md) 中追溯。
