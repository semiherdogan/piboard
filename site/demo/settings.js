import { Ids, Keys, PLAN_FIRST_CAPTION, Shortcuts } from './data.js';
import { h, icon } from './dom.js';
import { segmented, selectControl, switchControl, textInput } from './controls.js';
import { openModal } from './modal.js';
import { closeSettings, state } from './store.js';

const ILLUSTRATIVE_NOTE = 'Settings are illustrative in this demo.';
const IDLE_RECORD_TITLE = 'Record Shortcut';
const RECORDING_TITLE = 'Press keys...';
const CLOSE_LABEL = 'Close';
const AUTO_DETECT_PLACEHOLDER = 'Auto-detect';
const AGENT_ENABLED_CAPTION = 'Offered in the task preparation and project sheets. Off greys it out there; existing tasks keep their agent.';
const LAST_AGENT_CAPTION = 'At least one agent stays enabled.';
const MODIFIER_KEYS = new Set(['Shift', 'Control', 'Alt', 'Meta']);
const MODIFIER_SYMBOLS = [['ctrlKey', '⌃'], ['altKey', '⌥'], ['shiftKey', '⇧'], ['metaKey', '⌘']];
const SINGLE_CHARACTER = 1;
const SAMPLE = Object.freeze({
  fontSize: 13,
  lineHeight: 1.2,
  piVersion: '1.5.2',
  opencodeVersion: '1.4.3',
  claudeVersion: '2.1.341',
  opencodePath: '~/.opencode/bin/opencode',
  claudePath: '~/.local/bin/claude',
  claudeLogin: 'Signed in (claude.ai)',
});
const ProjectView = Object.freeze({ BOARD: 'board', LIST: 'list' });

const opts = (...labels) => labels.map((label) => ({ value: label, label }));
const group = (...items) => h('div', { class: 'form-group' }, items);
const section = (title, ...items) => h('section', { class: 'form-section' }, title ? h('h3', {}, title) : null, group(...items));
const row = (label, control) => h('div', { class: 'form-row' }, h('span', { class: 'form-label' }, label), control);
const note = (text) => h('p', { class: 'form-note' }, text);
const block = (control) => h('div', { class: 'form-block' }, control);
const value = (text) => h('span', { class: 'form-value' }, text);
const toggleRow = (label, checked = false) => row(label, switchControl({ label, checked }));
const buttonRow = (label, buttonLabel) => row(label, h('button', { type: 'button', class: 'btn-sm' }, buttonLabel));
const actions = (...labels) => h('div', { class: 'form-actions' }, labels.map((label) => h('button', { type: 'button', class: 'btn-sm' }, label)));
const readyPill = () => h('span', { class: 'status-pill' }, icon('check'), 'Ready');
const keycaps = (keys) => h('span', { class: 'keycaps' }, keys.map((key) => h('kbd', {}, key)));
const enabledRows = (caption) => [toggleRow('Enabled', true), note(caption)];
const executableRows = (ariaLabel, path) => [
  row('Executable path', textInput({ label: ariaLabel, placeholder: AUTO_DETECT_PLACEHOLDER })),
  note(`Leave empty to auto-detect at ${path} or shell PATH. A path set here is used as is, with no fallback.`),
];

function rangeRow(label, { min, max, step, initial, digits }) {
  const output = value(initial.toFixed(digits));
  const input = h('input', { type: 'range', min, max, step, value: initial, 'aria-label': label });
  input.addEventListener('input', () => { output.textContent = Number(input.value).toFixed(digits); });
  return row(label, h('span', { class: 'form-row-range' }, input, ' ', output));
}

function shortcutControl(title, initialKeys) {
  let keys = initialKeys;
  let recording = false;
  const button = h('button', { type: 'button', class: 'btn-sm' });
  const paint = () => {
    const shown = keys ? keys.join('') : IDLE_RECORD_TITLE;
    button.replaceChildren(recording ? RECORDING_TITLE : (keys ? keycaps(keys) : IDLE_RECORD_TITLE));
    button.setAttribute('aria-label', `${title}: ${recording ? RECORDING_TITLE : shown}`);
  };
  button.addEventListener('click', () => { recording = !recording; paint(); });
  button.addEventListener('blur', () => { if (recording) { recording = false; paint(); } });
  button.addEventListener('keydown', (e) => {
    if (!recording || MODIFIER_KEYS.has(e.key)) return;
    e.preventDefault();
    e.stopPropagation();
    recording = false;
    if (e.key !== Keys.ESCAPE) {
      const mods = MODIFIER_SYMBOLS.filter(([flag]) => e[flag]).map(([, symbol]) => symbol);
      keys = [...mods, e.key.length === SINGLE_CHARACTER ? e.key.toUpperCase() : e.key];
    }
    paint();
  });
  paint();
  return button;
}

