///|
/// 辅助函数：顺序执行一组命令并返回最终仓库
fn run_all(init : @src.Repo, cmds : Array[String]) -> @src.Repo {
  let mut r = init
  for c in cmds {
    let res = @src.execute(r, c)
    r = res.repo
  }
  r
}

///|
/// 辅助函数：校验仓库核心不变量
fn check_invariants(repo : @src.Repo) -> Bool {
  for _, cid in repo.branches {
    if !repo.commits.contains(cid) {
      return false
    }
  }
  match repo.head_commit_id() {
    Some(hcid) => repo.commits.contains(hcid)
    None => false
  }
}

///|
/// ==================== 1. 快照不可变与基础状态 ====================
test "01 快照不可变：创建分支不污染原 Repo" {
  let r0 = @src.Repo::new_basic()
  let res1 = @src.execute(r0, "git branch dev")
  assert_eq(r0.branches.contains("dev"), false)
  assert_eq(res1.repo.branches.contains("dev"), true)
}

///|
test "02 快照不可变：edit 与 add 不污染原 Repo" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "edit app.txt changed").repo
  let r2 = @src.execute(r1, "git add app.txt").repo
  assert_eq(r0.worktree.get("app.txt"), Some(["version = 1", "mode = stable"]))
  assert_eq(r1.index.get("app.txt"), Some(["version = 1", "mode = stable"]))
  assert_eq(r2.index.get("app.txt"), Some(["changed"]))
}

///|
test "03 快照不可变：reset --hard 不污染历史快照" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  let r1 = @src.execute(r0, "git reset --hard HEAD~1").repo
  assert_eq(r0.branches.get("main"), Some("C3"))
  assert_eq(r1.branches.get("main"), Some("C2"))
}

///|
test "04 基础初始化：new_basic 指向 C1 且工作区干净" {
  let r0 = @src.Repo::new_basic()
  assert_eq(r0.head_commit_id(), Some("C1"))
  assert_eq(r0.current_branch(), Some("main"))
  assert_eq(check_invariants(r0), true)
}

///|
/// ==================== 2. 命令解析与引用边界 ====================
test "05 解析边界：空命令给出中文提示" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "   ")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("语法提示"), true)
}

///|
test "06 解析边界：双引号包裹含空格提交信息" {
  let tokens = @src.tokenize("git commit -m \"fix login bug 100%\"")
  assert_eq(tokens.length(), 4)
  assert_eq(tokens[3], "fix login bug 100%")
}

///|
test "07 解析边界：单引号包裹含空格提交信息" {
  let tokens = @src.tokenize("git commit -m 'hello world'")
  assert_eq(tokens.length(), 4)
  assert_eq(tokens[3], "hello world")
}

///|
test "08 解析边界：commit 缺少 -m 参数报错" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git commit")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("-m"), true)
}

///|
test "09 解析边界：git 前缀拼写错误纠错" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "gti status")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("git"), true)
}

///|
test "10 解析边界：comit 拼写错误推荐 git commit" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git comit -m \"typo\"")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("git commit"), true)
}

///|
test "11 解析边界：stauts 拼写错误推荐 git status" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git stauts")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("git status"), true)
}

///|
test "12 解析边界：不支持的 git submodule 给出原因" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git submodule")
  assert_eq(res.ok, false)
  assert_eq(res.explanation.contains("暂不支持"), true)
}

///|
test "13 解析边界：不支持交互式 git rebase -i" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git rebase -i HEAD~2")
  assert_eq(res.ok, false)
  assert_eq(res.explanation.contains("交互式"), true)
}

///|
test "14 解析边界：不支持非 git 外部命令" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "rm -rf /")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("不支持"), true)
}

///|
test "15 引用解析：HEAD、HEAD~1、HEAD~2" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "HEAD"), Some("C3"))
  assert_eq(@src.resolve_ref(r0, "HEAD~1"), Some("C2"))
  assert_eq(@src.resolve_ref(r0, "HEAD~2"), Some("C1"))
}

///|
test "16 引用解析：HEAD~ 无数字等价于 HEAD~1" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "HEAD~"), Some("C2"))
}

///|
test "17 引用解析：分支^ 与 分支^^" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "main^"), Some("C2"))
  assert_eq(@src.resolve_ref(r0, "main^^"), Some("C1"))
}

///|
test "18 引用解析：相对引用越界 HEAD~99 返回 None" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "HEAD~99"), None)
}

///|
test "19 引用解析：相对引用越界 main^^^ 返回 None" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "main^^^"), None)
}

///|
test "20 引用解析：非法数字 HEAD~abc 返回 None" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "HEAD~abc"), None)
}

///|
test "21 引用解析：不存在的分支或提交编号返回 None" {
  let r0 = @src.Repo::new_basic()
  assert_eq(@src.resolve_ref(r0, "nonexistent"), None)
  assert_eq(@src.resolve_ref(r0, "C999"), None)
}

///|
test "22 引用解析：远程追踪分支 origin/main" {
  let sc = @src.scenario_push_rejected()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "origin/main"), Some("C1"))
  let r1 = @src.execute(r0, "git fetch").repo
  assert_eq(@src.resolve_ref(r1, "origin/main"), Some("C3"))
}

///|
/// ==================== 3. add / commit / branch / status ====================
test "23 基础流转：工作区干净时拒绝空提交" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git commit -m \"empty\"")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("没有需要提交"), true)
}

///|
test "24 基础流转：edit 后未 add 不能提交" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "edit app.txt v2").repo
  let res = @src.execute(r1, "git commit -m \"forgot add\"")
  assert_eq(res.ok, false)
}

///|
test "25 基础流转：edit -> git add 文件 -> git commit 成功" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"update app\"",
  ])
  assert_eq(r1.head_commit_id(), Some("C2"))
  assert_eq(r1.commits["C2"].message, "update app")
}

///|
test "26 基础流转：git add . 暂存全部修改文件" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit a.txt 1",
    "edit b.txt 2",
    "git add .",
    "git commit -m \"add two\"",
  ])
  assert_eq(r1.commits["C2"].tree.get("a.txt"), Some(["1"]))
  assert_eq(r1.commits["C2"].tree.get("b.txt"), Some(["2"]))
}

///|
test "27 基础流转：git add 不存在的文件报错" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git add ghost.txt")
  assert_eq(res.ok, false)
}

///|
test "28 分支管理：重复创建同名分支报错" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git branch main")
  assert_eq(res.ok, false)
}

///|
test "29 分支管理：git branch 不切换 HEAD" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "git branch feat").repo
  assert_eq(r1.current_branch(), Some("main"))
  assert_eq(r1.branches.get("feat"), Some("C1"))
}

///|
test "30 分支管理：git switch -c 新建并切换分支" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "git switch -c dev").repo
  assert_eq(r1.current_branch(), Some("dev"))
  assert_eq(r1.branches.get("dev"), Some("C1"))
}

///|
test "31 分支管理：git branch 列出当前分支带星号" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git branch")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("* main"), true)
}

///|
test "32 状态输出：git status 提示未暂存与待提交改动" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "edit app.txt v2").repo
  let st1 = @src.execute(r1, "git status")
  assert_eq(st1.output.contains("尚未暂存"), true)
  let r2 = @src.execute(r1, "git add app.txt").repo
  let st2 = @src.execute(r2, "git status")
  assert_eq(st2.output.contains("等待提交"), true)
}

