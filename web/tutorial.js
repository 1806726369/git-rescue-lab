export const TUTORIAL_LESSONS = [
  {
    id: "l1-basics",
    shortTitle: "仓库与提交",
    title: "第 1 课：什么是仓库和提交",
    initScenario: "sandbox",
    setupCmds: [],
    analogy: "把 Git 仓库想象成单机游戏的「存档文件夹」，每一次 commit（提交）都是一个带编号的永久存档点（如 C1），HEAD 就是你此刻站着的存档位置。",
    steps: [
      {
        title: "第一步：先看看仓库现在长什么样",
        explain: "刚打开一个项目时，最安全的习惯就是先问 Git「现在什么情况」。",
        task: "在左侧终端输入 git status 并回车",
        sampleCmd: "git status",
        highlight: "head",
        check: (cmd, state) => state.ok && /^git\s+status\b/i.test(cmd.trim()),
        wrongHint: "试试输入 git status（不用加其他参数），查看当前分支与文件状态。"
      },
      {
        title: "第二步：翻开存档本看看历史记录",
        explain: "git log 会按时间顺序列出从当前 HEAD 可达的所有存档，目前仓库里只有初始存档 C1。",
        task: "输入 git log 查看提交历史",
        sampleCmd: "git log",
        highlight: "commits",
        check: (cmd, state) => state.ok && /^git\s+log\b/i.test(cmd.trim()),
        wrongHint: "这一步请敲 git log，看看历史提交列表里显示的 C1。"
      },
      {
        title: "第三步：看看现在有几条时间线",
        explain: "Git 默认会建一条叫 main 的主时间线，前面带 * 号的代表你现在正站在它上面。",
        task: "输入 git branch 查看分支列表",
        sampleCmd: "git branch",
        highlight: "branches",
        check: (cmd, state) => state.ok && /^git\s+branch\b/i.test(cmd.trim()),
        wrongHint: "输入 git branch 回车即可查看当前所有分支。"
      }
    ]
  },
  {
    id: "l2-three-zones",
    shortTitle: "add/commit 三区",
    title: "第 2 课：add / commit 三区流转",
    initScenario: "sandbox",
    setupCmds: [],
    analogy: "保存代码像寄快递三步走：「工作区」是书桌（随便改），「暂存区」是纸箱（git add 装进去），「仓库区」是永久存档柜（git commit 封箱贴标签）。注意观察中栏下方的三区透视条！",
    steps: [
      {
        title: "第一步：在书桌（工作区）改一下文件",
        explain: "本实验室提供 edit 命令模拟改文件。改完后，变动只留在工作区，还没装进暂存区。",
        task: "输入 edit app.txt \"version = 2\"",
        sampleCmd: "edit app.txt \"version = 2\"",
        highlight: "zones",
        check: (cmd, state) => state.ok && /^edit\s+/i.test(cmd.trim()),
        wrongHint: "请敲 edit app.txt \"version = 2\"（或点右侧「填入命令」直接体验）。"
      },
      {
        title: "第二步：看看 Git 发现了什么变动",
        explain: "现在工作区和暂存区已经不一样了，用 git status 能立刻看到改动停在哪一区。",
        task: "输入 git status 观察三区状态",
        sampleCmd: "git status",
        highlight: "zones",
        check: (cmd, state) => state.ok && /^git\s+status\b/i.test(cmd.trim()),
        wrongHint: "先敲 git status，看看提示里未暂存的 app.txt。"
      },
      {
        title: "第三步：把改动装进快递纸箱（暂存区）",
        explain: "git add 把你挑好的改动放进暂存区，准备一起打包成下一次存档。",
        task: "输入 git add app.txt（或 git add .）",
        sampleCmd: "git add app.txt",
        highlight: "zones",
        check: (cmd, state) => state.ok && /^git\s+add\b/i.test(cmd.trim()),
        wrongHint: "试试敲 git add app.txt 或 git add . 把修改放入暂存区。"
      },
      {
        title: "第四步：封箱拍下永久存档 C2",
        explain: "git commit -m \"说明\" 会把暂存区拍成一张永久快照，中栏提交图会立刻长出新节点 C2！",
        task: "输入 git commit -m \"升级到 v2\"",
        sampleCmd: "git commit -m \"升级到 v2\"",
        highlight: "zones",
        check: (cmd, state) => state.ok && (state.repo.commits || []).length >= 2,
        wrongHint: "记得带上 -m 和引号里的提交说明，例如：git commit -m \"升级到 v2\"。"
      }
    ]
  },
  {
    id: "l3-branches",
    shortTitle: "分支是什么",
    title: "第 3 课：分支是什么",
    initScenario: "sandbox",
    setupCmds: [],
    analogy: "分支不是把整个文件夹复制一份，而是贴在存档上的「便利贴书签」。开新分支，就是多开一条草稿时间线，在上面随便折腾也不会弄脏 main 主线。",
    steps: [
      {
        title: "第一步：撕张新书签并站上去",
        explain: "git checkout -b feature（或 git switch -c feature）会新建名为 feature 的分支，并立刻切过去。",
        task: "输入 git checkout -b feature",
        sampleCmd: "git checkout -b feature",
        highlight: "branches",
        check: (cmd, state) => state.ok && state.repo.head.kind === "Attached" && state.repo.head.value !== "main",
        wrongHint: "试试敲 git checkout -b feature（或 git switch -c feature）创建并切换到新分支。"
      },
      {
        title: "第二步：在草稿分支里改点内容",
        explain: "现在 HEAD 跟着 feature 走，你的改动完全隔离在这条分支上。",
        task: "输入 edit app.txt \"new feature\"",
        sampleCmd: "edit app.txt \"new feature\"",
        highlight: "zones",
        check: (cmd, state) => state.ok && /^edit\s+/i.test(cmd.trim()),
        wrongHint: "先敲 edit app.txt \"new feature\" 模拟写新功能。"
      },
      {
        title: "第三步：暂存改动",
        explain: "老规矩，先把新功能的改动装进暂存区。",
        task: "输入 git add .",
        sampleCmd: "git add .",
        highlight: "zones",
        check: (cmd, state) => state.ok && /^git\s+add\b/i.test(cmd.trim()),
        wrongHint: "输入 git add . 或 git add app.txt 暂存修改。"
      },
      {
        title: "第四步：在 feature 上提交 C2",
        explain: "提交后看提交图：只有 feature 往前迈了一步到 C2，main 还稳稳留在 C1！",
        task: "输入 git commit -m \"完成新功能\"",
        sampleCmd: "git commit -m \"完成新功能\"",
        highlight: "branches",
        check: (cmd, state) => state.ok && (state.repo.commits || []).length >= 2 && state.repo.head.value !== "main",
        wrongHint: "输入 git commit -m \"完成新功能\" 生成分支上的新提交。"
      },
      {
        title: "第五步：切回 main 亲眼验证隔离效果",
        explain: "切回 main 后，右侧工作区文件瞬间变回初始版本——主线丝毫没受影响。",
        task: "输入 git checkout main（或 git switch main）",
        sampleCmd: "git checkout main",
        highlight: "branches",
        check: (cmd, state) => state.ok && state.repo.head.kind === "Attached" && state.repo.head.value === "main",
        wrongHint: "输入 git checkout main 或 git switch main 切回主分支。"
      }
    ]
  },
  {
    id: "l4-merge-conflict",
    shortTitle: "合并与冲突",
    title: "第 4 课：合并与冲突初体验",
    initScenario: "merge-conflict",
    setupCmds: [],
    analogy: "冲突不是仓库炸了！就像两个人同时改了共享文档的同一行，Git 不敢替你删掉任何人的心血，只好停下来请你当裁判选一份，再盖章完成合并。",
    steps: [
      {
        title: "第一步：尝试把 feature 合并进 main",
        explain: "现在 main（C2）和 feature（C3）都改了 app.txt。勇敢敲一次合并，亲眼看看冲突提示长啥样。",
        task: "输入 git merge feature",
        sampleCmd: "git merge feature",
        highlight: "branches",
        check: (cmd, state) => state.repo.merging === true,
        wrongHint: "输入 git merge feature，触发并观察合并冲突状态。"
      },
      {
        title: "第二步：当裁判决定保留哪份修改",
        explain: "看右侧弹出的「冲突解决面板」：ours 是 main，theirs 是 feature。你可以敲命令，也可以直接点按钮！",
        task: "输入 resolve app.txt both（或点面板里的保留按钮）",
        sampleCmd: "resolve app.txt both",
        highlight: "conflict",
        check: (cmd, state) => (state.repo.conflicts || []).length > 0 && state.repo.conflicts.every(c => c.resolved),
        wrongHint: "输入 resolve app.txt both（或 ours / theirs），也可以直接点右侧冲突面板的按钮。"
      },
      {
        title: "第三步：告诉 Git 冲突已处理完毕",
        explain: "选完保留内容后，必须 git add 标记这个冲突文件已经解决。",
        task: "输入 git add app.txt",
        sampleCmd: "git add app.txt",
        highlight: "zones",
        check: (cmd, state) => state.ok && /^git\s+add\b/i.test(cmd.trim()),
        wrongHint: "输入 git add app.txt，把已解决的冲突文件加入暂存区。"
      },
      {
        title: "第四步：盖章生成双父合并提交",
        explain: "最后一次 git commit，提交图上会出现同时连着 C2 和 C3 的合并节点 C4！",
        task: "输入 git commit -m \"解决冲突\"",
        sampleCmd: "git commit -m \"解决冲突\"",
        highlight: "commits",
        check: (cmd, state) => state.ok && !state.repo.merging && (state.repo.commits || []).length >= 4,
        wrongHint: "输入 git commit -m \"解决冲突\" 完成本次合并提交。"
      }
    ]
  },
  {
    id: "l5-reset",
    shortTitle: "reset 后悔药",
    title: "第 5 课：reset 与后悔药",
    initScenario: "sandbox",
    setupCmds: [
      "edit app.txt \"step = 2\"",
      "git add .",
      "git commit -m \"功能 A\"",
      "edit app.txt \"step = 3\"",
      "git add .",
      "git commit -m \"写歪的一步\""
    ],
    analogy: "git reset 就是把分支书签往回拨：--soft 只拨书签、改动还稳稳留在暂存区；--hard 连书桌和纸箱一起还原，但被跳过的提交不会灰飞烟灭，而是进入「平行宇宙」！注意：reset 适合本地尚未推送的历史，已经推给队友的公共提交应改用 git revert 新增反向提交来安全撤销。",
    steps: [
      {
        title: "第一步：先看看现在的三个存档",
        explain: "当前 main 上有 C1 → C2 → C3，假设 C3 是我们刚写歪的一步。",
        task: "输入 git log 查看当前历史",
        sampleCmd: "git log",
        highlight: "commits",
        check: (cmd, state) => state.ok && /^git\s+log\b/i.test(cmd.trim()),
        wrongHint: "先敲 git log 确认当前的 C1、C2、C3 提交链。"
      },
      {
        title: "第二步：吃一颗温柔后悔药（--soft）",
        explain: "HEAD~1 表示当前位置往回退 1 步。用 --soft 退回 C2，看三区透视条：改动还帮你留在暂存区里！",
        task: "输入 git reset --soft HEAD~1",
        sampleCmd: "git reset --soft HEAD~1",
        highlight: "ghost",
        check: (cmd, state) => state.ok && /reset\s+.*--soft/i.test(cmd) && state.repo.head.commit === "C2",
        wrongHint: "输入 git reset --soft HEAD~1，把 main 退回 C2 同时保留暂存区改动。"
      },
      {
        title: "第三步：体验彻底回退（--hard）并观察平行宇宙",
        explain: "这次用 --hard 退回 C1。别怕——看提交图，虚线的 C2 和 C3 变成了平行宇宙节点，依然静静等着被找回！",
        task: "输入 git reset --hard C1",
        sampleCmd: "git reset --hard C1",
        highlight: "ghost",
        check: (cmd, state) => state.ok && /reset\s+.*--hard/i.test(cmd) && state.repo.head.commit === "C1",
        wrongHint: "输入 git reset --hard C1（或 git reset --hard HEAD~1），观察虚线平行宇宙节点出现。"
      }
    ]
  },
  {
    id: "l6-reflog",
    shortTitle: "reflog 时间机",
    title: "第 6 课：reflog 时间机器",
    initScenario: "lost-reset",
    setupCmds: [],
    analogy: "git log 只看得到你现在站着的这条路；而 git reflog 是仓库里的「监控录像」，忠实记下 HEAD 每一次跳到过哪——就算手滑 reset --hard 丢了提交，也能凭 HEAD@{1} 一键穿越回去！",
    steps: [
      {
        title: "第一步：确认普通 log 里真的看不见 C4 了",
        explain: "有人刚误敲了 git reset --hard HEAD~2，现在 main 退回了 C2，log 里只剩 C1 和 C2。",
        task: "输入 git log 看看现状",
        sampleCmd: "git log",
        highlight: "ghost",
        check: (cmd, state) => state.ok && /^git\s+log\b/i.test(cmd.trim()),
        wrongHint: "先输入 git log，看看普通历史里是不是找不到 C3 和 C4。"
      },
      {
        title: "第二步：调出监控录像找到失踪的 C4",
        explain: "git reflog 会把 HEAD 走过的每一个坐标（HEAD@{0}、HEAD@{1}...）全亮出来，C4 就在里面！",
        task: "输入 git reflog 查出丢失的提交编号",
        sampleCmd: "git reflog",
        highlight: "ghost",
        check: (cmd, state) => state.ok && /^git\s+reflog\b/i.test(cmd.trim()),
        wrongHint: "输入 git reflog，在输出中寻找 C4 与 HEAD@{1} 的踪迹。"
      },
      {
        title: "第三步：启动时间机器，把 main 拉回 C4",
        explain: "直接用 git reset --hard HEAD@{1}（或 C4），平行宇宙里的 C3、C4 就会瞬间复活回主宇宙！",
        task: "输入 git reset --hard HEAD@{1}（或 git reset --hard C4）",
        sampleCmd: "git reset --hard HEAD@{1}",
        highlight: "ghost",
        check: (cmd, state) => state.ok && (state.repo.branches || []).some(b => b.commit === "C4"),
        wrongHint: "输入 git reset --hard HEAD@{1} 或 git reset --hard C4，完成时间机器救援！"
      }
    ]
  }
];
