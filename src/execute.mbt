///|
/// 判断 ancestor 是否是 target 的祖先提交（包含相等）
pub fn is_ancestor(repo : Repo, ancestor : String, target : String) -> Bool {
  if ancestor == target {
    return true
  }
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [target]
  let mut idx = 0
  while idx < queue.length() {
    let cur = queue[idx]
    idx = idx + 1
    if cur == ancestor {
      return true
    }
    if visited.contains(cur) {
      continue
    }
    visited[cur] = true
    match repo.commits.get(cur) {
      None => ()
      Some(c) =>
        for p in c.parents {
          if !visited.contains(p) {
            queue.push(p)
          }
        }
    }
  }
  false
}

///|
/// 寻找两个提交的最近公共祖先（简单 BFS）
fn find_lca(repo : Repo, a : String, b : String) -> String? {
  let ancestors_a : Map[String, Bool] = Map([])
  let qa : Array[String] = [a]
  let mut ia = 0
  while ia < qa.length() {
    let cur = qa[ia]
    ia = ia + 1
    if ancestors_a.contains(cur) {
      continue
    }
    ancestors_a[cur] = true
    match repo.commits.get(cur) {
      Some(c) =>
        for p in c.parents {
          qa.push(p)
        }
      None => ()
    }
  }
  let visited_b : Map[String, Bool] = Map([])
  let qb : Array[String] = [b]
  let mut ib = 0
  while ib < qb.length() {
    let cur = qb[ib]
    ib = ib + 1
    if ancestors_a.contains(cur) {
      return Some(cur)
    }
    if visited_b.contains(cur) {
      continue
    }
    visited_b[cur] = true
    match repo.commits.get(cur) {
      Some(c) =>
        for p in c.parents {
          qb.push(p)
        }
      None => ()
    }
  }
  None
}

///|
/// 为仓库分配下一个提交编号
fn alloc_commit_id(repo : Repo) -> String {
  let id = "C" + repo.next_commit_num.to_string()
  repo.next_commit_num = repo.next_commit_num + 1
  id
}

///|
/// 记录 HEAD 移动日志
fn push_reflog(repo : Repo, cid : String, action : String) -> Unit {
  repo.reflog.push({ commit_id: cid, action })
}

///|
/// 生成带冲突标记的虚拟文件内容
fn format_conflict_lines(
  ours : Array[String],
  theirs : Array[String],
  branch : String
) -> Array[String] {
  let out : Array[String] = ["<<<<<<< HEAD"]
  for l in ours {
    out.push(l)
  }
  out.push("=======")
  for l in theirs {
    out.push(l)
  }
  out.push(">>>>>>> " + branch)
  out
}

///|
/// 按用户选择生成解决冲突后的文件内容
fn pick_resolved_lines(
  cf : ConflictFile,
  choice : ResolveChoice
) -> Array[String] {
  match choice {
    Ours => clone_lines(cf.ours)
    Theirs => clone_lines(cf.theirs)
    Both => {
      let both = clone_lines(cf.ours)
      for l in cf.theirs {
        both.push(l)
      }
      both
    }
  }
}

///|
/// 检查文件内容是否仍包含未清理的冲突标记
fn has_conflict_markers(lines : Array[String]) -> Bool {
  for line in lines {
    if line.contains("<<<<<<<") || line == "=======" || line.contains(">>>>>>>") {
      return true
    }
  }
  false
}

///|
/// 在 git add 时自动标记不含冲突标记的冲突文件为已解决（对齐真实 Git 语义）
fn mark_conflict_resolved_on_add(
  repo : Repo,
  path : String,
  lines : Array[String],
  events : Array[TraceEvent]
) -> Unit {
  if has_conflict_markers(lines) {
    return
  }
  match repo.merging {
    Some(m) =>
      match m.conflicts.get(path) {
        Some(cf) =>
          if !cf.resolved {
            m.conflicts[path] = {
              path: cf.path,
              ours: cf.ours,
              theirs: cf.theirs,
              resolved: true,
            }
            events.push(ConflictResolved(path))
          }
        None => ()
      }
    None => ()
  }
  match repo.rebasing {
    Some(rb) =>
      match rb.conflicts.get(path) {
        Some(cf) =>
          if !cf.resolved {
            rb.conflicts[path] = {
              path: cf.path,
              ours: cf.ours,
              theirs: cf.theirs,
              resolved: true,
            }
            events.push(ConflictResolved(path))
          }
        None => ()
      }
    None => ()
  }
  match repo.stash_conflicts.get(path) {
    Some(cf) =>
      if !cf.resolved {
        repo.stash_conflicts[path] = {
          path: cf.path,
          ours: cf.ours,
          theirs: cf.theirs,
          resolved: true,
        }
        events.push(ConflictResolved(path))
      }
    None => ()
  }
}

///|
/// 获取当前 HEAD 提交的文件树
fn current_head_tree(repo : Repo) -> Map[String, Array[String]] {
  match repo.head_commit_id() {
    Some(cid) =>
      match repo.commits.get(cid) {
        Some(c) => c.tree
        None => Map([])
      }
    None => Map([])
  }
}

///|
/// 检查切换目标提交是否会覆盖工作区/暂存区中未提交的本地修改
fn find_dirty_overwrite(
  repo : Repo,
  target_tree : Map[String, Array[String]]
) -> String? {
  let head_tree = current_head_tree(repo)
  let checked : Map[String, Bool] = Map([])
  for k, _ in repo.worktree {
    checked[k] = true
  }
  for k, _ in repo.index {
    checked[k] = true
  }
  for k, _ in head_tree {
    checked[k] = true
  }
  for k, _ in checked {
    let h = head_tree.get(k)
    let w = repo.worktree.get(k)
    let ix = repo.index.get(k)
    let is_dirty = w != h || ix != h
    if is_dirty && target_tree.get(k) != h {
      return Some(k)
    }
  }
  None
}

