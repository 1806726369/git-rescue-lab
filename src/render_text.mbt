///|
/// 从给定起始提交集合沿 parents 做 BFS，收集所有可达提交编号
fn collect_reachable_commits(
  repo : Repo,
  seeds : Array[String]
) -> Map[String, Bool] {
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = []
  for s in seeds {
    if s.length() > 0 && !visited.contains(s) {
      queue.push(s)
    }
  }
  let mut idx = 0
  while idx < queue.length() {
    let cur = queue[idx]
    idx = idx + 1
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
  visited
}

///|
/// 渲染文字版提交图：默认仅展示 HEAD 可达提交；include_all=true 时展示所有分支及追踪分支可达提交（仍排除孤儿/不可达提交）
pub fn render_log_graph_with_opts(repo : Repo, include_all : Bool) -> String {
  let seeds : Array[String] = []
  match repo.head_commit_id() {
    Some(hcid) => seeds.push(hcid)
    None => ()
  }
  if include_all {
    for _, bcid in repo.branches {
      seeds.push(bcid)
    }
    match repo.remote {
      Some(r) =>
        for _, tcid in r.tracking_branches {
          seeds.push(tcid)
        }
      None => ()
    }
  }
  let reachable = collect_reachable_commits(repo, seeds)
  let buf = StringBuilder()
  let mut num = repo.next_commit_num - 1
  while num >= 1 {
    let cid = "C" + num.to_string()
    if !reachable.contains(cid) {
      num = num - 1
      continue
    }
    match repo.commits.get(cid) {
      None => ()
      Some(c) => {
        let refs : Array[String] = []
        match repo.head {
          Attached(b) =>
            match repo.branches.get(b) {
              Some(bcid) => if bcid == cid { refs.push("HEAD -> " + b) }
              None => ()
            }
          Detached(hcid) => if hcid == cid { refs.push("HEAD (游离)") }
        }
        for b, bcid in repo.branches {
          if bcid == cid {
            let mut already = false
            match repo.head {
              Attached(hb) => if hb == b { already = true }
              Detached(_) => ()
            }
            if !already {
              refs.push(b)
            }
          }
        }
        match repo.remote {
          Some(r) =>
            for tb, tcid in r.tracking_branches {
              if tcid == cid {
                refs.push(tb)
              }
            }
          None => ()
        }
        buf.write_string("* " + cid)
        if refs.length() > 0 {
          buf.write_string(" (")
          for i = 0; i < refs.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string(refs[i])
          }
          buf.write_string(")")
        }
        buf.write_string(" " + c.message)
        if c.parents.length() > 0 {
          buf.write_string("  [父提交: ")
          for i = 0; i < c.parents.length(); i = i + 1 {
            if i > 0 {
              buf.write_string(", ")
            }
            buf.write_string(c.parents[i])
          }
          buf.write_string("]")
        }
        buf.write_string("\n")
      }
    }
    num = num - 1
  }
  buf.to_string()
}

///|
/// 渲染文字版提交图（默认仅显示当前 HEAD 可达历史，供 CLI 演示与 git log 使用）
pub fn render_log_graph(repo : Repo) -> String {
  render_log_graph_with_opts(repo, false)
}

///|
/// 将 0..15 转为小写十六进制字符
fn hex_nibble(n : Int) -> Char {
  match n {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
/// RFC 8259 JSON 字符串转义：完整转义引号、反斜杠及全部 U+0000–U+001F 控制字符，原样保留中文与 Unicode
pub fn json_str(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ => {
        let code = ch.to_int()
        if code == 8 {
          buf.write_string("\\b")
        } else if code == 12 {
          buf.write_string("\\f")
        } else if code >= 0 && code < 32 {
          buf.write_string("\\u00")
          buf.write_char(hex_nibble(code / 16))
          buf.write_char(hex_nibble(code % 16))
        } else {
          buf.write_char(ch)
        }
      }
    }
  }
  buf.write_char('"')
  buf.to_string()
}