///|
/// ==================== 4. merge 快进、合并提交与 --abort ====================
test "33 merge 语义：快进合并（Fast-forward）不产生新提交" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit feat.txt ok",
    "git add feat.txt",
    "git commit -m \"feat 1\"",
    "git checkout main",
  ])
  let res = @src.execute(r1, "git merge feat")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("Fast-forward"), true)
  // 指针直接指向 C2，未生成 C3
  assert_eq(res.repo.branches.get("main"), Some("C2"))
  assert_eq(res.repo.commits.contains("C3"), false)
}

///|
test "34 merge 语义：无冲突分叉合并生成双父提交" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit feat.txt f1",
    "git add feat.txt",
    "git commit -m \"feat file\"",
    "git checkout main",
    "edit main.txt m1",
    "git add main.txt",
    "git commit -m \"main file\"",
  ])
  let res = @src.execute(r1, "git merge feat")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("main"), Some("C4"))
  assert_eq(res.repo.commits["C4"].parents, ["C3", "C2"])
  assert_eq(res.repo.worktree.get("feat.txt"), Some(["f1"]))
  assert_eq(res.repo.worktree.get("main.txt"), Some(["m1"]))
}

///|
test "35 merge 语义：已包含目标提交时提示 Already up to date" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git merge C2")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("Already up to date"), true)
}

///|
test "36 merge 语义：冲突时未解决禁止 commit" {
  let sc = @src.scenario_merge_conflict()
  let r1 = @src.execute((sc.init_repo)(), "git merge feature").repo
  assert_eq(r1.merging is Some(_), true)
  let blocked = @src.execute(r1, "git commit -m \"force\"")
  assert_eq(blocked.ok, false)
  assert_eq(blocked.output.contains("未解决"), true)
}

///|
test "37 merge 语义：冲突暂停时禁止 checkout 切换分支" {
  let sc = @src.scenario_merge_conflict()
  let r1 = @src.execute((sc.init_repo)(), "git merge feature").repo
  let blocked = @src.execute(r1, "git checkout feature")
  assert_eq(blocked.ok, false)
}

///|
test "38 merge 语义：merge --abort 完整回滚工作区与合并状态" {
  let sc = @src.scenario_merge_conflict()
  let r0 = (sc.init_repo)()
  let r1 = @src.execute(r0, "git merge feature").repo
  assert_eq(r1.merging is Some(_), true)
  let res = @src.execute(r1, "git merge --abort")
  assert_eq(res.ok, true)
  assert_eq(res.repo.merging is None, true)
  assert_eq(res.repo.branches.get("main"), Some("C2"))
  assert_eq(res.repo.worktree.get("app.txt"), r0.worktree.get("app.txt"))
}

///|
test "39 merge 语义：非合并态执行 merge --abort 报错" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git merge --abort")
  assert_eq(res.ok, false)
}

///|
test "40 merge 语义：解决冲突后提交生成双父合并提交" {
  let sc = @src.scenario_merge_conflict()
  let r_done = run_all((sc.init_repo)(), [
    "git merge feature",
    "resolve app.txt theirs",
    "git add app.txt",
    "git commit -m \"采用 feature 端口\"",
  ])
  assert_eq(r_done.merging is None, true)
  assert_eq(r_done.branches.get("main"), Some("C4"))
  assert_eq(r_done.commits["C4"].parents, ["C2", "C3"])
  assert_eq(r_done.worktree.get("app.txt"), Some(["port = 9090 (feature 修改)"]))
}

///|
/// ==================== 5. reset 三模式 ====================
test "41 reset 语义：--soft 仅回退指针，暂存区和工作区保留" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"v2\"",
  ])
  let r_soft = @src.execute(r1, "git reset --soft HEAD~1").repo
  assert_eq(r_soft.head_commit_id(), Some("C1"))
  assert_eq(r_soft.index.get("app.txt"), Some(["v2"]))
  assert_eq(r_soft.worktree.get("app.txt"), Some(["v2"]))
}

///|
test "42 reset 语义：--mixed 回退指针和暂存区，工作区保留" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"v2\"",
  ])
  let r_mixed = @src.execute(r1, "git reset --mixed HEAD~1").repo
  assert_eq(r_mixed.head_commit_id(), Some("C1"))
  assert_eq(r_mixed.index.get("app.txt"), r0.commits["C1"].tree.get("app.txt"))
  assert_eq(r_mixed.worktree.get("app.txt"), Some(["v2"]))
}

///|
test "43 reset 语义：默认模式（无参数）等价于 --mixed" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"v2\"",
  ])
  let r_def = @src.execute(r1, "git reset HEAD~1").repo
  assert_eq(r_def.head_commit_id(), Some("C1"))
  assert_eq(r_def.index.get("app.txt"), r0.commits["C1"].tree.get("app.txt"))
  assert_eq(r_def.worktree.get("app.txt"), Some(["v2"]))
}

///|
test "44 reset 语义：--hard 同时重置指针、暂存区和工作区并给警告" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"v2\"",
  ])
  let res = @src.execute(r1, "git reset --hard HEAD~1")
  assert_eq(res.ok, true)
  assert_eq(res.warnings.length() > 0, true)
  assert_eq(res.repo.head_commit_id(), Some("C1"))
  assert_eq(res.repo.worktree.get("app.txt"), r0.commits["C1"].tree.get("app.txt"))
}

///|
/// ==================== 6. detached HEAD 语义与归属 ====================
test "45 detached HEAD：checkout 到具体提交进入游离态并警告" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git checkout C1")
  assert_eq(res.ok, true)
  assert_eq(res.repo.current_branch(), None)
  assert_eq(res.repo.head_commit_id(), Some("C1"))
  assert_eq(res.warnings.length() > 0, true)
}

///|
test "46 detached HEAD：游离态提交不移动 main 分支指针" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  let r1 = @src.execute(r0, "git checkout C1").repo
  let r2 = run_all(r1, ["edit hot.txt 1", "git add hot.txt"])
  let res = @src.execute(r2, "git commit -m \"orphan commit\"")
  assert_eq(res.ok, true)
  // main 仍指向 C3，HEAD 游离指向新提交 C4
  assert_eq(res.repo.branches.get("main"), Some("C3"))
  assert_eq(res.repo.head, @src.Detached("C4"))
  assert_eq(res.warnings.length() > 0, true)
}

///|
test "47 detached HEAD：先建分支再切回 main 不会丢失游离提交" {
  let sc = @src.scenario_detached_head()
  let r1 = run_all((sc.init_repo)(), ["git branch saved", "git checkout main"])
  assert_eq(r1.branches.get("saved"), Some("C3"))
  assert_eq(r1.current_branch(), Some("main"))
}

///|
test "48 detached HEAD：游离态直接 push 被拒绝" {
  let sc = @src.scenario_push_rejected()
  let r1 = @src.execute((sc.init_repo)(), "git checkout C1").repo
  let res = @src.execute(r1, "git push")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("detached HEAD"), true)
}

///|
/// ==================== 7. cherry-pick 与 revert ====================
test "49 cherry-pick：复制提交生成新编号且不改原分支" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit hotfix.txt fix1",
    "git add hotfix.txt",
    "git commit -m \"修复补丁\"",
    "git checkout main",
  ])
  let res = @src.execute(r1, "git cherry-pick C2")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("main"), Some("C3"))
  assert_eq(res.repo.branches.get("feat"), Some("C2"))
  assert_eq(res.repo.worktree.get("hotfix.txt"), Some(["fix1"]))
}

///|
test "50 cherry-pick：遇到同行冲突时报错并保持仓库原状" {
  let sc = @src.scenario_merge_conflict()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git cherry-pick C3")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("冲突"), true)
  assert_eq(res.repo.branches.get("main"), Some("C2"))
}

///|
test "51 cherry-pick：不存在的提交编号报错" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git cherry-pick C99")
  assert_eq(res.ok, false)
}

