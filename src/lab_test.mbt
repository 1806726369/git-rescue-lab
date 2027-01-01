///|
/// 辅助函数：顺序执行一组命令并返回最终仓库
fn run_all(init : Repo, cmds : Array[String]) -> Repo {
  let mut r = init
  for c in cmds {
    let res = execute(r, c)
    r = res.repo
  }
  r
}

///|
/// 辅助函数：校验仓库核心不变量
fn check_invariants(repo : Repo) -> Bool {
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
test "快照不可变：执行命令不会污染历史 Repo" {
  let r0 = Repo::new_basic()
  let res1 = execute(r0, "git branch dev")
  assert_eq(r0.branches.contains("dev"), false)
  assert_eq(res1.repo.branches.contains("dev"), true)
}

///|
test "解析与引用：中文拼写纠错与不支持命令说明" {
  let r0 = Repo::new_basic()
  let typo = execute(r0, "git comit -m \"typo\"")
  assert_eq(typo.ok, false)
  assert_eq(typo.output.contains("git commit"), true)
  let unsup = execute(r0, "git stash")
  assert_eq(unsup.ok, false)
  assert_eq(unsup.explanation.contains("暂不支持"), true)
}

///|
test "解析与引用：HEAD~n 与 分支^ 相对引用" {
  let sc = scenario_wrong_branch()
  let r0 = (sc.init_repo)()
  assert_eq(resolve_ref(r0, "HEAD"), Some("C3"))
  assert_eq(resolve_ref(r0, "HEAD~1"), Some("C2"))
  assert_eq(resolve_ref(r0, "HEAD~2"), Some("C1"))
  assert_eq(resolve_ref(r0, "main^"), Some("C2"))
  assert_eq(resolve_ref(r0, "main^^"), Some("C1"))
}

///|
test "命令语义：reset --soft / --mixed / --hard 对三区的不同影响" {
  let r0 = Repo::new_basic()
  let r1 = run_all(r0, [
    "edit app.txt v2",
    "git add app.txt",
    "git commit -m \"升级到 v2\"",
  ])
  assert_eq(r1.head_commit_id(), Some("C2"))
  // --soft：指针回退到 C1，暂存区和工作区均保留 v2
  let r_soft = execute(r1, "git reset --soft HEAD~1").repo
  assert_eq(r_soft.head_commit_id(), Some("C1"))
  assert_eq(r_soft.index.get("app.txt"), Some(["v2"]))
  assert_eq(r_soft.worktree.get("app.txt"), Some(["v2"]))
  // --mixed：指针回退到 C1，暂存区回退到 C1，工作区保留 v2
  let r_mixed = execute(r1, "git reset --mixed HEAD~1").repo
  assert_eq(r_mixed.head_commit_id(), Some("C1"))
  assert_eq(r_mixed.index.get("app.txt"), r0.commits["C1"].tree.get("app.txt"))
  assert_eq(r_mixed.worktree.get("app.txt"), Some(["v2"]))
  // --hard：指针、暂存区、工作区全部回退到 C1
  let r_hard = execute(r1, "git reset --hard HEAD~1").repo
  assert_eq(r_hard.head_commit_id(), Some("C1"))
  assert_eq(r_hard.index.get("app.txt"), r0.commits["C1"].tree.get("app.txt"))
  assert_eq(
    r_hard.worktree.get("app.txt"),
    r0.commits["C1"].tree.get("app.txt"),
  )
}

///|
test "命令语义：cherry-pick 复制提交生成新编号且不改原分支" {
  let r0 = Repo::new_basic()
  let r1 = run_all(r0, [
    "git checkout -b feat",
    "edit hotfix.txt fix1",
    "git add hotfix.txt",
    "git commit -m \"修复补丁\"",
    "git checkout main",
  ])
  let res = execute(r1, "git cherry-pick C2")
  assert_eq(res.ok, true)
  // main 上生成了新编号 C3，而 feat 仍指向 C2
  assert_eq(res.repo.branches.get("main"), Some("C3"))
  assert_eq(res.repo.branches.get("feat"), Some("C2"))
  assert_eq(res.repo.worktree.get("hotfix.txt"), Some(["fix1"]))
  assert_eq(check_invariants(res.repo), true)
}

///|
test "命令语义：revert 生成反向提交且不改写历史" {
  let r0 = Repo::new_basic()
  let r1 = run_all(r0, [
    "edit extra.txt temp",
    "git add extra.txt",
    "git commit -m \"临时文件\"",
  ])
  let res = execute(r1, "git revert C2")
  assert_eq(res.ok, true)
  // 历史追加了 C3，父提交仍是 C2，且 extra.txt 被撤销删除
  assert_eq(res.repo.branches.get("main"), Some("C3"))
  assert_eq(res.repo.commits["C3"].parents, ["C2"])
  assert_eq(res.repo.commits.contains("C2"), true)
  assert_eq(res.repo.worktree.contains("extra.txt"), false)
  assert_eq(check_invariants(res.repo), true)
}

///|
test "命令语义：rebase 正常重放生成新提交编号并线性化历史" {
  let r0 = Repo::new_basic()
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
  // 此时 feat -> C2(parent C1), main -> C3(parent C1)
  let res = execute(r1, "git rebase main")
  assert_eq(res.ok, true)
  // feat 应指向新重放提交 C4，其父提交是 C3，且同时包含 main.txt 与 feat.txt
  assert_eq(res.repo.branches.get("feat"), Some("C4"))
  assert_eq(res.repo.commits["C4"].parents, ["C3"])
  assert_eq(res.repo.worktree.get("feat.txt"), Some(["f1"]))
  assert_eq(res.repo.worktree.get("main.txt"), Some(["m1"]))
  assert_eq(check_invariants(res.repo), true)
}

///|
test "命令语义：rebase 冲突暂停并支持 resolve + add + --continue" {
  let sc = scenario_merge_conflict()
  let r0 = (sc.init_repo)()
  let r1 = execute(r0, "git checkout feature").repo
  let conflict_res = execute(r1, "git rebase main")
  assert_eq(conflict_res.ok, false)
  assert_eq(conflict_res.repo.rebasing is Some(_), true)
  // 未解决冲突直接 continue 必须被拦截
  let blocked = execute(conflict_res.repo, "git rebase --continue")
  assert_eq(blocked.ok, false)
  // 解决冲突并 add 后继续
  let done = run_all(conflict_res.repo, [
    "resolve app.txt both",
    "git add app.txt",
    "git rebase --continue",
  ])
  assert_eq(done.rebasing is None, true)
  assert_eq(match done.head { Attached(b) => b == "feature"; Detached(_) => false }, true)
  assert_eq(is_ancestor(done, "C2", done.branches["feature"]), true)
  assert_eq(check_invariants(done), true)
}

///|
test "场景一：参考解法通过、替代解法通过、错误解法不通过" {
  let sc = scenario_wrong_branch()
  // 参考解法
  let r_ref = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_ref).passed, true)
  // 替代解法：先 checkout -b feature 再回 main 重置
  let r_alt = run_all((sc.init_repo)(), [
    "git checkout -b feature",
    "git checkout main",
    "git reset --hard HEAD~1",
  ])
  assert_eq((sc.check_goal)(r_alt).passed, true)
  // 错误解法：忘了把 main 回退到 C2
  let r_bad = run_all((sc.init_repo)(), ["git branch feature"])
  assert_eq((sc.check_goal)(r_bad).passed, false)
}

