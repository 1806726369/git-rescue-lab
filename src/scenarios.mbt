///|
/// 场景一：提交到了错误的分支
/// 初始状态：C1 <- C2 <- C3 (HEAD -> main)，其中 C3 本该在 feature 分支上
pub fn scenario_wrong_branch() -> Scenario {
  {
    id: "wrong-branch",
    title: "场景一：提交到了错误的分支",
    difficulty: "入门",
    topic: "分支指针迁移",
    estimated_steps: 2,
    background: "本该在 feature 分支开发新功能，结果直接提交到了 main（C3）。",
    goal: "把误提交 C3 保存在 feature 分支，同时让 main 恢复到 C2。",
    reference_commands: [
      "git branch feature",
      "git reset --hard HEAD~1",
      "git checkout feature",
    ],
    teaching_points: [
      "分支只是指向提交的指针，不是文件夹拷贝。",
      "先建分支保住提交，再把 main 指针拨回 C2。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["version = 2", "mode = stable"]
      r.commits["C2"] = {
        id: "C2",
        parents: ["C1"],
        message: "稳定基线版本",
        tree: clone_tree(t2),
      }
      let t3 = clone_tree(t2)
      t3["feature.txt"] = ["new feature draft"]
      r.commits["C3"] = {
        id: "C3",
        parents: ["C2"],
        message: "误提交到 main 的新功能",
        tree: clone_tree(t3),
      }
      r.next_commit_num = 4
      r.branches["main"] = "C3"
      sync_index_and_worktree(r, t3)
      r.reflog.push({ commit_id: "C2", action: "commit: 稳定基线版本" })
      r.reflog.push({ commit_id: "C3", action: "commit: 误提交到 main 的新功能" })
      r
    },
    check_goal: fn(repo) {
      let details : Array[String] = []
      let main_ok = match repo.branches.get("main") {
        Some(cid) => cid == "C2"
        None => false
      }
      let feat_ok = match repo.branches.get("feature") {
        Some(cid) => cid == "C3"
        None => false
      }
      let clean_ok = match repo.head {
        Attached(b) =>
          if b == "main" {
            match repo.commits.get("C2") {
              Some(c2) =>
                trees_equal(c2.tree, repo.index) &&
                trees_equal(c2.tree, repo.worktree)
              None => false
            }
          } else {
            true
          }
        Detached(_) => true
      }
      let no_in_progress = repo.merging is None && repo.rebasing is None
      details.push(
        if main_ok { "[达成] main 已恢复到 C2" } else { "[未达成] main 尚未恢复到 C2" },
      )
      details.push(
        if feat_ok { "[达成] feature 分支已保住误提交 C3" } else { "[未达成] 尚未用 feature 分支保住 C3" },
      )
      if !clean_ok {
        details.push("[未达成] 当前位于 main，工作区或暂存区仍残留未清理的改动（建议用 git reset --hard HEAD~1）")
      }
      let passed = main_ok && feat_ok && clean_ok && no_in_progress
      {
        passed,
        summary: if passed { "救援成功！误提交已安全移至 feature，main 已恢复干净。" } else { "尚未完全达成救援目标，请查看分项提示。" },
        details,
      }
    },
  }
}