///|
/// 切换提交时更新未修改文件，同时保留不冲突的本地未提交改动
fn checkout_tree_preserving_dirty(
  repo : Repo,
  head_tree : Map[String, Array[String]],
  target_tree : Map[String, Array[String]]
) -> Unit {
  let dirty_wt : Map[String, Array[String]] = Map([])
  let dirty_idx : Map[String, Array[String]] = Map([])
  let dirty_wt_keys : Map[String, Bool] = Map([])
  let dirty_idx_keys : Map[String, Bool] = Map([])
  for k, v in repo.worktree {
    if Some(v) != head_tree.get(k) {
      dirty_wt[k] = clone_lines(v)
      dirty_wt_keys[k] = true
    }
  }
  for k, v in repo.index {
    if Some(v) != head_tree.get(k) {
      dirty_idx[k] = clone_lines(v)
      dirty_idx_keys[k] = true
    }
  }
  sync_index_and_worktree(repo, target_tree)
  for k, _ in dirty_wt_keys {
    match dirty_wt.get(k) {
      Some(v) => repo.worktree[k] = clone_lines(v)
      None => ()
    }
  }
  for k, _ in dirty_idx_keys {
    match dirty_idx.get(k) {
      Some(v) => repo.index[k] = clone_lines(v)
      None => ()
    }
  }
}

///|
/// 判断工作区或暂存区是否存在未提交改动
fn has_uncommitted_changes(repo : Repo) -> Bool {
  let head_tree = current_head_tree(repo)
  !trees_equal(head_tree, repo.worktree) || !trees_equal(head_tree, repo.index)
}

