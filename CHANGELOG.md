# Changelog

All notable changes to `git-rescue-lab` are documented in this file.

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
