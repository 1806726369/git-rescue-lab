///|
/// 严格分词：支持双引号、单引号与引号内转义（\"、\'、\\），未闭合引号返回中文错误信息
fn tokenize_checked(input : String) -> (Array[String], String?) {
  let tokens : Array[String] = []
  let buf = StringBuilder()
  let mut in_quote : Char? = None
  let mut escaping = false
  let mut has_token = false
  for ch in input {
    match in_quote {
      Some(q) =>
        if escaping {
          if ch == q || ch == '\\' {
            buf.write_char(ch)
          } else {
            buf.write_char('\\')
            buf.write_char(ch)
          }
          escaping = false
          has_token = true
        } else if ch == '\\' {
          escaping = true
        } else if ch == q {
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
  match in_quote {
    Some('"') =>
      return ([], Some("命令中存在未闭合的双引号 (\")，请补全配对的引号后再运行。"))
    Some('\'') =>
      return ([], Some("命令中存在未闭合的单引号 (')，请补全配对的引号后再运行。"))
    Some(_) =>
      return ([], Some("命令中存在未闭合的引号，请补全配对的引号后再运行。"))
    None => ()
  }
  if has_token {
    tokens.push(buf.to_string())
  }
  (tokens, None)
}

///|
/// 将命令行文本拆分为 token，支持双引号与单引号包裹参数
pub fn tokenize(input : String) -> Array[String] {
  let (tokens, _) = tokenize_checked(input)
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
    "push", "stash", "fsck",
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
/// 解析用户输入的单条命令（严格校验引号、未知选项与参数个数，解析失败不改变仓库状态）
pub fn parse_command(input : String) -> Command {
  let (tokens, tok_err) = tokenize_checked(input)
  match tok_err {
    Some(msg) => return ParseError(msg)
    None => ()
  }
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
    if tokens.length() > 3 {
      return ParseError("参数过多，用法：edit <文件名> <内容>（内容包含空格请用双引号包裹）。")
    }
    return LabEdit(tokens[1], tokens[2])
  }
  if head == "resolve" {
    if tokens.length() < 3 {
      return ParseError("用法：resolve <文件名> ours|theirs|both")
    }
    if tokens.length() > 3 {
      return ParseError("参数过多，用法：resolve <文件名> ours|theirs|both")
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
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的 git add 选项 " + tokens[2] + "。用法：git add <文件名> 或 git add .")
      } else if tokens.length() > 3 {
        ParseError("参数过多（不支持多余参数 " + tokens[3] + "）。用法：git add <文件名> 或 git add .")
      } else {
        GitAdd(tokens[2])
      }
    "commit" => {
      let mut msg : String? = None
      let mut amend = false
      let mut no_edit = false
      let mut i = 2
      while i < tokens.length() {
        let tok = tokens[i]
        if tok == "-m" {
          if i + 1 >= tokens.length() {
            return ParseError("选项 -m 后缺少提交信息，用法：git commit -m \"修复问题\"。")
          }
          msg = Some(tokens[i + 1])
          i = i + 2
        } else if tok == "--amend" {
          amend = true
          i = i + 1
        } else if tok == "--no-edit" {
          no_edit = true
          i = i + 1
        } else if tok.has_prefix("-") {
          return ParseError(
            "不支持的 git commit 选项 " + tok + "。支持：git commit -m \"说明\" 或 git commit --amend [--no-edit | -m \"说明\"]。",
          )
        } else {
          return ParseError(
            "多余的参数 " + tok + "。用法：git commit -m \"说明\" 或 git commit --amend [--no-edit | -m \"说明\"]。",
          )
        }
      }
      if no_edit && !(msg is None) {
        return ParseError(
          "选项 --no-edit 与 -m 互斥：--no-edit 表示沿用原提交说明，-m 表示指定新说明，请勿同时使用。",
        )
      }
      if no_edit && !amend {
        return ParseError(
          "选项 --no-edit 需配合 --amend 使用，例如 git commit --amend --no-edit（创建新提交请使用 git commit -m \"说明\"）。",
        )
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
        if tokens.length() > 3 {
          ParseError("git branch -a 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitBranchList(true)
        }
      } else if tokens[2] == "-d" || tokens[2] == "-D" {
        if tokens.length() < 4 {
          ParseError("请指定要删除的分支名，例如 git branch -d feature。")
        } else if tokens[3].has_prefix("-") {
          ParseError("分支名称不能以 '-' 开头，用法：git branch " + tokens[2] + " <分支名>。")
        } else if tokens.length() > 4 {
          ParseError("参数过多，用法：git branch " + tokens[2] + " <分支名>。")
        } else {
          GitBranchDelete(tokens[3], tokens[2] == "-D")
        }
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的分支选项 " + tokens[2] + "。支持：git branch [-a] | [-d|-D <分支>] | <新分支> [起点]。")
      } else if tokens.length() == 3 {
        GitBranchCreate(tokens[2], None)
      } else if tokens.length() == 4 {
        if tokens[3].has_prefix("-") {
          ParseError("不支持的分支选项 " + tokens[3] + "。用法：git branch <新分支> [起点]。")
        } else {
          GitBranchCreate(tokens[2], Some(tokens[3]))
        }
      } else {
        ParseError("参数过多，用法：git branch <新分支> [起点]。")
      }
    "checkout" =>
      if tokens.length() < 3 {
        ParseError("请指定目标分支或提交，例如 git checkout main 或 git checkout -b feature。")
      } else if tokens[2] == "-b" {
        if tokens.length() < 4 {
          ParseError("请在 -b 后提供新分支名称，例如 git checkout -b feature [起点]。")
        } else if tokens[3].has_prefix("-") {
          ParseError("新分支名称不能以 '-' 开头。")
        } else if tokens.length() > 5 {
          ParseError("参数过多，用法：git checkout -b <新分支> [起点]。")
        } else if tokens.length() == 5 {
          if tokens[4].has_prefix("-") {
            ParseError("不支持的 git checkout 选项 " + tokens[4] + "。用法：git checkout -b <新分支> [起点]。")
          } else {
            GitCheckout(tokens[3], true, Some(tokens[4]))
          }
        } else {
          GitCheckout(tokens[3], true, None)
        }
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的 git checkout 选项 " + tokens[2] + "。用法：git checkout <分支|提交> 或 git checkout -b <新分支> [起点]。")
      } else if tokens.length() > 3 {
        ParseError("参数过多，用法：git checkout <分支|提交> 或 git checkout -b <新分支> [起点]。")
      } else {
        GitCheckout(tokens[2], false, None)
      }
    "switch" =>
      if tokens.length() < 3 {
        ParseError("请指定目标分支，例如 git switch main 或 git switch -c feature。")
      } else if tokens[2] == "-c" {
        if tokens.length() < 4 {
          ParseError("请在 -c 后提供新分支名称，例如 git switch -c feature [起点]。")
        } else if tokens[3].has_prefix("-") {
          ParseError("新分支名称不能以 '-' 开头。")
        } else if tokens.length() > 5 {
          ParseError("参数过多，用法：git switch -c <新分支> [起点]。")
        } else if tokens.length() == 5 {
          if tokens[4].has_prefix("-") {
            ParseError("不支持的 git switch 选项 " + tokens[4] + "。用法：git switch -c <新分支> [起点]。")
          } else {
            GitCheckout(tokens[3], true, Some(tokens[4]))
          }
        } else {
          GitCheckout(tokens[3], true, None)
        }
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的 git switch 选项 " + tokens[2] + "。用法：git switch <分支> 或 git switch -c <新分支> [起点]。")
      } else if tokens.length() > 3 {
        ParseError("参数过多，用法：git switch <分支> 或 git switch -c <新分支> [起点]。")
      } else {
        GitCheckout(tokens[2], false, None)
      }
    "reset" => {
      let mut mode = Mixed
      let mut target_opt : String? = None
      let mut i = 2
      while i < tokens.length() {
        let tok = tokens[i]
        match tok {
          "--soft" => mode = Soft
          "--mixed" => mode = Mixed
          "--hard" => mode = Hard
          _ =>
            if tok.has_prefix("-") {
              return ParseError(
                "不支持的 git reset 选项 " + tok + "。支持：--soft、--mixed、--hard。",
              )
            } else {
              match target_opt {
                Some(_) =>
                  return ParseError(
                    "参数过多（多余目标 " + tok + "）。用法：git reset [--soft|--mixed|--hard] [目标提交]。",
                  )
                None => target_opt = Some(tok)
              }
            }
        }
        i = i + 1
      }
      let target = match target_opt {
        Some(t) => t
        None => "HEAD"
      }
      GitReset(mode, target)
    }
    "merge" =>
      if tokens.length() < 3 {
        ParseError("请指定要合并的分支，例如 git merge feature 或 git merge --abort。")
      } else if tokens[2] == "--abort" {
        if tokens.length() > 3 {
          ParseError("git merge --abort 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitMergeAbort
        }
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的 git merge 选项 " + tokens[2] + "。支持：git merge <分支> 或 git merge --abort。")
      } else if tokens.length() > 3 {
        ParseError("参数过多，用法：git merge <分支>。")
      } else {
        GitMerge(tokens[2])
      }
    "rebase" =>
      if tokens.length() < 3 {
        ParseError("请指定基底分支或选项，例如 git rebase main 或 git rebase --abort。")
      } else if tokens[2] == "--abort" {
        if tokens.length() > 3 {
          ParseError("git rebase --abort 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitRebaseAbort
        }
      } else if tokens[2] == "--continue" {
        if tokens.length() > 3 {
          ParseError("git rebase --continue 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitRebaseContinue
        }
      } else if tokens[2] == "-i" || tokens[2] == "--interactive" {
        Unsupported(
          "git rebase -i",
          "本实验室不支持交互式 rebase 编辑器，请使用普通 rebase 或 --abort / --continue。",
        )
      } else if tokens[2].has_prefix("-") {
        ParseError("不支持的 git rebase 选项 " + tokens[2] + "。支持：git rebase <基底分支>、--continue、--abort。")
      } else if tokens.length() > 3 {
        ParseError("参数过多，用法：git rebase <基底分支>。")
      } else {
        GitRebase(tokens[2])
      }
    "cherry-pick" => {
      let mut mainline : Int? = None
      let mut target_opt : String? = None
      let mut i = 2
      while i < tokens.length() {
        let tok = tokens[i]
        if tok == "-m" {
          if !(mainline is None) {
            return ParseError("选项 -m 重复指定，用法：git cherry-pick [-m <父提交序号>] <提交编号>。")
          }
          if i + 1 >= tokens.length() {
            return ParseError("选项 -m 后缺少父提交序号（从 1 开始），例如 git cherry-pick -m 1 C4。")
          }
          match parse_uint(tokens[i + 1]) {
            Some(n) =>
              if n < 1 {
                return ParseError("选项 -m 的父提交序号必须是大于等于 1 的正整数，例如 -m 1 或 -m 2。")
              } else {
                mainline = Some(n)
              }
            None =>
              return ParseError("选项 -m 的参数必须是正整数（收到 " + tokens[i + 1] + "），例如 -m 1 或 -m 2。")
          }
          i = i + 2
        } else if tok.has_prefix("-") {
          return ParseError("不支持的 git cherry-pick 选项 " + tok + "。用法：git cherry-pick [-m <父提交序号>] <提交编号>。")
        } else {
          match target_opt {
            Some(_) =>
              return ParseError("参数过多，用法：git cherry-pick [-m <父提交序号>] <提交编号>。")
            None => target_opt = Some(tok)
          }
          i = i + 1
        }
      }
      match target_opt {
        Some(t) => GitCherryPick(t, mainline)
        None => ParseError("请指定要复制的提交编号，例如 git cherry-pick C3 或 git cherry-pick -m 1 C4。")
      }
    }
    "revert" => {
      let mut mainline : Int? = None
      let mut target_opt : String? = None
      let mut i = 2
      while i < tokens.length() {
        let tok = tokens[i]
        if tok == "-m" {
          if !(mainline is None) {
            return ParseError("选项 -m 重复指定，用法：git revert [-m <父提交序号>] <提交编号>。")
          }
          if i + 1 >= tokens.length() {
            return ParseError("选项 -m 后缺少父提交序号（从 1 开始），例如 git revert -m 1 C4。")
          }
          match parse_uint(tokens[i + 1]) {
            Some(n) =>
              if n < 1 {
                return ParseError("选项 -m 的父提交序号必须是大于等于 1 的正整数，例如 -m 1 或 -m 2。")
              } else {
                mainline = Some(n)
              }
            None =>
              return ParseError("选项 -m 的参数必须是正整数（收到 " + tokens[i + 1] + "），例如 -m 1 或 -m 2。")
          }
          i = i + 2
        } else if tok.has_prefix("-") {
          return ParseError("不支持的 git revert 选项 " + tok + "。用法：git revert [-m <父提交序号>] <提交编号>。")
        } else {
          match target_opt {
            Some(_) =>
              return ParseError("参数过多，用法：git revert [-m <父提交序号>] <提交编号>。")
            None => target_opt = Some(tok)
          }
          i = i + 1
        }
      }
      match target_opt {
        Some(t) => GitRevert(t, mainline)
        None => ParseError("请指定要反向撤销的提交编号，例如 git revert C3 或 git revert -m 1 C4。")
      }
    }
    "status" =>
      if tokens.length() > 2 {
        ParseError("git status 不支持额外参数或选项 " + tokens[2] + "。用法：git status")
      } else {
        GitStatus
      }
    "log" => {
      let mut all = false
      for i = 2; i < tokens.length(); i = i + 1 {
        let tok = tokens[i]
        if tok == "--all" {
          all = true
        } else {
          return ParseError("不支持的 git log 参数或选项 " + tok + "。支持：git log 或 git log --all。")
        }
      }
      GitLog(all)
    }
    "reflog" =>
      if tokens.length() > 2 {
        ParseError("git reflog 不支持额外参数或选项 " + tokens[2] + "。用法：git reflog")
      } else {
        GitReflog
      }
    "fetch" => {
      let mut pos_count = 0
      for i = 2; i < tokens.length(); i = i + 1 {
        let tok = tokens[i]
        if tok.has_prefix("-") {
          return ParseError("不支持的 git fetch 选项 " + tok + "。用法：git fetch [origin]")
        }
        pos_count = pos_count + 1
        if pos_count > 1 {
          return ParseError("参数过多，用法：git fetch [origin]")
        }
      }
      GitFetch
    }
    "push" => {
      let mut force = false
      let mut pos_count = 0
      for i = 2; i < tokens.length(); i = i + 1 {
        let tok = tokens[i]
        if tok == "-f" || tok == "--force" {
          force = true
        } else if tok.has_prefix("-") {
          return ParseError("不支持的 git push 选项 " + tok + "。用法：git push [-f|--force] [origin] [分支]")
        } else {
          pos_count = pos_count + 1
          if pos_count > 2 {
            return ParseError("参数过多，用法：git push [-f|--force] [origin] [分支]")
          }
        }
      }
      GitPush(force)
    }
    "stash" =>
      if tokens.length() == 2 {
        GitStashPush(None)
      } else if tokens[2] == "apply" {
        if tokens.length() > 3 {
          ParseError("git stash apply 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitStashApply
        }
      } else if tokens[2] == "pop" {
        if tokens.length() > 3 {
          ParseError("git stash pop 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitStashPop
        }
      } else if tokens[2] == "drop" {
        if tokens.length() == 3 {
          GitStashDrop(None)
        } else if tokens.length() == 4 {
          let arg = tokens[3]
          let chars : Array[Char] = []
          for ch in arg {
            chars.push(ch)
          }
          if chars.length() >= 9 &&
            chars[0] == 's' &&
            chars[1] == 't' &&
            chars[2] == 'a' &&
            chars[3] == 's' &&
            chars[4] == 'h' &&
            chars[5] == '@' &&
            chars[6] == '{' &&
            chars[chars.length() - 1] == '}' {
            let num_buf = StringBuilder()
            for j = 7; j < chars.length() - 1; j = j + 1 {
              num_buf.write_char(chars[j])
            }
            match parse_uint(num_buf.to_string()) {
              Some(n) => GitStashDrop(Some(n))
              None =>
                ParseError("无效的 stash 索引 " + arg + "，正确格式如 stash@{0}。")
            }
          } else {
            ParseError("无效的 git stash drop 参数 " + arg + "，用法：git stash drop 或 git stash drop stash@{0}。")
          }
        } else {
          ParseError("参数过多，用法：git stash drop [stash@{n}]。")
        }
      } else if tokens[2] == "list" {
        if tokens.length() > 3 {
          ParseError("git stash list 不接受额外参数 " + tokens[3] + "。")
        } else {
          GitStashList
        }
      } else if tokens[2] == "push" {
        let mut msg : String? = None
        let mut i = 3
        while i < tokens.length() {
          let tok = tokens[i]
          if tok == "-m" {
            if i + 1 >= tokens.length() {
              return ParseError("选项 -m 后缺少暂存说明，用法：git stash push -m \"说明\"。")
            }
            msg = Some(tokens[i + 1])
            i = i + 2
          } else if tok.has_prefix("-") {
            return ParseError("不支持的 git stash push 选项 " + tok + "。用法：git stash push [-m \"说明\"]。")
          } else {
            return ParseError("多余的参数 " + tok + "。用法：git stash push [-m \"说明\"]。")
          }
        }
        GitStashPush(msg)
      } else {
        ParseError("不支持的 stash 参数或子命令 " + tokens[2] + "。支持：git stash、git stash push -m \"说明\"、git stash apply、git stash pop、git stash drop [stash@{n}]、git stash list。")
      }
    "fsck" =>
      if tokens.length() > 2 {
        ParseError("git fsck（只读教学版）不支持额外参数或选项 " + tokens[2] + "。用法：git fsck")
      } else {
        GitFsck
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
