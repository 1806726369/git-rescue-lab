import { TUTORIAL_LESSONS } from "./tutorial.js";

const LAB_JS_PATH = "./lab.js";
const THEME_KEY = "git-rescue-lab-theme";
const TUTORIAL_KEY = "git-rescue-lab-tutorial-v09";
const PROGRESS_KEY = "git-rescue-lab-progress-v1";
const PROGRESS_VERSION = 1;

const banner = document.getElementById("loadBanner");
const challengeBanner = document.getElementById("challengeBanner");
const resumeBar = document.getElementById("resumeBar");
const diffBox = document.getElementById("diffBox");
const stripBar = document.getElementById("stripBar");
const modeTutorialBtn = document.getElementById("modeTutorial");
const modeForensicsBtn = document.getElementById("modeForensics");
const modeNormalBtn = document.getElementById("modeNormal");
const themeToggleBtn = document.getElementById("themeToggle");
const rightPanelMicro = document.getElementById("rightPanelMicro");
const rightPanelTitle = document.getElementById("rightPanelTitle");
const stashBadge = document.getElementById("stashBadge");
const undoBtn = document.getElementById("undoBtn");
const resetBtn = document.getElementById("resetBtn");
const shareBtn = document.getElementById("shareBtn");
const termLog = document.getElementById("termLog");
const termForm = document.getElementById("termForm");
const cmdInput = document.getElementById("cmdInput");
const dag = document.getElementById("dag");
const timeSlider = document.getElementById("timeSlider");
const timeLabel = document.getElementById("timeLabel");
const zonesBar = document.getElementById("zonesBar");

const ICON_SUN = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="square"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>`;
const ICON_MOON = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="square"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>`;

const GIT_SUBCMDS = [
  "status", "log", "reflog", "branch", "checkout", "switch",
  "add", "commit", "merge", "rebase", "reset", "cherry-pick",
  "revert", "fetch", "push", "stash", "fsck"
];

let api = null;
let scenarios = [];
let currentState = null;
let timeline = [];
let challengePar = null;
let playMode = "forensics";
let clueLevel = 0;
let sessionCmds = [];
let pendingSavedProgress = null;
let progressErrorNotice = "";
const inputHistory = [];
let historyCursor = -1;

let tutState = loadTutorialProgress();
let tutFeedback = null;

function loadTutorialProgress() {
  try {
    const raw = localStorage.getItem(TUTORIAL_KEY);
    if (raw) {
      const parsed = JSON.parse(raw);
      return {
        lessonIdx: Math.min(TUTORIAL_LESSONS.length - 1, Math.max(0, Number(parsed.lessonIdx) || 0)),
        stepIdx: Math.max(0, Number(parsed.stepIdx) || 0),
        completedLessons: Array.isArray(parsed.completedLessons) ? parsed.completedLessons : [],
        lessonCmds: Array.isArray(parsed.lessonCmds) ? parsed.lessonCmds : []
      };
    }
  } catch (e) {}
  return { lessonIdx: 0, stepIdx: 0, completedLessons: [], lessonCmds: [] };
}

function saveTutorialProgress() {
  try { localStorage.setItem(TUTORIAL_KEY, JSON.stringify(tutState)); } catch (e) {}
}

function currentLesson() {
  return TUTORIAL_LESSONS[tutState.lessonIdx] || TUTORIAL_LESSONS[0];
}

function currentTutorialHighlight() {
  if (playMode !== "tutorial") return null;
  const lesson = currentLesson();
  const step = lesson.steps[tutState.stepIdx];
  return step ? step.highlight : null;
}

/* ==================== 主题切换（浅色默认，深色可选） ==================== */
function updateThemeBtn() {
  const cur = document.documentElement.getAttribute("data-theme") || "light";
  if (cur === "light") {
    themeToggleBtn.innerHTML = `${ICON_MOON}<span>深色</span>`;
    themeToggleBtn.title = "切换到深色主题";
  } else {
    themeToggleBtn.innerHTML = `${ICON_SUN}<span>浅色</span>`;
    themeToggleBtn.title = "切换到纸白浅色主题";
  }
}

function toggleTheme() {
  const cur = document.documentElement.getAttribute("data-theme") || "light";
  const next = cur === "light" ? "dark" : "light";
  document.documentElement.setAttribute("data-theme", next);
  try { localStorage.setItem(THEME_KEY, next); } catch (e) {}
  updateThemeBtn();
}

updateThemeBtn();
themeToggleBtn.addEventListener("click", toggleTheme);

