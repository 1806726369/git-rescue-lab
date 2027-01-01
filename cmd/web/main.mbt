///|
/// 网页版 JSON 边界占位入口（供第 3 周编译到 JS/Wasm 供 index.html 调用）
fn json_escape(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
/// 演示用导出函数：在场景一上执行单条命令并返回 JSON 摘要
pub fn demo_exec_json(command_text : String) -> String {
  let sc = @lab.scenario_wrong_branch()
  let repo = (sc.init_repo)()
  let res = @lab.execute(repo, command_text)
  let ok_str = if res.ok { "true" } else { "false" }
  "{\"ok\":" +
  ok_str +
  ",\"output\":\"" +
  json_escape(res.output) +
  "\",\"explanation\":\"" +
  json_escape(res.explanation) +
  "\"}"
}