///|
/// 场景二：reset --hard 后提交不见了
pub fn scenario_lost_reset() -> Scenario {
  {
    id: "lost-reset",
    title: "场景二：reset --hard 后提交不见了",
    difficulty: "初级",
    topic: "reflog 恢复",
    estimated_steps: 2,
    background: "误执行了 git reset --hard HEAD~2，原本的 C3、C4 两个提交从 git log 里消失了。",
    goal: "通过 git reflog 找回 C4，并让 main（或新建的 rescue 分支）恢复指向 C4。",
    reference_commands: ["git reflog", "git reset --hard C4"],
    teaching_points: [
      "reset --hard 只是移动分支指针，旧提交对象依然留在仓库里。",
      "git reflog 记录了 HEAD 的每一次移动，是找回丢失提交的生命线。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["step = 2"]
      r.commits["C2"] = { id: "C2", parents: ["C1"], message: "基础框架", tree: clone_tree(t2) }
      let t3 = clone_tree(t2)
      t3["app.txt"] = ["step = 3"]
      r.commits["C3"] = { id: "C3", parents: ["C2"], message: "核心功能 A", tree: clone_tree(t3) }
      let t4 = clone_tree(t3)
      t4["app.txt"] = ["step = 4"]
      r.commits["C4"] = { id: "C4", parents: ["C3"], message: "核心功能 B", tree: clone_tree(t4) }
      r.next_commit_num = 5
      r.branches["main"] = "C2"
      sync_index_and_worktree(r, t2)
      r.reflog.push({ commit_id: "C2", action: "commit: 基础框架" })
      r.reflog.push({ commit_id: "C3", action: "commit: 核心功能 A" })
      r.reflog.push({ commit_id: "C4", action: "commit: 核心功能 B" })
      r.reflog.push({ commit_id: "C2", action: "reset: moving to HEAD~2" })
      r
    },
    check_goal: fn(repo) {
      let mut rescued = false
      for _, cid in repo.branches {
        if cid == "C4" {
          rescued = true
        }
      }
      let clean_state = repo.merging is None && repo.rebasing is None
      let passed = rescued && clean_state
      {
        passed,
        summary: if rescued { "救援成功！丢失的提交 C4 已被分支重新指向。" } else { "尚未找回提交 C4，试试先运行 git reflog。" },
        details: [
          if rescued { "[达成] 已有分支重新指向 C4" } else { "[未达成] 没有任何分支指向 C4" },
        ],
      }
    },
  }
}

///|
/// 场景三：合并冲突看不懂
pub fn scenario_merge_conflict() -> Scenario {
  {
    id: "merge-conflict",
    title: "场景三：合并冲突看不懂",
    difficulty: "中级",
    topic: "三方合并冲突",
    estimated_steps: 4,
    background: "main 和 feature 同时修改了 app.txt，准备在 main 上合并 feature 时触发冲突。",
    goal: "执行合并、解决 app.txt 的冲突并完成合并提交（无残留冲突）。",
    reference_commands: [
      "git merge feature",
      "resolve app.txt both",
      "git add app.txt",
      "git commit -m \"解决合并冲突\"",
    ],
    teaching_points: [
      "冲突不是仓库坏了，而是 Git 请你决定保留哪份修改。",
      "解决冲突的标准闭环：编辑文件 -> git add -> git commit；想重来就用 git merge --abort。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["port = 8080 (main 修改)"]
      r.commits["C2"] = { id: "C2", parents: ["C1"], message: "main 修改端口为 8080", tree: clone_tree(t2) }
      let t3 = clone_tree(r.commits["C1"].tree)
      t3["app.txt"] = ["port = 9090 (feature 修改)"]
      r.commits["C3"] = { id: "C3", parents: ["C1"], message: "feature 修改端口为 9090", tree: clone_tree(t3) }
      r.next_commit_num = 4
      r.branches["main"] = "C2"
      r.branches["feature"] = "C3"
      sync_index_and_worktree(r, t2)
      r.reflog.push({ commit_id: "C2", action: "commit: main 修改端口为 8080" })
      r
    },
    check_goal: fn(repo) {
      let no_conflict = repo.merging is None
      let merged = match repo.branches.get("main") {
        Some(mcid) => is_ancestor(repo, "C2", mcid) && is_ancestor(repo, "C3", mcid)
        None => false
      }
      let passed = no_conflict && merged
      {
        passed,
        summary: if passed { "救援成功！合并冲突已解决并生成合并提交。" } else { "尚未完成合并，请先合并 feature 并解决冲突。" },
        details: [
          if no_conflict { "[达成] 无残留合并冲突" } else { "[未达成] 仍处于合并冲突状态" },
          if merged { "[达成] main 已同时包含 C2 和 C3 的历史" } else { "[未达成] main 尚未整合 feature(C3)" },
        ],
      }
    },
  }
}

