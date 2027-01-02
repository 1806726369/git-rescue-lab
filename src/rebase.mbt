///|
/// 简化三方文件树合并，支持文件新增、修改、删除与冲突检测
fn apply_three_way(
  base_tree : Map[String, Array[String]],
  ours_tree : Map[String, Array[String]],
  theirs_tree : Map[String, Array[String]],
  theirs_label : String
) -> (Map[String, Array[String]], Map[String, ConflictFile], Array[String]) {
  let all_files : Map[String, Bool] = Map([])
  for k, _ in base_tree {
    all_files[k] = true
  }
  for k, _ in ours_tree {
    all_files[k] = true
  }
  for k, _ in theirs_tree {
    all_files[k] = true
  }
  let merged : Map[String, Array[String]] = Map([])
  let conflicts : Map[String, ConflictFile] = Map([])
  let conflict_names : Array[String] = []
  for path, _ in all_files {
    let base_opt = base_tree.get(path)
    let ours_opt = ours_tree.get(path)
    let theirs_opt = theirs_tree.get(path)
    if ours_opt == theirs_opt {
      match ours_opt {
        Some(l) => merged[path] = clone_lines(l)
        None => ()
      }
    } else if ours_opt == base_opt {
      match theirs_opt {
        Some(l) => merged[path] = clone_lines(l)
        None => ()
      }
    } else if theirs_opt == base_opt {
      match ours_opt {
        Some(l) => merged[path] = clone_lines(l)
        None => ()
      }
    } else {
      let ours_l = match ours_opt {
        Some(l) => l
        None => []
      }
      let theirs_l = match theirs_opt {
        Some(l) => l
        None => []
      }
      merged[path] = format_conflict_lines(ours_l, theirs_l, theirs_label)
      conflicts[path] = {
        path,
        ours: clone_lines(ours_l),
        theirs: clone_lines(theirs_l),
        resolved: false,
      }
      conflict_names.push(path)
    }
  }
  (merged, conflicts, conflict_names)
}

///|
/// 将提交快照同步写入暂存区与工作区
fn sync_index_and_worktree(
  repo : Repo,
  tree : Map[String, Array[String]]
) -> Unit {
  repo.index.clear()
  repo.worktree.clear()
  for k, v in tree {
    repo.index[k] = clone_lines(v)
    repo.worktree[k] = clone_lines(v)
  }
}

///|
/// 收集从 head_cid 回溯到 ancestor_cid（不含）之间的第一父提交链路（按时间正序）
fn collect_commits_to_replay(
  repo : Repo,
  head_cid : String,
  stop_cid : String?
) -> Array[String] {
  let rev : Array[String] = []
  let mut cur = head_cid
  while true {
    match stop_cid {
      Some(s) => if cur == s { break }
      None => ()
    }
    rev.push(cur)
    match repo.commits.get(cur) {
      Some(c) =>
        if c.parents.length() == 0 {
          break
        } else {
          cur = c.parents[0]
        }
      None => break
    }
  }
  let out : Array[String] = []
  let mut idx = rev.length() - 1
  while idx >= 0 {
    out.push(rev[idx])
    idx = idx - 1
  }
  out
}