///|
test "场景二：参考解法通过、替代解法(branch rescue)通过、错误解法不通过" {
  let sc = scenario_lost_reset()
  let r_ref = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_ref).passed, true)
  let r_alt = run_all((sc.init_repo)(), ["git reflog", "git branch rescue C4"])
  assert_eq((sc.check_goal)(r_alt).passed, true)
  // 错误解法：只 reset 到 C3，丢失了 C4
  let r_bad = run_all((sc.init_repo)(), ["git reset --hard C3"])
  assert_eq((sc.check_goal)(r_bad).passed, false)
}

///|
test "场景三：参考解法通过、替代解法(选 ours)通过、未解决冲突不通过" {
  let sc = scenario_merge_conflict()
  let r_ref = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_ref).passed, true)
  // 替代解法：选择保留 ours
  let r_alt = run_all((sc.init_repo)(), [
    "git merge feature",
    "resolve app.txt ours",
    "git add app.txt",
    "git commit -m \"保留 main 配置\"",
  ])
  assert_eq((sc.check_goal)(r_alt).passed, true)
  // 错误解法：触发冲突后直接 merge --abort（安全回退但尚未完成合并目标）
  let r_abort = run_all((sc.init_repo)(), [
    "git merge feature",
    "git merge --abort",
  ])
  assert_eq(r_abort.merging is None, true)
  assert_eq((sc.check_goal)(r_abort).passed, false)
}

///|
test "场景四：参考解法通过、替代解法(checkout -b)通过、直接切走不通过" {
  let sc = scenario_detached_head()
  let r_ref = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_ref).passed, true)
  let r_alt = run_all((sc.init_repo)(), ["git checkout -b rescue"])
  assert_eq((sc.check_goal)(r_alt).passed, true)
  // 错误解法：没建分支直接切回 main，游离提交 C3 丢了
  let r_bad = run_all((sc.init_repo)(), ["git checkout main"])
  assert_eq((sc.check_goal)(r_bad).passed, false)
}

///|
test "场景五：--abort 通过、进阶 --continue 通过、停在冲突态不通过" {
  let sc = scenario_rebase_abort()
  // 参考解法：rebase --abort
  let r_ref = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_ref).passed, true)
  // 进阶替代解法：解决冲突 + add + rebase --continue
  let r_alt = run_all((sc.init_repo)(), [
    "resolve app.txt both",
    "git add app.txt",
    "git rebase --continue",
  ])
  assert_eq((sc.check_goal)(r_alt).passed, true)
  // 错误解法：什么都没做仍卡在冲突态
  assert_eq((sc.check_goal)((sc.init_repo)()).passed, false)
}

///|
test "场景六：merge 解法通过、rebase 解法通过、直接 push/强推不通过" {
  let sc = scenario_push_rejected()
  let init = (sc.init_repo)()
  // 错误操作：直接 push 被拒绝，强推被拦截
  assert_eq(execute(init, "git push").ok, false)
  assert_eq(execute(init, "git push --force").ok, false)
  assert_eq((sc.check_goal)(init).passed, false)
  // 参考解法：fetch + merge + push
  let r_ref = run_all((sc.init_repo)(), sc.reference_commands)
  assert_eq((sc.check_goal)(r_ref).passed, true)
  // 替代解法：fetch + rebase origin/main + push
  let r_alt = run_all((sc.init_repo)(), [
    "git fetch",
    "git rebase origin/main",
    "git push",
  ])
  assert_eq((sc.check_goal)(r_alt).passed, true)
}