///|
/// 场景四：detached HEAD 里提交了
pub fn scenario_detached_head() -> Scenario {
  {
    id: "detached-head",
    title: "场景四：detached HEAD 里提交了",
    difficulty: "初级",
    topic: "游离提交抢救",
    estimated_steps: 2,
    background: "checkout 到旧提交 C1 查看代码，顺手改完并提交了 C3，现在 HEAD 处于游离态。",
    goal: "新建分支（如 rescue）保住游离提交 C3，并回到正常分支状态。",
    reference_commands: ["git branch rescue", "git checkout rescue"],
    teaching_points: [
      "游离态的新提交没有任何分支指向，直接切走就会变成孤儿提交。",
      "第一时间 git branch <名> 就能把它固定下来。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["main normal update"]
      r.commits["C2"] = { id: "C2", parents: ["C1"], message: "main 正常提交", tree: clone_tree(t2) }
      let t3 = clone_tree(r.commits["C1"].tree)
      t3["hotfix.txt"] = ["detached hotfix"]
      r.commits["C3"] = { id: "C3", parents: ["C1"], message: "在游离态下的修复提交", tree: clone_tree(t3) }
      r.next_commit_num = 4
      r.branches["main"] = "C2"
      r.head = Detached("C3")
      sync_index_and_worktree(r, t3)
      r.reflog.push({ commit_id: "C3", action: "commit: 在游离态下的修复提交" })
      r
    },
    check_goal: fn(repo) {
      let mut saved_by_branch = false
      for _, cid in repo.branches {
        if is_ancestor(repo, "C3", cid) {
          saved_by_branch = true
        }
      }
      let attached = match repo.head {
        Attached(_) => true
        Detached(_) => false
      }
      let passed = saved_by_branch && attached && repo.merging is None && repo.rebasing is None
      {
        passed,
        summary: if passed { "救援成功！游离提交 C3 已被分支保住，且 HEAD 已回到正常分支。" } else { "请先建分支保住 C3，再切换到正常分支。" },
        details: [
          if saved_by_branch { "[达成] 已有分支保住游离提交 C3" } else { "[未达成] 尚无分支指向或包含 C3" },
          if attached { "[达成] HEAD 已退出游离态" } else { "[未达成] HEAD 仍处于 detached HEAD 状态" },
        ],
      }
    },
  }
}

///|
/// 场景五：rebase 到一半乱了（支持 --abort 安全中止，也支持解决冲突后 --continue 进阶通关）
pub fn scenario_rebase_abort() -> Scenario {
  {
    id: "rebase-abort",
    title: "场景五：rebase 到一半乱了",
    difficulty: "中级",
    topic: "变基回滚与续跑",
    estimated_steps: 1,
    background: "在 feature 分支执行 rebase main 时连续冲突越改越乱。",
    goal: "使用 git rebase --abort 安全中止回到原状（feature -> C3），或解决冲突后 git add + git rebase --continue 完成变基。",
    reference_commands: ["git rebase --abort"],
    teaching_points: [
      "rebase 过程中随时可以 git rebase --abort 完整回滚，不必硬撑。",
      "进阶解法：解决冲突后 git add 再 git rebase --continue，把提交重放到 main 之上。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["main change"]
      r.commits["C2"] = { id: "C2", parents: ["C1"], message: "main 更新", tree: clone_tree(t2) }
      let t3 = clone_tree(r.commits["C1"].tree)
      t3["app.txt"] = ["feature change"]
      r.commits["C3"] = { id: "C3", parents: ["C1"], message: "feature 提交", tree: clone_tree(t3) }
      r.next_commit_num = 4
      r.branches["main"] = "C2"
      r.branches["feature"] = "C3"
      r.head = Detached("C2")
      sync_index_and_worktree(r, t2)
      r.worktree["app.txt"] = format_conflict_lines(["main change"], ["feature change"], "C3")
      let conflicts : Map[String, ConflictFile] = Map([])
      conflicts["app.txt"] = {
        path: "app.txt",
        ours: ["main change"],
        theirs: ["feature change"],
        resolved: false,
      }
      r.rebasing = Some({
        orig_branch: Some("feature"),
        orig_head: "C3",
        onto: "C2",
        todo: [],
        current: Some("C3"),
        conflicts,
      })
      r
    },
    check_goal: fn(repo) {
      let clean = repo.rebasing is None
      let aborted_ok = match repo.head {
        Attached("feature") => repo.branches.get("feature") == Some("C3")
        _ => false
      }
      let continued_ok = match (repo.head, repo.branches.get("feature")) {
        (Attached("feature"), Some(fcid)) =>
          fcid != "C2" && fcid != "C3" && is_ancestor(repo, "C2", fcid)
        _ => false
      }
      let passed = clean && (aborted_ok || continued_ok)
      let summary = if !passed {
        "尚未退出 rebase 状态，试试 git rebase --abort，或解决冲突后 git add + git rebase --continue。"
      } else if aborted_ok {
        "救援成功！rebase 已安全中止并完整恢复原状。"
      } else {
        "进阶救援成功！冲突已解决并完成 rebase --continue。"
      }
      {
        passed,
        summary,
        details: [
          if clean { "[达成] 已退出 rebase 进行态" } else { "[未达成] 仍处于 rebase 冲突暂停中" },
          if aborted_ok || continued_ok { "[达成] feature 分支处于一致且安全的状态" } else { "[未达成] feature 分支尚未恢复或完成变基" },
        ],
      }
    },
  }
}