///|
test "52 revert：撤销新增文件提交且不改写既有历史" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit extra.txt temp",
    "git add extra.txt",
    "git commit -m \"临时文件\"",
  ])
  let res = @src.execute(r1, "git revert C2")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("main"), Some("C3"))
  assert_eq(res.repo.commits["C3"].parents, ["C2"])
  assert_eq(res.repo.commits.contains("C2"), true)
  assert_eq(res.repo.worktree.contains("extra.txt"), false)
}

///|
test "53 revert：撤销修改文件提交后内容恢复为父提交快照" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt broken",
    "git add app.txt",
    "git commit -m \"破坏配置\"",
  ])
  let res = @src.execute(r1, "git revert C2")
  assert_eq(res.ok, true)
  assert_eq(
    res.repo.worktree.get("app.txt"),
    r0.commits["C1"].tree.get("app.txt"),
  )
}

///|
test "54 revert：后续提交覆盖同一文件时触发冲突保护" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"v2\"",
    "edit app.txt v3",
    "git add app.txt",
    "git commit -m \"v3\"",
  ])
  let res = @src.execute(r1, "git revert C2")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("冲突"), true)
}

///|
/// ==================== 8. rebase 完整语义 ====================
test "55 rebase：单提交正常重放生成新提交编号" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit feat.txt f1",
    "git add feat.txt",
    "git commit -m \"feat 改动\"",
    "git checkout main",
    "edit main.txt m1",
    "git add main.txt",
    "git commit -m \"main 改动\"",
    "git checkout feat",
  ])
  let res = @src.execute(r1, "git rebase main")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("feat"), Some("C4"))
  assert_eq(res.repo.commits["C4"].parents, ["C3"])
  assert_eq(res.repo.worktree.get("feat.txt"), Some(["f1"]))
  assert_eq(res.repo.worktree.get("main.txt"), Some(["m1"]))
}

///|
test "56 rebase：多提交顺序重放保持时间先后" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit f1.txt a",
    "git add f1.txt",
    "git commit -m \"f1\"",
    "edit f2.txt b",
    "git add f2.txt",
    "git commit -m \"f2\"",
    "git checkout main",
    "edit m1.txt m",
    "git add m1.txt",
    "git commit -m \"m1\"",
    "git checkout feat",
  ])
  // feat: C1 -> C2(f1) -> C3(f2); main: C1 -> C4(m1)
  let res = @src.execute(r1, "git rebase main")
  assert_eq(res.ok, true)
  // 重放后应为 C4 -> C5(f1) -> C6(f2)
  assert_eq(res.repo.branches.get("feat"), Some("C6"))
  assert_eq(res.repo.commits["C5"].parents, ["C4"])
  assert_eq(res.repo.commits["C6"].parents, ["C5"])
  assert_eq(res.repo.commits["C6"].message, "f2")
}

///|
test "57 rebase：快进变基直接移动指针" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit f.txt 1",
    "git add f.txt",
    "git commit -m \"f\"",
    "git checkout main",
  ])
  let res = @src.execute(r1, "git rebase feat")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("main"), Some("C2"))
}

///|
test "58 rebase：已包含基底时提示 up to date" {
  let sc = @src.scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git rebase C1")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("up to date"), true)
}

///|
test "59 rebase：冲突暂停后未解决禁止 --continue" {
  let sc = @src.scenario_merge_conflict()
  let r1 = @src.execute((sc.init_repo)(), "git checkout feature").repo
  let r2 = @src.execute(r1, "git rebase main").repo
  assert_eq(r2.rebasing is Some(_), true)
  let blocked = @src.execute(r2, "git rebase --continue")
  assert_eq(blocked.ok, false)
}

///|
test "60 rebase：resolve 后忘记 git add 禁止 --continue" {
  let sc = @src.scenario_rebase_abort()
  let r1 = @src.execute((sc.init_repo)(), "resolve app.txt both").repo
  let blocked = @src.execute(r1, "git rebase --continue")
  assert_eq(blocked.ok, false)
  assert_eq(blocked.output.contains("尚未加入暂存区"), true)
}

///|
test "61 rebase：冲突 resolve + add + --continue 完整通关" {
  let sc = @src.scenario_merge_conflict()
  let r1 = @src.execute((sc.init_repo)(), "git checkout feature").repo
  let conflict_res = @src.execute(r1, "git rebase main")
  assert_eq(conflict_res.ok, false)
  let done = run_all(conflict_res.repo, [
    "resolve app.txt both",
    "git add app.txt",
    "git rebase --continue",
  ])
  assert_eq(done.rebasing is None, true)
  assert_eq(
    match done.head {
      Attached(b) => b == "feature"
      Detached(_) => false
    },
    true,
  )
  assert_eq(@src.is_ancestor(done, "C2", done.branches["feature"]), true)
}

///|
test "62 rebase：非 rebase 态执行 --abort 与 --continue 报错" {
  let r0 = @src.Repo::new_basic()
  assert_eq(@src.execute(r0, "git rebase --abort").ok, false)
  assert_eq(@src.execute(r0, "git rebase --continue").ok, false)
}

///|
/// ==================== 9. reflog / fetch / push / log ====================
test "63 reflog：按倒序记录 HEAD 移动历史" {
  let sc = @src.scenario_lost_reset()
  let res = @src.execute((sc.init_repo)(), "git reflog")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("HEAD@{0}"), true)
  assert_eq(res.output.contains("C4"), true)
}

///|
test "64 fetch：更新 origin/main 但不改动本地 main" {
  let sc = @src.scenario_push_rejected()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git fetch")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("main"), Some("C2"))
  assert_eq(@src.resolve_ref(res.repo, "origin/main"), Some("C3"))
}

///|
test "65 fetch/push：无远程仓库场景下提示未配置远程" {
  let r0 = @src.Repo::new_basic()
  assert_eq(@src.execute(r0, "git fetch").ok, false)
  assert_eq(@src.execute(r0, "git push").ok, false)
}

///|
test "66 log：输出包含 HEAD 标记与父提交信息" {
  let sc = @src.scenario_wrong_branch()
  let res = @src.execute((sc.init_repo)(), "git log")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("HEAD -> main"), true)
  assert_eq(res.output.contains("C3"), true)
}

