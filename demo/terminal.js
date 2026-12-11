import { AGENTS, modelOf, RUN_CONTEXT_TITLE, Runtime, RunContext } from './data.js';
import { focusByKey, focusFirstEnabled, focusKeyOf, h, icon, prefersReducedMotion, renderKeepingFocus } from './dom.js';
import { badge, runtimeBadgeInfo } from './status.js';
import {
  closeTerminal, getProject, getTask, interruptTask, resumeTask, sendTerminalInput, state, stopTask,
} from './store.js';
import { footerLines, PROMPT_GLYPH, scriptLength, SEPARATOR, visibleLines } from './transcripts.js';

const NEAR_BOTTOM_PX = 40;
const COARSE_POINTER_QUERY = '(pointer: coarse)';
const TOKENS_PER_K = 1000;
const SINGULAR_COUNT = 1;
const FocusKey = Object.freeze({
  INPUT: 'terminal-input',
  BACK: 'terminal-back',
  INTERRUPT: 'terminal-interrupt',
  STOP: 'terminal-stop',
  RESUME: 'terminal-resume',
});
// Where focus goes when the focused control is disabled or gone after a re-render, in order.
const FOCUS_FALLBACK = Object.freeze({
  [FocusKey.RESUME]: [FocusKey.STOP, FocusKey.BACK],
  [FocusKey.STOP]: [FocusKey.RESUME, FocusKey.BACK],
  [FocusKey.INTERRUPT]: [FocusKey.STOP, FocusKey.RESUME, FocusKey.BACK],
  [FocusKey.INPUT]: [FocusKey.BACK],
});
const SELECT_EVENT = 'select';
const INPUT_EVENTS = Object.freeze(['input', 'keyup', 'click', SELECT_EVENT]);

const isNearBottom = (body) => body.scrollHeight - body.scrollTop - body.clientHeight < NEAR_BOTTOM_PX;

function segEl(seg) {
  const [cls, text, href] = seg;
  return href
    ? h('a', { class: cls, href, target: '_blank', rel: 'noopener' }, text)
    : h('span', { class: cls }, text);
}

const lineEl = (line) => h('div', { class: ['term-line', line.row].filter(Boolean).join(' ') }, line.segs.map(segEl));

const formatTokens = (count) => (count < TOKENS_PER_K ? String(count) : `${(count / TOKENS_PER_K).toFixed(1)}k`);
const turnsLabel = (turns) => `${turns} ${turns === SINGULAR_COUNT ? 'turn' : 'turns'}`;
const locationOf = (task, project) => (task.runContext === RunContext.WORKTREE ? task.branch : project.branch);

function stripEl(task) {
  const meta = [
    task.agentProfile && `@${task.agentProfile}`,
    modelOf(task),
    turnsLabel(task.turns),
    `${formatTokens(task.tokensIn)} in, ${formatTokens(task.tokensOut)} out`,
    task.lastReplyAt,
  ].filter(Boolean).join(SEPARATOR);
  return h('div', { class: 'term-strip' },
    h('span', { class: 'strip-prompt' }, icon('person'), h('span', { class: 'strip-text' }, task.lastPrompt ?? task.prompt)),
    h('span', { class: 'strip-meta' }, meta));
}

const footerEl = (task) => h('div', { class: 'term-foot' },
  footerLines(task).map((segs) => h('div', { class: 'term-foot-line' }, segs.map(segEl))));

function transcriptOf(task) {
  const { lines, run } = task.term;
  if (!run) return { lines, typing: false };
  const total = scriptLength(run.script.lines);
  const chars = prefersReducedMotion() ? total : Math.floor(run.progress * total);
  return { lines: [...lines, ...visibleLines(run.script.lines, chars)], typing: true };
}