///|
/// 场景六：push 被拒绝（模拟远程，兼容 merge 与 rebase 两种整合方式）
pub fn scenario_push_rejected() -> Scenario {
  {
    id: "push-rejected",
    title: "场景六：push 被拒绝",
    difficulty: "入门",
    topic: "远端同步整合",
    estimated_steps: 3,
    background: "远端 main 已经有队友的新提交 C3，你本地在 C1 上提交了 C2，直接 push 会被拒绝。",
    goal: "先 git fetch 同步远程追踪分支，通过 merge 或 rebase 整合 origin/main 后成功 git push。",
    reference_commands: ["git fetch", "git merge origin/main", "git push"],
    teaching_points: [
      "push 被拒绝是 Git 保护远端历史的机制，不要盲目 --force。",
      "先 fetch 查看远端变化，再 merge 或 rebase 整合，最后正常 push。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["local.txt"] = ["我的本地功能"]
      r.commits["C2"] = { id: "C2", parents: ["C1"], message: "本地新功能", tree: clone_tree(t2) }
      let t3 = clone_tree(r.commits["C1"].tree)
      t3["teammate.txt"] = ["队友的远端功能"]
      let c3 : Commit = { id: "C3", parents: ["C1"], message: "队友提交的新功能", tree: clone_tree(t3) }
      r.next_commit_num = 4
      r.branches["main"] = "C2"
      sync_index_and_worktree(r, t2)
      let rb : Map[String, String] = Map([])
      rb["main"] = "C3"
      let tb : Map[String, String] = Map([])
      tb["origin/main"] = "C1"
      let rc : Map[String, Commit] = Map([])
      rc["C3"] = c3
      r.remote = Some({
        remote_branches: rb,
        tracking_branches: tb,
        remote_commits: rc,
      })
      r
    },
    check_goal: fn(repo) {
      match repo.remote {
        None => { passed: false, summary: "远程状态缺失。", details: [] }
        Some(rem) => {
          let pushed_ok = match (repo.branches.get("main"), rem.remote_branches.get("main")) {
            (Some(l), Some(rm)) =>
              match repo.commits.get(rm) {
                Some(c) =>
                  l == rm &&
                  is_ancestor(repo, "C3", rm) &&
                  c.tree.contains("local.txt") &&
                  c.tree.contains("teammate.txt")
                None => false
              }
            _ => false
          }
          let passed = pushed_ok && repo.merging is None && repo.rebasing is None
          {
            passed,
            summary: if pushed_ok { "救援成功！已整合队友提交并安全推送到远端。" } else { "尚未成功整合并推送到模拟远程，请先 git fetch。" },
            details: [
              if pushed_ok { "[达成] 远端 main 已安全包含本地与队友双方改动" } else { "[未达成] 远端尚未同步整合后的提交" },
            ],
          }
        }
      }
    },
  }
}