///|
/// ==================== 10. 六大救援场景（正解 / 替代解 / 错解） ====================
test "67 场景一：参考解法通关" {
  let sc = @src.scenario_wrong_branch()
  let r = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "68 场景一：替代解法（checkout -b 后切回 reset）通关" {
  let sc = @src.scenario_wrong_branch()
  let r = run_all((sc.init_repo)(), [
    "git checkout -b feature",
    "git checkout main",
    "git reset --hard HEAD~1",
  ])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "69 场景一：错误解法（只建分支未恢复 main）不通过" {
  let sc = @src.scenario_wrong_branch()
  let r = run_all((sc.init_repo)(), ["git branch feature"])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "70 场景二：参考解法（reflog + reset --hard C4）通关" {
  let sc = @src.scenario_lost_reset()
  let r = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "71 场景二：替代解法（branch rescue C4）通关" {
  let sc = @src.scenario_lost_reset()
  let r = run_all((sc.init_repo)(), ["git reflog", "git branch rescue C4"])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "72 场景二：错误解法（只恢复到 C3）不通过" {
  let sc = @src.scenario_lost_reset()
  let r = run_all((sc.init_repo)(), ["git reset --hard C3"])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "73 场景三：参考解法（both）通关" {
  let sc = @src.scenario_merge_conflict()
  let r = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "74 场景三：替代解法（ours）通关" {
  let sc = @src.scenario_merge_conflict()
  let r = run_all((sc.init_repo)(), [
    "git merge feature",
    "resolve app.txt ours",
    "git add app.txt",
    "git commit -m \"保留 main\"",
  ])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "75 场景三：错误解法（merge --abort 未完成合并）不通过" {
  let sc = @src.scenario_merge_conflict()
  let r = run_all((sc.init_repo)(), ["git merge feature", "git merge --abort"])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "76 场景四：参考解法（branch + checkout）通关" {
  let sc = @src.scenario_detached_head()
  let r = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "77 场景四：替代解法（checkout -b rescue）通关" {
  let sc = @src.scenario_detached_head()
  let r = run_all((sc.init_repo)(), ["git checkout -b rescue"])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "78 场景四：错误解法（直接 checkout main 丢弃 C3）不通过" {
  let sc = @src.scenario_detached_head()
  let r = run_all((sc.init_repo)(), ["git checkout main"])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "79 场景五：参考解法（--abort）与进阶解法（--continue）均通关，停在冲突态不通过" {
  let sc = @src.scenario_rebase_abort()
  assert_eq((sc.check_goal)((sc.init_repo)()).passed, false)
  let r_abort = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_abort).passed, true)
  let r_cont = run_all((sc.init_repo)(), [
    "resolve app.txt both",
    "git add app.txt",
    "git rebase --continue",
  ])
  assert_eq((sc.check_goal)(r_cont).passed, true)
}

///|
test "80 场景六：merge 解法与 rebase 解法均通关，直接 push 与强推不通过" {
  let sc = @src.scenario_push_rejected()
  let init = (sc.init_repo)()
  assert_eq(@src.execute(init, "git push").ok, false)
  assert_eq(@src.execute(init, "git push --force").ok, false)
  assert_eq((sc.check_goal)(init).passed, false)
  let r_merge = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_merge).passed, true)
  let r_rebase = run_all((sc.init_repo)(), [
    "git fetch",
    "git rebase origin/main",
    "git push",
  ])
  assert_eq((sc.check_goal)(r_rebase).passed, true)
}

///|
/// ==================== 11. 全局不变量测试 ====================
test "81 全局不变量：全部 8 个场景初始状态合法且尚未通关" {
  let list = @src.all_scenarios()
  assert_eq(list.length(), 10)
  for sc in list {
    let r = (sc.init_repo)()
    assert_eq(check_invariants(r), true)
    assert_eq((sc.check_goal)(r).passed, false)
  }
}

///|
test "82 全局不变量：复杂多步操作序列后仓库指针始终有效" {
  let r0 = @src.Repo::new_basic()
  let r = run_all(r0, [
    "git checkout -b dev",
    "edit a.txt 1",
    "git add a.txt",
    "git commit -m \"dev1\"",
    "git checkout main",
    "edit b.txt 2",
    "git add b.txt",
    "git commit -m \"main1\"",
    "git cherry-pick C2",
    "git revert C4",
    "git merge dev",
  ])
  assert_eq(check_invariants(r), true)
  assert_eq(r.merging is None, true)
  assert_eq(r.rebasing is None, true)
}

///|
test "83 拼写纠错：brnach 换位拼写推荐 git branch" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git brnach")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("git branch"), true)
}

///|
test "84 拼写纠错：mrege 换位拼写推荐 git merge" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git mrege main")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("git merge"), true)
}

///|
/// ==================== 12. v0.8 审计修复专项测试（85-100） ====================
test "85 git log 可达性遍历：lost-reset 默认隐藏不可达 C3/C4" {
  let sc = @src.scenario_lost_reset()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git log")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("C2"), true)
  assert_eq(res.output.contains("C1"), true)
  assert_eq(res.output.contains("C3"), false)
  assert_eq(res.output.contains("C4"), false)
  let res_all = @src.execute(r0, "git log --all")
  assert_eq(res_all.ok, true)
  assert_eq(res_all.output.contains("C4"), false)
}

///|
test "86 git log vs git log --all：双分支场景区分当前分支与全部分支" {
  let sc = @src.scenario_merge_conflict()
  let r0 = (sc.init_repo)()
  let log_default = @src.execute(r0, "git log")
  assert_eq(log_default.output.contains("C2"), true)
  assert_eq(log_default.output.contains("C3"), false)
  let log_all = @src.execute(r0, "git log --all")
  assert_eq(log_all.output.contains("C2"), true)
  assert_eq(log_all.output.contains("C3"), true)
}

///|
test "87 HEAD@{n} 引用解析：支持 HEAD@{1} 与 HEAD@{1}~1" {
  let sc = @src.scenario_lost_reset()
  let r0 = (sc.init_repo)()
  assert_eq(@src.resolve_ref(r0, "HEAD@{0}"), Some("C2"))
  assert_eq(@src.resolve_ref(r0, "HEAD@{1}"), Some("C4"))
  assert_eq(@src.resolve_ref(r0, "HEAD@{1}~1"), Some("C3"))
  let res = @src.execute(r0, "git reset --hard HEAD@{1}")
  assert_eq(res.ok, true)
  assert_eq((sc.check_goal)(res.repo).passed, true)
}

///|
test "88 合并冲突闭环：resolve 后跳过 git add 直接 commit 必须被拒绝" {
  let sc = @src.scenario_merge_conflict()
  let r1 = run_all((sc.init_repo)(), ["git merge feature", "resolve app.txt both"])
  let bad_commit = @src.execute(r1, "git commit -m \"skip add\"")
  assert_eq(bad_commit.ok, false)
  assert_eq(bad_commit.output.contains("暂存区"), true)
  assert_eq((sc.check_goal)(bad_commit.repo).passed, false)
}

///|
test "89 合并冲突闭环：手动 edit 清除冲突标记 + git add + git commit 成功通关" {
  let sc = @src.scenario_merge_conflict()
  let r = run_all((sc.init_repo)(), [
    "git merge feature",
    "edit app.txt \"port = 8080\"",
    "git add app.txt",
    "git commit -m \"manual resolve\"",
  ])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "90 合并冲突闭环：文件仍含冲突标记时 git add 不得解除冲突状态" {
  let sc = @src.scenario_merge_conflict()
  let r1 = run_all((sc.init_repo)(), ["git merge feature", "git add app.txt"])
  let bad = @src.execute(r1, "git commit -m \"still conflicted\"")
  assert_eq(bad.ok, false)
}

///|
test "91 git branch -a 列出本地与追踪分支，不会创建名为 -a 的分支" {
  let sc = @src.scenario_push_rejected()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git branch -a")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.contains("-a"), false)
  assert_eq(res.output.contains("remotes/origin/main"), true)
}

///|
test "92 git branch -d/-D 删除分支并拦截删除当前分支或非法 - 前缀分支名" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, ["git branch temp"])
  let del_cur = @src.execute(r1, "git branch -d main")
  assert_eq(del_cur.ok, false)
  let bad_flag = @src.execute(r1, "git branch --unknown")
  assert_eq(bad_flag.ok, false)
  let del_ok = @src.execute(r1, "git branch -d temp")
  assert_eq(del_ok.ok, true)
  assert_eq(del_ok.repo.branches.contains("temp"), false)
}

///|
test "93 git checkout -b / switch -c 支持指定起点引用 C4" {
  let sc = @src.scenario_lost_reset()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git checkout -b rescue C4")
  assert_eq(res.ok, true)
  assert_eq(res.repo.branches.get("rescue"), Some("C4"))
  assert_eq((sc.check_goal)(res.repo).passed, true)
  let res2 = @src.execute(r0, "git switch -c rescue2 HEAD@{1}")
  assert_eq(res2.ok, true)
  assert_eq(res2.repo.branches.get("rescue2"), Some("C4"))
}

///|
test "94 命令解析边界：拒绝 && / ; / | 串联命令并明确提示" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "git add . && git commit -m \"v2\"")
  assert_eq(r1.ok, false)
  assert_eq(r1.output.contains("串联"), true)
  let r2 = @src.execute(r0, "git status ; git log")
  assert_eq(r2.ok, false)
}

///|
test "95 rebase 冲突态执行 git reset --hard 必须被拦截" {
  let sc = @src.scenario_rebase_abort()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git reset --hard")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("rebase"), true)
  assert_eq(res.repo.rebasing is Some(_), true)
}

///|
test "96 未提交改动保护：checkout 拦截覆盖同名脏文件，保留不冲突脏文件" {
  let sc = @src.scenario_merge_conflict()
  let r0 = (sc.init_repo)()
  // app.txt 在 main 与 feature 中不同 -> 切换必须拦截
  let dirty_conflict = @src.execute(r0, "edit app.txt \"unsaved\"").repo
  let blocked = @src.execute(dirty_conflict, "git checkout feature")
  assert_eq(blocked.ok, false)
  assert_eq(blocked.output.contains("覆盖"), true)
  // README.md 在 main 与 feature 中相同 -> 切换保留未提交修改
  let dirty_safe = @src.execute(r0, "edit README.md \"local note\"").repo
  let allowed = @src.execute(dirty_safe, "git checkout feature")
  assert_eq(allowed.ok, true)
  assert_eq(allowed.repo.worktree.get("README.md"), Some(["local note"]))
}

///|
test "97 未提交改动保护：存在脏文件时拦截 merge 与 rebase" {
  let sc = @src.scenario_merge_conflict()
  let r0 = @src.execute((sc.init_repo)(), "edit README.md \"wip\"").repo
  assert_eq(@src.execute(r0, "git merge feature").ok, false)
  assert_eq(@src.execute(r0, "git rebase feature").ok, false)
}

///|
test "98 场景一验收收紧：git reset --soft HEAD~1 导致 main 残留脏暂存区不得通关" {
  let sc = @src.scenario_wrong_branch()
  let r_soft = run_all((sc.init_repo)(), ["git branch feature", "git reset --soft HEAD~1"])
  assert_eq((sc.check_goal)(r_soft).passed, false)
  let r_hard = run_all((sc.init_repo)(), ["git branch feature", "git reset --hard HEAD~1"])
  assert_eq((sc.check_goal)(r_hard).passed, true)
}

///|
test "99 未合并分支删除拦截：-d 拒绝删除未合并分支，-D 允许强制删除" {
  let sc = @src.scenario_merge_conflict()
  let r0 = (sc.init_repo)()
  let safe_del = @src.execute(r0, "git branch -d feature")
  assert_eq(safe_del.ok, false)
  let force_del = @src.execute(r0, "git branch -D feature")
  assert_eq(force_del.ok, true)
  assert_eq(force_del.repo.branches.contains("feature"), false)
}

///|
test "100 场景二端到端：通过 git checkout -b rescue HEAD@{1} 一键救回 C4" {
  let sc = @src.scenario_lost_reset()
  let r = run_all((sc.init_repo)(), ["git reflog", "git checkout -b rescue HEAD@{1}"])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
/// ==================== 13. v0.9 新命令与新场景专项测试（101-114） ====================
test "101 git commit --amend：补加漏掉的文件并替换原提交（父提交不变）" {
  let sc = @src.scenario_amend_forgot()
  let r = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r).passed, true)
  let main_cid = match r.branches.get("main") {
    Some(id) => id
    None => ""
  }
  assert_eq(main_cid != "C2", true)
  match r.commits.get(main_cid) {
    Some(c) => assert_eq(c.parents, ["C1"])
    None => assert_eq(true, false)
  }
}

///|
test "102 git commit --amend：仅改提交说明（不改文件）生效" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, ["edit app.txt v2", "git add app.txt", "git commit -m \"typo\""])
  let res = @src.execute(r1, "git commit --amend -m \"正式说明\"")
  assert_eq(res.ok, true)
  let cid = match res.repo.head_commit_id() {
    Some(id) => id
    None => ""
  }
  match res.repo.commits.get(cid) {
    Some(c) => {
      assert_eq(c.message, "正式说明")
      assert_eq(c.parents, ["C1"])
    }
    None => assert_eq(true, false)
  }
}

