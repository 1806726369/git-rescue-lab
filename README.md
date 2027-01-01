# Git 事故救援实验室 (git-rescue-lab)

不教「Git 是什么」，专门练「Git 搞砸了怎么救」。

基于 **MoonBit** 编写的纯状态机 Git 事故救援模拟器：输入真实 Git 命令救回仓库，系统实时用中文解释命令影响、提示危险操作，并通过语义谓词自动判定是否达成救援目标。

## 当前版本（v0.2）已实现能力

- **核心状态机 (`src/types.mbt`, `src/execute.mbt`, `src/rebase.mbt`)**：
  - 完整支持 `git add`、`git commit`、`git branch`、`git checkout` / `git switch`、`git reset --soft/--mixed/--hard`、`git merge`（快进、合并提交、冲突检测、`--abort`）、`git rebase`（重放、冲突暂停、`--continue`、`--abort`）、`git cherry-pick`、`git revert`、`git status`、`git log`、`git reflog`、`git fetch`、`git push`。
  - 提供 CLI 辅助命令 `edit <文件> <内容>` 与 `resolve <文件> ours|theirs|both`（支持 merge 与 rebase 冲突）。
- **命令解析与中文纠错 (`src/parse.mbt`)**：支持带引号提交信息、相对引用（`HEAD~n`、`branch^n`、`origin/main`）、编辑距离拼写提示。
- **6 个救援场景与语义判定 (`src/scenarios.mbt`)**：兼容多种合法解法并拦截破坏性或未完成操作。
- **自动化测试 (`src/lab_test.mbt`)**：覆盖 6 个场景的参考解法、替代解法、错误解法，以及 `reset` 三模式、`rebase`、`cherry-pick`、`revert`、不变量与解析测试。

## 快速开始

```bash
# 类型与警告检查（适配 moonc 1.0.0-rc3+）
moon check

# 运行全部单元测试与场景测试
moon test

# 运行 CLI 演示
moon run cmd/cli
```

## 目录结构

```
git-rescue-lab/
  moon.mod
  README.md
  LICENSE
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
```