///|
/// 场景七：提交漏加文件 / 写错提交信息（git commit --amend）
pub fn scenario_amend_forgot() -> Scenario {
  {
    id: "amend-forgot",
    title: "场景七：提交漏加文件还写错说明",
    difficulty: "初级",
    topic: "amend 原地修正",
    estimated_steps: 2,
    background: "刚在 main 提交了 C2（提交信息随手写了「修了个bug」），提交完才发现新写的 config.txt 根本忘了 git add。",
    goal: "把漏掉的 config.txt 补进最近一次提交并修正提交信息，不额外堆出 C3 补丁提交（用 git commit --amend 替代 C2）。",
    reference_commands: [
      "git add config.txt",
      "git commit --amend -m \"修复支付超时配置\"",
    ],
    teaching_points: [
      "git commit --amend 会用全新提交替换当前 HEAD，旧提交进入平行宇宙而非直接消失。",
      "本地尚未 push 的提交非常适合用 --amend 保持历史整洁；已推送的公共提交慎用。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["version = 2", "payment_retry = true"]
      r.commits["C2"] = {
        id: "C2",
        parents: ["C1"],
        message: "修了个bug",
        tree: clone_tree(t2),
      }
      r.next_commit_num = 3
      r.branches["main"] = "C2"
      sync_index_and_worktree(r, t2)
      r.worktree["config.txt"] = ["timeout = 30s"]
      r.reflog.push({ commit_id: "C2", action: "commit: 修了个bug" })
      r
    },
    check_goal: fn(repo) {
      let details : Array[String] = []
      let main_cid = match repo.branches.get("main") {
        Some(cid) => cid
        None => ""
      }
      let (amended_ok, file_ok, msg_ok, clean_ok) = match repo.commits.get(main_cid) {
        Some(c) => {
          let is_replaced = main_cid != "C2" && c.parents == ["C1"]
          let has_cfg = c.tree.get("config.txt") == Some(["timeout = 30s"])
          let good_msg = c.message != "修了个bug" && c.message.length() >= 4
          let clean = trees_equal(c.tree, repo.index) && trees_equal(c.tree, repo.worktree)
          (is_replaced, has_cfg, good_msg, clean)
        }
        None => (false, false, false, false)
      }
      let no_conflict = repo.merging is None && repo.rebasing is None && !repo.has_unresolved_conflicts()
      details.push(
        if amended_ok { "[达成] 已用 --amend 替代原提交 C2（父提交仍直接为 C1）" } else { "[未达成] main 尚未通过 --amend 替换 C2" },
      )
      details.push(
        if file_ok { "[达成] 漏掉的 config.txt 已纳入提交" } else { "[未达成] 提交中尚未包含 config.txt（请先 git add config.txt）" },
      )
      details.push(
        if msg_ok { "[达成] 提交说明已同步优化" } else { "[可选] 沿用了原提交说明（--no-edit 也可通关；建议顺手用 -m 写明改动原因）" },
      )
      let passed = amended_ok && file_ok && clean_ok && no_conflict
      {
        passed,
        summary: if passed { "救援成功！已用 --amend 无痕补入 config.txt 并修正提交说明。" } else { "尚未完成 --amend 修正，请查看分项提示。" },
        details,
      }
    },
  }
}