///|
test "103 git commit --amend：无新暂存改动且未传 -m 时拒绝空操作" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git commit --amend")
  assert_eq(res.ok, false)
}

///|
test "104 场景七：错误解法（直接再堆一个普通 commit 而非 --amend）不通过" {
  let sc = @src.scenario_amend_forgot()
  let r = run_all((sc.init_repo)(), [
    "git add config.txt",
    "git commit -m \"补加 config\"",
  ])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "105 场景七：错误解法（忘了 git add config.txt 只改说明）不通过" {
  let sc = @src.scenario_amend_forgot()
  let r = run_all((sc.init_repo)(), ["git commit --amend -m \"修复支付超时配置\""])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "106 git stash / list / pop：无冲突完整闭环" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, ["edit app.txt \"wip\"", "git stash push -m \"半成品\""])
  assert_eq(r1.stash.length(), 1)
  assert_eq(r1.worktree.get("app.txt"), Some(["version = 1", "mode = stable"]))
  let list_res = @src.execute(r1, "git stash list")
  assert_eq(list_res.ok, true)
  assert_eq(list_res.output.contains("stash@{0}"), true)
  let pop_res = @src.execute(r1, "git stash pop")
  assert_eq(pop_res.ok, true)
  assert_eq(pop_res.repo.stash.length(), 0)
  assert_eq(pop_res.repo.worktree.get("app.txt"), Some(["wip"]))
}

///|
test "107 git stash：干净工作区执行 stash 失败，空栈执行 pop 失败" {
  let r0 = @src.Repo::new_basic()
  assert_eq(@src.execute(r0, "git stash").ok, false)
  assert_eq(@src.execute(r0, "git stash pop").ok, false)
}

///|
test "108 场景八：参考解法（stash -> merge hotfix -> stash pop 冲突 -> resolve -> add -> commit）通关" {
  let sc = @src.scenario_stash_hotfix()
  let r = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r).passed, true)
  assert_eq(check_invariants(r), true)
}

///|
test "109 场景八：替代解法（resolve ours 或手动 edit）通关" {
  let sc = @src.scenario_stash_hotfix()
  let r = run_all((sc.init_repo)(), [
    "git stash",
    "git merge hotfix",
    "git stash pop",
    "resolve app.txt ours",
    "git add .",
    "git commit -m \"保留热修复并提交半成品\"",
  ])
  assert_eq((sc.check_goal)(r).passed, true)
}

///|
test "110 场景八：未 stash 直接 merge hotfix 必须被脏工作区保护拦截" {
  let sc = @src.scenario_stash_hotfix()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git merge hotfix")
  assert_eq(res.ok, false)
}

///|
test "111 场景八：stash pop 冲突后未解决直接 commit 必须被拒绝" {
  let sc = @src.scenario_stash_hotfix()
  let r1 = run_all((sc.init_repo)(), ["git stash", "git merge hotfix", "git stash pop"])
  assert_eq(r1.has_unresolved_conflicts(), true)
  let bad = @src.execute(r1, "git commit -m \"force commit\"")
  assert_eq(bad.ok, false)
}

///|
test "112 场景八：stash pop 冲突后 resolve 跳过 git add 直接 commit 必须被拒绝" {
  let sc = @src.scenario_stash_hotfix()
  let r1 = run_all((sc.init_repo)(), [
    "git stash",
    "git merge hotfix",
    "git stash pop",
    "resolve app.txt both",
  ])
  let bad = @src.execute(r1, "git commit -m \"skip add\"")
  assert_eq(bad.ok, false)
}

