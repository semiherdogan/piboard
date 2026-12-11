import {
  Activity, AGENTS, LAST_REPLY_NOW, modelOf, PLAN_FIRST_CAPTION, Projects, Runtime, RunContext, RUN_CONTEXT_TITLE, RunUsage, SeedTasks,
  STATUS_TITLE, TaskStatus, Timings, WORKTREE_BRANCH_PREFIX,
} from './data.js';
import { announce } from './dom.js';
import {
  demoReply, echoLine, exitLine, interruptLines, resumeScript, scriptFor, scriptLength, visibleLines,
} from './transcripts.js';

// A seeded Working task is mid-run on first paint and only advances while its terminal is open.
const SEEDED_PROGRESS = 0.45;
const listeners = new Set();
const termListeners = new Set();
let ticker = 0;

export const state = {
  projects: Projects.map((p) => ({ ...p })),
  tasks: SeedTasks.map((t) => ({ ...t })),
  selectedProjectId: Projects[0].id,
  selectedTaskId: null,
  openTerminalTaskId: null,
  collapsed: new Set(),
  prep: null,
  settingsOpen: false,
  sidebarOpen: false,
};

export const subscribe = (fn) => { listeners.add(fn); return () => listeners.delete(fn); };
export const subscribeTerm = (fn) => { termListeners.add(fn); return () => termListeners.delete(fn); };
const emit = () => listeners.forEach((fn) => fn(state));
const emitTerm = (taskId) => termListeners.forEach((fn) => fn(taskId));

export const getTask = (id) => state.tasks.find((t) => t.id === id);
export const getProject = (id) => state.projects.find((p) => p.id === id);
export const tasksFor = (projectId, status) => state.tasks.filter((t) => t.projectId === projectId && t.status === status);
export const sessionTasks = (projectId) => tasksFor(projectId, TaskStatus.IN_PROGRESS).filter((t) => t.hasSession);
export const isRunning = (task) => task.runtime === Runtime.RUNNING;

function seedTerm(task) {
  if (!task.hasSession || !task.scriptKey) return;
  const script = scriptFor(task);
  const live = task.activity === Activity.WORKING;
  task.term = live
    ? { lines: [], run: { script, progress: SEEDED_PROGRESS, autoRun: false } }
    : { lines: [...script.lines], run: null };
}
state.tasks.forEach(seedTerm);

function place(task, status, index) {
  state.tasks.splice(state.tasks.indexOf(task), 1);
  task.status = status;
  const group = tasksFor(task.projectId, status);
  const at = Math.min(index, group.length);
  let insertAt = state.tasks.length;
  if (at < group.length) insertAt = state.tasks.indexOf(group[at]);
  else if (group.length) insertAt = state.tasks.indexOf(group[group.length - 1]) + 1;
  state.tasks.splice(insertAt, 0, task);
}

function flushRun(task) {
  const run = task.term?.run;
  if (!run) return;
  const chars = Math.floor(run.progress * scriptLength(run.script.lines));
  task.term.lines.push(...visibleLines(run.script.lines, chars));
  task.term.run = null;
}

function stopSession(task) {
  if (!isRunning(task)) return;
  flushRun(task);
  task.term.lines.push(exitLine(task.agent));
  task.runtime = Runtime.EXITED;
  task.activity = null;
}

export function requestMove(taskId, status, index) {
  const task = getTask(taskId);
  if (!task) return;
  const from = { status: task.status, index: tasksFor(task.projectId, task.status).indexOf(task) };
  const entering = status === TaskStatus.IN_PROGRESS && task.status !== TaskStatus.IN_PROGRESS;
  const leaving = status !== TaskStatus.IN_PROGRESS && task.status === TaskStatus.IN_PROGRESS;
  if (leaving) {
    stopSession(task);
    task.attention = false;
    if (state.openTerminalTaskId === taskId) state.openTerminalTaskId = null;
  }
  place(task, status, index);
  // The sheet is the only way to start an agent; the move itself never does.
  if (entering && !state.prep && !state.settingsOpen) {
    state.prep = { taskId, from };
    announce(`Moved "${task.title}" to ${STATUS_TITLE[status]}. Preparation sheet opened.`);
  } else if (status !== from.status) {
    announce(`Moved "${task.title}" to ${STATUS_TITLE[status]}.`);
  }
  emit();
}

export function requestPreparation(taskId) {
  const task = getTask(taskId);
  if (!task || state.prep || state.settingsOpen) return;
  state.prep = { taskId, from: null };
  emit();
}

export function cancelPreparation() {
  const prep = state.prep;
  if (!prep) return;
  const task = getTask(prep.taskId);
  state.prep = null;
  if (task && prep.from) {
    place(task, prep.from.status, prep.from.index);
    announce(`Cancelled. "${task.title}" is back in ${STATUS_TITLE[prep.from.status]}.`);
  }
  emit();
}

export function startPreparation({ prompt, agent, runContext, planFirst }) {
  const prep = state.prep;
  const task = prep && getTask(prep.taskId);
  if (!task) return;
  const resuming = task.hasSession;
  task.prompt = prompt;
  if (!resuming) task.agent = agent;
  task.model = modelOf(task);
  task.runContext = runContext;
  task.branch = runContext === RunContext.WORKTREE ? `${WORKTREE_BRANCH_PREFIX}${slug(task.title)}` : null;
  task.runtime = Runtime.RUNNING;
  task.activity = Activity.WORKING;
  task.attention = false;
  task.ago = LAST_REPLY_NOW;
  task.term ??= { lines: [], run: null };
  const sent = planFirst ? `${prompt} ${PLAN_FIRST_CAPTION}` : prompt;
  const script = resuming ? resumeScript(task.agent) : scriptFor({ ...task, prompt: sent });
  task.hasSession = true;
  task.term.run = { script, progress: 0, autoRun: true, durationMs: Timings.runDurationMs };
  state.prep = null;
  ensureTicker();
  announce(`${AGENTS[task.agent].title} started in ${RUN_CONTEXT_TITLE[runContext]}. "${task.title}" is working.`);
  openTerminal(task.id);
}