///|
/// 场景八：写到一半被叫去紧急修线上 Bug（git stash / git stash pop 含冲突处理）
pub fn scenario_stash_hotfix() -> Scenario {
  {
    id: "stash-hotfix",
    title: "场景八：写到一半紧急整合线上热修复",
    difficulty: "中级",
    topic: "stash 暂存与热修复",
    estimated_steps: 6,
    background: "你正在 main 上改半成品功能（工作区有未提交的 app.txt 与 draft.txt），突然要求立刻把 hotfix 分支（C3）合进 main，且不能丢掉半成品。",
    goal: "先 git stash 收起半成品，合并 hotfix，再 git stash pop 恢复半成品并解决 app.txt 冲突完成提交。",
    reference_commands: [
      "git stash",
      "git merge hotfix",
      "git stash pop",
      "resolve app.txt both",
      "git add .",
      "git commit -m \"整合热修复并恢复功能开发\"",
    ],
    teaching_points: [
      "半成品不想生成脏提交时，git stash 是最稳妥的临时储物柜。",
      "git stash pop 遇到冲突时会保留 stash 条目；解决冲突后 git add + git commit 即可安全收尾。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["port = 8080", "debug = false"]
      r.commits["C2"] = {
        id: "C2",
        parents: ["C1"],
        message: "线上稳定版 v1.0",
        tree: clone_tree(t2),
      }
      let t3 = clone_tree(t2)
      t3["app.txt"] = ["port = 8080", "hotfix = urgent_patch"]
      r.commits["C3"] = {
        id: "C3",
        parents: ["C2"],
        message: "紧急修复线上超时",
        tree: clone_tree(t3),
      }
      r.next_commit_num = 4
      r.branches["main"] = "C2"
      r.branches["hotfix"] = "C3"
      sync_index_and_worktree(r, t2)
      r.worktree["app.txt"] = ["port = 8080", "feature = wip_draft"]
      r.worktree["draft.txt"] = ["半成品功能代码"]
      r.reflog.push({ commit_id: "C2", action: "commit: 线上稳定版 v1.0" })
      r
    },
    check_goal: fn(repo) {
      let details : Array[String] = []
      let main_cid = match repo.branches.get("main") {
        Some(cid) => cid
        None => ""
      }
      let has_hotfix = main_cid != "" && is_ancestor(repo, "C3", main_cid)
      let (has_draft, clean_ok) = match repo.commits.get(main_cid) {
        Some(c) => (
          c.tree.contains("draft.txt"),
          trees_equal(c.tree, repo.index) && trees_equal(c.tree, repo.worktree),
        )
        None => (false, false)
      }
      let stash_empty = repo.stash.length() == 0
      let no_conflict = repo.merging is None && repo.rebasing is None && !repo.has_unresolved_conflicts()
      details.push(
        if has_hotfix { "[达成] main 已包含紧急热修复 C3" } else { "[未达成] main 尚未整合 hotfix(C3)" },
      )
      details.push(
        if has_draft { "[达成] 半成品 draft.txt 已恢复并安全提交" } else { "[未达成] 半成品 draft.txt 尚未恢复并提交到 main" },
      )
      details.push(
        if no_conflict && clean_ok {
          if stash_empty {
            "[达成] 冲突已解决、工作区干净且 stash 已清空"
          } else {
            "[达成] 冲突已解决且工作区干净（stash@{0} 仍保留，可运行 git stash drop 清理）"
          }
        } else {
          "[未达成] 请完成 stash pop 冲突解决并提交"
        },
      )
      let passed = has_hotfix && has_draft && clean_ok && no_conflict
      {
        passed,
        summary: if passed { "救援成功！已无缝合入热修复并完整救回半成品开发进度。" } else { "尚未完成热修复整合与 stash 恢复，请查看分项提示。" },
        details,
      }
    },
  }
}