export function createTerminal(parent) {
  const el = h('div', { class: 'workspace' });
  parent.append(el);
  let shownId = null;
  const drafts = new Map();
  let focusPending = false;

  function fillOutput(out, task) {
    const { lines, typing } = transcriptOf(task);
    const nodes = lines.map(lineEl);
    if (typing) {
      if (!nodes.length) nodes.push(h('div', { class: 'term-line' }));
      nodes[nodes.length - 1].append(h('span', { class: 'cursor' }));
    }
    out.replaceChildren(...nodes);
  }

  function inputBox(task, project, accepting) {
    const typed = h('span', { class: 't-text' });
    const input = h('input', {
      type: 'text', 'aria-label': 'Terminal input', 'data-focus-key': FocusKey.INPUT, autocomplete: 'off', autocapitalize: 'off', spellcheck: 'false', disabled: !accepting,
    });
    input.value = drafts.get(task.id) ?? '';
    // The block cursor covers the character at the real caret; a range selection shows it at its end.
    const paintTyped = () => {
      const { value, selectionEnd } = input;
      const at = Math.min(selectionEnd ?? value.length, value.length);
      typed.replaceChildren(...[value.slice(0, at), accepting && h('span', { class: 'cursor' }, value.charAt(at)), value.slice(at + 1)].filter(Boolean));
    };
    paintTyped();
    for (const type of INPUT_EVENTS) input.addEventListener(type, paintTyped);
    input.addEventListener('input', () => drafts.set(task.id, input.value));
    const where = locationOf(task, project);
    const form = h('form', { class: 'term-input' }, h('span', { class: 't-glyph' }, `${PROMPT_GLYPH} `), typed, input);
    form.addEventListener('submit', (e) => {
      e.preventDefault();
      const value = input.value;
      drafts.delete(task.id);
      input.value = '';
      paintTyped();
      sendTerminalInput(task.id, value);
    });
    return h('div', { class: 'term-box' }, where && h('span', { class: 'term-tab', title: where }, where), form);
  }

  function headerEl(task, project) {
    const running = task.runtime === Runtime.RUNNING;
    const exited = task.runtime === Runtime.EXITED;
    const info = runtimeBadgeInfo(task);
    const where = locationOf(task, project);
    return h('div', { class: 'ws-head' },
      h('button', { type: 'button', class: 'ws-back', 'data-focus-key': FocusKey.BACK, onClick: () => closeTerminal() }, icon('chevronLeft'), 'Back to Board'),
      h('span', { class: 'ws-divider' }),
      h('div', { class: 'ws-titles' },
        h('div', { class: 'ws-title' }, task.title),
        h('div', { class: 'ws-sub' }, [project.path, where, RUN_CONTEXT_TITLE[task.runContext]].filter(Boolean).join(SEPARATOR))),
      h('div', { class: 'ws-actions' },
        info && badge(info.icon, info.label),
        h('button', {
          type: 'button', class: 'card-btn', 'data-focus-key': FocusKey.INTERRUPT, 'aria-label': 'Interrupt', title: 'Interrupt the current turn (Ctrl-C)', disabled: !running,
          onClick: () => interruptTask(task.id),
        }, icon('octagon')),
        h('button', { type: 'button', class: 'btn-sm is-destructive', 'data-focus-key': FocusKey.STOP, disabled: !running, onClick: () => stopTask(task.id) }, AGENTS[task.agent].stopTitle),
        exited && h('button', { type: 'button', class: 'btn-sm is-prominent', 'data-focus-key': FocusKey.RESUME, onClick: () => resumeTask(task.id) }, AGENTS[task.agent].resumeTitle)));
  }

  function render() {
    const task = state.openTerminalTaskId && getTask(state.openTerminalTaskId);
    el.hidden = !task;
    for (const id of drafts.keys()) if (!getTask(id)) drafts.delete(id);
    if (!task) { shownId = null; return; }
    const project = getProject(task.projectId);
    const out = h('div', { class: 'term-scroll' });
    const accepting = task.runtime === Runtime.RUNNING && !task.term.run;
    const body = h('div', { class: 'term', role: 'region', 'aria-label': `${task.title} terminal` },
      out, inputBox(task, project, accepting), footerEl(task));
    fillOutput(out, task);
    body.addEventListener('click', () => {
      if (!window.getSelection().toString()) body.querySelector('input')?.focus({ preventScroll: true });
    });
    const previous = shownId === task.id ? el.querySelector('.term-scroll') : null;
    const stick = !previous || isNearBottom(previous);
    const previousTop = previous?.scrollTop ?? 0;
    const focused = el.contains(document.activeElement) ? document.activeElement : null;
    const focusedKey = focusKeyOf(focused);
    const caret = focusedKey === FocusKey.INPUT ? [focused.selectionStart, focused.selectionEnd] : null;
    renderKeepingFocus(el, () => el.replaceChildren(headerEl(task, project), stripEl(task), body));
    if (focusedKey && !el.contains(document.activeElement)) focusFirstEnabled(el, FOCUS_FALLBACK[focusedKey] ?? []);
    if (caret) {
      const input = body.querySelector('input');
      input?.setSelectionRange(...caret);
      input?.dispatchEvent(new Event(SELECT_EVENT));
    }
    out.scrollTop = stick ? out.scrollHeight : previousTop;
    if (shownId !== task.id) {
      shownId = task.id;
      focusPending = true;
    }
  }

  // Called after the sheets sync: a sheet that is still open keeps the page inert and would swallow the focus.
  function settleFocus() {
    if (!focusPending || el.hidden) return;
    focusPending = false;
    const input = el.querySelector('input:not([disabled])');
    if (input && !window.matchMedia(COARSE_POINTER_QUERY).matches) input.focus({ preventScroll: true });
    else focusByKey(el, FocusKey.BACK);
  }

  function refresh(taskId) {
    const task = getTask(taskId);
    if (taskId !== state.openTerminalTaskId || !task?.term) return;
    const out = el.querySelector('.term-scroll');
    if (!out) return;
    const stick = isNearBottom(out);
    fillOutput(out, task);
    if (stick) out.scrollTop = out.scrollHeight;
  }

  return { render, refresh, settleFocus };
}
