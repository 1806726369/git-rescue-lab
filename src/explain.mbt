///|
/// 为常见危险状态生成中文警告
pub fn collect_warnings(repo : Repo, cmd : Command) -> Array[String] {
  let warnings : Array[String] = []
  match cmd {
    GitReset(Hard, _) =>
      warnings.push(
        "危险提示：git reset --hard 会直接覆盖暂存区和工作区未提交的改动；如果误丢提交，可用 git reflog 找回。",
      )
    GitPush(true) =>
      warnings.push(
        "高危操作：强推（--force）会覆盖远程仓库已有历史，可能抹掉队友的提交，本实验室已拦截该操作。",
      )
    GitRebase(_) =>
      warnings.push(
        "提示：rebase 会生成新的提交编号并改写当前分支历史，请勿对已推送给队友的公共分支执行 rebase。",
      )
    GitCommitAmend(_) =>
      warnings.push(
        "提示：git commit --amend 会用全新提交替代当前提交（旧提交进入平行宇宙），请勿对已推送的公共提交使用。",
      )
    GitCommit(_) =>
      match repo.head {
        Detached(_) =>
          warnings.push(
            "注意：你正在 detached HEAD（游离态）下提交，这个提交目前没有任何分支指向，切走后可能丢失。建议立刻用 git branch <新分支名> 保住它。",
          )
        Attached(_) => ()
      }
    _ => ()
  }
  warnings
}

///|
/// 构造统一失败结果（不修改原仓库）
pub fn fail_result(
  repo : Repo,
  output : String,
  explanation : String,
  warnings : Array[String]
) -> CommandResult {
  { ok: false, repo, output, explanation, warnings, events: [] }
}