///|
/// 场景九：误删本地分支（deleted-branch）
pub fn scenario_deleted_branch() -> Scenario {
  {
    id: "deleted-branch",
    title: "场景九：误删本地分支",
    difficulty: "高级",
    topic: "误删分支找回",
    estimated_steps: 3,
    background: "本地 feature/search 分支包含尚未合并的搜索功能提交 C3、C4，刚才切回 main 时被误执行了 git branch -D feature/search，分支指针已消失。",
    goal: "用 git branch 确认分支丢失，通过 git reflog 定位删除前的提交 C4，再新建分支（如 git branch recover C4）恢复该提交，同时保持 main 不变。",
    reference_commands: ["git branch", "git reflog", "git branch recover C4"],
    teaching_points: [
      "git branch -D 只删除分支指针，提交对象仍完整留在仓库对象库里。",
      "通过 git reflog（或 git fsck）找到删除前最后提交的 ID，再用 git branch <新分支> <提交ID> 即可无损恢复。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["version = 1", "health = ok"]
      let t3 = clone_tree(r.index)
      t3["search.txt"] = ["index = v1"]
      let t4 = clone_tree(r.index)
      t4["search.txt"] = ["index = v1", "fuzzy = true", "rank = bm25"]
      r.commits["C2"] = {
        id: "C2",
        parents: ["C1"],
        message: "main：常规维护提交",
        tree: clone_tree(t2),
      }
      r.commits["C3"] = {
        id: "C3",
        parents: ["C1"],
        message: "feat：搭建全文搜索索引",
        tree: clone_tree(t3),
      }
      r.commits["C4"] = {
        id: "C4",
        parents: ["C3"],
        message: "feat：补齐模糊匹配与排序",
        tree: clone_tree(t4),
      }
      r.branches["main"] = "C2"
      r.head = Attached("main")
      r.next_commit_num = 5
      sync_index_and_worktree(r, t2)
      r.reflog.push({ commit_id: "C3", action: "commit: feat：搭建全文搜索索引" })
      r.reflog.push({ commit_id: "C4", action: "commit: feat：补齐模糊匹配与排序" })
      r.reflog.push({ commit_id: "C2", action: "checkout: moving from feature/search to main" })
      r
    },
    check_goal: fn(repo) {
      let mut recovered_name : String? = None
      for b, cid in repo.branches {
        if b != "main" && cid == "C4" {
          recovered_name = Some(b)
        }
      }
      let recovered_ok = !(recovered_name is None)
      let main_ok = repo.branches.get("main") == Some("C2")
      let no_conflict = !repo.has_unresolved_conflicts() && repo.merging is None && repo.rebasing is None
      let details : Array[String] = []
      details.push(
        match recovered_name {
          Some(b) => "[达成] 已新建恢复分支 " + b + " 并准确指向目标提交 C4"
          None => "[未达成] 尚未创建指向 C4 的非 main 恢复分支（恢复到相邻提交 C3 或 C2 不算完成）"
        },
      )
      details.push(
        if main_ok {
          "[达成] main 分支保持在 C2 未被误改"
        } else {
          "[未达成] main 分支偏离了 C2（请另建分支恢复 C4，不要覆盖 main）"
        },
      )
      details.push(
        if no_conflict {
          "[达成] 仓库无进行中的冲突或变基状态"
        } else {
          "[未达成] 存在未解决的冲突或进行中的合并/变基"
        },
      )
      let passed = recovered_ok && main_ok && no_conflict
      {
        passed,
        summary: if passed { "救援成功！误删分支的最新提交 C4 已通过新分支完整找回。" } else { "尚未把 C4 挂回恢复分支，试试 git branch 与 git reflog。" },
        details,
      }
    },
  }
}