///|
test "113 场景八：只合入 hotfix 忘了 stash pop 不得通关" {
  let sc = @src.scenario_stash_hotfix()
  let r = run_all((sc.init_repo)(), ["git stash", "git merge hotfix"])
  assert_eq((sc.check_goal)(r).passed, false)
}

///|
test "114 git stash pop 冲突时保留 stash@{0}，提交解决后清除冲突标记并保留条目待 drop" {
  let sc = @src.scenario_stash_hotfix()
  let r_conflict = run_all((sc.init_repo)(), ["git stash", "git merge hotfix", "git stash pop"])
  assert_eq(r_conflict.stash.length(), 1)
  let r_done = run_all(r_conflict, [
    "resolve app.txt both",
    "git add .",
    "git commit -m \"完成\"",
  ])
  assert_eq(r_done.stash.length(), 1)
  assert_eq(r_done.stash_conflicts.length(), 0)
  assert_eq((sc.check_goal)(r_done).passed, true)
  let drop_res = @src.execute(r_done, "git stash drop")
  assert_eq(drop_res.ok, true)
  assert_eq(drop_res.repo.stash.length(), 0)
}

///|
/// 简易 RFC 8259 JSON 字符串反转义校验器（用于 json_str 往返回归测试）
fn unescape_json_str(encoded : String) -> String? {
  let chars : Array[Char] = []
  for ch in encoded {
    chars.push(ch)
  }
  if chars.length() < 2 || chars[0] != '"' || chars[chars.length() - 1] != '"' {
    return None
  }
  let buf = StringBuilder()
  let mut i = 1
  while i < chars.length() - 1 {
    let ch = chars[i]
    if ch.to_int() < 32 {
      return None
    }
    if ch == '\\' {
      if i + 1 >= chars.length() - 1 {
        return None
      }
      let nxt = chars[i + 1]
      match nxt {
        '"' => { buf.write_char('"'); i = i + 2 }
        '\\' => { buf.write_char('\\'); i = i + 2 }
        'b' => { buf.write_char('\u{0008}'); i = i + 2 }
        'f' => { buf.write_char('\u{000c}'); i = i + 2 }
        'n' => { buf.write_char('\n'); i = i + 2 }
        'r' => { buf.write_char('\r'); i = i + 2 }
        't' => { buf.write_char('\t'); i = i + 2 }
        'u' => {
          if i + 5 >= chars.length() - 1 {
            return None
          }
          let mut val = 0
          for k = 0; k < 4; k = k + 1 {
            let hc = chars[i + 2 + k]
            let d = if hc >= '0' && hc <= '9' {
              hc.to_int() - '0'.to_int()
            } else if hc >= 'a' && hc <= 'f' {
              10 + hc.to_int() - 'a'.to_int()
            } else if hc >= 'A' && hc <= 'F' {
              10 + hc.to_int() - 'A'.to_int()
            } else {
              return None
            }
            val = val * 16 + d
          }
          match val {
            0 => buf.write_char('\u{0000}')
            1 => buf.write_char('\u{0001}')
            7 => buf.write_char('\u{0007}')
            8 => buf.write_char('\u{0008}')
            12 => buf.write_char('\u{000c}')
            27 => buf.write_char('\u{001b}')
            31 => buf.write_char('\u{001f}')
            _ => return None
          }
          i = i + 6
        }
        _ => return None
      }
    } else {
      buf.write_char(ch)
      i = i + 1
    }
  }
  Some(buf.to_string())
}

///|
/// ==================== v0.10 回归与新增测试 ====================
test "115 JSON 转义：控制字符、引号、反斜杠、中文与空串往返一致" {
  let samples = [
    "",
    "中文场景与 Unicode 保留",
    "\"quoted\"\\path\n\r\t",
    "\u{0000}\u{0001}\u{0007}\u{0008}\u{000c}\u{001b}\u{001f}",
  ]
  for s in samples {
    let encoded = @src.json_str(s)
    // 编码结果不得含原始 U+0000–U+001F 控制字符
    for ch in encoded {
      assert_eq(ch.to_int() >= 32, true)
    }
    assert_eq(unescape_json_str(encoded), Some(s))
  }
  assert_eq(@src.json_str("\u{0000}\u{0008}\u{000c}\u{001f}"), "\"\\u0000\\b\\f\\u001f\"")
}

///|
test "116 解析严格化：未闭合双引号报错且仓库状态不变" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git commit -m \"unclosed message")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("双引号"), true)
  assert_eq(res.repo, r0)
}

///|
test "117 解析严格化：未闭合单引号报错且仓库状态不变" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "edit app.txt 'unclosed")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("单引号"), true)
  assert_eq(res.repo, r0)
}

///|
test "118 解析严格化：未知选项明确报错且仓库状态不变" {
  let r0 = @src.Repo::new_basic()
  let cmds = [
    "git commit --unknown -m \"x\"",
    "git reset --bogus HEAD",
    "git log --unknown",
    "git status --bad",
    "git merge --squash feature",
  ]
  for cmd in cmds {
    let res = @src.execute(r0, cmd)
    assert_eq(res.ok, false)
    assert_eq(res.output.contains("不支持"), true)
    assert_eq(res.repo, r0)
  }
}

///|
test "119 解析严格化：缺参与多余参数明确报错且仓库状态不变" {
  let r0 = @src.Repo::new_basic()
  let cmds = [
    "git commit -m",
    "git branch -d",
    "git add a.txt b.txt",
    "git merge feature extra",
    "git stash push -m",
  ]
  for cmd in cmds {
    let res = @src.execute(r0, cmd)
    assert_eq(res.ok, false)
    assert_eq(res.repo, r0)
  }
}

///|
test "120 解析兼容性：含空格与转义引号的合法路径正常执行" {
  let r0 = @src.Repo::new_basic()
  let r1 = @src.execute(r0, "edit \"my file.txt\" \"hello world\"")
  assert_eq(r1.ok, true)
  assert_eq(r1.repo.worktree.get("my file.txt"), Some(["hello world"]))
  let r2 = @src.execute(r1.repo, "git add \"my file.txt\"")
  assert_eq(r2.ok, true)
  let r3 = @src.execute(r2.repo, "edit \"a\\\"b<c>&d.txt\" \"v1\"")
  assert_eq(r3.ok, true)
  assert_eq(r3.repo.worktree.get("a\"b<c>&d.txt"), Some(["v1"]))
}

///|
test "121 高风险提示：脏工作区拦截优先建议 status/stash/commit 并标注 reset --hard 风险" {
  let sc = @src.scenario_stash_hotfix()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git merge hotfix")
  assert_eq(res.ok, false)
  assert_eq(res.explanation.contains("git status"), true)
  assert_eq(res.explanation.contains("git stash"), true)
  assert_eq(res.explanation.contains("丢弃"), true)
}

///|
test "122 场景九：初始状态 feature/search 分支已不存在，C4 留在对象库且未通关" {
  let sc = @src.scenario_deleted_branch()
  let r0 = (sc.init_repo)()
  assert_eq(r0.branches.contains("feature/search"), false)
  assert_eq(r0.branches.get("main"), Some("C2"))
  assert_eq(r0.commits.contains("C4"), true)
  assert_eq((sc.check_goal)(r0).passed, false)
}

