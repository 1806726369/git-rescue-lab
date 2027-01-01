///|
/// CLI 演示入口：演练场景一并打印每步中文解释与文字提交图
fn main {
  let sc = @lab.scenario_wrong_branch()
  println("=== " + sc.title + " ===")
  println("背景：" + sc.background)
  println("目标：" + sc.goal)
  println("")
  let mut repo = (sc.init_repo)()
  println("【初始提交图】")
  println(@lab.render_log_graph(repo))
  for cmd in sc.reference_commands {
    println(">>> " + cmd)
    let res = @lab.execute(repo, cmd)
    repo = res.repo
    println("输出：" + res.output)
    println("解释：" + res.explanation)
    for w in res.warnings {
      println("警告：" + w)
    }
    println("")
  }
  println("【救援后提交图】")
  println(@lab.render_log_graph(repo))
  let check = (sc.check_goal)(repo)
  println("【目标判定】" + check.summary)
  for d in check.details {
    println("  " + d)
  }
}