///|
/// 场景十：对象已被 GC 回收（gc-purged，与场景九形成对照：本地不可恢复，需借助远端备份分支）
pub fn scenario_gc_purged() -> Scenario {
  {
    id: "gc-purged",
    title: "场景十：对象已被 GC 回收",
    difficulty: "高级",
    topic: "GC 边界与备份恢复",
    estimated_steps: 3,
    background: "本地分支 feature/billing 早已删除，且（教学模拟规则）reflog 已过期、GC 已将本地不可达提交彻底清理，git reflog 与 git fsck 均已查无此物。幸好远端 origin 上曾保留备份分支 backup/billing。",
    goal: "先用 git fsck / git reflog 确认本地对象已被回收，再通过 git fetch 从远端拉取 backup/billing 备份提交，并新建本地分支（如 git branch recover origin/backup/billing）恢复对账代码。",
    reference_commands: ["git fsck", "git fetch", "git branch recover origin/backup/billing"],
    teaching_points: [
      "与场景九不同：一旦 reflog 过期且 GC 回收完成，本地对象库中不再存在该提交，reflog 和 fsck 都无法凭空恢复（本场景为教学模拟规则，不复刻真实 Git 的 GC 触发时机）。",
      "对抗 GC 不可逆丢失的唯一可靠防线是外部/远端备份：通过 git fetch 拉取远端备份分支并重建本地分支。",
    ],
    init_repo: fn() {
      let r = Repo::new_basic()
      let t2 = clone_tree(r.index)
      t2["app.txt"] = ["version = 1", "mode = stable", "release = 2027.01"]
      r.commits["C2"] = {
        id: "C2",
        parents: ["C1"],
        message: "main：月度维护发版",
        tree: clone_tree(t2),
      }
      r.branches["main"] = "C2"
      r.head = Attached("main")
      r.next_commit_num = 4
      sync_index_and_worktree(r, t2)
      r.reflog.push({ commit_id: "C2", action: "commit: main：月度维护发版（旧 reflog 已过期清理）" })
      // 本地对象库中没有任何 feature/billing 提交（模拟 GC 已回收）；仅远端 origin 留有备份提交 C3
      let t3 = clone_tree(r.commits["C1"].tree)
      t3["billing.txt"] = ["reconcile = v2", "currency = CNY"]
      let c3 : Commit = {
        id: "C3",
        parents: ["C1"],
        message: "backup：支付对账模块最终版",
        tree: clone_tree(t3),
      }
      let rb : Map[String, String] = Map([])
      rb["main"] = "C2"
      rb["backup/billing"] = "C3"
      let tb : Map[String, String] = Map([])
      tb["origin/main"] = "C2"
      let rc : Map[String, Commit] = Map([])
      rc["C3"] = c3
      r.remote = Some({
        remote_branches: rb,
        tracking_branches: tb,
        remote_commits: rc,
      })
      r
    },
    check_goal: fn(repo) {
      let fetched = repo.commits.contains("C3")
      let mut recovered_name : String? = None
      for b, cid in repo.branches {
        if b != "main" && cid == "C3" {
          match repo.commits.get(cid) {
            Some(c) =>
              if c.tree.get("billing.txt") == Some(["reconcile = v2", "currency = CNY"]) {
                recovered_name = Some(b)
              }
            None => ()
          }
        }
      }
      let recovered_ok = !(recovered_name is None)
      let main_ok = repo.branches.get("main") == Some("C2")
      let no_conflict = !repo.has_unresolved_conflicts() && repo.merging is None && repo.rebasing is None
      let details : Array[String] = []
      details.push(
        if fetched {
          "[达成] 已通过 git fetch 从远端拉取备份提交 C3（本地 GC 回收后无法靠 reflog/fsck 找回）"
        } else {
          "[未达成] 本地对象库中不存在目标提交 C3（已被模拟 GC 回收），请先 git fetch 拉取远端备份"
        },
      )
      details.push(
        match recovered_name {
          Some(b) => "[达成] 已新建本地分支 " + b + " 指向远端备份提交 C3（包含 billing.txt）"
          None => "[未达成] 尚未创建指向远端备份提交 C3 的本地恢复分支（如 git branch recover origin/backup/billing）"
        },
      )
      details.push(
        if main_ok {
          "[达成] main 分支保持在 C2 未被误改"
        } else {
          "[未达成] main 分支偏离了 C2（请另建分支恢复备份，不要覆盖 main）"
        },
      )
      let passed = fetched && recovered_ok && main_ok && no_conflict
      {
        passed,
        summary: if passed { "救援成功！已确认本地对象被 GC 回收，并通过远端备份分支完整恢复了对账代码。" } else { "本地 reflog 与 fsck 均已找不到目标提交，请先 git fsck 确认并尝试 git fetch 检查远端备份。" },
        details,
      }
    },
  }
}

///|
/// 返回全部 10 个救援场景
pub fn all_scenarios() -> Array[Scenario] {
  [
    scenario_wrong_branch(),
    scenario_lost_reset(),
    scenario_merge_conflict(),
    scenario_detached_head(),
    scenario_rebase_abort(),
    scenario_push_rejected(),
    scenario_amend_forgot(),
    scenario_stash_hotfix(),
    scenario_deleted_branch(),
    scenario_gc_purged(),
  ]
}
