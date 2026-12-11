import {
  AGENTS, Activity, DEMO_ONLY_HINT, DotKind, EMPTY_TEXT, Keys, MISSING_FOLDER_TITLE, PointerKind, Runtime, STATUS_ORDER, STATUS_TITLE, TaskStatus,
} from './data.js';
import { h, icon, renderKeepingFocus } from './dom.js';
import { createDragController } from './drag.js';
import { openConfirm, openMenu } from './popover.js';
import { activityDotKind, metadataBadges, runtimeBadgeInfo, statusDot } from './status.js';
import {
  clearDone, getProject, getTask, openTerminal, requestMove, requestPreparation, selectTask, state, stopTask, tasksFor,
} from './store.js';

const Action = Object.freeze({
  OPEN_TERMINAL: 'open-terminal',
  STOP_IDLE: 'stop-idle',
  MOVE_MENU: 'move-menu',
  CLEAR: 'clear',
});

const CLEAR_FOCUS_KEY = 'clear';
const CLEAR_MESSAGE = 'Delete every task in Done?';
const CLEAR_HELP = 'Delete every task in Done';
const SHIFT_F10_KEY = 'F10';
const SINGLE_CLICK_COUNT = 1;
const DOUBLE_CLICK_COUNT = 2;

// click events are plain MouseEvents in some engines, so the pointer type comes from the last pointerdown.
let lastPointerType = null;

function iconButton(className, action, label, iconName, taskId) {
  return h('button', {
    type: 'button', class: `card-btn ${className}`, 'data-action': action, 'data-task-id': taskId, 'aria-label': label, title: label,
  }, icon(iconName));
}

function cardEl(task) {
  const showsTerminal = task.status === TaskStatus.IN_PROGRESS && task.hasSession;
  const idle = task.runtime === Runtime.RUNNING && task.activity === Activity.IDLE;
  const kind = activityDotKind(task);
  const info = runtimeBadgeInfo(task);
  const label = [task.title, info?.label].filter(Boolean).join(', ');
  return h('article', {
    class: `card${state.selectedTaskId === task.id ? ' is-selected' : ''}`,
    tabindex: '0',
    role: 'group',
    'aria-label': label,
    'data-task-id': task.id,
    'data-focus-key': `card:${task.id}`,
  },
  h('div', { class: 'card-title-row' },
    kind && statusDot(kind),
    task.attention && statusDot(DotKind.FINISHED),
    h('div', { class: 'card-title' }, task.title)),
  task.prompt && h('div', { class: 'card-prompt' }, task.prompt),
  task.hasSession && task.lastMessage && h('div', { class: 'card-last' }, icon('bubble'), task.lastMessage),
  h('div', { class: 'card-meta' }, metadataBadges(task)),
  showsTerminal && iconButton('card-term', Action.OPEN_TERMINAL, 'Open Terminal', 'terminal', task.id),
  h('div', { class: 'card-foot' },
    iconButton('card-move', Action.MOVE_MENU, `Move or act on "${task.title}"`, 'ellipsis', task.id),
    idle && iconButton('card-stop', Action.STOP_IDLE, `${AGENTS[task.agent].stopTitle} (idle)`, 'stop', task.id)));
}

function columnEl(project, status) {
  const tasks = tasksFor(project.id, status);
  const showClear = status === TaskStatus.DONE && tasks.length > 0;
  return h('section', { class: 'col', 'data-zone': status, 'aria-label': STATUS_TITLE[status] },
    h('div', { class: 'col-head' },
      h('span', { class: 'col-title' }, STATUS_TITLE[status]),
      h('span', { class: 'col-count' }, String(tasks.length)),
      h('span', { class: 'col-spacer' }),
      showClear && h('button', { type: 'button', class: 'col-clear', 'data-action': Action.CLEAR, title: CLEAR_HELP, 'data-focus-key': CLEAR_FOCUS_KEY }, 'Clear')),
    h('div', { class: 'col-list', 'data-list': '' },
      tasks.map(cardEl),
      h('div', { class: 'col-empty' }, icon('tray'), EMPTY_TEXT[status])));
}

function headerEl(project) {
  return h('div', { class: 'board-head' },
    h('h2', { class: 'board-title' }, project.name),
    h('div', { class: 'board-path' }, project.path),
    project.exists && h('div', { class: 'git-row' },
      h('span', {}, icon('branch'), project.branch),
      project.changes > 0 && h('span', { class: 'git-changes' }, icon('warning'), `${project.changes} changes`)));
}

function bannerEl(project) {
  return h('div', { class: 'banner', role: 'status' },
    icon('warning'),
    h('div', { class: 'banner-text' },
      h('div', { class: 'banner-title' }, MISSING_FOLDER_TITLE),
      h('div', { class: 'banner-msg' }, project.path)),
    h('div', { class: 'banner-actions' },
      h('button', { type: 'button', class: 'btn-sm', disabled: true, title: DEMO_ONLY_HINT }, 'Edit Project...'),
      h('button', { type: 'button', class: 'btn-sm', disabled: true, title: DEMO_ONLY_HINT }, 'Locate Folder...')));
}

