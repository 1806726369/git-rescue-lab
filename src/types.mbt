///|
/// 提交对象：使用 C1、C2 等可读编号
#derive(Debug, Eq)
pub struct Commit {
  id : String
  parents : Array[String]
  message : String
  tree : Map[String, Array[String]]
}

///|
/// HEAD 状态：附着在分支上，或处于游离状态
#derive(Debug, Eq)
pub(all) enum Head {
  Attached(String)
  Detached(String)
}

///|
/// HEAD 移动记录，供 git reflog 使用
#derive(Debug, Eq)
pub struct ReflogEntry {
  commit_id : String
  action : String
}

///|
/// 冲突文件记录
#derive(Debug, Eq)
pub struct ConflictFile {
  path : String
  ours : Array[String]
  theirs : Array[String]
  resolved : Bool
}

///|
/// 合并进行中状态
#derive(Debug, Eq)
pub struct MergeState {
  target_branch : String
  merge_head : String
  orig_head : String
  conflicts : Map[String, ConflictFile]
}

///|
/// Rebase 进行中状态（供 --continue 与 --abort 使用）
#derive(Debug, Eq)
pub struct RebaseState {
  orig_branch : String?
  orig_head : String
  onto : String
  todo : Array[String]
  current : String?
  conflicts : Map[String, ConflictFile]
}

///|
/// 模拟远程状态（仅场景六使用）
#derive(Debug, Eq)
pub struct RemoteState {
  remote_branches : Map[String, String]
  tracking_branches : Map[String, String]
  remote_commits : Map[String, Commit]
}

///|
/// Stash 暂存条目（保存工作区、暂存区与基线提交树，供 git stash pop 三方合并使用）
#derive(Debug, Eq)
pub struct StashEntry {
  base_commit : String
  base_tree : Map[String, Array[String]]
  worktree : Map[String, Array[String]]
  index : Map[String, Array[String]]
  message : String
}

///|
/// 虚拟仓库完整状态
#derive(Debug, Eq)
pub struct Repo {
  commits : Map[String, Commit]
  mut next_commit_num : Int
  branches : Map[String, String]
  mut head : Head
  index : Map[String, Array[String]]
  worktree : Map[String, Array[String]]
  reflog : Array[ReflogEntry]
  stash : Array[StashEntry]
  stash_conflicts : Map[String, ConflictFile]
  mut remote : RemoteState?
  mut merging : MergeState?
  mut rebasing : RebaseState?
}

///|
/// Reset 模式
#derive(Debug, Eq)
pub(all) enum ResetMode {
  Soft
  Mixed
  Hard
}

///|
/// 冲突解决策略（供 CLI 辅助命令使用）
#derive(Debug, Eq)
pub(all) enum ResolveChoice {
  Ours
  Theirs
  Both
}

///|
/// 解析后的结构化命令
#derive(Debug, Eq)
pub(all) enum Command {
  GitAdd(String)
  GitCommit(String)
  GitCommitAmend(String?)
  GitStashPush(String?)
  GitStashApply
  GitStashPop
  GitStashDrop(Int?)
  GitStashList
  GitFsck
  GitBranchList(Bool)
  GitBranchCreate(String, String?)
  GitBranchDelete(String, Bool)
  GitCheckout(String, Bool, String?)
  GitReset(ResetMode, String)
  GitMerge(String)
  GitMergeAbort
  GitRebase(String)
  GitRebaseAbort
  GitRebaseContinue
  GitCherryPick(String, Int?)
  GitRevert(String, Int?)
  GitStatus
  GitLog(Bool)
  GitReflog
  GitFetch
  GitPush(Bool)
  LabEdit(String, String)
  LabResolve(String, ResolveChoice)
  Unsupported(String, String)
  ParseError(String)
}

///|
/// 轨迹事件（供网页版 SVG 动画消费）
#derive(Debug, Eq)
pub(all) enum TraceEvent {
  CommitCreated(String, Array[String])
  BranchMoved(String, String, String)
  BranchCreated(String, String)
  HeadChanged(String)
  ConflictRaised(Array[String])
  ConflictResolved(String)
  RemoteSynced(String, String)
}

///|
/// 命令执行结果
#derive(Debug, Eq)
pub struct CommandResult {
  ok : Bool
  repo : Repo
  output : String
  explanation : String
  warnings : Array[String]
  events : Array[TraceEvent]
}

///|
/// 场景目标判定结果
#derive(Debug, Eq)
pub struct GoalCheckResult {
  passed : Bool
  summary : String
  details : Array[String]
}

///|
/// 救援场景定义
pub struct Scenario {
  id : String
  title : String
  difficulty : String
  topic : String
  estimated_steps : Int
  background : String
  goal : String
  reference_commands : Array[String]
  teaching_points : Array[String]
  init_repo : () -> Repo
  check_goal : (Repo) -> GoalCheckResult
}

///|
/// 深拷贝工具：复制字符串数组
pub fn clone_lines(lines : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for line in lines {
    out.push(line)
  }
  out
}

///|
/// 深拷贝工具：复制文件树
pub fn clone_tree(
  tree : Map[String, Array[String]]
) -> Map[String, Array[String]] {
  let out : Map[String, Array[String]] = Map([])
  for k, v in tree {
    out[k] = clone_lines(v)
  }
  out
}

