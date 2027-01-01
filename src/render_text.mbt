///|
/// 渲染文字版提交图（供 CLI 交互和 git log 使用）
pub fn render_log_graph(repo : Repo) -> String {
  let buf = StringBuilder()
  let mut num = repo.next_commit_num - 1
  while num >= 1 {
    let cid = "C" + num.to_string()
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
