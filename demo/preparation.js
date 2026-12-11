import { AGENTS, AgentKind, Ids, PLAN_FIRST_CAPTION, RUN_CONTEXT_TITLE, RunContext } from './data.js';
import { h, icon } from './dom.js';
import { segmented, selectControl } from './controls.js';
import { openModal } from './modal.js';
import { cancelPreparation, getProject, getTask, startPreparation, state } from './store.js';

const startLabel = (agent, resuming) => (resuming ? AGENTS[agent].resumeTitle : `Start ${AGENTS[agent].title}`);

export function createPreparation({ host, layer, shell }) {
  let modal = null;

  function build(prep) {
    const task = getTask(prep.taskId);
    const project = getProject(task.projectId);
    const resuming = task.hasSession;
    let agent = task.agent;
    let runContext = task.runContext;
    let planFirst = false;

    const prompt = h('textarea', { id: Ids.prepPrompt, 'aria-label': 'Initial Prompt' });
    prompt.value = task.prompt;
    const planBox = h('input', { type: 'checkbox', id: Ids.prepPlan });
    planBox.addEventListener('change', () => { planFirst = planBox.checked; });
    const start = h('button', { type: 'button', class: 'btn-sm is-prominent' }, startLabel(agent, resuming));

    const agentSelect = selectControl({
      label: 'Agent',
      value: agent,
      options: Object.values(AgentKind).map((kind) => ({ value: kind, label: AGENTS[kind].title })),
      onChange: (value) => { agent = value; start.textContent = startLabel(agent, resuming); },
    });
    agentSelect.disabled = resuming;

    const runSwitch = segmented({
      label: 'Run in',
      value: runContext,
      options: Object.values(RunContext).map((value) => ({ value, label: RUN_CONTEXT_TITLE[value] })),
      onChange: (value) => { runContext = value; },
    });

    start.addEventListener('click', () => startPreparation({ prompt: prompt.value, agent, runContext, planFirst }));

    return [
      h('h2', { id: Ids.prepTitle }, task.title),
      h('p', { class: 'sheet-sub' }, `${project.name} · ${project.path}`),
      h('div', { class: 'field' },
        h('label', { class: 'field-label', for: Ids.prepPrompt }, 'Initial Prompt'), prompt),
      h('div', { class: 'field' },
        h('label', { class: 'check' }, planBox, 'Plan first'),
        h('p', { class: 'caption' }, PLAN_FIRST_CAPTION)),
      h('div', { class: 'field' },
        h('span', { class: 'field-label' }, 'Agent'), agentSelect,
        resuming && h('p', { class: 'sheet-hint' }, `The session belongs to ${AGENTS[task.agent].title}. Start Fresh to switch.`)),
      h('div', { class: 'field' }, h('span', { class: 'field-label' }, 'Run in'), runSwitch,
        h('div', { class: 'run-hint' }, icon('check'), 'Ready to start.')),
      h('div', { class: 'sheet-actions' },
        h('button', { type: 'button', class: 'btn-sm', onClick: () => cancelPreparation() }, 'Cancel'),
        start),
    ];
  }

  function sync() {
    const prep = state.prep;
    if (prep && !modal) {
      modal = openModal({
        host, layer, shell, content: build(prep), labelledBy: Ids.prepTitle, onRequestClose: cancelPreparation,
        initialFocus: (dialog) => dialog.querySelector('textarea'),
      });
    } else if (!prep && modal) {
      // Confirming opens the terminal, which takes focus; cancelling returns it to the opener.
      modal.close({ restoreFocus: state.openTerminalTaskId === null });
      modal = null;
    }
  }

  return { sync };
}
