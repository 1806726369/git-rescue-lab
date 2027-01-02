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
/// JSON 字符串转义（复用 src/ 的完整 RFC 8259 转义实现，覆盖全部 U+0000–U+001F 控制字符）
fn json_str(s : String) -> String {
  @lab.json_str(s)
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
  for _, cf in repo.stash_conflicts {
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
  buf.write_char(']')
  buf.to_string()
}

///|
/// 序列化 reflog 倒序时间坐标（HEAD@{0}, HEAD@{1}, ...），供平行宇宙提交图标注
fn json_reflog(repo : @lab.Repo) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  let mut idx = repo.reflog.length() - 1
  let mut step = 0
  while idx >= 0 {
    if step > 0 {
      buf.write_char(',')
    }
    let e = repo.reflog[idx]
    let ref_name = "HEAD@{" + step.to_string() + "}"
    buf.write_string(
      "{\"ref\":" +
      json_str(ref_name) +
      ",\"commit\":" +
      json_str(e.commit_id) +
      ",\"action\":" +
      json_str(e.action) +
      "}",
    )
    idx = idx - 1
    step = step + 1
  }
  buf.write_char(']')
  buf.to_string()
}

///|
/// 计算两棵文件树之间有差异的文件数（供三区流转透视条精确渲染）
fn count_tree_diff(
  a : Map[String, Array[String]],
  b : Map[String, Array[String]]
) -> Int {
  let keys : Map[String, Bool] = Map([])
  for k, _ in a {
    keys[k] = true
  }
  for k, _ in b {
    keys[k] = true
  }
  let mut diff = 0
  for k, _ in keys {
    if a.get(k) != b.get(k) {
      diff = diff + 1
    }
  }
  diff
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
  let rem_buf = StringBuilder()
  rem_buf.write_char('[')
  let mut first_r = true
  let srv_buf = StringBuilder()
  srv_buf.write_char('[')
  let mut first_s = true
  match repo.remote {
    Some(rem) => {
      for name, cid in rem.tracking_branches {
        if !first_r {
          rem_buf.write_char(',')
        }
        first_r = false
        rem_buf.write_string(
          "{\"name\":" + json_str(name) + ",\"commit\":" + json_str(cid) + "}",
        )
      }
      for name, cid in rem.remote_branches {
        if !first_s {
          srv_buf.write_char(',')
        }
        first_s = false
        srv_buf.write_string(
          "{\"name\":" + json_str(name) + ",\"commit\":" + json_str(cid) + "}",
        )
      }
    }
    None => ()
  }
  rem_buf.write_char(']')
  srv_buf.write_char(']')
  let head_tree : Map[String, Array[String]] = match repo.head_commit_id() {
    Some(hcid) =>
      match repo.commits.get(hcid) {
        Some(c) => c.tree
        None => Map([])
      }
    None => Map([])
  }
  let unstaged_count = count_tree_diff(repo.worktree, repo.index)
  let staged_count = count_tree_diff(repo.index, head_tree)
  "{\"head\":" +
  head_json +
  ",\"commits\":" +
  commits_buf.to_string() +
  ",\"branches\":" +
  br_buf.to_string() +
  ",\"remote_branches\":" +
  rem_buf.to_string() +
  ",\"remote_server_branches\":" +
  srv_buf.to_string() +
  ",\"reflog\":" +
  json_reflog(repo) +
  ",\"worktree\":" +
  json_tree(repo.worktree) +
  ",\"index\":" +
  json_tree(repo.index) +
  ",\"head_tree\":" +
  json_tree(head_tree) +
  ",\"unstaged_count\":" +
  unstaged_count.to_string() +
  ",\"staged_count\":" +
  staged_count.to_string() +
  ",\"stash_count\":" +
  repo.stash.length().to_string() +
  ",\"conflicts\":" +
  json_conflicts(repo) +
  ",\"merging\":" +
  (if repo.merging is Some(_) { "true" } else { "false" }) +
  ",\"rebasing\":" +
  (if repo.rebasing is Some(_) { "true" } else { "false" }) +
  "}"
}