///|
/// 纯状态机入口：接收当前 Repo 与命令文本，返回全新 Repo 与中文诊断
pub fn execute(orig_repo : Repo, command_text : String) -> CommandResult {
  let cmd = parse_command(command_text)
  match cmd {
    ParseError(msg) =>
      return fail_result(orig_repo, "语法提示：" + msg, "命令未执行，仓库状态没有变化。", [])
    Unsupported(name, reason) =>
      return fail_result(orig_repo, "不支持的命令：" + name, reason, [])
    _ => ()
  }
  let repo = orig_repo.clone()
  let warnings = collect_warnings(repo, cmd)
  let events : Array[TraceEvent] = []
  match cmd {
    LabEdit(path, content) => {
      repo.worktree[path] = [content]
      {
        ok: true,
        repo,
        output: "已修改工作区文件 " + path + "。",
        explanation: "工作区文件 " + path + " 的内容已更新，但尚未加入暂存区（可运行 git status 查看或 git add 暂存）。",
        warnings,
        events,
      }
    }
    LabResolve(path, choice) => {
      match repo.merging {
        Some(m) =>
          match m.conflicts.get(path) {
            Some(cf) => {
              repo.worktree[path] = pick_resolved_lines(cf, choice)
              m.conflicts[path] = {
                path: cf.path,
                ours: cf.ours,
                theirs: cf.theirs,
                resolved: true,
              }
              events.push(ConflictResolved(path))
              return {
                ok: true,
                repo,
                output: "已解决 " + path + " 的合并冲突标记。",
                explanation: "冲突文件 " + path + " 已按所选方案写入工作区。接下来请执行 git add " + path + " 将解决结果加入暂存区，再执行 git commit 完成合并。",
                warnings,
                events,
              }
            }
            None =>
              return fail_result(
                orig_repo,
                "文件 " + path + " 没有冲突。",
                "请先用 git status 查看存在冲突的文件名。",
                [],
              )
          }
        None => ()
      }
      match repo.rebasing {
        Some(rb) =>
          match rb.conflicts.get(path) {
            Some(cf) => {
              repo.worktree[path] = pick_resolved_lines(cf, choice)
              rb.conflicts[path] = {
                path: cf.path,
                ours: cf.ours,
                theirs: cf.theirs,
                resolved: true,
              }
              events.push(ConflictResolved(path))
              return {
                ok: true,
                repo,
                output: "已解决 " + path + " 的 rebase 冲突标记。",
                explanation: "冲突文件 " + path + " 已写入工作区。接下来请执行 git add " + path + "，再执行 git rebase --continue 继续重放。",
                warnings,
                events,
              }
            }
            None =>
              return fail_result(
                orig_repo,
                "文件 " + path + " 没有冲突。",
                "请先用 git status 查看存在冲突的文件名。",
                [],
              )
          }
        None =>
          match repo.stash_conflicts.get(path) {
            Some(cf) => {
              repo.worktree[path] = pick_resolved_lines(cf, choice)
              repo.stash_conflicts[path] = {
                path: cf.path,
                ours: cf.ours,
                theirs: cf.theirs,
                resolved: true,
              }
              events.push(ConflictResolved(path))
              {
                ok: true,
                repo,
                output: "已解决 " + path + " 的 stash pop 冲突标记。",
                explanation: "冲突文件 " + path + " 已写入工作区。接下来请执行 git add " + path + " 与 git commit 完成保存。",
                warnings,
                events,
              }
            }
            None =>
              fail_result(
                orig_repo,
                "当前没有进行中的合并、rebase 或 stash 冲突。",
                "只有在发生冲突暂停时才需要使用 resolve 命令。",
                [],
              )
          }
      }
    }
    GitAdd(target) => {
      if target == "." {
        for k, v in repo.worktree {
          repo.index[k] = clone_lines(v)
          mark_conflict_resolved_on_add(repo, k, v, events)
        }
        {
          ok: true,
          repo,
          output: "已将工作区所有文件加入暂存区。",
          explanation: "暂存区（index）已同步当前工作区的全部快照（无冲突标记的冲突文件已自动标记为已解决），现在可以用 git commit 或 git rebase --continue。",
          warnings,
          events,
        }
      } else {
        match repo.worktree.get(target) {
          None =>
            fail_result(
              orig_repo,
              "错误：工作区中不存在文件 " + target + "。",
              "请先运行 git status 确认文件名。",
              [],
            )
          Some(lines) => {
            repo.index[target] = clone_lines(lines)
            mark_conflict_resolved_on_add(repo, target, lines, events)
            {
              ok: true,
              repo,
              output: "已暂存文件 " + target + "。",
              explanation: "文件 " + target + " 的最新内容已写入暂存区，下次提交或继续 rebase 会包含本次修改。",
              warnings,
              events,
            }
          }
        }
      }
    }
    GitCommit(msg) => {
      if repo.has_unresolved_conflicts() {
        return fail_result(
          orig_repo,
          "错误：仍有未解决的合并冲突，无法提交。",
          "请先解决冲突文件（CLI 用 resolve，网页版在文件面板编辑），再 git add 后提交，或用 git merge --abort 退出合并。",
          [],
        )
      }
      let head_cid = match repo.head_commit_id() {
        Some(id) => id
        None =>
          return fail_result(orig_repo, "错误：HEAD 指向无效。", "仓库状态异常。", [])
      }
      let parents : Array[String] = [head_cid]
      if repo.stash_conflicts.length() > 0 {
        for path, _ in repo.stash_conflicts {
          if repo.index.get(path) != repo.worktree.get(path) {
            return fail_result(
              orig_repo,
              "错误：stash 冲突文件 " + path + " 尚未加入暂存区，无法提交。",
              "请先执行 git add " + path + "（或 git add .），再运行 git commit。",
              [],
            )
          }
        }
        repo.stash_conflicts.clear()
      }
      let mut is_merge_commit = false
      match repo.merging {
        Some(m) => {
          for path, _ in m.conflicts {
            if repo.index.get(path) != repo.worktree.get(path) {
              return fail_result(
                orig_repo,
                "错误：冲突文件 " + path + " 尚未加入暂存区，无法完成合并提交。",
                "resolve 只修改了工作区，请先执行 git add " + path + "（或 git add .）将其加入暂存区，再运行 git commit。",
                [],
              )
            }
          }
          parents.push(m.merge_head)
          is_merge_commit = true
          repo.merging = None
        }
        None =>
          match repo.commits.get(head_cid) {
            Some(hc) =>
              if trees_equal(hc.tree, repo.index) {
                return fail_result(
                  orig_repo,
                  "没有需要提交的暂存改动（working tree / index clean）。",
                  "暂存区内容和当前提交完全一致。若修改了工作区文件，请先执行 git add。",
                  [],
                )
              }
            None => ()
          }
      }
      let new_id = alloc_commit_id(repo)
      let new_commit : Commit = {
        id: new_id,
        parents,
        message: msg,
        tree: clone_tree(repo.index),
      }
      repo.commits[new_id] = new_commit
      match repo.head {
        Attached(branch) => {
          repo.branches[branch] = new_id
          events.push(BranchMoved(branch, head_cid, new_id))
        }
        Detached(_) => {
          repo.head = Detached(new_id)
          events.push(HeadChanged(new_id))
        }
      }
      events.push(CommitCreated(new_id, parents))
      push_reflog(repo, new_id, "commit: " + msg)
      let expl = if is_merge_commit {
        "创建了合并提交 " + new_id + "（包含两个父提交），合并流程已结束。"
      } else {
        match repo.head {
          Attached(b) =>
            "基于暂存区创建了新提交 " + new_id + "，并将分支 " + b + " 指针向前移动到 " + new_id + "。"
          Detached(_) =>
            "在游离 HEAD 状态下创建了新提交 " + new_id + "，HEAD 指向了 " + new_id + "。"
        }
      }
      {
        ok: true,
        repo,
        output: "[" + new_id + "] " + msg,
        explanation: expl,
        warnings,
        events,
      }
    }
    GitCommitAmend(msg_opt) => {
      if repo.merging is Some(_) || repo.rebasing is Some(_) || repo.has_unresolved_conflicts() {
        return fail_result(
          orig_repo,
          "错误：当前存在未解决的冲突或进行中的合并/变基，不能执行 --amend。",
          "请先解决冲突完成当前流程，再修改提交。",
          [],
        )
      }
      let head_cid = match repo.head_commit_id() {
        Some(id) => id
        None => return fail_result(orig_repo, "错误：HEAD 指向无效。", "仓库状态异常。", [])
      }
      let head_commit = match repo.commits.get(head_cid) {
        Some(c) => c
        None => return fail_result(orig_repo, "错误：当前提交不存在。", "仓库状态异常。", [])
      }
      let new_msg = match msg_opt {
        Some(m) => m
        None => head_commit.message
      }
      if msg_opt is None && trees_equal(head_commit.tree, repo.index) {
        return fail_result(
          orig_repo,
          "没有新的暂存改动，也未提供新的提交信息，无需执行 --amend。",
          "如需补加漏掉的文件请先 git add <文件>；如需修改提交说明请加上 -m \"新说明\"。",
          [],
        )
      }
      let new_id = alloc_commit_id(repo)
      let new_parents = clone_lines(head_commit.parents)
      let amended : Commit = {
        id: new_id,
        parents: new_parents,
        message: new_msg,
        tree: clone_tree(repo.index),
      }
      repo.commits[new_id] = amended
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
      events.push(CommitCreated(new_id, new_parents))
      push_reflog(repo, new_id, "commit (amend): " + new_msg)
      {
        ok: true,
        repo,
        output: "[" + new_id + " (amended)] " + new_msg,
        explanation: "已用新提交 " + new_id + " 替代原提交 " + head_cid + "；旧提交 " + head_cid + " 已移入平行宇宙，仍可通过 reflog 查看。",
        warnings,
        events,
      }
    }
    GitStashPush(msg_opt) => {
      if repo.merging is Some(_) || repo.rebasing is Some(_) || repo.stash_conflicts.length() > 0 {
        return fail_result(
          orig_repo,
          "错误：当前存在冲突状态，无法执行 git stash。",
          "请先解决或中止当前冲突。",
          [],
        )
      }
      if !has_uncommitted_changes(repo) {
        return fail_result(
          orig_repo,
          "工作区和暂存区均干净，没有需要 stash 暂存的改动。",
          "只有存在未提交的本地修改时才需要使用 git stash。",
          [],
        )
      }
      let head_cid = match repo.head_commit_id() {
        Some(id) => id
        None => "C1"
      }
      let head_tree = current_head_tree(repo)
      let label = match msg_opt {
        Some(m) => m
        None => "WIP on " + head_cid
      }
      repo.stash.push({
        base_commit: head_cid,
        base_tree: clone_tree(head_tree),
        worktree: clone_tree(repo.worktree),
        index: clone_tree(repo.index),
        message: label,
      })
      sync_index_and_worktree(repo, head_tree)
      {
        ok: true,
        repo,
        output: "已将工作区与暂存区改动存入 stash@{0}（" + label + "），工作区已恢复干净。",
        explanation: "半成品改动已安全收进临时储物柜（stash 栈），现在可以放心切换分支、合并热修复或拉取代码，稍后用 git stash pop 取出。",
        warnings,
        events,
      }
    }
    GitStashList => {
      if repo.stash.length() == 0 {
        return {
          ok: true,
          repo,
          output: "当前 stash 栈为空。",
          explanation: "没有暂存的半成品记录。",
          warnings,
          events,
        }
      }
      let buf = StringBuilder()
      let mut idx = repo.stash.length() - 1
      let mut step = 0
      while idx >= 0 {
        let s = repo.stash[idx]
        buf.write_string("stash@{" + step.to_string() + "}: " + s.message + " (基于 " + s.base_commit + ")\n")
        idx = idx - 1
        step = step + 1
      }
      {
        ok: true,
        repo,
        output: buf.to_string(),
        explanation: "列出了当前储物柜（stash 栈）中保存的全部半成品记录，stash@{0} 为最新一条。",
        warnings,
        events,
      }
    }
    GitStashApply | GitStashPop => {
      let is_pop = match cmd {
        GitStashPop => true
        _ => false
      }
      let cmd_label = if is_pop { "git stash pop" } else { "git stash apply" }
      if repo.merging is Some(_) || repo.rebasing is Some(_) || repo.stash_conflicts.length() > 0 {
        return fail_result(
          orig_repo,
          "错误：当前已有未解决的冲突，无法执行 " + cmd_label + "。",
          "请先解决冲突并提交，再恢复 stash。",
          [],
        )
      }
      if repo.stash.length() == 0 {
        return fail_result(
          orig_repo,
          "错误：stash 栈为空，没有可恢复的暂存改动。",
          "可先运行 git stash list 确认栈状态。",
          [],
        )
      }
      if has_uncommitted_changes(repo) {
        return fail_result(
          orig_repo,
          "错误：当前工作区或暂存区有未提交改动，无法执行 " + cmd_label + "。",
          "请先提交或清理当前改动后再取出 stash。",
          [],
        )
      }
      let top_idx = repo.stash.length() - 1
      let entry = repo.stash[top_idx]
      let cur_tree = current_head_tree(repo)
      let (merged, conflicts, conflict_names) = apply_three_way(
        entry.base_tree,
        cur_tree,
        entry.worktree,
        "stash@{0}",
      )
      if conflict_names.length() > 0 {
        repo.worktree.clear()
        for k, v in merged {
          repo.worktree[k] = clone_lines(v)
        }
        repo.stash_conflicts.clear()
        for k, cf in conflicts {
          repo.stash_conflicts[k] = cf
        }
        events.push(ConflictRaised(conflict_names))
        return {
          ok: false,
          repo,
          output: cmd_label + " 发生冲突：stash 中的改动与当前代码修改了同一文件（stash@{0} 已保留以防丢失）。",
          explanation: "请使用 resolve <文件> ours|theirs|both（或手动 edit）解决冲突，再执行 git add 与 git commit 完成保存；收尾后可用 git stash drop 手动清理 stash@{0}。",
          warnings: [
            "提示：发生冲突时 Git 会保留 stash@{0}（与真实 Git 一致），解决冲突并提交后请按需执行 git stash drop 清理栈顶条目。",
          ],
          events,
        }
      }
      if is_pop {
        let _ = repo.stash.pop()
      }
      repo.worktree.clear()
      for k, v in merged {
        repo.worktree[k] = clone_lines(v)
      }
      if trees_equal(entry.base_tree, cur_tree) {
        repo.index.clear()
        for k, v in entry.index {
          repo.index[k] = clone_lines(v)
        }
      }
      if is_pop {
        {
          ok: true,
          repo,
          output: "已弹出并恢复 stash@{0}（" + entry.message + "）。",
          explanation: "git stash pop 已将暂存的改动合并回当前工作区，并从 stash 栈中移除了该条目。",
          warnings,
          events,
        }
      } else {
        {
          ok: true,
          repo,
          output: "已应用 stash@{0}（" + entry.message + "），条目仍保留在 stash 栈中。",
          explanation: "git stash apply 会把改动应用到当前工作区但不删除条目（便于在多个分支复用）；不再需要时可用 git stash drop 清理。",
          warnings,
          events,
        }
      }
    }
    GitStashDrop(idx_opt) => {
      if repo.stash.length() == 0 {
        return fail_result(
          orig_repo,
          "错误：stash 栈为空，没有可删除的暂存条目。",
          "可先运行 git stash list 确认栈状态。",
          [],
        )
      }
      let n = match idx_opt {
        Some(v) => v
        None => 0
      }
      let total = repo.stash.length()
      if n < 0 || n >= total {
        return fail_result(
          orig_repo,
          "错误：找不到 stash@{" + n.to_string() + "}（当前共有 " + total.to_string() + " 条暂存记录）。",
          "请先运行 git stash list 查看有效编号。",
          [],
        )
      }
      let target_pos = total - 1 - n
      let dropped = repo.stash[target_pos]
      let kept : Array[StashEntry] = []
      for i = 0; i < total; i = i + 1 {
        if i != target_pos {
          kept.push(repo.stash[i])
        }
      }
      repo.stash.clear()
      for item in kept {
        repo.stash.push(item)
      }
      {
        ok: true,
        repo,
        output: "已删除 stash@{" + n.to_string() + "}（" + dropped.message + "）。",
        explanation: "git stash drop 已从 stash 栈中移除指定暂存条目，不会改动当前工作区与暂存区。",
        warnings,
        events,
      }
    }
    GitBranchList(include_all) => {
      let buf = StringBuilder()
      for b, cid in repo.branches {
        let mark = match repo.head {
          Attached(hb) => if hb == b { "* " } else { "  " }
          Detached(_) => "  "
        }
        buf.write_string(mark + b + " -> " + cid + "\n")
      }
      if include_all {
        match repo.remote {
          Some(r) =>
            for tb, tcid in r.tracking_branches {
              buf.write_string("  remotes/" + tb + " -> " + tcid + "\n")
            }
          None => ()
        }
      }
      {
        ok: true,
        repo,
        output: buf.to_string(),
        explanation: if include_all {
          "列出了当前仓库的全部本地分支与远程追踪分支（带 * 号的是当前所在分支）。"
        } else {
          "列出了当前仓库的所有本地分支及其指向的提交（带 * 号的是当前所在分支）。"
        },
        warnings,
        events,
      }
    }
    GitBranchDelete(name, force) => {
      match repo.head {
        Attached(hb) =>
          if hb == name {
            return fail_result(
              orig_repo,
              "错误：不能删除当前所在的分支 " + name + "。",
              "请先使用 git checkout 切换到其他分支，再删除 " + name + "。",
              [],
            )
          }
        Detached(_) => ()
      }
      let target_cid = match repo.branches.get(name) {
        Some(cid) => cid
        None =>
          return fail_result(
            orig_repo,
            "错误：找不到要删除的分支 " + name + "。",
            "请先运行 git branch 查看存在的本地分支名。",
            [],
          )
      }
      if !force {
        match repo.head_commit_id() {
          Some(hcid) =>
            if !is_ancestor(repo, target_cid, hcid) {
              return fail_result(
                orig_repo,
                "错误：分支 " + name + " 尚未完全合并到当前 HEAD，安全删除被拒绝。",
                "若确认要强制删除该分支指针，请使用 git branch -D " + name + "（提交对象仍会留在仓库中）。",
                [],
              )
            }
          None => ()
        }
      }
      repo.branches.remove(name)
      {
        ok: true,
        repo,
        output: "已删除分支 " + name + "（原指向 " + target_cid + "）。",
        explanation: "已移除分支指针 " + name + "；其原本指向的提交 " + target_cid + " 仍保留在仓库对象中，必要时可通过 reflog 找回。",
        warnings,
        events,
      }
    }
    GitBranchCreate(name, start_opt) => {
      if repo.branches.contains(name) {
        return fail_result(
          orig_repo,
          "错误：分支 " + name + " 已经存在。",
          "分支名不能重复，请换一个名称或直接切换到该分支。",
          [],
        )
      }
      let target_cid = match start_opt {
        Some(expr) =>
          match resolve_ref(repo, expr) {
            Some(cid) => cid
            None =>
              return fail_result(
                orig_repo,
                "错误：无法解析起点引用 " + expr + "。",
                "请检查提交编号或分支名是否正确。",
                [],
              )
          }
        None =>
          match repo.head_commit_id() {
            Some(cid) => cid
            None =>
              return fail_result(orig_repo, "错误：HEAD 无效。", "仓库状态异常。", [])
          }
      }
      repo.branches[name] = target_cid
      events.push(BranchCreated(name, target_cid))
      {
        ok: true,
        repo,
        output: "已创建分支 " + name + "，指向 " + target_cid + "。",
        explanation: "新建了一个名为 " + name + " 的指针指向提交 " + target_cid + "。注意：HEAD 位置没有切换，你仍在原来的位置。",
        warnings,
        events,
      }
    }
    GitCheckout(target, create_new, start_opt) => {
      if repo.merging is Some(_) || repo.rebasing is Some(_) {
        return fail_result(
          orig_repo,
          "错误：当前处于合并或 rebase 进行中，不能切换分支。",
          "请先完成冲突解决，或执行 --abort 回滚后再切换。",
          [],
        )
      }
      let head_tree = current_head_tree(repo)
      if create_new {
        if repo.branches.contains(target) {
          return fail_result(
            orig_repo,
            "错误：分支 " + target + " 已存在。",
            "如需切换到已有分支，请去掉 -b / -c 参数。",
            [],
          )
        }
        let cid = match start_opt {
          Some(expr) =>
            match resolve_ref(repo, expr) {
              Some(c) => c
              None =>
                return fail_result(
                  orig_repo,
                  "错误：无法解析起点引用 " + expr + "。",
                  "请检查提交编号、分支名或 HEAD@{n} 是否正确。",
                  [],
                )
            }
          None =>
            match repo.head_commit_id() {
              Some(c) => c
              None =>
                return fail_result(orig_repo, "错误：HEAD 无效。", "仓库状态异常。", [])
            }
        }
        match repo.commits.get(cid) {
          Some(tc) => {
            match find_dirty_overwrite(repo, tc.tree) {
              Some(conflict_file) =>
                return fail_result(
                  orig_repo,
                  "错误：本地未提交的改动（" + conflict_file + "）将被切换到 " + cid + " 覆盖。",
                  "建议先用 git status 查看改动，再通过 git stash 暂存或 git commit 保存检查点；仅在明确要放弃未提交改动时，才使用 git reset --hard（会丢弃工作区与暂存区的未提交改动）。",
                  [],
                )
              None => ()
            }
            if repo.head_commit_id() != Some(cid) {
              checkout_tree_preserving_dirty(repo, head_tree, tc.tree)
            }
          }
          None => ()
        }
        repo.branches[target] = cid
        repo.head = Attached(target)
        push_reflog(repo, cid, "checkout: moving to " + target)
        events.push(BranchCreated(target, cid))
        events.push(HeadChanged(target))
        return {
          ok: true,
          repo,
          output: "已创建并切换到新分支 " + target + "（指向 " + cid + "）。",
          explanation: "新建分支 " + target + " 指向提交 " + cid + "，并把 HEAD 附着到该分支上。",
          warnings,
          events,
        }
      }
      match repo.branches.get(target) {
        Some(cid) => {
          match repo.commits.get(cid) {
            Some(c) => {
              match find_dirty_overwrite(repo, c.tree) {
                Some(conflict_file) =>
                  return fail_result(
                    orig_repo,
                    "错误：本地未提交的改动（" + conflict_file + "）将被切换分支覆盖。",
                    "建议先用 git status 查看改动，再通过 git stash 暂存或 git commit 保存检查点；仅在明确要放弃未提交改动时，才使用 git reset --hard（会丢弃工作区与暂存区的未提交改动）。",
                    [],
                  )
                None => ()
              }
              checkout_tree_preserving_dirty(repo, head_tree, c.tree)
            }
            None => ()
          }
          repo.head = Attached(target)
          push_reflog(repo, cid, "checkout: moving to " + target)
          events.push(HeadChanged(target))
          return {
            ok: true,
            repo,
            output: "已切换到分支 " + target + "（" + cid + "）。",
            explanation: "HEAD 已指向分支 " + target + "，暂存区和工作区已同步为提交 " + cid + " 的文件快照。",
            warnings,
            events,
          }
        }
        None => ()
      }
      match resolve_ref(repo, target) {
        Some(cid) => {
          match repo.commits.get(cid) {
            Some(c) => {
              match find_dirty_overwrite(repo, c.tree) {
                Some(conflict_file) =>
                  return fail_result(
                    orig_repo,
                    "错误：本地未提交的改动（" + conflict_file + "）将被切换覆盖。",
                    "建议先用 git status 查看改动，再通过 git stash 暂存或 git commit 保存检查点；仅在明确要放弃未提交改动时，才使用 git reset --hard（会丢弃工作区与暂存区的未提交改动）。",
                    [],
                  )
                None => ()
              }
              checkout_tree_preserving_dirty(repo, head_tree, c.tree)
            }
            None => ()
          }
          repo.head = Detached(cid)
          push_reflog(repo, cid, "checkout: moving to " + cid)
          events.push(HeadChanged(cid))
          let w = warnings
          w.push("提示：你已进入 detached HEAD（游离状态）。在这里产生的新提交不会被任何分支记录。")
          {
            ok: true,
            repo,
            output: "HEAD 已游离到提交 " + cid + "。",
            explanation: "HEAD 直接指向了提交 " + cid + " 而非某个分支。查看代码很安全，但如果要在此处修改提交，记得先建分支。",
            warnings: w,
            events,
          }
        }
        None =>
          fail_result(
            orig_repo,
            "错误：找不到分支或提交 " + target + "。",
            "请运行 git branch 或 git log 确认目标名称。",
            [],
          )
      }
    }
    GitReset(mode, target_expr) => {
      if repo.rebasing is Some(_) {
        return fail_result(
          orig_repo,
          "错误：当前处于 rebase 暂停冲突状态，不能直接执行 git reset。",
          "请先运行 git rebase --abort 安全退回变基前的状态，或解决冲突后执行 git rebase --continue。",
          [],
        )
      }
      let target_cid = match resolve_ref(repo, target_expr) {
        Some(cid) => cid
        None =>
          return fail_result(
            orig_repo,
            "错误：无法解析目标引用 " + target_expr + "。",
            "请检查提交编号、分支名或 HEAD~n 写法是否正确。",
            [],
          )
      }
      let target_commit = match repo.commits.get(target_cid) {
        Some(c) => c
        None => return fail_result(orig_repo, "错误：目标提交不存在。", "引用指向无效。", [])
      }
      let old_cid = match repo.head_commit_id() {
        Some(id) => id
        None => ""
      }
      match repo.head {
        Attached(b) => {
          repo.branches[b] = target_cid
          events.push(BranchMoved(b, old_cid, target_cid))
        }
        Detached(_) => {
          repo.head = Detached(target_cid)
          events.push(HeadChanged(target_cid))
        }
      }
      let mode_desc = match mode {
        Soft => "仅移动指针，暂存区和工作区保持不变"
        Mixed => {
          repo.index.clear()
          for k, v in target_commit.tree {
            repo.index[k] = clone_lines(v)
          }
          "移动指针并重置暂存区，工作区文件保留"
        }
        Hard => {
          sync_index_and_worktree(repo, target_commit.tree)
          "移动指针，并强制将暂存区和工作区都重置为目标快照"
        }
      }
      repo.merging = None
      push_reflog(repo, target_cid, "reset: moving to " + target_expr)
      {
        ok: true,
        repo,
        output: "HEAD 现在位于 " + target_cid + " (" + target_commit.message + ")。",
        explanation: "执行了 reset：" + mode_desc + "。旧提交对象仍留在仓库中，随时可通过 git reflog 找回。",
        warnings,
        events,
      }
    }
    GitMergeAbort =>
      match repo.merging {
        None =>
          fail_result(
            orig_repo,
            "错误：当前没有正在进行的合并。",
            "只有在合并冲突暂停时才需要 git merge --abort。",
            [],
          )
        Some(m) => {
          match repo.commits.get(m.orig_head) {
            Some(c) => sync_index_and_worktree(repo, c.tree)
            None => ()
          }
          repo.merging = None
          {
            ok: true,
            repo,
            output: "已安全中止合并，仓库恢复到合并前的状态（" + m.orig_head + "）。",
            explanation: "所有冲突标记已清除，工作区和暂存区已完整还原到合并之前的状态。",
            warnings,
            events,
          }
        }
      }
    GitMerge(target_expr) => {
      if repo.merging is Some(_) || repo.rebasing is Some(_) {
        return fail_result(
          orig_repo,
          "错误：已有正在进行的合并或 rebase 冲突。",
          "请先解决冲突并完成提交，或执行 --abort 回滚。",
          [],
        )
      }
      if has_uncommitted_changes(repo) {
        return fail_result(
          orig_repo,
          "错误：工作区或暂存区存在未提交改动，无法执行合并。",
          "建议先用 git status 查看改动，再通过 git stash 暂存或 git commit 保存检查点后再合并；仅在明确要放弃未提交改动时，才使用 git reset --hard（会丢弃工作区与暂存区的未提交改动）。",
          [],
        )
      }
      let head_cid = match repo.head_commit_id() {
        Some(id) => id
        None => return fail_result(orig_repo, "错误：HEAD 无效。", "仓库状态异常。", [])
      }
      let target_cid = match resolve_ref(repo, target_expr) {
        Some(id) => id
        None =>
          return fail_result(
            orig_repo,
            "错误：找不到要合并的分支或提交 " + target_expr + "。",
            "请检查分支名称是否正确。",
            [],
          )
      }
      if is_ancestor(repo, target_cid, head_cid) {
        return {
          ok: true,
          repo,
          output: "已经是最新的（Already up to date）。",
          explanation: target_expr + " 的所有提交都已经包含在当前历史中，无需合并。",
          warnings,
          events,
        }
      }
      if is_ancestor(repo, head_cid, target_cid) {
        match repo.head {
          Attached(b) => {
            repo.branches[b] = target_cid
            events.push(BranchMoved(b, head_cid, target_cid))
          }
          Detached(_) => {
            repo.head = Detached(target_cid)
            events.push(HeadChanged(target_cid))
          }
        }
        match repo.commits.get(target_cid) {
          Some(tc) => sync_index_and_worktree(repo, tc.tree)
          None => ()
        }
        push_reflog(repo, target_cid, "merge " + target_expr + ": Fast-forward")
        return {
          ok: true,
          repo,
          output: "快进合并成功（Fast-forward），指针已前进到 " + target_cid + "。",
          explanation: "因为当前分支没有分叉新提交，Git 直接把当前分支指针快进到了 " + target_cid + "，没有产生额外合并提交。",
          warnings,
          events,
        }
      }
      let base_tree : Map[String, Array[String]] = match
        find_lca(repo, head_cid, target_cid) {
        Some(lca_id) =>
          match repo.commits.get(lca_id) {
            Some(c) => c.tree
            None => Map([])
          }
        None => Map([])
      }
      let ours_tree : Map[String, Array[String]] = match
        repo.commits.get(head_cid) {
        Some(c) => c.tree
        None => Map([])
      }
      let theirs_tree : Map[String, Array[String]] = match
        repo.commits.get(target_cid) {
        Some(c) => c.tree
        None => Map([])
      }
      let (merged_tree, conflicts, conflict_names) = apply_three_way(
        base_tree,
        ours_tree,
        theirs_tree,
        target_expr,
      )
      if conflict_names.length() > 0 {
        repo.worktree.clear()
        for k, v in merged_tree {
          repo.worktree[k] = clone_lines(v)
        }
        repo.merging = Some({
          target_branch: target_expr,
          merge_head: target_cid,
          orig_head: head_cid,
          conflicts,
        })
        events.push(ConflictRaised(conflict_names))
        return {
          ok: false,
          repo,
          output: "自动合并失败：存在冲突文件，请解决冲突后提交（或执行 git merge --abort 放弃合并）。",
          explanation: "当前分支与 " + target_expr + " 修改了同一文件，Git 无法自动决定保留哪一份，已在文件中写入 <<<<<<< / ======= / >>>>>>> 冲突标记并暂停合并。",
          warnings: [
            "提示：可使用 resolve <文件> ours|theirs|both 解决冲突，再 git add <文件> 与 git commit -m \"解决冲突\"；想重来可执行 git merge --abort。",
          ],
          events,
        }
      }
      let new_id = alloc_commit_id(repo)
      let merge_commit : Commit = {
        id: new_id,
        parents: [head_cid, target_cid],
        message: "Merge " + target_expr,
        tree: clone_tree(merged_tree),
      }
      repo.commits[new_id] = merge_commit
      sync_index_and_worktree(repo, merged_tree)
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
      events.push(CommitCreated(new_id, [head_cid, target_cid]))
      push_reflog(repo, new_id, "merge " + target_expr + ": Merge made")
      {
        ok: true,
        repo,
        output: "合并成功，生成合并提交 " + new_id + "。",
        explanation: "已将 " + target_expr + " 的改动整合进当前分支，并创建了双父提交 " + new_id + "。",
        warnings,
        events,
      }
    }
    GitRebaseAbort =>
      match repo.rebasing {
        None =>
          fail_result(
            orig_repo,
            "错误：当前没有正在进行的 rebase。",
            "只有在 rebase 暂停时才需要 git rebase --abort。",
            [],
          )
        Some(rb) => {
          match rb.orig_branch {
            Some(b) => {
              repo.branches[b] = rb.orig_head
              repo.head = Attached(b)
            }
            None => repo.head = Detached(rb.orig_head)
          }
          match repo.commits.get(rb.orig_head) {
            Some(c) => sync_index_and_worktree(repo, c.tree)
            None => ()
          }
          repo.rebasing = None
          push_reflog(repo, rb.orig_head, "rebase (abort): returning to " + rb.orig_head)
          {
            ok: true,
            repo,
            output: "已安全中止 rebase，仓库完整回到 rebase 之前的状态（" + rb.orig_head + "）。",
            explanation: "rebase --abort 把分支指针、暂存区和工作区都恢复到了 rebase 开始之前，之前的冲突和半成品重放已全部撤销。",
            warnings,
            events,
          }
        }
      }
    GitRebase(target_expr) =>
      exec_rebase(orig_repo, repo, target_expr, warnings, events)
    GitRebaseContinue =>
      exec_rebase_continue(orig_repo, repo, warnings, events)
    GitCherryPick(target_expr, mainline) =>
      exec_cherry_pick(orig_repo, repo, target_expr, mainline, warnings, events)
    GitRevert(target_expr, mainline) =>
      exec_revert(orig_repo, repo, target_expr, mainline, warnings, events)
    GitStatus => {
      let buf = StringBuilder()
      match repo.head {
        Attached(b) => buf.write_string("位于分支 " + b + "\n")
        Detached(cid) => buf.write_string("头指针分离于（detached HEAD）" + cid + "\n")
      }
      match repo.merging {
        Some(m) => {
          buf.write_string("状态：正在合并 " + m.target_branch + "\n")
          for p, cf in m.conflicts {
            let st = if cf.resolved { "已解决（待 git add）" } else { "存在冲突" }
            buf.write_string("  冲突文件：" + p + " [" + st + "]\n")
          }
        }
        None => ()
      }
      match repo.rebasing {
        Some(rb) => {
          buf.write_string(
            "状态：正在 rebase 到 " + rb.onto + "（可用 git rebase --abort 安全回滚）\n",
          )
          for p, cf in rb.conflicts {
            let st = if cf.resolved { "已解决（待 git add）" } else { "存在冲突" }
            buf.write_string("  冲突文件：" + p + " [" + st + "]\n")
          }
        }
        None => ()
      }
      if repo.stash_conflicts.length() > 0 {
        buf.write_string("状态：stash pop 恢复冲突中\n")
        for p, cf in repo.stash_conflicts {
          let st = if cf.resolved { "已解决（待 git add）" } else { "存在冲突" }
          buf.write_string("  冲突文件：" + p + " [" + st + "]\n")
        }
      }
      if repo.stash.length() > 0 {
        buf.write_string(
          "stash 储物柜：当前存有 " + repo.stash.length().to_string() + " 条记录（可用 git stash list / git stash pop 查看或取出）。\n",
        )
      }
      if !trees_equal(repo.index, repo.worktree) {
        buf.write_string("工作区有尚未暂存的改动（可用 git add 加入暂存区）。\n")
      }
      match repo.head_commit_id() {
        Some(cid) =>
          match repo.commits.get(cid) {
            Some(c) =>
              if !trees_equal(c.tree, repo.index) {
                buf.write_string("暂存区有等待提交的改动（可用 git commit -m \"...\" 提交）。\n")
              } else if trees_equal(repo.index, repo.worktree) && repo.merging is None && repo.rebasing is None {
                buf.write_string("工作区和暂存区均干净。\n")
              }
            None => ()
          }
        None => ()
      }
      {
        ok: true,
        repo,
        output: buf.to_string(),
        explanation: "已用中文汇总当前分支、冲突状态、工作区和暂存区情况。",
        warnings,
        events,
      }
    }
    GitLog(include_all) => {
      let graph = render_log_graph_with_opts(repo, include_all)
      {
        ok: true,
        repo,
        output: graph,
        explanation: if include_all {
          "按时间倒序展示了所有分支及追踪分支可达的提交历史（不可达的平行宇宙提交仍需通过 git reflog 查找）。"
        } else {
          "按时间倒序展示了从当前 HEAD 出发可达的提交历史（被 reset/rebase 丢弃的提交不会出现在这里，需用 git reflog 找回）。"
        },
        warnings,
        events,
      }
    }
    GitFsck => {
      let reachable : Map[String, Bool] = Map([])
      let queue : Array[String] = []
      match repo.head_commit_id() {
        Some(hcid) => queue.push(hcid)
        None => ()
      }
      for _, bcid in repo.branches {
        queue.push(bcid)
      }
      match repo.remote {
        Some(rem) =>
          for _, tcid in rem.tracking_branches {
            queue.push(tcid)
          }
        None => ()
      }
      for st in repo.stash {
        if st.base_commit.length() > 0 {
          queue.push(st.base_commit)
        }
      }
      let mut qidx = 0
      while qidx < queue.length() {
        let cur = queue[qidx]
        qidx = qidx + 1
        if !reachable.contains(cur) {
          reachable[cur] = true
          match repo.commits.get(cur) {
            Some(c) =>
              for p in c.parents {
                if !reachable.contains(p) {
                  queue.push(p)
                }
              }
            None => ()
          }
        }
      }
      let dangling : Array[Commit] = []
      for cid, c in repo.commits {
        if !reachable.contains(cid) {
          dangling.push(c)
        }
      }
      let buf = StringBuilder()
      if dangling.length() == 0 {
        buf.write_string("检查完成：未发现不可达（dangling）提交，当前所有提交均被分支或引用覆盖。\n")
        buf.write_string("（教学模拟边界：本实验室只读教学版 git fsck 仅扫描不可达提交，不模拟对象校验和；默认场景不会自动触发 GC，不可达提交会暂时保留以便练习救援，GC 回收后的不可逆边界见 CASE 10。）")
      } else {
        buf.write_string("发现 " + dangling.length().to_string() + " 个不可达（dangling）提交：\n")
        for c in dangling {
          buf.write_string("dangling commit " + c.id + "  " + c.message + "\n")
          buf.write_string("  原因：当前没有任何本地分支、HEAD 或远程追踪引用指向该提交及其后代。\n")
          buf.write_string("  恢复方式：git branch recover " + c.id + " 或 git checkout -b recover " + c.id + "\n")
        }
        buf.write_string("（教学模拟边界：本实验室只读教学版 git fsck 仅扫描不可达提交，不模拟对象校验和；默认场景不会自动触发 GC，不可达提交会暂时保留以便练习救援，GC 回收后的不可逆边界见 CASE 10。）")
      }
      {
        ok: true,
        repo: orig_repo,
        output: buf.to_string(),
        explanation: if dangling.length() == 0 {
          "git fsck 只读扫描了对象库，所有提交均处于可达状态，仓库状态未发生任何改变。"
        } else {
          "git fsck 找出了隐藏在平行宇宙中的不可达提交；你可以直接用 git branch recover <ID> 重新挂载分支指针。"
        },
        warnings,
        events,
      }
    }
    GitReflog => {
      let buf = StringBuilder()
      let mut idx = repo.reflog.length() - 1
      let mut step = 0
      while idx >= 0 {
        let e = repo.reflog[idx]
        buf.write_string(
          e.commit_id + " HEAD@{" + step.to_string() + "}: " + e.action + "\n",
        )
        idx = idx - 1
        step = step + 1
      }
      {
        ok: true,
        repo,
        output: buf.to_string(),
        explanation: "reflog 记录了 HEAD 最近的每一次移动，即使提交已经从 git log 消失，也能在这里找到提交编号并救回。",
        warnings,
        events,
      }
    }
    GitFetch =>
      match repo.remote {
        None =>
          fail_result(
            orig_repo,
            "当前场景未配置模拟远程仓库。",
            "当前仅在含模拟远程的救援场景（如场景六、场景十）中配置了 origin 远端。",
            [],
          )
        Some(r) => {
          for cid, c in r.remote_commits {
            if !repo.commits.contains(cid) {
              repo.commits[cid] = c.clone()
            }
          }
          for b, cid in r.remote_branches {
            let track = "origin/" + b
            r.tracking_branches[track] = cid
            events.push(RemoteSynced(track, cid))
          }
          {
            ok: true,
            repo,
            output: "已从模拟远程 origin 拉取最新提交并更新远程追踪分支（可用 git branch -a 查看）。",
            explanation: "git fetch 只更新了本地的远程追踪分支（如 origin/main），不会直接改动你当前的工作分支，方便你先查看再决定 merge 或 rebase。",
            warnings,
            events,
          }
        }
      }
    GitPush(force) => {
      if force {
        return fail_result(
          orig_repo,
          "已拒绝：本实验室禁止使用 git push --force 覆盖队友提交。",
          "正确做法是先 git fetch，再通过 merge 或 rebase 整合远程提交后正常 push。",
          warnings,
        )
      }
      match repo.remote {
        None =>
          fail_result(
            orig_repo,
            "当前场景未配置模拟远程仓库。",
            "当前仅在含模拟远程的救援场景（如场景六、场景十）中配置了 origin 远端。",
            [],
          )
        Some(r) => {
          let branch = match repo.current_branch() {
            Some(b) => b
            None =>
              return fail_result(
                orig_repo,
                "错误：当前处于 detached HEAD，无法推送。",
                "请先切回本地分支再执行 git push。",
                [],
              )
          }
          let local_cid = match repo.branches.get(branch) {
            Some(c) => c
            None => return fail_result(orig_repo, "错误：分支无效。", "状态异常。", [])
          }
          let remote_cid = match r.remote_branches.get(branch) {
            Some(c) => c
            None => ""
          }
          if remote_cid != "" && !is_ancestor(repo, remote_cid, local_cid) {
            return fail_result(
              orig_repo,
              "! [rejected] " + branch + " -> " + branch + " (fetch first)",
              "推送被拒绝是因为远程 " + branch + " 已经有你本地不包含的新提交。这不是故障，而是保护机制：请先 git fetch，再 merge 或 rebase origin/" + branch + " 后重新 push。",
              [],
            )
          }
          r.remote_branches[branch] = local_cid
          r.tracking_branches["origin/" + branch] = local_cid
          events.push(RemoteSynced("origin/" + branch, local_cid))
          {
            ok: true,
            repo,
            output: "推送成功：" + branch + " -> origin/" + branch + " (" + local_cid + ")。",
            explanation: "本地分支历史已包含远端全部提交，模拟远程仓库已安全快进更新到 " + local_cid + "。",
            warnings,
            events,
          }
        }
      }
    }
    ParseError(_) | Unsupported(_, _) =>
      fail_result(orig_repo, "命令无法执行。", "请检查命令输入。", [])
  }
}