export function createBoard(host, parent) {
  const el = h('div', { class: 'board' });
  parent.append(el);
  let dirty = false;

  const drag = createDragController({
    root: el,
    host,
    itemSelector: '.card',
    zoneSelector: '[data-zone]',
    listSelector: '[data-list]',
    excludeSelector: 'button, a, input',
    scrollSelector: '.board-cols',
    keyOf: (item) => item.dataset.taskId,
    zoneKeyOf: (zone) => zone.dataset.zone,
    onDrop: ({ key, toZone, toIndex }) => requestMove(key, toZone, toIndex),
    onIdle: () => { if (dirty) render(); },
  });

  function render() {
    el.hidden = state.openTerminalTaskId !== null;
    if (el.hidden) return;
    if (drag.isBusy()) { dirty = true; return; }
    dirty = false;
    const project = getProject(state.selectedProjectId);
    // replaceChildren stringifies a boolean, so the optional banner is spread rather than short-circuited.
    renderKeepingFocus(el, () => el.replaceChildren(
      headerEl(project),
      ...(project.exists ? [] : [bannerEl(project)]),
      h('div', { class: 'board-cols' }, STATUS_ORDER.map((status) => columnEl(project, status))),
    ));
  }

  function openActions(task, anchor) {
    const items = [];
    if (task.status === TaskStatus.IN_PROGRESS && task.hasSession) {
      items.push({ label: 'Open Terminal', onSelect: () => openTerminal(task.id) });
    } else if (task.status === TaskStatus.IN_PROGRESS) {
      items.push({ label: 'Prepare and Start...', onSelect: () => requestPreparation(task.id) });
    }
    if (task.runtime === Runtime.RUNNING) {
      items.push({ label: AGENTS[task.agent].stopTitle, destructive: true, onSelect: () => stopTask(task.id) });
    }
    if (items.length) items.push({ separator: true });
    for (const status of STATUS_ORDER.filter((s) => s !== task.status)) {
      items.push({
        label: `Move to ${STATUS_TITLE[status]}`,
        onSelect: () => requestMove(task.id, status, tasksFor(task.projectId, status).length),
      });
    }
    openMenu({ host, anchor, items, label: `Actions for ${task.title}`, restoreKey: `card:${task.id}` });
  }

  function openSession(task) {
    if (task.status !== TaskStatus.IN_PROGRESS) return;
    if (task.hasSession) openTerminal(task.id);
    else requestPreparation(task.id);
  }

  let firstClickTaskId = null;

  el.addEventListener('pointerdown', (e) => { lastPointerType = e.pointerType; });

  // Selecting re-renders the card, so the native dblclick never reaches it; the second click carries detail 2 instead.
  el.addEventListener('click', (e) => {
    const button = e.target.closest('[data-action]');
    if (button?.dataset.action === Action.CLEAR) {
      openConfirm({
        host, anchor: button, message: CLEAR_MESSAGE, confirmLabel: 'Delete', restoreKey: CLEAR_FOCUS_KEY,
        onConfirm: () => clearDone(state.selectedProjectId),
      });
      return;
    }
    const task = getTask(button?.dataset.taskId ?? e.target.closest('.card')?.dataset.taskId);
    if (!task) return;
    // The first click can move another control under the pointer, so repeat clicks on controls are dropped.
    if (button && e.detail > SINGLE_CLICK_COUNT) return;
    switch (button?.dataset.action) {
      case Action.OPEN_TERMINAL: openTerminal(task.id); break;
      case Action.STOP_IDLE: stopTask(task.id); break;
      case Action.MOVE_MENU: openActions(task, button); break;
      default:
        selectTask(task.id);
        if (e.detail === SINGLE_CLICK_COUNT) firstClickTaskId = task.id;
        // A re-render between the clicks can shift the layout, so the second click must hit the same task.
        else if (e.detail === DOUBLE_CLICK_COUNT && lastPointerType !== PointerKind.TOUCH && task.id === firstClickTaskId) openSession(task);
    }
  });

  el.addEventListener('keydown', (e) => {
    const card = e.target.closest('.card');
    if (!card || e.target !== card) return;
    const task = getTask(card.dataset.taskId);
    if (e.key === Keys.SPACE) {
      e.preventDefault();
      selectTask(task.id);
    } else if (e.key === Keys.ENTER) {
      e.preventDefault();
      if (task.status === TaskStatus.IN_PROGRESS && task.hasSession) openTerminal(task.id);
      else selectTask(task.id);
    } else if (e.key === SHIFT_F10_KEY && e.shiftKey) {
      e.preventDefault();
      openActions(task, card);
    }
  });

  el.addEventListener('contextmenu', (e) => {
    const card = e.target.closest('.card');
    const task = card && getTask(card.dataset.taskId);
    if (!task || e.pointerType === PointerKind.TOUCH) return;
    e.preventDefault();
    openActions(task, e.clientX || e.clientY ? { x: e.clientX, y: e.clientY } : card);
  });

  return { render };
}