///|
/// 推进 rebase 待重放队列；若遇冲突则暂停，全部完成则重新附着原分支
fn replay_rebase_queue(
  repo : Repo,
  orig_branch : String?,
  orig_head : String,
  onto : String,
  todo : Array[String],
  events : Array[TraceEvent],
  warnings : Array[String]
) -> CommandResult {
  let mut idx = 0
  let replayed_ids : Array[String] = []
  while idx < todo.length() {
    let pick_id = todo[idx]
    let cur_head = match repo.head_commit_id() {
      Some(id) => id
      None => onto
    }
    let pick_commit = match repo.commits.get(pick_id) {
      Some(c) => c
      None =>
        return fail_result(repo, "错误：待重放提交 " + pick_id + " 不存在。", "状态异常。", [])
    }
    let base_tree : Map[String, Array[String]] = if pick_commit.parents.length() >
      0 {
      match repo.commits.get(pick_commit.parents[0]) {
        Some(pc) => pc.tree
        None => Map([])
      }
    } else {
      Map([])
    }
    let ours_tree : Map[String, Array[String]] = match
      repo.commits.get(cur_head) {
      Some(hc) => hc.tree
      None => Map([])
    }
    let (merged, conflicts, conflict_names) = apply_three_way(
      base_tree,
      ours_tree,
      pick_commit.tree,
      pick_id,
    )
    if conflict_names.length() > 0 {
      let remaining : Array[String] = []
      for j = idx + 1; j < todo.length(); j = j + 1 {
        remaining.push(todo[j])
      }
      repo.worktree.clear()
      for k, v in merged {
        repo.worktree[k] = clone_lines(v)
      }
      repo.rebasing = Some({
        orig_branch,
        orig_head,
        onto,
        todo: remaining,
        current: Some(pick_id),
        conflicts,
      })
      events.push(ConflictRaised(conflict_names))
      let w = warnings
      w.push(
        "提示：可使用 resolve <文件> ours|theirs|both 解决冲突，再执行 git add <文件> 与 git rebase --continue；若想完整回滚请执行 git rebase --abort。",
      )
      return {
        ok: false,
        repo,
        output: "rebase 在重放提交 " + pick_id + " 时发生冲突，已暂停。",
        explanation: "重放提交 " + pick_id + "（" + pick_commit.message + "）与当前基底修改了同一文件，Git 已写入冲突标记并暂停 rebase。",
        warnings: w,
        events,
      }
    }
    let new_id = alloc_commit_id(repo)
    let new_commit : Commit = {
      id: new_id,
      parents: [cur_head],
      message: pick_commit.message,
      tree: clone_tree(merged),
    }
    repo.commits[new_id] = new_commit
    repo.head = Detached(new_id)
    sync_index_and_worktree(repo, merged)
    events.push(CommitCreated(new_id, [cur_head]))
    replayed_ids.push(new_id)
    idx = idx + 1
  }
  let final_head = match repo.head_commit_id() {
    Some(id) => id
    None => onto
  }
  match orig_branch {
    Some(b) => {
      repo.branches[b] = final_head
      repo.head = Attached(b)
      events.push(BranchMoved(b, orig_head, final_head))
    }
    None => {
      repo.head = Detached(final_head)
      events.push(HeadChanged(final_head))
    }
  }
  repo.rebasing = None
  push_reflog(repo, final_head, "rebase (finish): returning to " + final_head)
  let count_str = replayed_ids.length().to_string()
  {
    ok: true,
    repo,
    output: "rebase 成功完成，当前位于 " + final_head + "（新重放 " + count_str + " 个提交）。",
    explanation: "已将原分支上的提交按顺序复制到 " + onto + " 之上生成全新提交编号，并把分支指针移动到最新位置 " + final_head + "。",
    warnings,
    events,
  }
}

///|
/// 执行 git rebase <target>
fn exec_rebase(
  orig_repo : Repo,
  repo : Repo,
  target_expr : String,
  warnings : Array[String],
  events : Array[TraceEvent]
) -> CommandResult {
  if repo.merging is Some(_) || repo.rebasing is Some(_) {
    return fail_result(
      orig_repo,
      "错误：当前已有进行中的合并或 rebase。",
      "请先完成当前冲突处理，或使用 --abort 安全退出。",
      [],
    )
  }
  if has_uncommitted_changes(repo) {
    return fail_result(
      orig_repo,
      "错误：工作区或暂存区存在未提交改动，无法开始 rebase。",
      "请先 git commit 提交本地改动，或用 git reset --hard 清理后再执行 rebase。",
      [],
    )
  }
  let head_cid = match repo.head_commit_id() {
    Some(id) => id
    None => return fail_result(orig_repo, "错误：HEAD 无效。", "仓库状态异常。", [])
  }
  let onto_cid = match resolve_ref(repo, target_expr) {
    Some(id) => id
    None =>
      return fail_result(
        orig_repo,
        "错误：找不到目标基底 " + target_expr + "。",
        "请检查分支名或提交编号是否正确。",
        [],
      )
  }
  if is_ancestor(repo, onto_cid, head_cid) {
    return {
      ok: true,
      repo,
      output: "当前分支已包含 " + target_expr + "（Current branch is up to date）。",
      explanation: "目标基底已经在当前分支历史中，无需重放提交。",
      warnings: [],
      events,
    }
  }
  if is_ancestor(repo, head_cid, onto_cid) {
    match repo.head {
      Attached(b) => {
        repo.branches[b] = onto_cid
        events.push(BranchMoved(b, head_cid, onto_cid))
      }
      Detached(_) => {
        repo.head = Detached(onto_cid)
        events.push(HeadChanged(onto_cid))
      }
    }
    match repo.commits.get(onto_cid) {
      Some(c) => sync_index_and_worktree(repo, c.tree)
      None => ()
    }
    push_reflog(repo, onto_cid, "rebase (fast-forward): moving to " + onto_cid)
    return {
      ok: true,
      repo,
      output: "快进变基完成，分支指针直接前进到 " + onto_cid + "。",
      explanation: "当前分支没有分叉提交，直接将分支指针移动到了 " + onto_cid + "。",
      warnings: [],
      events,
    }
  }
  let lca = find_lca(repo, head_cid, onto_cid)
  let todo = collect_commits_to_replay(repo, head_cid, lca)
  let orig_branch = repo.current_branch()
  repo.head = Detached(onto_cid)
  match repo.commits.get(onto_cid) {
    Some(c) => sync_index_and_worktree(repo, c.tree)
    None => ()
  }
  replay_rebase_queue(repo, orig_branch, head_cid, onto_cid, todo, events, warnings)
}

