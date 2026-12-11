import { Ids } from './data.js';
import { focusByKey, h, icon, mountLiveRegion } from './dom.js';
import { createBoard } from './board.js';
import { createPreparation } from './preparation.js';
import { createSettings } from './settings.js';
import { createSidebar } from './sidebar.js';
import { state, subscribe, subscribeTerm, toggleSidebar } from './store.js';
import { createTerminal } from './terminal.js';

const SidebarState = Object.freeze({ OPEN: 'open', CLOSED: 'closed' });
const COMPACT_QUERY = '(max-width: 820px)';

const root = document.getElementById(Ids.root);

if (root) {
  root.replaceChildren();
  root.tabIndex = -1;

  const toggle = h('button', {
    type: 'button', class: 'card-btn sidebar-toggle', 'aria-label': 'Toggle sidebar', 'aria-expanded': 'false', onClick: () => toggleSidebar(),
  }, icon('sidebar'));
  const titlebar = h('div', { class: 'titlebar' },
    h('div', { class: 'lights', 'aria-hidden': 'true' }, h('i'), h('i'), h('i')),
    toggle,
    h('div', { class: 'titlebar-title', 'aria-hidden': 'true' }, 'PiBoard'));
  const app = h('div', { class: 'app' });
  const main = h('main', { class: 'main' });
  const layer = h('div', { class: 'overlay-layer' });
  const shell = h('div', { class: 'demo-shell' }, titlebar, app);
  root.append(shell, layer);
  mountLiveRegion(root);

  const sidebar = createSidebar(root, app);
  app.append(main);
  const board = createBoard(root, main);
  const terminal = createTerminal(main);
  const preparation = createPreparation({ host: root, layer, shell });
  const settings = createSettings({ host: root, layer, shell });

  // Tapping the board closes the drawer on narrow screens.
  main.addEventListener('pointerdown', () => {
    if (state.sidebarOpen && window.matchMedia(COMPACT_QUERY).matches) toggleSidebar();
  }, true);

  let previousTerminalId = null;
  const renderAll = () => {
    root.dataset.sidebar = state.sidebarOpen ? SidebarState.OPEN : SidebarState.CLOSED;
    toggle.setAttribute('aria-expanded', String(state.sidebarOpen));
    board.render();
    sidebar.render();
    terminal.render();
    preparation.sync();
    settings.sync();
    if (!shell.inert) terminal.settleFocus();
    if (previousTerminalId !== null && state.openTerminalTaskId === null) focusByKey(root, `card:${previousTerminalId}`);
    previousTerminalId = state.openTerminalTaskId;
  };

  subscribe(renderAll);
  subscribeTerm(terminal.refresh);
  renderAll();
}
