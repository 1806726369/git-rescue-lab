///|
/// 将命令行文本拆分为 token，支持双引号与单引号包裹参数
pub fn tokenize(input : String) -> Array[String] {
  let tokens : Array[String] = []
  let buf = StringBuilder()
  let mut in_quote : Char? = None
  let mut has_token = false
  for ch in input {
    match in_quote {
      Some(q) =>
        if ch == q {
          in_quote = None
        } else {
          buf.write_char(ch)
          has_token = true
        }
      None =>
        if ch == '"' || ch == '\'' {
          in_quote = Some(ch)
          has_token = true
        } else if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
          if has_token {
            tokens.push(buf.to_string())
            buf.reset()
            has_token = false
          }
        } else {
          buf.write_char(ch)
          has_token = true
        }
    }
  }
  if has_token {
    tokens.push(buf.to_string())
  }
  tokens
}

///|
/// 计算两个字符串的编辑距离（用于中文拼写纠错）
fn edit_distance(a : String, b : String) -> Int {
  let ca : Array[Char] = []
  for c in a {
    ca.push(c)
  }
  let cb : Array[Char] = []
  for c in b {
    cb.push(c)
  }
  let m = ca.length()
  let n = cb.length()
  let dp : Array[Array[Int]] = []
  for i = 0; i <= m; i = i + 1 {
    let row : Array[Int] = []
    for j = 0; j <= n; j = j + 1 {
      if i == 0 {
        row.push(j)
      } else if j == 0 {
        row.push(i)
      } else {
        row.push(0)
      }
    }
    dp.push(row)
  }
  for i = 1; i <= m; i = i + 1 {
    for j = 1; j <= n; j = j + 1 {
      let cost = if ca[i - 1] == cb[j - 1] { 0 } else { 1 }
      let del = dp[i - 1][j] + 1
      let ins = dp[i][j - 1] + 1
      let sub = dp[i - 1][j - 1] + cost
      let mut best = del
      if ins < best {
        best = ins
      }
      if sub < best {
        best = sub
      }
      // Damerau-Levenshtein：支持相邻字母换位（如 gti -> git、stauts -> status）
      if i > 1 && j > 1 && ca[i - 1] == cb[j - 2] && ca[i - 2] == cb[j - 1] {
        let trans = dp[i - 2][j - 2] + 1
        if trans < best {
          best = trans
        }
      }
      dp[i][j] = best
    }
  }
  dp[m][n]
}

///|
/// 为拼错的 git 子命令推荐最接近的合法子命令
fn suggest_subcommand(sub : String) -> String? {
  let supported = [
    "add", "commit", "branch", "checkout", "switch", "merge", "rebase",
    "cherry-pick", "reset", "revert", "status", "log", "reflog", "fetch",
    "push", "stash",
  ]
  let mut best_cmd : String? = None
  let mut best_dist = 3
  for cand in supported {
    let d = edit_distance(sub, cand)
    if d < best_dist {
      best_dist = d
      best_cmd = Some(cand)
    }
  }
  best_cmd
}