///|
/// 执行 git rebase --continue
fn exec_rebase_continue(
  orig_repo : Repo,
  repo : Repo,
  warnings : Array[String],
  events : Array[TraceEvent]
) -> CommandResult {
  match repo.rebasing {
    None =>
      fail_result(
        orig_repo,
        "错误：当前没有暂停中的 rebase。",
        "只有在 rebase 冲突暂停并解决冲突后才需要执行 git rebase --continue。",
        [],
      )
    Some(rb) => {
      if repo.has_unresolved_conflicts() {
        return fail_result(
          orig_repo,
          "错误：仍有未解决的 rebase 冲突，无法继续。",
          "请先用 resolve <文件> ours|theirs|both 解决冲突，再执行 git add <文件>，然后 git rebase --continue。",
          [],
        )
      }
      if !trees_equal(repo.index, repo.worktree) {
        return fail_result(
          orig_repo,
          "错误：冲突文件已编辑，但尚未加入暂存区。",
          "请先执行 git add <文件名>（或 git add .）标记冲突已解决，再运行 git rebase --continue。",
          [],
        )
      }
      let cur_head = match repo.head_commit_id() {
        Some(id) => id
        None => rb.onto
      }
      let msg = match rb.current {
        Some(cid) =>
          match repo.commits.get(cid) {
            Some(c) => c.message
            None => "rebased commit"
          }
        None => "rebased commit"
      }
      let new_id = alloc_commit_id(repo)
      let new_commit : Commit = {
        id: new_id,
        parents: [cur_head],
        message: msg,
        tree: clone_tree(repo.index),
      }
      repo.commits[new_id] = new_commit
      repo.head = Detached(new_id)
      sync_index_and_worktree(repo, repo.index)
      events.push(CommitCreated(new_id, [cur_head]))
      replay_rebase_queue(
        repo,
        rb.orig_branch,
        rb.orig_head,
        rb.onto,
        rb.todo,
        events,
        warnings,
      )
    }
  }
}

