///|
/// 网页版会话状态（使用 Ref 持有当前场景、仓库、撤销快照栈与命令历史）
let session_scenario_id : Ref[String] = { val: "wrong-branch" }

///|
let session_repo : Ref[@lab.Repo?] = { val: None }

///|
let session_undo_stack : Ref[Array[@lab.Repo]] = { val: [] }

///|
let session_cmd_log : Ref[Array[String]] = { val: [] }

///|
/// 按 ID 查找场景（返回 None 表示自由沙盒模式）
fn find_scenario(id : String) -> @lab.Scenario? {
  for sc in @lab.all_scenarios() {
    if sc.id == id {
      return Some(sc)
    }
  }
  None
}

///|
/// 确保会话已初始化并返回当前 Repo
fn current_repo() -> @lab.Repo {
  match session_repo.val {
    Some(r) => r
    None => {
      let r = match find_scenario(session_scenario_id.val) {
        Some(sc) => (sc.init_repo)()
        None => @lab.Repo::new_basic()
      }
      session_repo.val = Some(r)
      r
    }
  }
}

///|
/// JSON 字符串转义
fn json_str(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ => buf.write_char(ch)
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
/// 序列化字符串数组为 JSON
fn json_str_array(arr : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < arr.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(json_str(arr[i]))
  }
  buf.write_char(']')
  buf.to_string()
}

///|
/// 序列化文件树 Map[String, Array[String]] 为 JSON 对象
fn json_tree(tree : Map[String, Array[String]]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  let mut first = true
  for k, v in tree {
    if !first {
      buf.write_char(',')
    }
    first = false
    buf.write_string(json_str(k))
    buf.write_char(':')
    buf.write_string(json_str_array(v))
  }
  buf.write_char('}')
  buf.to_string()
}

///|
/// 序列化单条 TraceEvent 为 JSON
fn json_event(ev : @lab.TraceEvent) -> String {
  match ev {
    CommitCreated(id, parents) =>
      "{\"type\":\"CommitCreated\",\"id\":" +
      json_str(id) +
      ",\"parents\":" +
      json_str_array(parents) +
      "}"
    BranchMoved(name, from_id, to_id) =>
      "{\"type\":\"BranchMoved\",\"name\":" +
      json_str(name) +
      ",\"from\":" +
      json_str(from_id) +
      ",\"to\":" +
      json_str(to_id) +
      "}"
    BranchCreated(name, cid) =>
      "{\"type\":\"BranchCreated\",\"name\":" +
      json_str(name) +
      ",\"commit\":" +
      json_str(cid) +
      "}"
    HeadChanged(target) =>
      "{\"type\":\"HeadChanged\",\"target\":" + json_str(target) + "}"
    ConflictRaised(files) =>
      "{\"type\":\"ConflictRaised\",\"files\":" + json_str_array(files) + "}"
    ConflictResolved(file) =>
      "{\"type\":\"ConflictResolved\",\"file\":" + json_str(file) + "}"
    RemoteSynced(name, cid) =>
      "{\"type\":\"RemoteSynced\",\"name\":" +
      json_str(name) +
      ",\"commit\":" +
      json_str(cid) +
      "}"
  }
}

///|
/// 序列化冲突列表为 JSON
fn json_conflicts(repo : @lab.Repo) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  let mut first = true
  match repo.merging {
    Some(m) =>
      for _, cf in m.conflicts {
        if !first {
          buf.write_char(',')
        }
        first = false
        buf.write_string(
          "{\"path\":" +
          json_str(cf.path) +
          ",\"ours\":" +
          json_str_array(cf.ours) +
          ",\"theirs\":" +
          json_str_array(cf.theirs) +
          ",\"resolved\":" +
          (if cf.resolved { "true" } else { "false" }) +
          "}",
        )
      }
    None => ()
  }
  match repo.rebasing {
    Some(rb) =>
      for _, cf in rb.conflicts {
        if !first {
          buf.write_char(',')
        }
        first = false
        buf.write_string(
          "{\"path\":" +
          json_str(cf.path) +
          ",\"ours\":" +
          json_str_array(cf.ours) +
          ",\"theirs\":" +
          json_str_array(cf.theirs) +
          ",\"resolved\":" +
          (if cf.resolved { "true" } else { "false" }) +
          "}",
        )
      }
    None => ()
  }
  buf.write_char(']')
  buf.to_string()
}

