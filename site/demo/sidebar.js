import { Activity, DotKind, Keys, MISSING_FOLDER_TITLE } from './data.js';
import { h, icon, renderKeepingFocus } from './dom.js';
import { createDragController } from './drag.js';
import { openMenu } from './popover.js';
import { statusDot } from './status.js';
import {
  getProject, moveProject, moveProjectBy, openSettings, openTerminal, selectProject, sessionTasks, state, toggleCollapsed,
} from './store.js';

const SETTINGS_KEY = 'settings-button';

function sessionDot(task) {
  if (task.activity === Activity.NEEDS_INPUT) return statusDot(DotKind.NEEDS_INPUT);
  if (task.activity === Activity.WORKING) return statusDot(DotKind.WORKING);
  if (task.attention) return statusDot(DotKind.FINISHED);
  if (task.activity === Activity.IDLE) return statusDot(DotKind.IDLE);
  return statusDot(DotKind.IDLE, { hidden: true });
}

function sessionRow(task) {
  const selected = state.openTerminalTaskId === task.id;
  return h('div', {
    class: `sess-row${selected ? ' is-selected' : ''}`, role: 'button', tabindex: '0', 'aria-current': selected ? 'true' : null,
    'data-task-id': task.id, 'data-focus-key': `session:${task.id}`,
  }, sessionDot(task), h('span', { class: 'sess-title' }, task.title), h('span', { class: 'sess-time' }, task.ago));
}

function projectDots(tasks) {
  const has = (test) => tasks.some(test);
  return [
    has((t) => t.activity === Activity.WORKING) && statusDot(DotKind.WORKING),
    has((t) => t.activity === Activity.NEEDS_INPUT) && statusDot(DotKind.NEEDS_INPUT),
    has((t) => t.attention) && statusDot(DotKind.FINISHED),
    has((t) => t.activity === Activity.IDLE) && statusDot(DotKind.IDLE),
  ];
}

function groupEl(project) {
  const sessions = sessionTasks(project.id);
  const open = !state.collapsed.has(project.id);
  // Tasks with a session row show their dot there, not twice.
  const shown = new Set(open ? sessions.map((t) => t.id) : []);
  const summarized = state.tasks.filter((t) => t.projectId === project.id && !shown.has(t.id));
  const selected = project.id === state.selectedProjectId && state.openTerminalTaskId === null;
  const row = h('div', {
    class: `proj-row${selected ? ' is-selected' : ''}`, role: 'button', tabindex: '0',
    'aria-expanded': sessions.length ? String(open) : null, 'aria-current': selected ? 'true' : null,
    'data-project-id': project.id, 'data-focus-key': `project:${project.id}`,
    'aria-label': project.name,
  },
  h('span', { class: `proj-chevron${open ? ' is-open' : ''}`, 'data-chevron': '' }, sessions.length ? icon('chevronRight') : null),
  h('span', { class: 'proj-name' }, project.name),
  h('span', { class: 'proj-dots' }, projectDots(summarized)),
  !project.exists && h('span', { class: 'proj-warn', title: MISSING_FOLDER_TITLE }, icon('warning')));
  return h('div', { class: 'proj-group', 'data-project-id': project.id }, row, open && sessions.map(sessionRow));
}

export function createSidebar(host, parent) {
  const zone = h('div', { class: 'proj-zone', 'data-zone': 'projects' });
  const list = h('div', { class: 'sidebar-list' }, zone);
  const settings = h('button', {
    type: 'button', class: 'link-btn', 'data-focus-key': SETTINGS_KEY, onClick: () => openSettings(),
  }, icon('gear'), 'Settings');
  const el = h('aside', { class: 'sidebar', 'aria-label': 'Projects' },
    h('div', { class: 'sidebar-head' }, 'Projects'), list, h('div', { class: 'sidebar-foot' }, settings));
  parent.append(el);
  let dirty = false;

  const drag = createDragController({
    root: list,
    host,
    itemSelector: '.proj-group',
    zoneSelector: '[data-zone]',
    handleSelector: '.proj-row',
    keyOf: (item) => item.dataset.projectId,
    zoneKeyOf: (z) => z.dataset.zone,
    onDrop: ({ key, toIndex }) => moveProject(key, toIndex),
    onIdle: () => { if (dirty) render(); },
  });

  function render() {
    if (drag.isBusy()) { dirty = true; return; }
    dirty = false;
    renderKeepingFocus(el, () => zone.replaceChildren(...state.projects.map(groupEl)));
  }

  function activate(target) {
    const session = target.closest('.sess-row');
    if (session) { openTerminal(session.dataset.taskId); return; }
    const row = target.closest('.proj-row');
    if (!row) return;
    if (target.closest('[data-chevron]') && sessionTasks(row.dataset.projectId).length) toggleCollapsed(row.dataset.projectId);
    else selectProject(row.dataset.projectId);
  }

  list.addEventListener('click', (e) => activate(e.target));

  list.addEventListener('keydown', (e) => {
    const row = e.target.closest('.proj-row');
    if (e.target !== row && e.target !== e.target.closest('.sess-row')) return;
    if (row && e.altKey && (e.key === Keys.ARROW_UP || e.key === Keys.ARROW_DOWN)) {
      e.preventDefault();
      moveProjectBy(row.dataset.projectId, e.key === Keys.ARROW_UP ? -1 : 1);
    } else if (e.key === Keys.ENTER || e.key === Keys.SPACE) {
      e.preventDefault();
      activate(e.target);
    }
  });

  list.addEventListener('contextmenu', (e) => {
    const row = e.target.closest('.proj-row');
    if (!row) return;
    e.preventDefault();
    const id = row.dataset.projectId;
    const index = state.projects.indexOf(getProject(id));
    const items = [];
    if (index > 0) items.push({ label: 'Move Up', onSelect: () => moveProjectBy(id, -1) });
    if (index < state.projects.length - 1) items.push({ label: 'Move Down', onSelect: () => moveProjectBy(id, 1) });
    openMenu({ host, anchor: e.clientX || e.clientY ? { x: e.clientX, y: e.clientY } : row, items, label: `Actions for ${getProject(id).name}`, restoreKey: `project:${id}` });
  });

  return { render, el };
}