/* ==================== 工具函数 ==================== */
function escHtml(s) {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function quoteArg(arg) {
  const s = String(arg ?? "");
  if (s.length > 0 && !/[\s"'\\]/.test(s)) return s;
  return `"${s.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
}

/* ==================== 实验进度持久化（versioned localStorage + 命令重放） ==================== */
function loadSavedProgress(validScenarioIds) {
  let raw = null;
  try {
    raw = localStorage.getItem(PROGRESS_KEY);
  } catch (e) {
    return { data: null, error: "" };
  }
  if (!raw) return { data: null, error: "" };
  try {
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object") {
      throw new Error("invalid format");
    }
    if (parsed.version !== PROGRESS_VERSION) {
      try { localStorage.removeItem(PROGRESS_KEY); } catch (e) {}
      return { data: null, error: "检测到旧版实验存档，已自动重置为全新开始。" };
    }
    if (typeof parsed.scenarioId !== "string" || !validScenarioIds.has(parsed.scenarioId)) {
      throw new Error("unknown scenario");
    }
    if (!Array.isArray(parsed.commands) || !parsed.commands.every(c => typeof c === "string")) {
      throw new Error("invalid commands");
    }
    const mode = parsed.mode === "normal" ? "normal" : "forensics";
    const clue = Number.isInteger(parsed.clueLevel) ? Math.max(0, Math.min(3, parsed.clueLevel)) : 0;
    if (parsed.commands.length === 0 && clue === 0) {
      return { data: null, error: "" };
    }
    return {
      data: {
        version: PROGRESS_VERSION,
        scenarioId: parsed.scenarioId,
        commands: parsed.commands,
        clueLevel: clue,
        mode,
        updatedAt: typeof parsed.updatedAt === "number" ? parsed.updatedAt : Date.now(),
      },
      error: "",
    };
  } catch (e) {
    try { localStorage.removeItem(PROGRESS_KEY); } catch (_) {}
    return { data: null, error: "检测到损坏的实验存档，已安全清理并重新开始。" };
  }
}

function saveLabProgress() {
  if (playMode === "tutorial" || !currentState) return;
  if (sessionCmds.length === 0 && clueLevel === 0) return;
  const payload = {
    version: PROGRESS_VERSION,
    scenarioId: currentState.scenario_id,
    commands: sessionCmds.slice(),
    clueLevel,
    mode: playMode === "normal" ? "normal" : "forensics",
    updatedAt: Date.now(),
  };
  try {
    localStorage.setItem(PROGRESS_KEY, JSON.stringify(payload));
  } catch (e) {}
}

function clearLabProgress() {
  pendingSavedProgress = null;
  progressErrorNotice = "";
  try {
    localStorage.removeItem(PROGRESS_KEY);
  } catch (e) {}
  renderResumeBar();
}

function resumeSavedProgress() {
  if (!api || !pendingSavedProgress) return;
  const saved = pendingSavedProgress;
  pendingSavedProgress = null;
  progressErrorNotice = "";
  playMode = saved.mode;
  modeTutorialBtn.classList.remove("active");
  modeForensicsBtn.classList.toggle("active", playMode === "forensics");
  modeNormalBtn.classList.toggle("active", playMode === "normal");
  challengePar = null;
  challengeBanner.style.display = "none";
  clueLevel = saved.clueLevel;
  sessionCmds = [];
  termLog.innerHTML = "";
  const initState = JSON.parse(api.load_scenario_json(saved.scenarioId));
  renderState(initState, { logCmd: true, resetTimeline: true });
  for (const line of saved.commands) {
    const stepState = JSON.parse(api.exec_command_json(line));
    sessionCmds.push(line);
    renderState(stepState, { logCmd: true, recordTimeline: true });
  }
  saveLabProgress();
  renderResumeBar();
}

function renderResumeBar() {
  if (!resumeBar) return;
  resumeBar.innerHTML = "";
  if (progressErrorNotice) {
    resumeBar.style.display = "flex";
    const info = document.createElement("div");
    info.className = "resume-bar-info resume-warn";
    info.textContent = progressErrorNotice;
    const closeBtn = document.createElement("button");
    closeBtn.type = "button";
    closeBtn.textContent = "知道了";
    closeBtn.addEventListener("click", () => {
      progressErrorNotice = "";
      renderResumeBar();
    });
    resumeBar.appendChild(info);
    resumeBar.appendChild(closeBtn);
    return;
  }
  if (!pendingSavedProgress || playMode === "tutorial") {
    resumeBar.style.display = "none";
    return;
  }
  const sc = scenarios.find(s => s.id === pendingSavedProgress.scenarioId);
  const title = sc ? sc.title : pendingSavedProgress.scenarioId;
  resumeBar.style.display = "flex";
  const info = document.createElement("div");
  info.className = "resume-bar-info";
  const tag = document.createElement("span");
  tag.className = "micro-label";
  tag.textContent = "SAVED SESSION";
  const desc = document.createElement("span");
  desc.textContent = `${title} · 已记录 ${pendingSavedProgress.commands.length} 条命令 · 线索 ${pendingSavedProgress.clueLevel}/3`;
  info.appendChild(tag);
  info.appendChild(desc);

  const actions = document.createElement("div");
  actions.className = "resume-bar-actions";
  const contBtn = document.createElement("button");
  contBtn.type = "button";
  contBtn.className = "btn-signal";
  contBtn.textContent = "继续上次实验";
  contBtn.addEventListener("click", resumeSavedProgress);
  const clrBtn = document.createElement("button");
  clrBtn.type = "button";
  clrBtn.textContent = "清除进度";
  clrBtn.addEventListener("click", clearLabProgress);
  actions.appendChild(contBtn);
  actions.appendChild(clrBtn);

  resumeBar.appendChild(info);
  resumeBar.appendChild(actions);
}

/* ==================== 恢复前后 Diff 面板（纯 DOM 安全渲染） ==================== */
function computeLineDiff(beforeLines, afterLines) {
  const a = Array.isArray(beforeLines) ? beforeLines : [];
  const b = Array.isArray(afterLines) ? afterLines : [];
  const m = a.length;
  const n = b.length;
  const dp = Array.from({ length: m + 1 }, () => new Array(n + 1).fill(0));
  for (let i = m - 1; i >= 0; i--) {
    for (let j = n - 1; j >= 0; j--) {
      dp[i][j] = a[i] === b[j] ? dp[i + 1][j + 1] + 1 : Math.max(dp[i + 1][j], dp[i][j + 1]);
    }
  }
  const out = [];
  let i = 0;
  let j = 0;
  while (i < m && j < n) {
    if (a[i] === b[j]) {
      out.push({ kind: "ctx", text: a[i] });
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      out.push({ kind: "del", text: a[i] });
      i++;
    } else {
      out.push({ kind: "add", text: b[j] });
      j++;
    }
  }
  while (i < m) { out.push({ kind: "del", text: a[i++] }); }
  while (j < n) { out.push({ kind: "add", text: b[j++] }); }
  return out;
}

function diffTrees(beforeTree, afterTree) {
  const bt = beforeTree || {};
  const at = afterTree || {};
  const allPaths = Array.from(new Set([...Object.keys(bt), ...Object.keys(at)])).sort();
  const changes = [];
  for (const p of allPaths) {
    const hasB = Object.prototype.hasOwnProperty.call(bt, p);
    const hasA = Object.prototype.hasOwnProperty.call(at, p);
    const bl = hasB ? bt[p] : [];
    const al = hasA ? at[p] : [];
    if (!hasB && hasA) {
      changes.push({ path: p, status: "add", before: [], after: al });
    } else if (hasB && !hasA) {
      changes.push({ path: p, status: "del", before: bl, after: [] });
    } else if (bl.length !== al.length || bl.some((v, idx) => v !== al[idx])) {
      changes.push({ path: p, status: "mod", before: bl, after: al });
    }
  }
  return changes;
}

function formatHeadLabel(head) {
  if (!head) return "—";
  return head.kind === "Attached" ? `${head.value} (${head.commit})` : `DETACHED (${head.commit})`;
}

function renderDiffBox(initRepo, curRepo, passed) {
  if (!diffBox) return;
  if (playMode === "tutorial" || !initRepo || !curRepo) {
    diffBox.style.display = "none";
    return;
  }
  diffBox.style.display = "block";
  diffBox.innerHTML = "";

  const kicker = document.createElement("div");
  kicker.className = "card-kicker";
  const micro = document.createElement("span");
  micro.className = "micro-label";
  micro.textContent = "BEFORE / AFTER DIFF";
  const h3 = document.createElement("h3");
  h3.textContent = "事故态 vs 当前态对比";
  kicker.appendChild(micro);
  kicker.appendChild(h3);
  diffBox.appendChild(kicker);

  const refChanges = [];
  const initHeadStr = formatHeadLabel(initRepo.head);
  const curHeadStr = formatHeadLabel(curRepo.head);
  if (initHeadStr !== curHeadStr) {
    refChanges.push(`HEAD: ${initHeadStr}  →  ${curHeadStr}`);
  }
  const initBr = new Map((initRepo.branches || []).map(b => [b.name, b.commit]));
  const curBr = new Map((curRepo.branches || []).map(b => [b.name, b.commit]));
  const allBr = Array.from(new Set([...initBr.keys(), ...curBr.keys()])).sort();
  for (const name of allBr) {
    const b0 = initBr.get(name);
    const b1 = curBr.get(name);
    if (!b0 && b1) {
      refChanges.push(`+ 分支 ${name} → ${b1}`);
    } else if (b0 && !b1) {
      refChanges.push(`- 分支 ${name}（原 ${b0}）`);
    } else if (b0 !== b1) {
      refChanges.push(`~ 分支 ${name}: ${b0} → ${b1}`);
    }
  }

  const wtChanges = diffTrees(initRepo.worktree, curRepo.worktree);
  const idxChanges = diffTrees(initRepo.index, curRepo.index);
  const totalChanges = refChanges.length + wtChanges.length + idxChanges.length;

  if (totalChanges === 0) {
    const empty = document.createElement("div");
    empty.className = "diff-empty";
    empty.textContent = "暂无变化 · 当前仓库与事故初始状态完全一致。";
    diffBox.appendChild(empty);
    return;
  }

  if (refChanges.length > 0) {
    const sec = document.createElement("div");
    sec.className = "diff-section";
    const hd = document.createElement("div");
    hd.className = "diff-section-hd";
    hd.textContent = `HEAD 与分支指针 (${refChanges.length})`;
    sec.appendChild(hd);
    const list = document.createElement("div");
    list.className = "diff-ref-list";
    for (const line of refChanges) {
      const row = document.createElement("div");
      row.className = "diff-ref-row";
      row.textContent = line;
      list.appendChild(row);
    }
    sec.appendChild(list);
    diffBox.appendChild(sec);
  }

  const renderTreeSection = (title, changes) => {
    if (!changes.length) return;
    const sec = document.createElement("div");
    sec.className = "diff-section";
    const hd = document.createElement("div");
    hd.className = "diff-section-hd";
    hd.textContent = `${title} (${changes.length})`;
    sec.appendChild(hd);
    const autoOpen = passed && changes.length <= 2;
    for (const ch of changes) {
      const det = document.createElement("details");
      det.className = "diff-file-item";
      if (autoOpen) det.open = true;
      const sum = document.createElement("summary");
      const badge = document.createElement("span");
      badge.className = `diff-badge diff-badge-${ch.status}`;
      badge.textContent = ch.status === "add" ? "新增" : ch.status === "del" ? "删除" : "修改";
      const fname = document.createElement("span");
      fname.textContent = ch.path;
      sum.appendChild(badge);
      sum.appendChild(fname);
      det.appendChild(sum);

      const pre = document.createElement("div");
      pre.className = "diff-lines";
      const lines = computeLineDiff(ch.before, ch.after);
      for (const ln of lines) {
        const div = document.createElement("div");
        div.className = `diff-line diff-line-${ln.kind}`;
        const prefix = ln.kind === "add" ? "+ " : ln.kind === "del" ? "- " : "  ";
        div.textContent = prefix + ln.text;
        pre.appendChild(div);
      }
      det.appendChild(pre);
      sec.appendChild(det);
    }
    diffBox.appendChild(sec);
  };

  renderTreeSection("工作区文件变化", wtChanges);
  renderTreeSection("暂存区文件变化", idxChanges);
}

async function copyTextSafe(text) {
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch (e) {}
  try {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    const ok = document.execCommand("copy");
    document.body.removeChild(ta);
    if (ok) return true;
  } catch (e) {}
  window.prompt("当前环境不支持自动复制，请手动复制以下链接：", text);
  return false;
}

function highlightCommand(cmd) {
  const tokens = String(cmd).match(/"[^"]*"|'[^']*'|\S+/g) || [cmd];
  return tokens.map((tok, i) => {
    const safe = escHtml(tok);
    if (i === 0) return `<span class="syn-bin">${safe}</span>`;
    if (i === 1 && (tokens[0] === "git" || tokens[0] === "resolve")) return `<span class="syn-sub">${safe}</span>`;
    if (/^-/.test(tok)) return `<span class="syn-flag">${safe}</span>`;
    return `<span class="syn-arg">${safe}</span>`;
  }).join(" ");
}

function appendLog(cmd, output, ok, warnings) {
  const div = document.createElement("div");
  div.className = "log-entry";
  let html = "";
  if (cmd) html += `<div class="log-cmd">${highlightCommand(cmd)}</div>`;
  if (output) html += `<div class="${ok ? "log-out" : "log-err"}">${escHtml(output)}</div>`;
  for (const w of warnings || []) {
    html += `<div class="log-warn">! ${escHtml(w)}</div>`;
  }
  div.innerHTML = html;
  termLog.appendChild(div);
  termLog.scrollTop = termLog.scrollHeight;
}

/* ==================== 案件列表 / 课时条（纯文本行 + 信号黄左竖条） ==================== */
function renderStrip(activeId) {
  stripBar.classList.toggle("tutorial-strip", playMode === "tutorial");
  if (playMode === "tutorial") {
    const doneSet = new Set(tutState.completedLessons);
    const items = TUTORIAL_LESSONS.map((les, idx) => {
      const isActive = idx === tutState.lessonIdx;
      const isDone = doneSet.has(les.id);
      return `<button type="button" class="case-row-btn${isActive ? " active" : ""}${isDone ? " done-lesson" : ""}" data-lesson="${idx}">
        <span class="case-code">${isDone ? "DONE" : `L0${idx + 1}`}</span>
        <span>${escHtml(les.shortTitle)}</span>
      </button>`;
    }).join("");
    stripBar.innerHTML = `${items}<span class="tut-progress-pill">${doneSet.size}/${TUTORIAL_LESSONS.length}</span>`;
    stripBar.querySelectorAll("button[data-lesson]").forEach(btn => {
      btn.addEventListener("click", () => startTutorialLesson(Number(btn.getAttribute("data-lesson")), 0));
    });
    return;
  }

  stripBar.innerHTML = scenarios.map((s, idx) => {
    const isActive = s.id === activeId;
    const shortTitle = s.title.replace(/^场景[一二三四五六七八九十]+：/, "");
    const code = s.id === "sandbox" ? "SANDBOX" : `CASE ${String(idx + 1).padStart(2, "0")}`;
    const diffTag = s.difficulty ? `<span class="case-diff-tag">${escHtml(s.difficulty)}</span>` : "";
    return `<button type="button" class="case-row-btn${isActive ? " active" : ""}" data-sc="${escHtml(s.id)}">
      <span class="case-code">${code}</span>
      <span>${escHtml(shortTitle)}</span>
      ${diffTag}
    </button>`;
  }).join("");

  stripBar.querySelectorAll("button[data-sc]").forEach(btn => {
    btn.addEventListener("click", () => {
      const nextId = btn.getAttribute("data-sc");
      if (!api || !nextId) return;
      challengePar = null;
      challengeBanner.style.display = "none";
      clueLevel = 0;
      sessionCmds = [];
      pendingSavedProgress = null;
      renderResumeBar();
      termLog.innerHTML = "";
      renderState(JSON.parse(api.load_scenario_json(nextId)), { logCmd: true, resetTimeline: true });
    });
  });
}

/* ==================== 三区流转透视条 ==================== */
function renderZonesBar(repo) {
  zonesBar.classList.toggle("highlight-zones", currentTutorialHighlight() === "zones");
  const wtDiff = typeof repo.unstaged_count === "number" ? repo.unstaged_count : 0;
  const stagedDiff = typeof repo.staged_count === "number" ? repo.staged_count : 0;
  const hasConflicts = (repo.conflicts || []).length > 0;
  const headCid = repo.head && repo.head.commit ? repo.head.commit : "C1";

  const wtEl = document.getElementById("zoneWorktree");
  wtEl.classList.toggle("dirty", wtDiff > 0);
  document.getElementById("zoneWtTag").textContent = wtDiff > 0 ? `${wtDiff} 处未暂存` : "干净";
  document.getElementById("zoneWtDesc").textContent = wtDiff > 0 ? "已修改，待 git add / stash" : "工作区与暂存区一致";

  const idxEl = document.getElementById("zoneIndex");
  idxEl.classList.toggle("staged", stagedDiff > 0 && !hasConflicts);
  document.getElementById("zoneIdxTag").textContent = hasConflicts
    ? "冲突中"
    : (stagedDiff > 0 ? `${stagedDiff} 处待提交` : "干净");
  document.getElementById("zoneIdxDesc").textContent = hasConflicts
    ? "解决冲突后 git add"
    : (stagedDiff > 0 ? "已暂存，可 git commit" : "暂存区与 HEAD 一致");

  document.getElementById("zoneRepoTag").textContent = headCid;
  document.getElementById("zoneRepoDesc").textContent = `共 ${(repo.commits || []).length} 个存档`;
}

/* ==================== 平行宇宙 SVG 提交图（圆形节点 + 黑底黄字 HEAD@{n}） ==================== */
function computeReachable(repo) {
  const byId = new Map((repo.commits || []).map(c => [c.id, c]));
  const reach = new Set();
  const queue = [];
  if (repo.head && repo.head.commit) queue.push(repo.head.commit);
  for (const b of repo.branches || []) queue.push(b.commit);
  for (const rb of repo.remote_branches || []) queue.push(rb.commit);
  while (queue.length) {
    const id = queue.shift();
    if (!id || reach.has(id)) continue;
    reach.add(id);
    const c = byId.get(id);
    if (c) for (const p of c.parents) queue.push(p);
  }
  return reach;
}

function buildReflogMap(repo) {
  const map = new Map();
  for (const entry of repo.reflog || []) {
    if (!map.has(entry.commit)) map.set(entry.commit, entry.ref);
  }
  return map;
}

function renderGraph(repo, events) {
  const commits = repo.commits || [];
  const reachable = computeReachable(repo);
  const reflogMap = buildReflogMap(repo);
  const newIds = new Set((events || []).filter(e => e.type === "CommitCreated").map(e => e.id));
  const highlight = currentTutorialHighlight();
  const pos = new Map();
  const depthMap = new Map();

  for (const c of commits) {
    let d = 0;
    for (const p of c.parents) d = Math.max(d, (depthMap.get(p) ?? 0) + 1);
    depthMap.set(c.id, d);
  }

  const rows = new Map();
  for (const c of commits) {
    const d = depthMap.get(c.id) ?? 0;
    if (!rows.has(d)) rows.set(d, { main: [], ghost: [] });
    if (reachable.has(c.id)) rows.get(d).main.push(c.id);
    else rows.get(d).ghost.push(c.id);
  }

  const maxD = Math.max(0, ...depthMap.values());
  const height = Math.max(360, (maxD + 2) * 86);
  let maxX = 640;

  for (const [d, group] of rows.entries()) {
    const y = height - 56 - d * 82;
    group.main.forEach((id, idx) => {
      const x = 130 + idx * 175;
      pos.set(id, { x, y });
      maxX = Math.max(maxX, x + 225);
    });
    const ghostStart = group.main.length > 0 ? 130 + group.main.length * 190 : 300;
    group.ghost.forEach((id, idx) => {
      const x = ghostStart + idx * 190;
      pos.set(id, { x, y });
      maxX = Math.max(maxX, x + 225);
    });
  }
  dag.setAttribute("viewBox", `0 0 ${maxX} ${height}`);

  let svg = `<defs>
    <marker id="arrow-main" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 0 0 L 10 5 L 0 10 z" fill="var(--svg-edge-main)"/></marker>
    <marker id="arrow-ghost" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 0 0 L 10 5 L 0 10 z" fill="var(--svg-edge-ghost)"/></marker>
  </defs>`;

  for (const c of commits) {
    const from = pos.get(c.id);
    const ghost = !reachable.has(c.id);
    for (const pid of c.parents) {
      const to = pos.get(pid);
      if (!from || !to) continue;
      const midY = (from.y + to.y) / 2;
      if (ghost) {
        svg += `<path d="M ${from.x} ${from.y + 18} C ${from.x} ${midY}, ${to.x} ${midY}, ${to.x} ${to.y - 18}" fill="none" stroke="var(--svg-edge-ghost)" stroke-width="1.8" stroke-dasharray="5 4" marker-end="url(#arrow-ghost)" />`;
      } else {
        svg += `<path d="M ${from.x} ${from.y + 18} C ${from.x} ${midY}, ${to.x} ${midY}, ${to.x} ${to.y - 18}" fill="none" stroke="var(--svg-edge-main)" stroke-width="2" marker-end="url(#arrow-main)" />`;
      }
    }
  }

  const labelsByCommit = new Map();
  const pushLabel = (cid, text, bg, fg, isBeacon = false) => {
    if (!labelsByCommit.has(cid)) labelsByCommit.set(cid, []);
    labelsByCommit.get(cid).push({ text, bg, fg, isBeacon });
  };
  if (repo.head.kind === "Detached") {
    pushLabel(repo.head.commit, "HEAD (DETACHED)", "var(--svg-tag-detached-bg)", "var(--svg-tag-detached-fg)", highlight === "head");
  }
  for (const b of repo.branches || []) {
    const isHead = repo.head.kind === "Attached" && repo.head.value === b.name;
    const beacon = (highlight === "head" && isHead) || highlight === "branches";
    pushLabel(
      b.commit,
      isHead ? `HEAD → ${b.name}` : b.name,
      isHead ? "var(--svg-tag-head-bg)" : "var(--svg-tag-branch-bg)",
      isHead ? "var(--svg-tag-head-fg)" : "var(--svg-tag-branch-fg)",
      beacon
    );
  }
  for (const rb of repo.remote_branches || []) {
    pushLabel(rb.commit, rb.name, "var(--svg-tag-remote-bg)", "var(--svg-tag-remote-fg)", false);
  }
  let ghostCount = 0;
  for (const c of commits) {
    if (!reachable.has(c.id)) {
      ghostCount++;
      const refCoord = reflogMap.get(c.id);
      const tagText = refCoord ? `${refCoord}` : "PARALLEL";
      pushLabel(c.id, tagText, "var(--svg-tag-ghost-bg)", "var(--svg-tag-ghost-fg)", highlight === "ghost");
    }
  }

  for (const c of commits) {
    const p = pos.get(c.id);
    if (!p) continue;
    const ghost = !reachable.has(c.id);
    const isHeadCommit = repo.head.commit === c.id;
    const isNew = newIds.has(c.id);
    const fill = ghost ? "var(--svg-node-ghost-fill)" : (isHeadCommit ? "var(--svg-node-head-fill)" : "var(--svg-node-fill)");
    const stroke = ghost ? "var(--svg-node-ghost-stroke)" : (isHeadCommit ? "var(--svg-node-head-stroke)" : "var(--svg-node-stroke)");
    const textFill = ghost ? "var(--svg-node-ghost-text)" : (isHeadCommit ? "var(--svg-node-head-text)" : "var(--svg-node-text)");
    const msgFill = ghost ? "var(--svg-msg-ghost-text)" : "var(--svg-msg-text)";
    const cls = `${isNew ? "node-new" : ""}${(highlight === "commits" || (highlight === "ghost" && ghost)) ? " tag-highlight" : ""}`.trim();
    const dash = ghost ? `stroke-dasharray="4 3"` : "";
    let hasRightSibling = false;
    for (const [oid, op] of pos.entries()) {
      if (oid !== c.id && Math.abs(op.y - p.y) < 12 && op.x > p.x) {
        hasRightSibling = true;
        break;
      }
    }
    const maxMsgChars = hasRightSibling ? 8 : 16;
    const shortMsg = c.message.length > maxMsgChars ? c.message.slice(0, maxMsgChars) + "…" : c.message;

    svg += `<g${cls ? ` class="${cls}"` : ""}><title>${escHtml(c.id)}: ${escHtml(c.message)}</title>`;
    svg += `<circle cx="${p.x}" cy="${p.y}" r="18" fill="${fill}" stroke="${stroke}" stroke-width="${isHeadCommit ? "3" : "2"}" ${dash} />`;
    svg += `<text x="${p.x}" y="${p.y + 4}" text-anchor="middle" fill="${textFill}" font-size="12" font-weight="800" font-family="monospace">${escHtml(c.id)}</text>`;
    svg += `<text x="${p.x + 26}" y="${p.y + 4}" fill="${msgFill}" font-size="11.5">${escHtml(shortMsg)}</text>`;

    const tags = labelsByCommit.get(c.id) || [];
    tags.forEach((t, idx) => {
      const ty = p.y - 26 - idx * 21;
      const tw = Math.max(60, t.text.length * 8 + 16);
      const tagCls = t.isBeacon ? ` class="tag-highlight"` : "";
      svg += `<g${tagCls}>`;
      svg += `<rect x="${p.x - tw / 2}" y="${ty - 13}" width="${tw}" height="18" fill="${t.bg}" />`;
      svg += `<text x="${p.x}" y="${ty}" text-anchor="middle" fill="${t.fg}" font-size="10.5" font-weight="800" font-family="monospace">${escHtml(t.text)}</text>`;
      svg += `</g>`;
    });
    svg += `</g>`;
  }

  const srvBranches = repo.remote_server_branches || [];
  if (srvBranches.length > 0) {
    const boxW = 190;
    const boxH = 26 + srvBranches.length * 18;
    const bx = maxX - boxW - 14;
    const by = 14;
    svg += `<g>`;
    svg += `<rect x="${bx}" y="${by}" width="${boxW}" height="${boxH}" fill="var(--surface)" stroke="var(--ink)" stroke-width="1.2" stroke-dasharray="4 3" />`;
    svg += `<text x="${bx + 9}" y="${by + 16}" fill="var(--ink)" font-size="10" font-weight="800" font-family="monospace" letter-spacing="1">REMOTE // ORIGIN</text>`;
    srvBranches.forEach((sb, i) => {
      const synced = (repo.remote_branches || []).some(rb => rb.name === "origin/" + sb.name && rb.commit === sb.commit);
      const label = `${sb.name} → ${sb.commit}${synced ? " [SYNCED]" : " [FETCH]"}`;
      svg += `<text x="${bx + 9}" y="${by + 34 + i * 18}" fill="var(--ink-secondary)" font-size="10.5" font-family="monospace">${escHtml(label)}</text>`;
    });
    svg += `</g>`;
  }

  dag.innerHTML = svg;
  const ghostMeta = ghostCount > 0 ? ` · ${ghostCount} PARALLEL` : "";
  document.getElementById("graphMeta").textContent = `${commits.length} COMMITS · ${(repo.branches || []).length} BRANCHES${ghostMeta}`;
}

function updateTimelineUI(index) {
  const maxIdx = Math.max(0, timeline.length - 1);
  timeSlider.max = String(maxIdx);
  timeSlider.value = String(index);
  const snap = timeline[index];
  if (!snap) return;
  const isLive = index === maxIdx;
  timeLabel.textContent = isLive ? `STEP ${index}` : `VIEW ${index} (RO)`;
  renderGraph(snap.repo, isLive ? snap.events : []);
  renderZonesBar(snap.repo);
}

/* ==================== 右栏：事故报告 / 教程 / 普通练习 ==================== */
function renderGoalChecklist(details) {
  if (!details || !details.length) return "";
  return `<ul class="goal-list">` + details.map(d => {
    const done = d.startsWith("[达成]");
    const clean = d.replace(/^\[(达成|未达成)\]\s*/, "");
    return `<li><span class="goal-mark${done ? " done" : ""}">${done ? "✓" : ""}</span><span>${escHtml(clean)}</span></li>`;
  }).join("") + `</ul>`;
}

function renderTutorialBox() {
  const goalBox = document.getElementById("goalBox");
  const statusBadge = document.getElementById("statusBadge");
  const lesson = currentLesson();
  const totalSteps = lesson.steps.length;
  const lessonDone = tutState.stepIdx >= totalSteps;
  const allGraduated = tutState.completedLessons.length >= TUTORIAL_LESSONS.length;
  const pct = Math.round((Math.min(tutState.stepIdx, totalSteps) / totalSteps) * 100);

  rightPanelMicro.textContent = "TRAINING MODULE // STEP-BY-STEP";
  rightPanelTitle.textContent = "互动新手教程";
  goalBox.className = `report-card has-signal-top${lessonDone ? " goal-pass" : ""}`;
  statusBadge.className = `status-pill${lessonDone ? " passed" : ""}`;
  statusBadge.textContent = lessonDone
    ? `DONE · ${tutState.completedLessons.length}/${TUTORIAL_LESSONS.length}`
    : `L0${tutState.lessonIdx + 1} · ${tutState.stepIdx + 1}/${totalSteps}`;

  let html = `<div class="card-kicker"><span class="micro-label">LESSON 0${tutState.lessonIdx + 1} // ${pct}%</span><h3><span>${escHtml(lesson.title)}</span></h3></div>`;
  html += `<div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div>`;
  html += `<div class="tut-analogy"><b>大白话类比：</b>${escHtml(lesson.analogy)}</div>`;

  if (lessonDone) {
    if (allGraduated) {
      html += `<div class="debrief-block">
        <div class="debrief-badge">TRAINING COMPLETE · 6/6</div>
        <div style="font-weight:800;margin-bottom:4px">恭喜结业！你已掌握全部 6 项 Git 核心救援基本功。</div>
        <div style="font-size:12px;color:var(--ink-secondary);margin-bottom:10px">现在切入「案发现场」，处理 8 起真实线上事故吧。</div>
        <button id="goForensicsBtn" type="button" class="btn-signal">进入案发现场实战 →</button>
      </div>`;
    } else {
      const nextIdx = (tutState.lessonIdx + 1) % TUTORIAL_LESSONS.length;
      html += `<div class="debrief-block">
        <div class="debrief-badge">MODULE CLEARED</div>
        <div style="margin-bottom:9px">本课全部步骤已完成，继续下一课解锁更多能力。</div>
        <div style="display:flex;gap:8px;flex-wrap:wrap">
          <button id="nextLessonBtn" type="button" class="btn-signal">下一课：${escHtml(TUTORIAL_LESSONS[nextIdx].shortTitle)} →</button>
          <button id="replayLessonBtn" type="button">重练本课</button>
        </div>
      </div>`;
    }
  } else {
    const step = lesson.steps[tutState.stepIdx];
    html += `<div class="tut-task-card">
      <div style="font-weight:800;margin-bottom:4px">${escHtml(step.title)}</div>
      <div style="color:var(--ink-secondary)">${escHtml(step.explain)}</div>
      <div style="margin-top:6px;font-weight:800">动手任务：${escHtml(step.task)}</div>
      <div class="tut-cmd-row">
        <span>${highlightCommand(step.sampleCmd)}</span>
        <button id="fillCmdBtn" type="button">填入命令</button>
      </div>
    </div>`;

    if (tutFeedback) {
      html += `<div class="tut-feedback ${tutFeedback.type}">${escHtml(tutFeedback.text)}</div>`;
    }
    html += `<div class="tut-actions">
      <button id="replayLessonBtn" type="button">重头开始本课</button>
      <button id="skipToForensicsBtn" type="button">直接去案发现场 →</button>
    </div>`;
  }

  goalBox.innerHTML = html;

  const fillBtn = document.getElementById("fillCmdBtn");
  if (fillBtn) {
    fillBtn.addEventListener("click", () => {
      const step = lesson.steps[tutState.stepIdx];
      if (!step) return;
      cmdInput.value = step.sampleCmd;
      cmdInput.focus();
    });
  }
  const nextBtn = document.getElementById("nextLessonBtn");
  if (nextBtn) nextBtn.addEventListener("click", () => startTutorialLesson((tutState.lessonIdx + 1) % TUTORIAL_LESSONS.length, 0));
  const replayBtn = document.getElementById("replayLessonBtn");
  if (replayBtn) replayBtn.addEventListener("click", () => startTutorialLesson(tutState.lessonIdx, 0));
  const goBtn = document.getElementById("goForensicsBtn") || document.getElementById("skipToForensicsBtn");
  if (goBtn) goBtn.addEventListener("click", () => setMode("forensics"));
}

function renderGoalBox(state) {
  if (playMode === "tutorial") {
    renderTutorialBox();
    return;
  }

  const sc = scenarios.find(s => s.id === state.scenario_id);
  const steps = (state.command_log || []).length;
  const goalBox = document.getElementById("goalBox");
  const statusBadge = document.getElementById("statusBadge");
  const hasForensics = Boolean(sc && sc.forensics);
  const isForensics = playMode === "forensics" && hasForensics;

  const details = state.goal.details || [];
  const doneCount = details.filter(d => d.startsWith("[达成]")).length;
  const pct = state.goal.passed ? 100 : (details.length ? Math.round((doneCount / details.length) * 100) : 0);

  rightPanelMicro.textContent = isForensics ? "INCIDENT REPORT // CASE FILE" : "PRACTICE BRIEF // OBJECTIVE";
  rightPanelTitle.textContent = isForensics ? "事故报告与线索" : "场景目标与诊断";
  goalBox.className = `report-card has-signal-top${state.goal.passed ? " goal-pass" : ""}`;
  statusBadge.className = `status-pill${state.goal.passed ? " passed" : ""}`;
  statusBadge.textContent = state.goal.passed
    ? `RESOLVED · ${steps} STEPS`
    : `ACTIVE · ${steps} STEPS`;

  if (isForensics) {
    const f = sc.forensics;
    let html = `<div class="card-kicker"><span class="micro-label">CASE DISPATCH // CLUE ${clueLevel}/3</span><h3><span>${escHtml(sc.title.replace(/^场景[一二三四五六七八九十]+：/, ""))}</span></h3></div>`;
    if (sc && (sc.difficulty || sc.topic)) {
      const est = sc.estimated_steps > 0 ? ` · 参考约 ${sc.estimated_steps} 步` : "";
      html += `<div class="case-meta-line"><span class="micro-label">META</span><strong>${escHtml(sc.difficulty || "")}</strong><span>知识点：${escHtml(sc.topic || "")}${escHtml(est)}</span></div>`;
    }
    html += `<div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div>`;
    html += `<div class="incident-msg">
      <div class="incident-meta"><span class="incident-sender">${escHtml(f.sender)}</span><span class="micro-label">PRIORITY // URGENT</span></div>
      <div>${escHtml(f.distress_msg)}</div>
    </div>`;

    if (!state.goal.passed) {
      html += `<div class="clue-bar"><span class="micro-label">INVESTIGATION CLUES</span>`;
      if (clueLevel < 3) {
        html += `<button id="unlockClueBtn" type="button" class="btn-signal">解锁 0${clueLevel + 1} 号线索</button>`;
      }
      html += `</div>`;
    }

    for (let i = 0; i < clueLevel && i < f.clues.length; i++) {
      html += `<div class="clue-item"><span class="clue-num">0${i + 1}</span><span>${escHtml(f.clues[i])}</span></div>`;
    }

    if (clueLevel >= 3 && !state.goal.passed) {
      html += renderGoalChecklist(details);
    }

    if (state.goal.passed) {
      const clueBadge = clueLevel === 0 ? "ZERO CLUES" : `CLUES ${clueLevel}/3`;
      html += `<div class="debrief-block">
        <div class="debrief-badge">CASE CLOSED · ${steps} STEPS · ${clueBadge}</div>
        <div><b>事故复盘：</b>${escHtml(f.debrief)}</div>`;
      if (challengePar !== null) {
        const cmp = steps <= challengePar ? `你只用了 ${steps} 步，追平或超越了 ${challengePar} 步挑战！` : `你用了 ${steps} 步通关，挑战目标是 ${challengePar} 步。`;
        html += `<div style="margin-top:6px;font-weight:800">${escHtml(cmp)}</div>`;
      }
      if (sc.teaching_points && sc.teaching_points.length) {
        html += `<ul class="clean">${sc.teaching_points.map(p => `<li>${escHtml(p)}</li>`).join("")}</ul>`;
      }
      html += `</div>`;
    }

    goalBox.innerHTML = html;
    const clueBtn = document.getElementById("unlockClueBtn");
    if (clueBtn) {
      clueBtn.addEventListener("click", () => {
        clueLevel = Math.min(3, clueLevel + 1);
        saveLabProgress();
        renderGoalBox(currentState);
      });
    }
    return;
  }

  let gHtml = `<div class="card-kicker"><span class="micro-label">OBJECTIVE // ${pct}%</span><h3><span>${escHtml(sc ? sc.title : "自由沙盒")}</span></h3></div>`;
  if (sc && (sc.difficulty || sc.topic)) {
    const est = sc.estimated_steps > 0 ? ` · 参考约 ${sc.estimated_steps} 步` : "";
    gHtml += `<div class="case-meta-line"><span class="micro-label">META</span><strong>${escHtml(sc.difficulty || "")}</strong><span>知识点：${escHtml(sc.topic || "")}${escHtml(est)}</span></div>`;
  }
  gHtml += `<div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div>`;
  if (sc) {
    gHtml += `<div><b>背景：</b>${escHtml(sc.background)}</div>`;
    gHtml += `<div style="margin-top:4px"><b>目标：</b>${escHtml(sc.goal)}</div>`;
  }
  gHtml += `<div style="margin-top:6px;font-weight:800">${escHtml(state.goal.summary)}</div>`;
  if (state.goal.passed && challengePar !== null) {
    const cmp = steps <= challengePar ? `你只用了 ${steps} 步，追平或超越了 ${challengePar} 步挑战！` : `你用了 ${steps} 步通关，挑战目标是 ${challengePar} 步。`;
    gHtml += `<div style="margin-top:4px;font-weight:800">${escHtml(cmp)}</div>`;
  }
  gHtml += renderGoalChecklist(details);
  if (sc && sc.reference_commands.length) {
    gHtml += `<details style="margin-top:9px"><summary>查看参考解法与教学要点</summary>`;
    gHtml += `<pre class="file-pre">${escHtml(sc.reference_commands.join("\n"))}</pre>`;
    gHtml += `<ul class="clean">${sc.teaching_points.map(p => `<li>${escHtml(p)}</li>`).join("")}</ul></details>`;
  }
  goalBox.innerHTML = gHtml;
}

function renderState(state, { logCmd = true, recordTimeline = true, resetTimeline = false } = {}) {
  const graphLoading = document.getElementById("graphLoading");
  if (graphLoading) graphLoading.remove();
  currentState = state;
  if (resetTimeline) {
    timeline = [{ cmd: "初始状态", repo: state.repo, events: [] }];
  } else if (recordTimeline && state.state_changed !== false) {
    timeline.push({ cmd: state.command || "状态更新", repo: state.repo, events: state.events || [] });
  }
  renderStrip(state.scenario_id);
  updateTimelineUI(timeline.length - 1);

  if (logCmd && (state.command || state.output)) {
    appendLog(state.command, state.output, state.ok, state.warnings);
  }
  undoBtn.disabled = !state.can_undo;
  const head = state.repo.head;
  document.getElementById("headBadge").textContent =
    head.kind === "Attached" ? `HEAD → ${head.value} (${head.commit})` : `DETACHED (${head.commit})`;

  const stashCount = typeof state.repo.stash_count === "number" ? state.repo.stash_count : 0;
  if (stashCount > 0) {
    stashBadge.style.display = "inline-flex";
    stashBadge.textContent = `STASH ${stashCount}`;
  } else {
    stashBadge.style.display = "none";
  }

  renderGoalBox(state);
  document.getElementById("explainText").textContent = state.explanation || "";

  const warnBox = document.getElementById("warnBox");
  if (state.warnings && state.warnings.length) {
    warnBox.style.display = "block";
    warnBox.innerHTML = `<div class="card-kicker"><span class="micro-label">WARNING // ALERT</span><h3>危险与注意事项</h3></div>` +
      state.warnings.map(w => `<div>! ${escHtml(w)}</div>`).join("");
  } else {
    warnBox.style.display = "none";
  }

  const conflictBox = document.getElementById("conflictBox");
  const conflicts = state.repo.conflicts || [];
  if (conflicts.length) {
    conflictBox.style.display = "block";
    conflictBox.innerHTML = `<div class="card-kicker"><span class="micro-label">CONFLICT RESOLVER</span><h3>冲突解决面板</h3></div>`;
    conflicts.forEach(cf => {
      const wrap = document.createElement("div");
      wrap.style.marginTop = "6px";

      const titleLine = document.createElement("div");
      const b = document.createElement("b");
      b.textContent = cf.path;
      titleLine.appendChild(b);
      titleLine.appendChild(document.createTextNode(` (${cf.resolved ? "已解决，请 git add" : "待解决"})`));
      wrap.appendChild(titleLine);

      const pre = document.createElement("pre");
      pre.className = "file-pre";
      pre.textContent = `<<<<<<< ours (当前)\n${(cf.ours || []).join("\n")}\n=======\n${(cf.theirs || []).join("\n")}\n>>>>>>> theirs (传入)`;
      wrap.appendChild(pre);

      const actions = document.createElement("div");
      actions.className = "conflict-actions";
      const safePath = quoteArg(cf.path);
      const defs = [
        { label: "保留 ours", cmd: `resolve ${safePath} ours`, cls: "" },
        { label: "保留 theirs", cmd: `resolve ${safePath} theirs`, cls: "" },
        { label: "两者都保留", cmd: `resolve ${safePath} both`, cls: "" },
        { label: `git add ${cf.path}`, cmd: `git add ${safePath}`, cls: "btn-signal" },
      ];
      defs.forEach(d => {
        const btn = document.createElement("button");
        btn.type = "button";
        if (d.cls) btn.className = d.cls;
        btn.textContent = d.label;
        btn.addEventListener("click", () => runCmd(d.cmd));
        actions.appendChild(btn);
      });
      wrap.appendChild(actions);
      conflictBox.appendChild(wrap);
    });
  } else {
    conflictBox.style.display = "none";
  }

  const wt = state.repo.worktree || {};
  renderDiffBox(timeline[0] ? timeline[0].repo : null, state.repo, Boolean(state.goal && state.goal.passed));

  document.getElementById("filesContent").innerHTML = Object.entries(wt).map(([k, lines]) =>
    `<div style="margin-top:6px"><b>${escHtml(k)}</b><pre class="file-pre">${escHtml(lines.join("\n"))}</pre></div>`
  ).join("");
}

/* ==================== 教程引擎 ==================== */
function startTutorialLesson(lessonIdx, stepIdx = 0, replayCmds = []) {
  if (!api) return;
  tutState.lessonIdx = Math.min(TUTORIAL_LESSONS.length - 1, Math.max(0, lessonIdx));
  tutState.stepIdx = stepIdx;
  tutState.lessonCmds = Array.isArray(replayCmds) ? [...replayCmds] : [];
  tutFeedback = null;
  saveTutorialProgress();

  const lesson = currentLesson();
  termLog.innerHTML = "";
  let state = JSON.parse(api.load_scenario_json(lesson.initScenario));
  for (const setupCmd of lesson.setupCmds || []) {
    state = JSON.parse(api.exec_command_json(setupCmd));
  }
  for (const prevCmd of tutState.lessonCmds) {
    state = JSON.parse(api.exec_command_json(prevCmd));
  }
  state.command = "";
  state.output = tutState.stepIdx > 0
    ? `已续学「${lesson.title}」（恢复到第 ${Math.min(tutState.stepIdx + 1, lesson.steps.length)} 步）。`
    : `已进入「${lesson.title}」，跟着右侧引导敲下第一条命令吧！`;
  state.explanation = lesson.analogy;
  renderState(state, { logCmd: true, resetTimeline: true });
}

function evaluateTutorialStep(cmd, state) {
  if (playMode !== "tutorial") return;
  const lesson = currentLesson();
  const step = lesson.steps[tutState.stepIdx];
  if (!step) return;

  if (step.check(cmd, state)) {
    tutState.lessonCmds = [...(tutState.lessonCmds || []), cmd];
    tutState.stepIdx += 1;
    if (tutState.stepIdx >= lesson.steps.length) {
      if (!tutState.completedLessons.includes(lesson.id)) {
        tutState.completedLessons.push(lesson.id);
      }
      tutFeedback = { type: "ok", text: `✓ 「${lesson.shortTitle}」全部步骤已通关！` };
    } else {
      tutFeedback = { type: "ok", text: "✓ 命令正确，已自动进入下一步。" };
    }
    saveTutorialProgress();
  } else {
    tutFeedback = { type: "hint", text: `提示：${step.wrongHint}` };
  }
  renderStrip(state.scenario_id);
  renderTutorialBox();
  updateTimelineUI(timeline.length - 1);
}

/* ==================== 模式切换与交互 ==================== */
function setMode(mode) {
  const prevMode = playMode;
  playMode = mode;
  modeTutorialBtn.classList.toggle("active", mode === "tutorial");
  modeForensicsBtn.classList.toggle("active", mode === "forensics");
  modeNormalBtn.classList.toggle("active", mode === "normal");

  if (mode === "tutorial") {
    challengeBanner.style.display = "none";
    const lesson = currentLesson();
    const canResume = tutState.stepIdx > 0 && tutState.stepIdx < lesson.steps.length && (tutState.lessonCmds || []).length > 0;
    startTutorialLesson(tutState.lessonIdx, canResume ? tutState.stepIdx : 0, canResume ? tutState.lessonCmds : []);
    return;
  }

  if (prevMode === "tutorial" && api) {
    clueLevel = 0;
    termLog.innerHTML = "";
    const targetSc = scenarios[0] ? scenarios[0].id : "wrong-branch";
    renderState(JSON.parse(api.load_scenario_json(targetSc)), { logCmd: true, resetTimeline: true });
    return;
  }

  if (currentState) {
    renderStrip(currentState.scenario_id);
    renderGoalBox(currentState);
    renderDiffBox(timeline[0] ? timeline[0].repo : null, currentState.repo, Boolean(currentState.goal && currentState.goal.passed));
    updateTimelineUI(timeline.length - 1);
    saveLabProgress();
  }
  renderResumeBar();
}

function runCmd(cmd) {
  if (!api || !cmd.trim()) return;
  inputHistory.push(cmd);
  historyCursor = inputHistory.length;
  const state = JSON.parse(api.exec_command_json(cmd));
  if (playMode !== "tutorial") {
    sessionCmds.push(cmd);
    pendingSavedProgress = null;
    renderResumeBar();
  }
  renderState(state, { logCmd: true, recordTimeline: true });
  if (playMode !== "tutorial") {
    saveLabProgress();
  }
  evaluateTutorialStep(cmd, state);
}

async function boot() {
  try {
    api = await import(LAB_JS_PATH);
  } catch (err) {
    const graphLoading = document.getElementById("graphLoading");
    if (graphLoading) graphLoading.remove();
    banner.style.display = "block";
    banner.innerHTML = `未检测到 MoonBit 编译产物 <code>web/lab.js</code>。本地开发请在根目录执行：<code>moon build --target js --release &amp;&amp; cp _build/js/release/build/cmd/web/web.js web/lab.js</code>，然后刷新本页。`;
    return;
  }
  scenarios = JSON.parse(api.list_scenarios_json());

  const params = new URLSearchParams(location.search);
  const initId = params.get("scenario") || scenarios[0].id;
  const modeParam = params.get("mode");
  const parParam = params.get("par");
  if (parParam && !Number.isNaN(Number(parParam))) {
    challengePar = Number(parParam);
    challengeBanner.style.display = "block";
    challengeBanner.textContent = `步数挑战：分享者用 ${challengePar} 步救回了这个仓库，试试你能几步？`;
  }

  if (modeParam === "tutorial") {
    setMode("tutorial");
    return;
  }
  if (modeParam === "normal") {
    playMode = "normal";
    modeTutorialBtn.classList.remove("active");
    modeForensicsBtn.classList.remove("active");
    modeNormalBtn.classList.add("active");
  }

  clueLevel = 0;
  termLog.innerHTML = "";
  sessionCmds = [];
  const initState = JSON.parse(api.load_scenario_json(initId));
  renderState(initState, { logCmd: true, resetTimeline: true });

  const cmdsParam = params.get("cmds");
  if (cmdsParam) {
    const lines = cmdsParam.split(/\r?\n/).map(s => s.trim()).filter(Boolean);
    for (const line of lines) {
      const stepState = JSON.parse(api.exec_command_json(line));
      sessionCmds.push(line);
      renderState(stepState, { logCmd: true, recordTimeline: true });
    }
  } else {
    const validIds = new Set(scenarios.map(s => s.id));
    const loaded = loadSavedProgress(validIds);
    pendingSavedProgress = loaded.data;
    progressErrorNotice = loaded.error;
    renderResumeBar();
  }
}

modeTutorialBtn.addEventListener("click", () => setMode("tutorial"));
modeForensicsBtn.addEventListener("click", () => setMode("forensics"));
modeNormalBtn.addEventListener("click", () => setMode("normal"));
timeSlider.addEventListener("input", () => updateTimelineUI(Number(timeSlider.value)));

undoBtn.addEventListener("click", () => {
  if (!api) return;
  const undone = JSON.parse(api.undo_json());
  if (undone.ok) {
    if (typeof undone.undo_depth === "number") {
      timeline = timeline.slice(0, Math.max(1, undone.undo_depth + 1));
      timeline[timeline.length - 1] = { cmd: "撤销后状态", repo: undone.repo, events: undone.events || [] };
    } else if (timeline.length > 1) {
      timeline.pop();
    }
    if (playMode !== "tutorial" && sessionCmds.length > 0) {
      sessionCmds.pop();
      saveLabProgress();
    }
  }
  renderState(undone, { logCmd: true, recordTimeline: false });
});

resetBtn.addEventListener("click", () => {
  if (!api) return;
  if (playMode === "tutorial") {
    startTutorialLesson(tutState.lessonIdx, 0);
    return;
  }
  clueLevel = 0;
  termLog.innerHTML = "";
  renderState(JSON.parse(api.reset_scenario_json()), { logCmd: true, resetTimeline: true });
});

shareBtn.addEventListener("click", async (ev) => {
  if (!currentState) return;
  const steps = (currentState.command_log || []).length;
  const url = new URL(location.href);
  url.searchParams.set("scenario", currentState.scenario_id);
  url.searchParams.set("mode", playMode);
  if (!ev.shiftKey && playMode !== "tutorial" && currentState.goal && currentState.goal.passed && steps > 0) {
    url.searchParams.delete("cmds");
    url.searchParams.set("par", String(steps));
    const copied = await copyTextSafe(url.toString());
    if (copied) appendLog("", `已复制步数挑战链接（${steps} 步）。按住 Shift 点击分享可复制完整解法回放链接。`, true, []);
  } else {
    url.searchParams.delete("par");
    url.searchParams.set("cmds", (currentState.command_log || []).join("\n"));
    const copied = await copyTextSafe(url.toString());
    if (copied) appendLog("", "已复制命令回放链接到剪贴板。", true, []);
  }
});

termForm.addEventListener("submit", e => {
  e.preventDefault();
  const val = cmdInput.value.trim();
  if (!val) return;
  cmdInput.value = "";
  runCmd(val);
});

cmdInput.addEventListener("keydown", e => {
  if (e.key === "Tab") {
    e.preventDefault();
    const parts = cmdInput.value.split(/\s+/);
    const last = parts[parts.length - 1] || "";
    let candidates = [];
    if (parts.length === 1) {
      candidates = ["git", "edit", "resolve"];
    } else if (parts[0] === "git" && parts.length === 2) {
      candidates = GIT_SUBCMDS;
    } else if (parts[0] === "git" && parts[1] === "stash" && parts.length === 3) {
      candidates = ["push", "apply", "pop", "drop", "list"];
    } else if (parts[0] === "git" && parts[1] === "commit" && (parts.length === 3 || parts.length === 4)) {
      candidates = ["--amend", "--no-edit", "-m"];
    } else if (parts[0] === "resolve" && parts.length === 3) {
      candidates = ["ours", "theirs", "both"];
    } else if (currentState && currentState.repo) {
      const repo = currentState.repo;
      if (parts[0] === "edit" || parts[0] === "resolve" || (parts[0] === "git" && parts[1] === "add")) {
        candidates = Object.keys(repo.worktree || {});
      } else {
        candidates = [
          ...(repo.branches || []).map(b => b.name),
          ...(repo.remote_branches || []).map(rb => rb.name),
          ...(repo.commits || []).map(c => c.id),
          ...(repo.reflog || []).map(r => r.ref)
        ];
      }
    }
    const match = candidates.find(c => c.startsWith(last) && c !== last);
    if (match) {
      parts[parts.length - 1] = match;
      cmdInput.value = parts.join(" ") + (parts.length <= 2 ? " " : "");
    }
    return;
  }
  if (e.key === "ArrowUp" && historyCursor > 0) {
    historyCursor--;
    cmdInput.value = inputHistory[historyCursor];
    e.preventDefault();
  } else if (e.key === "ArrowDown") {
    historyCursor = Math.min(inputHistory.length, historyCursor + 1);
    cmdInput.value = inputHistory[historyCursor] || "";
    e.preventDefault();
  }
});

document.querySelectorAll("#quickBar button").forEach(btn => {
  btn.addEventListener("click", () => runCmd(btn.getAttribute("data-cmd")));
});

boot();