///|
/// 序列化整个 Repo 状态供网页版 SVG 图与面板渲染
fn json_repo(repo : @lab.Repo) -> String {
  let head_json = match repo.head {
    Attached(b) => {
      let cid = match repo.head_commit_id() {
        Some(c) => c
        None => ""
      }
      "{\"kind\":\"Attached\",\"value\":" +
      json_str(b) +
      ",\"commit\":" +
      json_str(cid) +
      "}"
    }
    Detached(cid) =>
      "{\"kind\":\"Detached\",\"value\":" +
      json_str(cid) +
      ",\"commit\":" +
      json_str(cid) +
      "}"
  }
  // commits 按编号升序输出（C1, C2, ...）
  let commits_buf = StringBuilder()
  commits_buf.write_char('[')
  let mut first_c = true
  for i = 1; i < repo.next_commit_num; i = i + 1 {
    let cid = "C" + i.to_string()
    match repo.commits.get(cid) {
      Some(c) => {
        if !first_c {
          commits_buf.write_char(',')
        }
        first_c = false
        commits_buf.write_string(
          "{\"id\":" +
          json_str(c.id) +
          ",\"parents\":" +
          json_str_array(c.parents) +
          ",\"message\":" +
          json_str(c.message) +
          "}",
        )
      }
      None => ()
    }
  }
  commits_buf.write_char(']')
  // branches
  let br_buf = StringBuilder()
  br_buf.write_char('[')
  let mut first_b = true
  for name, cid in repo.branches {
    if !first_b {
      br_buf.write_char(',')
    }
    first_b = false
    br_buf.write_string(
      "{\"name\":" + json_str(name) + ",\"commit\":" + json_str(cid) + "}",
    )
  }
  br_buf.write_char(']')
  // remote tracking branches
  let rem_buf = StringBuilder()
  rem_buf.write_char('[')
  let mut first_r = true
  match repo.remote {
    Some(rem) =>
      for name, cid in rem.tracking_branches {
        if !first_r {
          rem_buf.write_char(',')
        }
        first_r = false
        rem_buf.write_string(
          "{\"name\":" + json_str(name) + ",\"commit\":" + json_str(cid) + "}",
        )
      }
    None => ()
  }
  rem_buf.write_char(']')
  "{\"head\":" +
  head_json +
  ",\"commits\":" +
  commits_buf.to_string() +
  ",\"branches\":" +
  br_buf.to_string() +
  ",\"remote_branches\":" +
  rem_buf.to_string() +
  ",\"worktree\":" +
  json_tree(repo.worktree) +
  ",\"index\":" +
  json_tree(repo.index) +
  ",\"conflicts\":" +
  json_conflicts(repo) +
  ",\"merging\":" +
  (if repo.merging is Some(_) { "true" } else { "false" }) +
  ",\"rebasing\":" +
  (if repo.rebasing is Some(_) { "true" } else { "false" }) +
  "}"
}

///|
/// 构造统一响应 JSON（含命令反馈、目标判定、撤销可用性与完整仓库快照）
fn build_response_json(
  ok : Bool,
  command : String,
  output : String,
  explanation : String,
  warnings : Array[String],
  events : Array[@lab.TraceEvent],
  repo : @lab.Repo
) -> String {
  let ev_buf = StringBuilder()
  ev_buf.write_char('[')
  for i = 0; i < events.length(); i = i + 1 {
    if i > 0 {
      ev_buf.write_char(',')
    }
    ev_buf.write_string(json_event(events[i]))
  }
  ev_buf.write_char(']')
  let goal_json = match find_scenario(session_scenario_id.val) {
    Some(sc) => {
      let g = (sc.check_goal)(repo)
      "{\"passed\":" +
      (if g.passed { "true" } else { "false" }) +
      ",\"summary\":" +
      json_str(g.summary) +
      ",\"details\":" +
      json_str_array(g.details) +
      "}"
    }
    None =>
      "{\"passed\":false,\"summary\":\"自由沙盒模式：随便试错，随时撤销。\",\"details\":[]}"
  }
  "{\"ok\":" +
  (if ok { "true" } else { "false" }) +
  ",\"scenario_id\":" +
  json_str(session_scenario_id.val) +
  ",\"command\":" +
  json_str(command) +
  ",\"output\":" +
  json_str(output) +
  ",\"explanation\":" +
  json_str(explanation) +
  ",\"warnings\":" +
  json_str_array(warnings) +
  ",\"events\":" +
  ev_buf.to_string() +
  ",\"can_undo\":" +
  (if session_undo_stack.val.length() > 0 { "true" } else { "false" }) +
  ",\"command_log\":" +
  json_str_array(session_cmd_log.val) +
  ",\"goal\":" +
  goal_json +
  ",\"repo\":" +
  json_repo(repo) +
  "}"
}