///|
/// 根据 mainline（-m <n>，从 1 起）解析提交的基线父提交树；对 merge commit 未指定 -m 或越界时返回中文错误
fn resolve_mainline_parent_tree(
  repo : Repo,
  commit : Commit,
  mainline : Int?,
  cmd_name : String
) -> (Map[String, Array[String]]?, String?) {
  let pcount = commit.parents.length()
  if pcount > 1 {
    match mainline {
      None =>
        (
          None,
          Some(
            "错误：" +
            commit.id +
            " 是一个合并提交（有 " +
            pcount.to_string() +
            " 个父提交：" +
            commit.parents[0] +
            "、" +
            commit.parents[1] +
            "），无法自动判断差异基线，必须使用 -m 指定主线父提交（mainline）。用法：git " +
            cmd_name +
            " -m 1 " +
            commit.id +
            "（1 表示第 1 个父提交 " +
            commit.parents[0] +
            "，2 表示第 2 个父提交 " +
            commit.parents[1] +
            "）。",
          ),
        )
      Some(m) =>
        if m < 1 || m > pcount {
          (
            None,
            Some(
              "错误：-m " +
              m.to_string() +
              " 超出父提交范围，合并提交 " +
              commit.id +
              " 共有 " +
              pcount.to_string() +
              " 个父提交（有效范围 1.." +
              pcount.to_string() +
              "）。",
            ),
          )
        } else {
          let pid = commit.parents[m - 1]
          match repo.commits.get(pid) {
            Some(pc) => (Some(pc.tree), None)
            None => (Some(Map([])), None)
          }
        }
    }
  } else if pcount == 1 {
    match mainline {
      None | Some(1) =>
        match repo.commits.get(commit.parents[0]) {
          Some(pc) => (Some(pc.tree), None)
          None => (Some(Map([])), None)
        }
      Some(m) =>
        (
          None,
          Some(
            "错误：-m " +
            m.to_string() +
            " 超出范围，普通单父提交 " +
            commit.id +
            " 只有 1 个父提交（可省略 -m 或使用 -m 1）。",
          ),
        )
    }
  } else {
    match mainline {
      None => (Some(Map([])), None)
      Some(m) =>
        (
          None,
          Some(
            "错误：根提交 " +
            commit.id +
            " 没有父提交，不能指定 -m " +
            m.to_string() +
            "。",
          ),
        )
    }
  }
}

///|
/// 执行 git cherry-pick [-m <n>] <commit>
fn exec_cherry_pick(
  orig_repo : Repo,
  repo : Repo,
  target_expr : String,
  mainline : Int?,
  warnings : Array[String],
  events : Array[TraceEvent]
) -> CommandResult {
  if repo.merging is Some(_) || repo.rebasing is Some(_) {
    return fail_result(
      orig_repo,
      "错误：当前处于合并或 rebase 进行中，不能执行 cherry-pick。",
      "请先处理当前冲突或使用 --abort 退出。",
      [],
    )
  }
  let head_cid = match repo.head_commit_id() {
    Some(id) => id
    None => return fail_result(orig_repo, "错误：HEAD 无效。", "仓库状态异常。", [])
  }
  let pick_cid = match resolve_ref(repo, target_expr) {
    Some(id) => id
    None =>
      return fail_result(
        orig_repo,
        "错误：找不到提交 " + target_expr + "。",
        "请通过 git log 或 git reflog 确认提交编号。",
        [],
      )
  }
  let pick_commit = match repo.commits.get(pick_cid) {
    Some(c) => c
    None => return fail_result(orig_repo, "错误：目标提交不存在。", "仓库状态异常。", [])
  }
  let (base_opt, ml_err) = resolve_mainline_parent_tree(
    repo,
    pick_commit,
    mainline,
    "cherry-pick",
  )
  let base_tree : Map[String, Array[String]] = match (base_opt, ml_err) {
    (Some(t), None) => t
    (_, Some(msg)) =>
      return fail_result(
        orig_repo,
        msg,
        "merge commit 有多个父提交，必须用 -m 1 或 -m 2 明确以哪条主线为基线计算改动；仓库状态未发生变化。",
        [],
      )
    _ => Map([])
  }
  let ours_tree : Map[String, Array[String]] = match
    repo.commits.get(head_cid) {
    Some(hc) => hc.tree
    None => Map([])
  }
  let (merged, _, conflict_names) = apply_three_way(
    base_tree,
    ours_tree,
    pick_commit.tree,
    pick_cid,
  )
  if conflict_names.length() > 0 {
    return fail_result(
      orig_repo,
      "cherry-pick 冲突：无法自动应用提交 " + pick_cid + " 的改动。",
      "目标提交与当前分支修改了同一文件，已保持仓库原状未产生半成品提交。",
      [],
    )
  }
  let new_id = alloc_commit_id(repo)
  let new_commit : Commit = {
    id: new_id,
    parents: [head_cid],
    message: pick_commit.message,
    tree: clone_tree(merged),
  }
  repo.commits[new_id] = new_commit
  sync_index_and_worktree(repo, merged)
  match repo.head {
    Attached(b) => {
      repo.branches[b] = new_id
      events.push(BranchMoved(b, head_cid, new_id))
    }
    Detached(_) => {
      repo.head = Detached(new_id)
      events.push(HeadChanged(new_id))
    }
  }
  events.push(CommitCreated(new_id, [head_cid]))
  push_reflog(repo, new_id, "cherry-pick: " + pick_commit.message)
  {
    ok: true,
    repo,
    output: "cherry-pick 成功：已将 " + pick_cid + " 复制为新提交 " + new_id + "。",
    explanation: "cherry-pick 把提交 " + pick_cid + " 的改动复制到了当前分支顶部，生成新提交 " + new_id + "，原提交和原分支保持不变。",
    warnings,
    events,
  }
}