///|
/// 深拷贝工具：复制 Commit
pub fn Commit::clone(self : Commit) -> Commit {
  {
    id: self.id,
    parents: clone_lines(self.parents),
    message: self.message,
    tree: clone_tree(self.tree),
  }
}

///|
/// 深拷贝工具：复制 ConflictFile Map
fn clone_conflicts(
  conflicts : Map[String, ConflictFile]
) -> Map[String, ConflictFile] {
  let out : Map[String, ConflictFile] = Map([])
  for k, v in conflicts {
    out[k] = {
      path: v.path,
      ours: clone_lines(v.ours),
      theirs: clone_lines(v.theirs),
      resolved: v.resolved,
    }
  }
  out
}

///|
/// 深拷贝工具：复制整个 Repo，确保撤销栈历史快照不可变
pub fn Repo::clone(self : Repo) -> Repo {
  let commits : Map[String, Commit] = Map([])
  for k, v in self.commits {
    commits[k] = v.clone()
  }
  let branches : Map[String, String] = Map([])
  for k, v in self.branches {
    branches[k] = v
  }
  let reflog : Array[ReflogEntry] = []
  for entry in self.reflog {
    reflog.push({ commit_id: entry.commit_id, action: entry.action })
  }
  let stash : Array[StashEntry] = []
  for s in self.stash {
    stash.push({
      base_commit: s.base_commit,
      base_tree: clone_tree(s.base_tree),
      worktree: clone_tree(s.worktree),
      index: clone_tree(s.index),
      message: s.message,
    })
  }
  let stash_conflicts = clone_conflicts(self.stash_conflicts)
  let remote = match self.remote {
    None => None
    Some(r) => {
      let rb : Map[String, String] = Map([])
      for k, v in r.remote_branches {
        rb[k] = v
      }
      let tb : Map[String, String] = Map([])
      for k, v in r.tracking_branches {
        tb[k] = v
      }
      let rc : Map[String, Commit] = Map([])
      for k, v in r.remote_commits {
        rc[k] = v.clone()
      }
      Some({ remote_branches: rb, tracking_branches: tb, remote_commits: rc })
    }
  }
  let merging = match self.merging {
    None => None
    Some(m) =>
      Some({
        target_branch: m.target_branch,
        merge_head: m.merge_head,
        orig_head: m.orig_head,
        conflicts: clone_conflicts(m.conflicts),
      })
  }
  let rebasing = match self.rebasing {
    None => None
    Some(rb) =>
      Some({
        orig_branch: rb.orig_branch,
        orig_head: rb.orig_head,
        onto: rb.onto,
        todo: clone_lines(rb.todo),
        current: rb.current,
        conflicts: clone_conflicts(rb.conflicts),
      })
  }
  {
    commits,
    next_commit_num: self.next_commit_num,
    branches,
    head: self.head,
    index: clone_tree(self.index),
    worktree: clone_tree(self.worktree),
    reflog,
    stash,
    stash_conflicts,
    remote,
    merging,
    rebasing,
  }
}

///|
/// 获取当前 HEAD 指向的提交编号
pub fn Repo::head_commit_id(self : Repo) -> String? {
  match self.head {
    Attached(branch) => self.branches.get(branch)
    Detached(cid) => Some(cid)
  }
}

///|
/// 获取当前分支名（游离态返回 None）
pub fn Repo::current_branch(self : Repo) -> String? {
  match self.head {
    Attached(branch) => Some(branch)
    Detached(_) => None
  }
}

///|
/// 比较两棵文件树是否完全一致
pub fn trees_equal(
  a : Map[String, Array[String]],
  b : Map[String, Array[String]]
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for k, va in a {
    match b.get(k) {
      None => return false
      Some(vb) => if va != vb { return false }
    }
  }
  true
}

///|
/// 检查是否存在尚未解决的冲突
pub fn Repo::has_unresolved_conflicts(self : Repo) -> Bool {
  match self.merging {
    Some(m) =>
      for _, c in m.conflicts {
        if !c.resolved {
          return true
        }
      }
    None => ()
  }
  match self.rebasing {
    Some(r) =>
      for _, c in r.conflicts {
        if !c.resolved {
          return true
        }
      }
    None => ()
  }
  for _, c in self.stash_conflicts {
    if !c.resolved {
      return true
    }
  }
  false
}

///|
/// 创建一个带根提交 C1 的基础空仓库
pub fn Repo::new_basic() -> Repo {
  let root_tree : Map[String, Array[String]] = Map([])
  root_tree["README.md"] = ["# git-rescue-lab", "初始版本"]
  root_tree["app.txt"] = ["version = 1", "mode = stable"]
  let c1 : Commit = {
    id: "C1",
    parents: [],
    message: "初始提交",
    tree: clone_tree(root_tree),
  }
  let commits : Map[String, Commit] = Map([])
  commits["C1"] = c1
  let branches : Map[String, String] = Map([])
  branches["main"] = "C1"
  {
    commits,
    next_commit_num: 2,
    branches,
    head: Attached("main"),
    index: clone_tree(root_tree),
    worktree: clone_tree(root_tree),
    reflog: [{ commit_id: "C1", action: "commit (initial): 初始提交" }],
    stash: [],
    stash_conflicts: Map([]),
    remote: None,
    merging: None,
    rebasing: None,
  }
}