///|
test "123 场景九：参考解法（branch -> reflog -> git branch recover C4）通关" {
  let sc = @src.scenario_deleted_branch()
  let r0 = (sc.init_repo)()
  let r_done = run_all(r0, sc.reference_commands)
  assert_eq(r_done.branches.get("recover"), Some("C4"))
  assert_eq(r_done.branches.get("main"), Some("C2"))
  assert_eq((sc.check_goal)(r_done).passed, true)
}

///|
test "124 场景九：替代解法（git checkout -b feature/search HEAD@{1}）通关" {
  let sc = @src.scenario_deleted_branch()
  let r0 = (sc.init_repo)()
  let r_done = run_all(r0, ["git reflog", "git checkout -b feature/search HEAD@{1}"])
  assert_eq(r_done.branches.get("feature/search"), Some("C4"))
  assert_eq(r_done.branches.get("main"), Some("C2"))
  assert_eq((sc.check_goal)(r_done).passed, true)
}

///|
test "125 场景九：错误恢复到相邻提交 C3 或 C2 不得通关" {
  let sc = @src.scenario_deleted_branch()
  let r0 = (sc.init_repo)()
  let r_wrong1 = run_all(r0, ["git branch recover C3"])
  assert_eq((sc.check_goal)(r_wrong1).passed, false)
  let r_wrong2 = run_all(r0, ["git branch recover C2"])
  assert_eq((sc.check_goal)(r_wrong2).passed, false)
}

///|
test "126 git fsck：检测不可达提交并给出原因、恢复命令与教学边界" {
  let sc = @src.scenario_deleted_branch()
  let r0 = (sc.init_repo)()
  let res = @src.execute(r0, "git fsck")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("dangling commit C4"), true)
  assert_eq(res.output.contains("dangling commit C3"), true)
  assert_eq(res.output.contains("git branch recover C4"), true)
  assert_eq(res.output.contains("GC"), true)
  assert_eq(res.repo, r0)
}

///|
test "127 git fsck：无不可达提交时输出清晰结论且不修改状态" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git fsck")
  assert_eq(res.ok, true)
  assert_eq(res.output.contains("未发现不可达"), true)
  assert_eq(res.output.contains("GC"), true)
  assert_eq(res.repo, r0)
}

///|
test "128 git fsck：拒绝不支持的选项且不改变仓库状态" {
  let r0 = @src.Repo::new_basic()
  let res = @src.execute(r0, "git fsck --full")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("不支持"), true)
  assert_eq(res.repo, r0)
}

///|
/// 辅助函数：构造含双父 merge commit (C4) 的仓库
/// C1(base) -> C2(main: m.txt="from-main") & C3(feat: f.txt="from-feat")
/// C4 = merge feat into main (parents = [C2, C3], 含 m.txt 与 f.txt)
/// 目标分支 target 位于 C1，用于对比 cherry-pick -m 1 与 -m 2 的结果差异
fn build_merge_commit_repo() -> @src.Repo {
  let r0 = @src.Repo::new_basic()
  run_all(r0, [
    "git branch target",
    "git branch feat",
    "edit m.txt from-main",
    "git add m.txt",
    "git commit -m \"main change\"",
    "git checkout feat",
    "edit f.txt from-feat",
    "git add f.txt",
    "git commit -m \"feat change\"",
    "git checkout main",
    "git merge feat",
  ])
}

///|
/// ==================== v0.11 回归与新增测试 ====================
test "129 merge commit cherry-pick：未指定 -m 必须报错且仓库状态不变" {
  let r = run_all(build_merge_commit_repo(), ["git checkout target"])
  let res = @src.execute(r, "git cherry-pick C4")
  assert_eq(res.ok, false)
  assert_eq(res.output.contains("-m"), true)
  assert_eq(res.output.contains("合并提交"), true)
  assert_eq(res.repo, r)
}

///|
test "130 merge commit cherry-pick：-m 1 与 -m 2 基线不同产出截然不同的文件树" {
  let r = run_all(build_merge_commit_repo(), ["git checkout target"])
  // -m 1 以 C2(main) 为基线，因此 C4 相对 C2 引入的是 f.txt="from-feat"（不含 m.txt）
  let res1 = @src.execute(r, "git cherry-pick -m 1 C4")
  assert_eq(res1.ok, true)
  assert_eq(res1.repo.worktree.get("f.txt"), Some(["from-feat"]))
  assert_eq(res1.repo.worktree.contains("m.txt"), false)
  // -m 2 以 C3(feat) 为基线，因此 C4 相对 C3 引入的是 m.txt="from-main"（不含 f.txt）
  let res2 = @src.execute(r, "git cherry-pick -m 2 C4")
  assert_eq(res2.ok, true)
  assert_eq(res2.repo.worktree.get("m.txt"), Some(["from-main"]))
  assert_eq(res2.repo.worktree.contains("f.txt"), false)
}

///|
test "131 merge commit revert：未指定 -m 报错，-m 1 撤销 feat 侧，-m 2 撤销 main 侧" {
  let r = build_merge_commit_repo()
  // 未指定 -m 必须拒绝且不改状态
  let err_res = @src.execute(r, "git revert C4")
  assert_eq(err_res.ok, false)
  assert_eq(err_res.output.contains("-m"), true)
  assert_eq(err_res.repo, r)
  // -m 1 保留第一父提交 C2(main)，撤销第二父提交引入的 f.txt
  let rev1 = @src.execute(r, "git revert -m 1 C4")
  assert_eq(rev1.ok, true)
  assert_eq(rev1.repo.worktree.get("m.txt"), Some(["from-main"]))
  assert_eq(rev1.repo.worktree.contains("f.txt"), false)
  // -m 2 保留第二父提交 C3(feat)，撤销第一父提交引入的 m.txt
  let rev2 = @src.execute(r, "git revert -m 2 C4")
  assert_eq(rev2.ok, true)
  assert_eq(rev2.repo.worktree.get("f.txt"), Some(["from-feat"]))
  assert_eq(rev2.repo.worktree.contains("m.txt"), false)
}

///|
test "132 mainline 参数边界：越界、0、缺参、非数字均报错且不改状态" {
  let r = build_merge_commit_repo()
  let bad_cmds = [
    "git cherry-pick -m 3 C4",
    "git cherry-pick -m 0 C4",
    "git cherry-pick -m abc C4",
    "git cherry-pick -m",
    "git revert -m 3 C4",
    "git revert -m 0 C4",
    "git revert -m xyz C4",
    "git revert -m",
  ]
  for cmd in bad_cmds {
    let res = @src.execute(r, cmd)
    assert_eq(res.ok, false)
    assert_eq(res.repo, r)
  }
}

///|
test "133 单父普通提交：-m 1 正常生效，-m 2 报错且不改状态" {
  let r0 = @src.Repo::new_basic()
  let r1 = run_all(r0, [
    "git branch target",
    "edit extra.txt ok",
    "git add extra.txt",
    "git commit -m \"single parent\"",
    "git checkout target",
  ])
  let cp_ok = @src.execute(r1, "git cherry-pick -m 1 C2")
  assert_eq(cp_ok.ok, true)
  assert_eq(cp_ok.repo.worktree.get("extra.txt"), Some(["ok"]))
  let cp_bad = @src.execute(r1, "git cherry-pick -m 2 C2")
  assert_eq(cp_bad.ok, false)
  assert_eq(cp_bad.repo, r1)
  let r_main = @src.execute(r1, "git checkout main").repo
  let rv_ok = @src.execute(r_main, "git revert -m 1 C2")
  assert_eq(rv_ok.ok, true)
  assert_eq(rv_ok.repo.worktree.contains("extra.txt"), false)
  let rv_bad = @src.execute(r_main, "git revert -m 2 C2")
  assert_eq(rv_bad.ok, false)
  assert_eq(rv_bad.repo, r_main)
}