///|
/// 执行 git revert [-m <n>] <commit>（生成反向提交，不改写已有历史）
fn exec_revert(
  orig_repo : Repo,
  repo : Repo,
  target_expr : String,
  mainline : Int?,
  warnings : Array[String],
  events : Array[TraceEvent]
) -> CommandResult {
  if repo.merging is Some(_) || repo.rebasing is Some(_) {
    return fail_result(
      orig_repo,
      "错误：当前处于合并或 rebase 进行中，不能执行 revert。",
      "请先处理当前冲突或使用 --abort 退出。",
      [],
    )
  }
  let head_cid = match repo.head_commit_id() {
    Some(id) => id
    None => return fail_result(orig_repo, "错误：HEAD 无效。", "仓库状态异常。", [])
  }
  let rev_cid = match resolve_ref(repo, target_expr) {
    Some(id) => id
    None =>
      return fail_result(
        orig_repo,
        "错误：找不到提交 " + target_expr + "。",
        "请通过 git log 确认要撤销的提交编号。",
        [],
      )
  }
  let rev_commit = match repo.commits.get(rev_cid) {
    Some(c) => c
    None => return fail_result(orig_repo, "错误：目标提交不存在。", "仓库状态异常。", [])
  }
  let (parent_opt, ml_err) = resolve_mainline_parent_tree(
    repo,
    rev_commit,
    mainline,
    "revert",
  )
  let parent_tree : Map[String, Array[String]] = match (parent_opt, ml_err) {
    (Some(t), None) => t
    (_, Some(msg)) =>
      return fail_result(
        orig_repo,
        msg,
        "回退 merge commit 时需要用 -m 1 或 -m 2 指定保留哪一侧主线；仓库状态未发生变化。",
        [],
      )
    _ => Map([])
  }
  let ours_tree : Map[String, Array[String]] = match
    repo.commits.get(head_cid) {
    Some(hc) => hc.tree
    None => Map([])
  }
  // 反向应用：以 rev_commit.tree 为基准，目标变为 parent_tree
  let (merged, _, conflict_names) = apply_three_way(
    rev_commit.tree,
    ours_tree,
    parent_tree,
    "revert-" + rev_cid,
  )
  if conflict_names.length() > 0 {
    return fail_result(
      orig_repo,
      "revert 冲突：后续提交已修改了 " + rev_cid + " 触及的文件，无法自动反向撤销。",
      "历史未被改动；若需撤销历史更早的提交，请先确认后续依赖改动。",
      [],
    )
  }
  let new_id = alloc_commit_id(repo)
  let msg = "Revert \"" + rev_commit.message + "\""
  let new_commit : Commit = {
    id: new_id,
    parents: [head_cid],
    message: msg,
    tree: clone_tree(merged),
  }
  repo.commits[new_id] = new_commit
  sync_index_and_worktree(repo, merged)
  match repo.head {
    Attached(b) => {
      repo.branches[b] = new_id
      events.push(BranchMoved(b, head_cid, new_id))
    }
    Detached(_) => {
      repo.head = Detached(new_id)
      events.push(HeadChanged(new_id))
    }
  }
  events.push(CommitCreated(new_id, [head_cid]))
  push_reflog(repo, new_id, "revert: " + rev_commit.message)
  {
    ok: true,
    repo,
    output: "revert 成功：已创建反向提交 " + new_id + "（" + msg + "）。",
    explanation: "git revert 没有删除或改写旧提交 " + rev_cid + "，而是追加了一个反向抵消改动的新提交 " + new_id + "，非常适合公共分支上的安全回退。",
    warnings,
    events,
  }
}
