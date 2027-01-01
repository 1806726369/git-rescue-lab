# Git 事故救援实验室 (git-rescue-lab)

不教「Git 是什么」，专门练「Git 搞砸了怎么救」。

基于 **MoonBit** 编写的纯状态机 Git 事故救援模拟器：每个场景给出一个已经搞砸的仓库和明确目标，用户敲真实 Git 命令把仓库救回来；系统用中文实时解释每条命令的影响和危险，并通过语义谓词自动判定是否救回。

## 与同类工具的差异

国外已有成熟的 Learn Git Branching（偏关卡式命令教学）。本项目不做复刻，差异在三点：

1. **事故驱动**：从真实翻车现场出发（提交错分支、`reset --hard` 丢提交、合并冲突、detached HEAD、rebase 中止、push 被拒绝），而不是从零散命令出发。
2. **中文实时诊断**：每条命令附带中文影响解释与危险警告，支持 Damerau-Levenshtein 拼写纠错（如 `gti`、`stauts`、`comit`）。
3. **语义目标判定**：不绑死固定提交 ID，自动兼容多种合法解法（如场景六用 `merge` 或 `rebase` 均可通过），同时拦截破坏性操作（如 `push --force`）。

## 网页版预览

在线演示（零安装，打开即玩）：https://1806726369.github.io/git-rescue-lab/

> 将本地运行的网页版三栏界面截图保存至 `docs/screenshot.png` 后即可在此展示：
>
> `![Git 事故救援实验室网页版](docs/screenshot.png)`

网页版支持：
- 三栏响应式布局（左侧终端 + 快捷命令、中间动态 SVG 提交图、右侧中文诊断 + 冲突一键解决面板 + 目标清单）。
- **时间旅行滑杆**：拖动回看任意历史步骤的提交图快照，直观看到 `reset --hard` 前后提交对象的存在与恢复。
- **步数挑战回放链接**：一键复制带场景、命令序列与通关步数的分享链接，打开自动重演并发起步数挑战。

## 支持命令一览

| 命令 | 模拟范围 |
| --- | --- |
| `git add <文件\|.>` | 将工作区改动或已解决的冲突文件加入暂存区 |
| `git commit -m "信息"` | 从暂存区创建新提交；合并态自动生成双父合并提交 |
| `git branch [名称] [起点]` | 列出分支或基于指定提交新建分支 |
| `git checkout / git switch` | 切分支、切提交（进入 detached HEAD）、`-b` / `-c` 新建并切换 |
| `git reset --soft/--mixed/--hard <目标>` | 三种模式对指针、暂存区和工作区的不同影响 |
| `git merge <分支>` / `--abort` | 快进合并、双父合并提交、同行冲突检测与安全中止 |
| `git rebase <分支>` / `--continue` / `--abort` | 提交重放、冲突暂停、解决后续跑与完整回滚 |
| `git cherry-pick <提交>` | 复制单个提交到当前分支 |
| `git revert <提交>` | 生成反向提交撤销改动，不改写既有历史 |
| `git status` / `git log` / `git reflog` | 中文状态汇总、文字提交图、HEAD 移动历史 |
| `git fetch` / `git push` | 场景六内置模拟远程（区分远端分支与 `origin/main` 追踪分支） |
| `edit <文件> <内容>` / `resolve <文件> ours\|theirs\|both` | 实验室虚拟文件编辑与 CLI 冲突解决辅助命令 |

引用解析支持：分支名、`origin/main`、提交编号（`C1`、`C2`）、`HEAD`、`HEAD~n`、`分支^n`。

## 快速开始

### 1. 检查、测试与 CLI 演示

```bash
# 类型与警告检查（适配 moonc 1.0.0-rc3+）
moon check

# 运行全部 84 个单元测试与场景测试
moon test

# 运行 CLI 演示（自动演练场景一并打印文字提交图）
moon run cmd/cli
```

### 2. 构建并运行零安装网页版

```bash
# 编译 cmd/web 为 JS ES Module（默认 debug 产物）
moon build --target js
cp _build/js/debug/build/cmd/web/web.js web/lab.js

# 若需生产压缩版，可加 --release：
# moon build --target js --release
# cp _build/js/release/build/cmd/web/web.js web/lab.js

# 启动静态服务器（ES Module 需通过 HTTP 访问）
python3 -m http.server 8000 -d web
# 浏览器打开 http://localhost:8000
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
    index.html
```

## 设计文档与 AI 辅助开发说明

- 详细架构、状态机不变量与取舍请见 [docs/设计说明.md](docs/设计说明.md)。
- 6 个救援场景的完整参考解法与替代解法命令序列见 `examples/` 目录。
- **AI 辅助范围说明**：本项目在项目规划评审、MoonBit 状态机代码实现、84 个自动化测试用例编写与网页版三栏 SVG 界面开发中借助了 AI 辅助编程；所有版本均通过 `moonc 1.0.0-rc3` 本地实跑 `moon check`、`moon test`、`moon build --target js` 与浏览器全流程交互验收，所有核心语义和架构取舍均可在 [docs/设计说明.md](docs/设计说明.md) 中追溯。