///|
test "134 场景元数据：全部 10 个场景均具备非空难度、知识点与预计步数" {
  let list = @src.all_scenarios()
  assert_eq(list.length(), 10)
  for sc in list {
    assert_eq(
      sc.difficulty == "入门" ||
      sc.difficulty == "初级" ||
      sc.difficulty == "中级" ||
      sc.difficulty == "高级",
      true,
    )
    assert_eq(sc.topic.length() > 0, true)
    assert_eq(sc.estimated_steps > 0, true)
  }
}

///|
test "135 场景十（GC 回收）：初始态 reflog 与 fsck 均找不到 C3，且未通关" {
  let sc = @src.scenario_gc_purged()
  let r0 = (sc.init_repo)()
  assert_eq(r0.commits.contains("C3"), false)
  assert_eq(r0.branches.get("main"), Some("C2"))
  let fsck_res = @src.execute(r0, "git fsck")
  assert_eq(fsck_res.ok, true)
  assert_eq(fsck_res.output.contains("未发现不可达"), true)
  let reflog_res = @src.execute(r0, "git reflog")
  assert_eq(reflog_res.ok, true)
  assert_eq(reflog_res.output.contains("C3"), false)
  assert_eq((sc.check_goal)(r0).passed, false)
}

///|
test "136 场景十（GC 回收）：参考解法（fsck -> fetch -> git branch recover origin/backup/billing）通关" {
  let sc = @src.scenario_gc_purged()
  let r0 = (sc.init_repo)()
  let r_done = run_all(r0, sc.reference_commands)
  assert_eq(r_done.branches.get("recover"), Some("C3"))
  assert_eq(r_done.branches.get("main"), Some("C2"))
  assert_eq((sc.check_goal)(r_done).passed, true)
}

///|
test "137 场景十（GC 回收）：替代解法（fetch + checkout -b）通关" {
  let sc = @src.scenario_gc_purged()
  let r0 = (sc.init_repo)()
  let r_done = run_all(r0, [
    "git fetch",
    "git checkout -b billing-recover origin/backup/billing",
  ])
  assert_eq(r_done.branches.get("billing-recover"), Some("C3"))
  assert_eq(r_done.branches.get("main"), Some("C2"))
  assert_eq((sc.check_goal)(r_done).passed, true)
}

///|
test "138 场景十（GC 回收）：只 fetch 不建恢复分支、或误改 main 均不得通关" {
  let sc = @src.scenario_gc_purged()
  let r0 = (sc.init_repo)()
  let only_fetch = run_all(r0, ["git fetch"])
  assert_eq((sc.check_goal)(only_fetch).passed, false)
  let wrong_branch = run_all(r0, ["git fetch", "git branch recover C2"])
  assert_eq((sc.check_goal)(wrong_branch).passed, false)
  let wrong_main = run_all(r0, ["git fetch", "git reset --hard origin/backup/billing"])
  assert_eq((sc.check_goal)(wrong_main).passed, false)
}

///|
/// ==================== v0.12 回归与新增测试 ====================
test "139 git stash drop：支持删除栈顶与指定 stash@{n}，空栈或越界报错且状态不变" {
  let r0 = @src.Repo::new_basic()
  let err_empty = @src.execute(r0, "git stash drop")
  assert_eq(err_empty.ok, false)
  assert_eq(err_empty.repo, r0)
  let r2 = run_all(r0, [
    "edit app.txt v1",
    "git stash push -m \"first\"",
    "edit app.txt v2",
    "git stash push -m \"second\"",
  ])
  assert_eq(r2.stash.length(), 2)
  // 删除指定 stash@{1}（较早的 first）
  let d1 = @src.execute(r2, "git stash drop stash@{1}")
  assert_eq(d1.ok, true)
  assert_eq(d1.repo.stash.length(), 1)
  assert_eq(d1.repo.stash[0].message, "second")
  // 越界索引报错且状态不变
  let d_oob = @src.execute(d1.repo, "git stash drop stash@{5}")
  assert_eq(d_oob.ok, false)
  assert_eq(d_oob.repo, d1.repo)
  // 删除栈顶后归零
  let d0 = @src.execute(d1.repo, "git stash drop")
  assert_eq(d0.ok, true)
  assert_eq(d0.repo.stash.length(), 0)
}

///|
test "140 git stash apply：应用改动但不弹出条目，空栈报错且状态不变" {
  let r0 = @src.Repo::new_basic()
  let err_empty = @src.execute(r0, "git stash apply")
  assert_eq(err_empty.ok, false)
  assert_eq(err_empty.repo, r0)
  let r1 = run_all(r0, ["edit app.txt \"apply-wip\"", "git stash push -m \"保留条目\""])
  assert_eq(r1.stash.length(), 1)
  let app_res = @src.execute(r1, "git stash apply")
  assert_eq(app_res.ok, true)
  assert_eq(app_res.repo.worktree.get("app.txt"), Some(["apply-wip"]))
  assert_eq(app_res.repo.stash.length(), 1)
}

///|
test "141 git stash apply：遇冲突时走完整冲突流程并保留 stash@{0}" {
  let sc = @src.scenario_stash_hotfix()
  let r1 = run_all((sc.init_repo)(), ["git stash", "git merge hotfix"])
  let app_res = @src.execute(r1, "git stash apply")
  assert_eq(app_res.ok, false)
  assert_eq(app_res.repo.has_unresolved_conflicts(), true)
  assert_eq(app_res.repo.stash.length(), 1)
}

///|
test "142 git commit --amend --no-edit：CASE 07 补加 config.txt 后沿用原说明通关" {
  let sc = @src.scenario_amend_forgot()
  let r0 = (sc.init_repo)()
  let r_done = run_all(r0, ["git add config.txt", "git commit --amend --no-edit"])
  assert_eq((sc.check_goal)(r_done).passed, true)
  let cid = match r_done.branches.get("main") {
    Some(id) => id
    None => ""
  }
  assert_eq(cid != "C2", true)
  match r_done.commits.get(cid) {
    Some(c) => {
      assert_eq(c.parents, ["C1"])
      assert_eq(c.message, "修了个bug")
      assert_eq(c.tree.get("config.txt"), Some(["timeout = 30s"]))
    }
    None => assert_eq(true, false)
  }
}

///|
test "143 git commit --no-edit 边界：与 -m 互斥报错，单独无 --amend 报错且状态不变" {
  let sc = @src.scenario_amend_forgot()
  let r1 = @src.execute((sc.init_repo)(), "git add config.txt").repo
  let bad1 = @src.execute(r1, "git commit --amend --no-edit -m \"冲突说明\"")
  assert_eq(bad1.ok, false)
  assert_eq(bad1.output.contains("互斥"), true)
  assert_eq(bad1.repo, r1)
  let bad2 = @src.execute(r1, "git commit --no-edit")
  assert_eq(bad2.ok, false)
  assert_eq(bad2.output.contains("--amend"), true)
  assert_eq(bad2.repo, r1)
}

///|
test "144 git fsck 边界文案统一：不再出现与 CASE 10 冲突的「一直保留」绝对表述" {
  let sc9 = @src.scenario_deleted_branch()
  let res9 = @src.execute((sc9.init_repo)(), "git fsck")
  assert_eq(res9.ok, true)
  assert_eq(res9.output.contains("一直保留"), false)
  assert_eq(res9.output.contains("CASE 10"), true)
  let sc10 = @src.scenario_gc_purged()
  let res10 = @src.execute((sc10.init_repo)(), "git fsck")
  assert_eq(res10.ok, true)
  assert_eq(res10.output.contains("一直保留"), false)
  assert_eq(res10.output.contains("CASE 10"), true)
}