const slug = (title) => title.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

function finishRun(task) {
  const { script } = task.term.run;
  task.term.lines.push(...script.lines);
  task.term.run = null;
  task.activity = Activity.IDLE;
  task.turns += RunUsage.turns;
  task.tokensIn += RunUsage.tokensIn;
  task.tokensOut += RunUsage.tokensOut;
  task.ctxPercent += RunUsage.ctxPercent;
  task.lastReplyAt = LAST_REPLY_NOW;
  task.lastMessage = script.summary;
  const watching = state.openTerminalTaskId === task.id;
  task.attention = !watching;
  announce(watching ? `"${task.title}" is idle.` : `"${task.title}" finished while you were away.`);
  emit();
}

function tick() {
  let advanced = false;
  for (const task of state.tasks) {
    const run = task.term?.run;
    if (!run || !(run.autoRun || state.openTerminalTaskId === task.id)) continue;
    advanced = true;
    run.progress = Math.min(1, run.progress + Timings.tickMs / (run.durationMs ?? Timings.runDurationMs));
    if (run.progress >= 1) finishRun(task);
    else if (state.openTerminalTaskId === task.id) emitTerm(task.id);
  }
  if (!advanced) {
    clearInterval(ticker);
    ticker = 0;
  }
}

function ensureTicker() {
  if (!ticker) ticker = setInterval(tick, Timings.tickMs);
}

export function stopTask(taskId) {
  const task = getTask(taskId);
  if (!task || !isRunning(task)) return;
  stopSession(task);
  task.attention = false;
  announce(`${AGENTS[task.agent].title} stopped.`);
  emit();
}

export function resumeTask(taskId) {
  const task = getTask(taskId);
  if (!task || task.runtime !== Runtime.EXITED) return;
  task.runtime = Runtime.RUNNING;
  task.activity = Activity.WORKING;
  task.term.run = { script: resumeScript(task.agent), progress: 0, autoRun: true, durationMs: Timings.resumeDurationMs };
  ensureTicker();
  emit();
}

export function interruptTask(taskId) {
  const task = getTask(taskId);
  if (!task || !isRunning(task)) return;
  const wasBusy = task.activity !== Activity.IDLE;
  flushRun(task);
  const [signal, message] = interruptLines();
  task.term.lines.push(signal);
  if (wasBusy) task.term.lines.push(message);
  task.activity = Activity.IDLE;
  emit();
}

export function sendTerminalInput(taskId, value) {
  const task = getTask(taskId);
  if (!task?.term || !value.trim()) return;
  task.lastPrompt = value;
  task.term.lines.push(echoLine(task.agent, value), demoReply(task.agent));
  emit();
}

export function openTerminal(taskId) {
  const task = getTask(taskId);
  if (!task || !task.hasSession) return;
  state.openTerminalTaskId = taskId;
  state.selectedProjectId = task.projectId;
  state.selectedTaskId = taskId;
  state.sidebarOpen = false;
  if (task.attention) {
    task.attention = false;
    announce('Attention cleared.');
  }
  ensureTicker();
  emit();
}

export function closeTerminal() {
  state.openTerminalTaskId = null;
  emit();
}

export function selectProject(projectId) {
  if (projectId === state.selectedProjectId && state.openTerminalTaskId === null) {
    toggleCollapsed(projectId);
    return;
  }
  state.selectedProjectId = projectId;
  state.openTerminalTaskId = null;
  state.sidebarOpen = false;
  emit();
}

export function toggleCollapsed(projectId) {
  if (!state.collapsed.delete(projectId)) state.collapsed.add(projectId);
  emit();
}

export function selectTask(taskId) {
  state.selectedTaskId = taskId;
  emit();
}

export function moveProject(projectId, index) {
  const from = state.projects.findIndex((p) => p.id === projectId);
  if (from < 0) return;
  const [project] = state.projects.splice(from, 1);
  state.projects.splice(Math.max(0, Math.min(index, state.projects.length)), 0, project);
  announce(`${project.name} moved to position ${state.projects.indexOf(project) + 1}.`);
  emit();
}

export function moveProjectBy(projectId, delta) {
  const from = state.projects.findIndex((p) => p.id === projectId);
  const to = from + delta;
  if (from < 0 || to < 0 || to >= state.projects.length) return;
  moveProject(projectId, to);
}

export function clearDone(projectId) {
  const doomed = tasksFor(projectId, TaskStatus.DONE);
  state.tasks = state.tasks.filter((t) => !doomed.includes(t));
  if (doomed.some((t) => t.id === state.selectedTaskId)) state.selectedTaskId = null;
  announce(`Cleared ${doomed.length} done ${doomed.length === 1 ? 'task' : 'tasks'}.`);
  emit();
}

export function openSettings() {
  if (state.prep || state.settingsOpen) return;
  state.settingsOpen = true;
  emit();
}

export function closeSettings() {
  if (!state.settingsOpen) return;
  state.settingsOpen = false;
  emit();
}

export function toggleSidebar() {
  state.sidebarOpen = !state.sidebarOpen;
  emit();
}