const TABS = [
  {
    id: 'general', label: 'General', icon: 'gear',
    build: () => [
      section('Plan first', block(h('textarea', { class: 'text-input', 'aria-label': 'Plan first suffix', rows: '2' }, PLAN_FIRST_CAPTION)),
        note('Appended to the initial prompt when Plan first is checked in task preparation.')),
      section('Projects', row('Project view', segmented({ label: 'Project view', value: ProjectView.BOARD, options: [{ value: ProjectView.BOARD, label: 'Board' }, { value: ProjectView.LIST, label: 'List' }] }))),
      section('External Apps',
        row('Editor', selectControl({ label: 'Editor', value: 'Visual Studio Code', options: opts('Visual Studio Code', 'Cursor', 'Zed', 'Xcode') })),
        row('Terminal', selectControl({ label: 'Terminal', value: 'Terminal', options: opts('Terminal', 'iTerm', 'Ghostty') }))),
      section('Updates', toggleRow('Check automatically', true), note('Beta builds may be unstable.')),
    ],
  },
  {
    id: 'terminal', label: 'Terminal', icon: 'textformat',
    build: () => [
      section('Font',
        row('Font', selectControl({ label: 'Font', value: 'Menlo', options: opts('Menlo', 'SF Mono', 'Monaco') })),
        rangeRow('Size', { min: 9, max: 24, step: 1, initial: SAMPLE.fontSize, digits: 0 }),
        rangeRow('Line Height', { min: 1, max: 1.6, step: 0.05, initial: SAMPLE.lineHeight, digits: 2 })),
      section('Cursor',
        row('Style', selectControl({ label: 'Style', value: 'Block', options: opts('Block', 'Underline', 'Bar') })),
        toggleRow('Blink', true),
        row('Scrollback', selectControl({ label: 'Scrollback', value: '10,000 lines', options: opts('1,000 lines', '10,000 lines', '100,000 lines') })),
        note('Applies to new sessions.')),
      section('', toggleRow('Show Your Last Message', true),
        note("The line above a task's terminal starts with what you last wrote to the agent. Click it to find it in the terminal.")),
      section('', toggleRow('macOS Text Editing Keys', true), toggleRow('Use Option as Meta'), toggleRow('Select Text Without Shift'), toggleRow('Copy on Select')),
    ],
  },
  {
    id: 'shortcuts', label: 'Shortcuts', icon: 'keyboard',
    build: () => [
      section('Shortcuts', ...Shortcuts.map(({ title, keys }) => row(title, shortcutControl(title, keys))),
        note('Shortcuts work while PiBoard is the active app. Press Escape to cancel a recording.')),
    ],
  },
  {
    id: 'pi', label: 'Pi Runtime', icon: 'terminal',
    build: () => [
      section('Pi Runtime', ...enabledRows(AGENT_ENABLED_CAPTION),
        row('Status', readyPill()), row('Installed', value(SAMPLE.piVersion)), row('Latest', value(SAMPLE.piVersion)),
        actions('Check for Updates')),
      section('Previous Versions', row('None', null)),
      section('User Environment', buttonRow('~/.pi/agent', 'Open Folder'), buttonRow('Extensions', 'Update Extensions')),
      section('Commit Messages', row('Model', textInput({ label: 'Pi commit message model', placeholder: 'provider/model' })),
        note('Used when Pi is the commit message agent (General). Leave empty to let the agent choose.')),
    ],
  },
  {
    id: 'opencode', label: 'OpenCode', icon: 'agentOpenCode',
    build: () => [
      section('OpenCode', ...enabledRows(AGENT_ENABLED_CAPTION),
        ...executableRows('OpenCode executable path', SAMPLE.opencodePath),
        row('Status', readyPill()), row('Version', value(SAMPLE.opencodeVersion)), row('Executable', value(SAMPLE.opencodePath)),
        actions('Refresh', 'Update'),
        note('Install runs the official installer; Update runs opencode upgrade. PiBoard uses the path set above, otherwise the copy it finds at ~/.opencode/bin/opencode or on your shell PATH.')),
    ],
  },
  {
    id: 'claude', label: 'Claude Code', icon: 'agentClaude',
    build: () => [
      section('Claude Code', ...enabledRows(LAST_AGENT_CAPTION),
        ...executableRows('Claude Code executable path', SAMPLE.claudePath),
        row('Status', readyPill()), row('Version', value(SAMPLE.claudeVersion)), row('Executable', value(SAMPLE.claudePath)), row('Login', value(SAMPLE.claudeLogin)),
        actions('Refresh', 'Update'),
        note('Install runs the official installer; Update runs claude update. PiBoard uses the path set above, otherwise the copy it finds at ~/.local/bin/claude or on your shell PATH. Sign in by running claude and /login in a terminal.')),
      section('Sessions', row('Default Agent', textInput({ label: 'Default Agent', placeholder: 'agent name, e.g. architect' })),
        note('New sessions start with claude --agent <name>; the preparation sheet can turn it off per task. Leave empty to start without an agent.')),
      section('Commit Messages', row('Model', textInput({ label: 'Claude Code commit message model', placeholder: 'model name or alias' })),
        note('Used when Claude Code is the commit message agent (General). Leave empty to let Claude Code choose.')),
    ],
  },
];