///|
/// 解析用户输入的单条命令
pub fn parse_command(input : String) -> Command {
  let tokens = tokenize(input)
  if tokens.length() == 0 {
    return ParseError("请输入一条 Git 命令，例如 git status。")
  }
  for tok in tokens {
    if tok == "&&" || tok == "||" || tok == ";" || tok == "|" {
      return ParseError(
        "每次请只输入一条 Git 命令（不支持 && / ; / | 串联执行），请拆分成单条命令依次运行。",
      )
    }
  }
  let head = tokens[0]
  if head == "edit" {
    if tokens.length() < 3 {
      return ParseError("用法：edit <文件名> <内容>")
    }
    return LabEdit(tokens[1], tokens[2])
  }
  if head == "resolve" {
    if tokens.length() < 3 {
      return ParseError("用法：resolve <文件名> ours|theirs|both")
    }
    match tokens[2] {
      "ours" => return LabResolve(tokens[1], Ours)
      "theirs" => return LabResolve(tokens[1], Theirs)
      "both" => return LabResolve(tokens[1], Both)
      _ => return ParseError("resolve 的策略只能是 ours、theirs 或 both。")
    }
  }
  if head != "git" {
    if edit_distance(head, "git") <= 1 {
      return ParseError("命令前缀拼写有误，你是不是想输入 git ...？")
    }
    return Unsupported(
      head,
      "本实验室只支持 git 命令，以及用于虚拟文件操作的 edit / resolve 辅助命令。",
    )
  }
  if tokens.length() < 2 {
    return ParseError("请在 git 后输入子命令，例如 git status 或 git log。")
  }
  let sub = tokens[1]
  match sub {
    "add" =>
      if tokens.length() < 3 {
        ParseError("请指定要暂存的文件，例如 git add app.txt 或 git add .")
      } else {
        GitAdd(tokens[2])
      }
    "commit" => {
      let mut msg : String? = None
      let mut amend = false
      let mut i = 2
      while i < tokens.length() {
        if tokens[i] == "-m" && i + 1 < tokens.length() {
          msg = Some(tokens[i + 1])
          i = i + 2
        } else if tokens[i] == "--amend" {
          amend = true
          i = i + 1
        } else {
          i = i + 1
        }
      }
      if amend {
        GitCommitAmend(msg)
      } else {
        match msg {
          Some(m) => GitCommit(m)
          None => ParseError("请使用 -m 指定提交信息，例如 git commit -m \"修复问题\"。")
        }
      }
    }
    "branch" =>
      if tokens.length() == 2 {
        GitBranchList(false)
      } else if tokens[2] == "-a" || tokens[2] == "--all" {
        GitBranchList(true)
      } else if tokens[2] == "-d" || tokens[2] == "-D" {
        if tokens.length() < 4 {
          ParseError("请指定要删除的分支名，例如 git branch -d feature。")
        } else {
          GitBranchDelete(tokens[3], tokens[2] == "-D")
        }
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的分支选项 " + tokens[2] + "，且分支名称不能以 '-' 开头。")
      } else if tokens.length() == 3 {
        GitBranchCreate(tokens[2], None)
      } else {
        GitBranchCreate(tokens[2], Some(tokens[3]))
      }
    "checkout" =>
      if tokens.length() < 3 {
        ParseError("请指定目标分支或提交，例如 git checkout main 或 git checkout -b feature。")
      } else if tokens[2] == "-b" {
        if tokens.length() < 4 {
          ParseError("请在 -b 后提供新分支名称。")
        } else if tokens[3].has_prefix("-") {
          ParseError("新分支名称不能以 '-' 开头。")
        } else if tokens.length() >= 5 {
          GitCheckout(tokens[3], true, Some(tokens[4]))
        } else {
          GitCheckout(tokens[3], true, None)
        }
      } else {
        GitCheckout(tokens[2], false, None)
      }
    "switch" =>
      if tokens.length() < 3 {
        ParseError("请指定目标分支，例如 git switch main 或 git switch -c feature。")
      } else if tokens[2] == "-c" {
        if tokens.length() < 4 {
          ParseError("请在 -c 后提供新分支名称。")
        } else if tokens[3].has_prefix("-") {
          ParseError("新分支名称不能以 '-' 开头。")
        } else if tokens.length() >= 5 {
          GitCheckout(tokens[3], true, Some(tokens[4]))
        } else {
          GitCheckout(tokens[3], true, None)
        }
      } else {
        GitCheckout(tokens[2], false, None)
      }
    "reset" => {
      let mut mode = Mixed
      let mut target = "HEAD"
      let mut i = 2
      while i < tokens.length() {
        match tokens[i] {
          "--soft" => mode = Soft
          "--mixed" => mode = Mixed
          "--hard" => mode = Hard
          arg => target = arg
        }
        i = i + 1
      }
      GitReset(mode, target)
    }
    "merge" =>
      if tokens.length() < 3 {
        ParseError("请指定要合并的分支，例如 git merge feature 或 git merge --abort。")
      } else if tokens[2] == "--abort" {
        GitMergeAbort
      } else {
        GitMerge(tokens[2])
      }
    "rebase" =>
      if tokens.length() < 3 {
        ParseError("请指定基底分支或选项，例如 git rebase main 或 git rebase --abort。")
      } else if tokens[2] == "--abort" {
        GitRebaseAbort
      } else if tokens[2] == "--continue" {
        GitRebaseContinue
      } else if tokens[2] == "-i" || tokens[2] == "--interactive" {
        Unsupported(
          "git rebase -i",
          "本实验室不支持交互式 rebase 编辑器，请使用普通 rebase 或 --abort / --continue。",
        )
      } else {
        GitRebase(tokens[2])
      }
    "cherry-pick" =>
      if tokens.length() < 3 {
        ParseError("请指定要复制的提交编号，例如 git cherry-pick C3。")
      } else {
        GitCherryPick(tokens[2])
      }
    "revert" =>
      if tokens.length() < 3 {
        ParseError("请指定要反向撤销的提交编号，例如 git revert C3。")
      } else {
        GitRevert(tokens[2])
      }
    "status" => GitStatus
    "log" => {
      let mut all = false
      for i = 2; i < tokens.length(); i = i + 1 {
        if tokens[i] == "--all" {
          all = true
        }
      }
      GitLog(all)
    }
    "reflog" => GitReflog
    "fetch" => GitFetch
    "push" => {
      let mut force = false
      for i = 2; i < tokens.length(); i = i + 1 {
        if tokens[i] == "-f" || tokens[i] == "--force" {
          force = true
        }
      }
      GitPush(force)
    }
    "stash" =>
      if tokens.length() == 2 {
        GitStashPush(None)
      } else if tokens[2] == "pop" {
        GitStashPop
      } else if tokens[2] == "list" {
        GitStashList
      } else if tokens[2] == "push" {
        let mut msg : String? = None
        let mut i = 3
        while i < tokens.length() {
          if tokens[i] == "-m" && i + 1 < tokens.length() {
            msg = Some(tokens[i + 1])
            i = i + 2
          } else {
            i = i + 1
          }
        }
        GitStashPush(msg)
      } else {
        ParseError("支持的 stash 用法：git stash、git stash push -m \"说明\"、git stash pop、git stash list。")
      }
    "submodule" | "worktree" | "bisect" =>
      Unsupported(
        "git " + sub,
        "本实验室首期暂不支持 git " + sub + "，专注于核心分支、重置、合并与远程冲突救援。",
      )
    _ =>
      match suggest_subcommand(sub) {
        Some(cand) =>
          ParseError("未识别的命令 git " + sub + "，你是不是想输入 git " + cand + "？")
        None =>
          Unsupported(
            "git " + sub,
            "本实验室不支持命令 git " + sub + "。",
          )
      }
  }
}