///|
/// 为 10 个场景提供「案发现场推理模式」的求助消息、三级线索与真相复盘（纯导出层扩展，不触碰 src/）
fn scenario_forensics_json(id : String) -> String {
  match id {
    "wrong-branch" =>
      "{\"sender\":\"后端队友 · 阿杰\",\"distress_msg\":\"救命！我刚才写完半成品顺手就 commit 了，发完才发现右下角写着 main……待会测试同学就要拉 main 发预发环境，能不能神不知鬼不觉把这次提交挪去 feature，让 main 干干净净像没发生过一样？\",\"clues\":[\"一级线索（排查方向）：先敲 git log 和 git branch，看看当前 main 指在哪个提交、feature 分支存不存在。\",\"二级线索（关键证据）：误提交 C3 已经落在了 main 上，但分支只是指针——先建一个 feature 分支把 C3 拴住，再把 main 往回拨一步。\",\"三级线索（完整目标）：把误提交 C3 保存在 feature 分支，同时让 main 恢复到 C2（目标清单已解锁）。\"],\"debrief\":\"这是最常见的「切错分支就提交」事故：你在 main 上直接产生了 C3。因为分支本质只是指向提交的指针，先 git branch feature 保住 C3，再把 main 回退到 C2，就能无损恢复现场。\"}"
    "lost-reset" =>
      "{\"sender\":\"前端队友 · 小林\",\"distress_msg\":\"完了完了！！我刚才想撤回点东西，照网上复制了条 git reset --hard HEAD~2，一回车昨天熬夜写的两个提交全从 git log 里蒸发了！10 分钟后组长要拉代码看进度，能救回来吗？！\",\"clues\":[\"一级线索（排查方向）：git log 看不见不代表提交真的被删了——试试 git reflog，查一下 HEAD 最近是怎么跳走的。\",\"二级线索（关键证据）：留意提交图里半透明的「平行宇宙」和 reflog 里的 C4 编号：reset --hard 只是挪走了指针，C3/C4 还在仓库里。\",\"三级线索（完整目标）：通过 git reflog 找回 C4，并让 main（或新建的 rescue 分支）重新指向 C4（目标清单已解锁）。\"],\"debrief\":\"刚才的 git reset --hard HEAD~2 把 main 从 C4 强行拨回了 C2，所以 git log 顺着 main 找不到 C3 和 C4。但 Git 几乎不会立刻删掉提交对象，通过 reflog 坐标找到 C4 并重新把分支指回去，熬夜写的代码完好无损。\"}"
    "merge-conflict" =>
      "{\"sender\":\"发版值班 · 老周\",\"distress_msg\":\"上线前我要把 feature 合进 main，结果一合并满屏报错，打开 app.txt 里面冒出一堆 <<<<<<< 和 =======，我完全不敢乱删……现在卡在这动弹不得，快帮我把这两个分支顺利合完！\",\"clues\":[\"一级线索（排查方向）：先敲 git status 和 git log 看看 main 和 feature 各自改了什么，再试着把 feature 合并进来观察冲突提示。\",\"二级线索（关键证据）：main（8080 端口）和 feature（9090 端口）改了同一文件。在右侧冲突面板（或 resolve 命令）选定保留内容后，记得必须 git add 再 git commit。\",\"三级线索（完整目标）：在 main 上合并 feature，解决 app.txt 冲突并完成双父合并提交，无残留冲突（目标清单已解锁）。\"],\"debrief\":\"main 和 feature 基于 C1 分别改了 app.txt，Git 无法替你决定保留哪份改动，所以暂停合并并写入冲突标记。标准闭环是「解决冲突 → git add 暂存 → git commit 生成双父合并提交」（若想重来，随时可用 git merge --abort 安全退回）。\"}"
    "detached-head" =>
      "{\"sender\":\"救火队友 · 小陈\",\"distress_msg\":\"刚才线上报了个急 Bug，我 checkout 到旧版本排查，顺手改好还 commit 了。结果切分支前 Git 弹出红字警告说我在什么 detached HEAD，我一直接切回 main 是不是刚刚的修复就没了？！\",\"clues\":[\"一级线索（排查方向）：先运行 git status 和 git log，看看 HEAD 现在到底指在分支上，还是悬空指在某个提交上。\",\"二级线索（关键证据）：你刚提交的 C3 没有任何分支指针拴着，直接切回 main 它就会变成孤儿提交。先在当前位置建个新分支（如 rescue）固定住它。\",\"三级线索（完整目标）：新建分支保住游离提交 C3，并让 HEAD 回到正常分支状态（目标清单已解锁）。\"],\"debrief\":\"直接 checkout 到历史提交会进入 detached HEAD（游离态），此时新产生的提交 C3 只有 HEAD 孤零零指着。第一时间用 git branch rescue（或 git checkout -b rescue）给它拴上分支指针，切走就再也不会丢。\"}"
    "rebase-abort" =>
      "{\"sender\":\"实习生 · 小吴\",\"distress_msg\":\"听同事说 rebase 能让提交记录更好看，结果我一敲完就开始弹冲突，手忙脚乱改了一半现在彻底乱套了，连自己在哪个分支都看不清了……能先把仓库安全退回变基之前（或者帮我彻底收拾完）吗？\",\"clues\":[\"一级线索（排查方向）：先用 git status 确认当前是不是正卡在 rebase 暂停状态，以及原来所在的分支是哪一个。\",\"二级线索（关键证据）：rebase 到一半随时有逃生舱：直接 git rebase --abort 可以一秒无损回到变基前；想进阶修完则先 resolve 冲突，再 git add 和 git rebase --continue。\",\"三级线索（完整目标）：安全中止 rebase 回到 feature -> C3，或解决冲突并完成 rebase --continue（目标清单已解锁）。\"],\"debrief\":\"rebase 本质是把旧提交逐个复制到新基底上重放，中途遇冲突会暂停在游离态。越改越乱时，git rebase --abort 永远能完整回滚到变基前；若选择解决冲突并 --continue，被替换的旧提交也仍会留在平行宇宙里可供对照。\"}"
    "push-rejected" =>
      "{\"sender\":\"同组队友 · 阿明\",\"distress_msg\":\"下班前想把今天的代码 push 上去，结果终端直接报 [rejected] (fetch first) 把我拒了！组长刚说千万别手贱加 --force，不然明天我就得请全组喝奶茶……现在到底该怎么把代码安全推上去？\",\"clues\":[\"一级线索（排查方向）：先别强推！试试 git fetch 把远端最新情况拉到本地追踪分支，再用 git log 看看本地 main 和 origin/main 是怎么分叉的。\",\"二级线索（关键证据）：远端已经有队友的新提交 C3，你本地有 C2。先用 git merge origin/main 或 git rebase origin/main 把队友提交整合进来，再正常 git push。\",\"三级线索（完整目标）：先 git fetch 同步远程追踪分支，整合 origin/main 且不丢本地提交后成功 git push（目标清单已解锁）。\"],\"debrief\":\"push 被拒绝不是 Git 故障，而是保护机制防止你覆盖远端队友的新提交 C3。先 git fetch 更新 origin/main，再用 merge 或 rebase 整合双方改动，最后正常 git push，就能既保住本地提交又保护团队历史。\"}"
    "amend-forgot" =>
      "{\"sender\":\"后端队友 · 阿凯\",\"distress_msg\":\"社死了……刚才急着提 PR 顺手敲了个 git commit -m '修了个bug'，敲完才发现关键的 config.txt 压根忘了 git add！组长最烦提交记录里多出一堆 '补漏文件' 垃圾提交，能不能把这次提交原地改漂亮？\",\"clues\":[\"一级线索（排查方向）：先敲 git status 和 git log 看看，工作区里躺着没暂存的 config.txt，而 C2 的提交信息也不规范。\",\"二级线索（关键证据）：先把漏掉的文件 git add config.txt，然后用 git commit --amend -m \\\"修复支付超时配置\\\" 原地替换 C2，而不是再堆一个 C3。\",\"三级线索（完整目标）：把 config.txt 补进最近一次提交并修正提交信息，确保新提交的父提交仍直接是 C1（目标清单已解锁）。\"],\"debrief\":\"git commit --amend 本质不是原地篡改旧对象，而是基于相同父提交 C1 和新暂存区生成全新提交 C3，旧的 C2 优雅退居平行宇宙。本地未 push 的提交用 --amend 是保持历史整洁的利器。\"}"
    "stash-hotfix" =>
      "{\"sender\":\"运维值班 · 老林\",\"distress_msg\":\"线上支付超时告警炸了！我已经把紧急修复推到 hotfix 分支了，你快把 hotfix 合进 main！啥？你本地还有写到一半的半成品不能提交，merge 也被拦住了？别把半成品删了，赶紧找个地方先存起来！\",\"clues\":[\"一级线索（排查方向）：先敲 git status 看看工作区里有哪些未提交的半成品文件，以及为什么直接 git merge hotfix 会被拦截。\",\"二级线索（关键证据）：用 git stash 把半成品先收进储物柜，工作区干净后立刻 git merge hotfix，再用 git stash pop 把半成品取回来。\",\"三级线索（完整目标）：stash 收起半成品 -> 合并 hotfix(C3) -> stash pop 恢复并解决 app.txt 冲突 -> git add 与 git commit 收尾（目标清单已解锁）。\"],\"debrief\":\"开发到一半遇到紧急热修复是高频真实场景：git stash 把未提交改动安全收进栈里，腾出干净工作区合入 hotfix；随后 git stash pop 恢复进度，哪怕与热修复撞车触发冲突，也能按 resolve -> git add -> git commit 稳妥闭环。\"}"
    "deleted-branch" =>
      "{\"sender\":\"搜索组 · 阿凯\",\"distress_msg\":\"手滑了！我切回 main 准备清理旧分支，结果顺手把还没合的 feature/search 给 git branch -D 删掉了！两天写的模糊搜索代码全在里面，明天一早就要提测，救命！！\",\"clues\":[\"一级线索（排查方向）：先运行 git branch 确认本地还剩哪些分支，再跑 git reflog 翻看 HEAD 切回 main 之前停在哪条提交。\",\"二级线索（关键证据）：reflog 里 checkout 离开 feature/search 之前的最后一条提交就是最新进度（对应 HEAD@{1}），也可以用 git fsck 看到不可达提交。\",\"三级线索（完整目标）：新建一个指向 C4 的分支（如 git branch recover C4 或 git branch feature/search HEAD@{1}），同时保持 main 指向 C2 不变（目标清单已解锁）。\"],\"debrief\":\"git branch -D 只删掉了指向 C4 的标签，提交对象 C3、C4 仍完整留在对象库里。通过 reflog 定位到切出前的最后提交 C4 并重新挂上分支指针，两天的工作毫发无损地回来了。\"}"
    "gc-purged" =>
      "{\"sender\":\"结算组 · 婉清\",\"distress_msg\":\"出大事了……上个月删掉的 feature/billing 对账分支现在财务突然要复用，我照着老经验敲了 git reflog 和 git fsck，里面居然干干净净什么都没有！本地是不是彻底找不回来了？难道只能重写吗？！\",\"clues\":[\"一级线索（排查方向）：先敲 git reflog 和 git fsck 亲自确认——本案模拟了 reflog 过期且 GC 回收后的状态，本地对象库确实已无 dangling 提交。\",\"二级线索（关键证据）：本地彻底无解时，立刻检查外部/远端备份！试试 git fetch 再用 git branch -a 看看远端 origin 有没有留着备份分支。\",\"三级线索（完整目标）：git fetch 拉回远端备份 origin/backup/billing（C3），再新建本地恢复分支（如 git branch recover origin/backup/billing）并保持 main 在 C2（目标清单已解锁）。\"],\"debrief\":\"与场景九形成鲜明对照：reflog 并非永久保险箱，一旦过期并被 GC 清理，本地对象就真的不可逆地消失了（本案以教学模拟规则呈现）。真正能兜底的是远端备份与及时推送——git fetch 拉回 origin/backup/billing 后成功恢复了全部对账代码。\"}"
    _ => "null"
  }
}