export function createSettings({ host, layer, shell }) {
  let modal = null;

  function build() {
    const heading = h('h2', { id: Ids.settingsTitle, class: 'win-title' }, TABS[0].label);
    const closeButton = h('button', { type: 'button', class: 'light-close', 'aria-label': CLOSE_LABEL, onClick: () => closeSettings() });
    const bar = h('div', { class: 'win-bar' },
      h('div', { class: 'lights' }, closeButton, h('i', { 'aria-hidden': 'true' }), h('i', { 'aria-hidden': 'true' })),
      heading);
    const panel = h('div', { class: 'panel', id: Ids.settingsPanel, role: 'tabpanel', tabindex: '0' });
    const tabButtons = TABS.map((tab) => h('button', {
      type: 'button', class: 'tab', role: 'tab', id: `${Ids.tabPrefix}${tab.id}`, 'data-tab': tab.id, 'aria-controls': Ids.settingsPanel,
    }, icon(tab.icon), tab.label));
    const tablist = h('div', { class: 'tabs', role: 'tablist', 'aria-label': 'Settings' }, tabButtons);

    const select = (id, focus) => {
      const tab = TABS.find((t) => t.id === id);
      tabButtons.forEach((b) => {
        const on = b.dataset.tab === id;
        b.setAttribute('aria-selected', String(on));
        b.tabIndex = on ? 0 : -1;
        if (on && focus) b.focus();
      });
      heading.textContent = tab.label;
      panel.setAttribute('aria-labelledby', `${Ids.tabPrefix}${id}`);
      panel.scrollTop = 0;
      panel.replaceChildren(...tab.build(), h('p', { class: 'form-note is-footnote' }, ILLUSTRATIVE_NOTE));
    };
    tablist.addEventListener('click', (e) => {
      const button = e.target.closest('[data-tab]');
      if (button) select(button.dataset.tab, false);
    });
    tablist.addEventListener('keydown', (e) => {
      const at = tabButtons.indexOf(document.activeElement);
      if (at < 0) return;
      let next = null;
      if (e.key === Keys.ARROW_RIGHT) next = (at + 1) % tabButtons.length;
      else if (e.key === Keys.ARROW_LEFT) next = (at - 1 + tabButtons.length) % tabButtons.length;
      else if (e.key === Keys.HOME) next = 0;
      else if (e.key === Keys.END) next = tabButtons.length - 1;
      if (next === null) return;
      e.preventDefault();
      select(tabButtons[next].dataset.tab, true);
    });
    select(TABS[0].id, false);

    return [bar, tablist, panel];
  }

  function sync() {
    if (state.settingsOpen && !modal) {
      modal = openModal({
        host, layer, shell, content: build(), labelledBy: Ids.settingsTitle, wide: true, onRequestClose: closeSettings,
        initialFocus: (dialog) => dialog.querySelector('[role="tab"][aria-selected="true"]'),
      });
    } else if (!state.settingsOpen && modal) {
      modal.close();
      modal = null;
    }
  }

  return { sync };
}