///|
/// 解析简单的十进制正整数
fn parse_uint(s : String) -> Int? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0
  for ch in s {
    if ch >= '0' && ch <= '9' {
      acc = acc * 10 + (ch.to_int() - '0'.to_int())
    } else {
      return None
    }
  }
  Some(acc)
}

///|
/// 沿第一父提交回溯 steps 步
fn walk_first_parent(repo : Repo, start : String, steps : Int) -> String? {
  let mut cur = start
  for i = 0; i < steps; i = i + 1 {
    match repo.commits.get(cur) {
      None => return None
      Some(c) =>
        if c.parents.length() == 0 {
          return None
        } else {
          cur = c.parents[0]
        }
    }
  }
  Some(cur)
}

///|
/// 解析引用表达式：HEAD、HEAD~n、分支名、分支^、origin/main、提交编号 C1 等
pub fn resolve_ref(repo : Repo, ref_expr : String) -> String? {
  let mut tilde_idx = -1
  let chars : Array[Char] = []
  for ch in ref_expr {
    chars.push(ch)
  }
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '~' {
      tilde_idx = i
      break
    }
  }
  if tilde_idx > 0 {
    let base_buf = StringBuilder()
    for i = 0; i < tilde_idx; i = i + 1 {
      base_buf.write_char(chars[i])
    }
    let num_buf = StringBuilder()
    for i = tilde_idx + 1; i < chars.length(); i = i + 1 {
      num_buf.write_char(chars[i])
    }
    let steps = if num_buf.to_string().length() == 0 {
      1
    } else {
      match parse_uint(num_buf.to_string()) {
        Some(n) => n
        None => return None
      }
    }
    match resolve_ref(repo, base_buf.to_string()) {
      Some(base_id) => return walk_first_parent(repo, base_id, steps)
      None => return None
    }
  }
  let mut caret_count = 0
  let mut idx = chars.length() - 1
  while idx >= 0 && chars[idx] == '^' {
    caret_count = caret_count + 1
    idx = idx - 1
  }
  if caret_count > 0 && idx >= 0 {
    let base_buf = StringBuilder()
    for i = 0; i <= idx; i = i + 1 {
      base_buf.write_char(chars[i])
    }
    match resolve_ref(repo, base_buf.to_string()) {
      Some(base_id) => return walk_first_parent(repo, base_id, caret_count)
      None => return None
    }
  }
  if chars.length() >= 8 &&
    chars[0] == 'H' &&
    chars[1] == 'E' &&
    chars[2] == 'A' &&
    chars[3] == 'D' &&
    chars[4] == '@' &&
    chars[5] == '{' &&
    chars[chars.length() - 1] == '}' {
    let num_buf = StringBuilder()
    for i = 6; i < chars.length() - 1; i = i + 1 {
      num_buf.write_char(chars[i])
    }
    match parse_uint(num_buf.to_string()) {
      Some(n) => {
        let total = repo.reflog.length()
        if n >= 0 && n < total {
          return Some(repo.reflog[total - 1 - n].commit_id)
        } else {
          return None
        }
      }
      None => return None
    }
  }
  if ref_expr == "HEAD" {
    return repo.head_commit_id()
  }
  match repo.branches.get(ref_expr) {
    Some(cid) => return Some(cid)
    None => ()
  }
  match repo.remote {
    Some(r) =>
      match r.tracking_branches.get(ref_expr) {
        Some(cid) => return Some(cid)
        None => ()
      }
    None => ()
  }
  if repo.commits.contains(ref_expr) {
    return Some(ref_expr)
  }
  None
}
