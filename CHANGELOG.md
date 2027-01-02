# Changelog

All notable changes to `git-rescue-lab` are documented in this file.

## [v0.12.0] - 2027-01-03
- **补全 `git stash drop` / `git stash apply`**：支持 `git stash apply`（应用不弹出）与 `git stash drop [stash@{n}]`（删除栈顶或指定索引）；`git stash pop` 冲突解决并提交后按真实 Git 语义保留 `stash@{0}`，支持用 `git stash drop` 完整收尾并清零顶栏 `STASH` 计数；同步 Tab 自动补全。
- **支持 `git commit --amend --no-edit`**：沿用原提交说明原地修订（CASE 07 补加 `config.txt` 后可通关），同时拦截 `--no-edit` 与 `-m` 互斥组合及无 `--amend` 的单独 `--no-edit`。
- **统一 `git fsck` 教学边界文案**：消除与 CASE 10 自相矛盾的「一直保留」绝对表述，明确默认场景不自动触发 GC、GC 回收边界见 CASE 10。
- **演示站 UI 体验修复**：
  - 案件条在 1440 / 1920 桌面宽度下改为紧凑两行网格，10 个案件 + SANDBOX 全部首屏无横向滚动可见；修复案件按钮 hover/按下跳动及 `CASE 0X` 字样消失问题。
  - 终端快捷命令栏支持自动换行与紧凑间距，全部 7 个快捷按钮完整可见不截断。
  - 右栏标题区改为不透明 sticky 顶栏，滚动区增加深浅双主题可读的细滚动条提示，保持 `100dvh` 全屏零页面滚动布局。
  - `index.html` 为案件条、提交图、终端与事故报告区增加纯静态首屏加载占位，JS 初始化完成后自动替换无残留。
- **测试与文档**：测试数由 138 条增至 **144 条**，同步 `README.md` 与 `CHANGELOG.md`。

## [v0.11.0] - 2027-01-02
- **merge commit mainline 处理**：`git cherry-pick -m <n>` 与 `git revert -m <n>` 完整支持 1 起父提交基线选择；对 merge commit 未指定 `-m`、越界、缺参或非数字均明确报中文错误且不改变仓库状态；单父提交支持 `-m 1`、拒绝 `-m 2`。
- **恢复前后 Diff 面板**：`cmd/web` 导出层新增向后兼容的 `head_tree` 快照字段；前端基于初始事故快照与当前真实状态机快照渲染 HEAD/分支指向变化与文件新增/修改/删除分类及可折叠行级 Diff（全 DOM API 安全渲染）。
- **实验进度持久化**：新增带 `version` 字段的 `localStorage` 存档（保存案件 ID、命令历史、已解锁线索与模式，通过重放命令历史恢复仓库状态），损坏或旧版存档自动安全降级；案件区提供「继续上次实验」与「清除进度」入口，保留既有主题与教程键。
- **案件难度与知识点标签**：`Scenario` 结构新增 `difficulty`、`topic`、`estimated_steps` 元数据并经 `cmd/web` 导出，前端在案件列表与事故报告区按终末地微标签体系展示。
- **新增 CASE 10（`gc-purged` · 对象已被 GC 回收）**：与 CASE 09 形成对照，演示 reflog 过期且模拟 GC 回收后本地 `reflog`/`fsck` 不可恢复的边界，需通过 `git fetch` 拉取远端备份分支 `origin/backup/billing` 恢复；附 `examples/10-gc-purged.txt` 与完整案发现场文案。
- **测试与文档**：新增 `CHANGELOG.md` 并同步 `README.md`，自动化测试扩充至 **138 条**（10 个案件 + Sandbox）。

## [v0.10.0] - 2027-01-02
- JSON 序列化补全全部 U+0000–U+001F 控制字符转义（`\b`、`\f`、`\u00xx`），前端修复属性注入风险（全局 5 字符 `escHtml` + DOM API 冲突面板）。
- 命令解析严格化：未闭合单/双引号、未知选项、缺参与多余参数均报中文错误且不改变仓库状态。
- 优化 4 处脏工作区提示，优先建议 `git status` / `git stash` / `git commit`，为 `git reset --hard` 附带风险说明。
- 新增 CASE 09（`deleted-branch` · 误删本地分支）与只读教学版 `git fsck`，测试增至 128 条。

## [v0.9.0] - 2027-01-01
- 终末地视觉语言改版（纸白 `#f4f4f2`、墨黑 `#141414`、单一信号黄 `#f5c400`，浅色默认、深色可选）。
- 双 `index.html` 拆分为单入口 + `web/styles.css`、`web/app.js`、`web/tutorial.js` + `web/index.html` 重定向页；`web/lab.js` 脱轨并由 Actions 压缩产出。
- 新增 `git commit --amend` 与 `git stash`（CASE 07、CASE 08），测试增至 114 条。

## [v0.8.0] - 2027-01-01
- 深度审计修复：`git log` BFS 可达性与 `--all`、合并冲突 `git add` / `git commit` 双向闭环、`HEAD@{n}` 引用解析、`branch -a/-d/-D`、`checkout -b <分支> <起点>`、脏工作区保护、浅色 `::selection` 配色等。
- 测试扩充至 100 条，接入 GitHub Actions 自动测试与 Pages 部署。

## [v0.7.0] - 2027-01-01
- 桌面端 `100dvh` 全屏零滚动三栏布局与移动端适配。
- 新增 6 节零基础交互式新手教程。

## [v0.6.0] - 2027-01-01
- 深色侦探风与清新现代风双主题切换，支持 `localStorage` 持久化与系统配色跟随。

## [v0.5.0] - 2027-01-01
- 案发现场推理模式（队友崩溃求助消息、三级线索渐进解锁、通关真相揭晓复盘）。
- 平行宇宙提交图升级与 `HEAD@{n}` 时间坐标标注。

## [v0.4.0] - 2027-01-01
- Damerau-Levenshtein 相邻换位拼写纠错（如 `gti`、`stauts`）。
- 时间旅行滑杆与 reflog 透视、步数挑战回放链接、84 条自动化测试全过且 `moon check` 0 警告。