///|
/// 导出函数 1：列出全部 6 个救援场景元数据 + 自由沙盒模式
#export_name("list_scenarios_json")
pub fn list_scenarios_json() -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  let scenarios = @lab.all_scenarios()
  for i = 0; i < scenarios.length(); i = i + 1 {
    let sc = scenarios[i]
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(
      "{\"id\":" +
      json_str(sc.id) +
      ",\"title\":" +
      json_str(sc.title) +
      ",\"background\":" +
      json_str(sc.background) +
      ",\"goal\":" +
      json_str(sc.goal) +
      ",\"reference_commands\":" +
      json_str_array(sc.reference_commands) +
      ",\"teaching_points\":" +
      json_str_array(sc.teaching_points) +
      "}",
    )
  }
  buf.write_string(
    ",{\"id\":\"sandbox\",\"title\":\"自由沙盒模式\",\"background\":\"从干净仓库 C1 起步，自由练习分支、合并、重置与变基。\",\"goal\":\"无固定目标，可随时撤销试错。\",\"reference_commands\":[],\"teaching_points\":[\"可搭配 edit 与 git add 体验完整三区流转。\"]}]",
  )
  buf.to_string()
}

///|
/// 导出函数 2：加载指定场景并重置撤销栈
#export_name("load_scenario_json")
pub fn load_scenario_json(id : String) -> String {
  session_scenario_id.val = id
  session_undo_stack.val = []
  session_cmd_log.val = []
  let repo = match find_scenario(id) {
    Some(sc) => (sc.init_repo)()
    None => @lab.Repo::new_basic()
  }
  session_repo.val = Some(repo)
  build_response_json(
    true,
    "",
    "已加载场景，可以开始输入 Git 命令。",
    "点击左侧快捷命令或直接输入真实 Git 命令，系统会实时解释每一步的影响。",
    [],
    [],
    repo,
  )
}

///|
/// 导出函数 3：执行单条命令并更新会话状态与撤销栈
#export_name("exec_command_json")
pub fn exec_command_json(command_text : String) -> String {
  let old_repo = current_repo()
  let res = @lab.execute(old_repo, command_text)
  if res.repo != old_repo {
    session_undo_stack.val.push(old_repo)
    session_cmd_log.val.push(command_text)
    session_repo.val = Some(res.repo)
  }
  build_response_json(
    res.ok,
    command_text,
    res.output,
    res.explanation,
    res.warnings,
    res.events,
    res.repo,
  )
}

///|
/// 导出函数 4：撤销上一步（从深拷贝快照栈回退）
#export_name("undo_json")
pub fn undo_json() -> String {
  let stack = session_undo_stack.val
  if stack.length() == 0 {
    let r = current_repo()
    return build_response_json(
      false,
      "undo",
      "已经回到场景初始状态，没有可撤销的步骤。",
      "撤销栈为空。",
      [],
      [],
      r,
    )
  }
  let prev = stack.pop()
  let _ = session_cmd_log.val.pop()
  match prev {
    Some(p) => {
      session_repo.val = Some(p)
      build_response_json(
        true,
        "undo",
        "已撤销上一步操作，仓库恢复到上一个快照。",
        "由于核心采用不可变快照栈，撤销可以无损还原所有指针、暂存区和工作区。",
        [],
        [],
        p,
      )
    }
    None =>
      build_response_json(false, "undo", "撤销失败。", "状态异常。", [], [], current_repo())
  }
}

///|
/// 导出函数 5：重置当前场景
#export_name("reset_scenario_json")
pub fn reset_scenario_json() -> String {
  load_scenario_json(session_scenario_id.val)
}

///|
/// 导出函数 6：按换行分隔的命令序列自动重演（供分享链接回放使用）
#export_name("replay_commands_json")
pub fn replay_commands_json(commands_text : String) -> String {
  let _ = load_scenario_json(session_scenario_id.val)
  let buf = StringBuilder()
  let cmds : Array[String] = []
  for ch in commands_text {
    if ch == '\n' {
      let line = buf.to_string()
      if line.length() > 0 {
        cmds.push(line)
      }
      buf.reset()
    } else if ch != '\r' {
      buf.write_char(ch)
    }
  }
  let tail = buf.to_string()
  if tail.length() > 0 {
    cmds.push(tail)
  }
  let mut last_json = get_state_json()
  for c in cmds {
    last_json = exec_command_json(c)
  }
  last_json
}

///|
/// 导出函数 7：读取当前状态快照 JSON
#export_name("get_state_json")
pub fn get_state_json() -> String {
  let r = current_repo()
  build_response_json(true, "", "", "当前仓库状态已加载。", [], [], r)
}