///|
/// 构造统一响应 JSON（含命令反馈、目标判定、撤销可用性与完整仓库快照）
fn build_response_json(
  ok : Bool,
  state_changed : Bool,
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
  ",\"state_changed\":" +
  (if state_changed { "true" } else { "false" }) +
  ",\"undo_depth\":" +
  session_undo_stack.val.length().to_string() +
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
/// 导出函数 1：列出全部 6 个救援场景元数据（含案发现场推理扩展字段）+ 自由沙盒模式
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
      ",\"difficulty\":" +
      json_str(sc.difficulty) +
      ",\"topic\":" +
      json_str(sc.topic) +
      ",\"estimated_steps\":" +
      sc.estimated_steps.to_string() +
      ",\"background\":" +
      json_str(sc.background) +
      ",\"goal\":" +
      json_str(sc.goal) +
      ",\"reference_commands\":" +
      json_str_array(sc.reference_commands) +
      ",\"teaching_points\":" +
      json_str_array(sc.teaching_points) +
      ",\"forensics\":" +
      scenario_forensics_json(sc.id) +
      "}",
    )
  }
  buf.write_string(
    ",{\"id\":\"sandbox\",\"title\":\"自由沙盒模式\",\"difficulty\":\"自由\",\"topic\":\"自由练习\",\"estimated_steps\":0,\"background\":\"从干净仓库 C1 起步，自由练习分支、合并、重置与变基。\",\"goal\":\"无固定目标，可随时撤销试错。\",\"reference_commands\":[],\"teaching_points\":[\"可搭配 edit 与 git add 体验完整三区流转。\"],\"forensics\":null}]",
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
    false,
    "",
    "已加载场景，可以开始输入 Git 命令排查现场。",
    "建议先敲 git status / git log / git reflog 摸清仓库现状，系统会实时解释每一步的影响。",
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
  let changed = res.repo != old_repo
  if changed {
    session_undo_stack.val.push(old_repo)
    session_cmd_log.val.push(command_text)
    session_repo.val = Some(res.repo)
  }
  build_response_json(
    res.ok,
    changed,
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
      build_response_json(false, false, "undo", "撤销失败。", "状态异常。", [], [], current_repo())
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
  build_response_json(true, false, "", "", "当前仓库状态已加载。", [], [], r)
}
