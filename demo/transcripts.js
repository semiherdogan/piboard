import { AgentKind, AGENTS, Links, modelOf } from './data.js';

export const Seg = Object.freeze({
  PROMPT: 't-prompt', TEXT: 't-text', TOOL: 't-tool', OK: 't-ok', ADD: 't-add', DEL: 't-del', DIM: 't-dim',
  WARN: 't-warn', LINK: 't-link', GLYPH: 't-glyph', CODE: 't-code', BOLD: 't-bold', BULLET: 't-bullet',
});

export const Row = Object.freeze({ PLAIN: '', USER: 'is-user', BULLET: 'is-bullet', RESULT: 'is-result' });

export const PROMPT_GLYPH = '❯';
export const SEPARATOR = ' · ';
const BULLET_GLYPH = '●';
const RESULT_GLYPH = '⎿';
const OPENCODE_BAR = '┃';
const WARNING_GLYPH = '△';
const PERMISSION_TITLE = 'Permission required';
const PERMISSION_CHOICES = '  [Allow once]  [Allow always]  [Reject]';
const AUTO_MODE_LABEL = '▸▸ auto mode on';
const AUTO_MODE_HINT = ' (shift+tab to cycle)';
const PI_VERB_WIDTH = 5;

const Step = Object.freeze({ USER: 'user', SAY: 'say', TOOL: 'tool', BLANK: 'blank', PERMISSION: 'permission' });
const Verb = Object.freeze({ READ: 'read', EDIT: 'edit', WRITE: 'write', BASH: 'bash' });

const line = (row, ...segs) => ({ row, segs });
const blank = () => line(Row.PLAIN);
const flatten = (segs) => segs.map(([, value]) => [Seg.TEXT, value]);

const code = (value) => [Seg.CODE, value];
const bold = (value) => [Seg.BOLD, value];
const user = (value) => ({ kind: Step.USER, value });
const say = (...parts) => ({ kind: Step.SAY, segs: parts.map((part) => (typeof part === 'string' ? [Seg.TEXT, part] : part)) });
const tool = (verb, arg, detail = {}) => ({ kind: Step.TOOL, verb, arg, ...detail });
const gap = { kind: Step.BLANK };
const permission = (command) => ({ kind: Step.PERMISSION, command });

const SINGULAR_COUNT = 1;
const plural = (count, word) => `${count} ${word}${count === SINGULAR_COUNT ? '' : 's'}`;

function piTool(step) {
  const diff = step.add === undefined ? [] : [[Seg.ADD, `  +${step.add}`], [Seg.DEL, ` -${step.del}`]];
  return [
    line(Row.PLAIN, [Seg.TOOL, `  ${step.verb.padEnd(PI_VERB_WIDTH)} `], [Seg.TEXT, step.arg], ...diff),
    ...(step.result ? [line(Row.PLAIN, [Seg.OK, `        ${step.result}`])] : []),
  ];
}

const OPENCODE_TOOLS = Object.freeze({
  [Verb.READ]: { arrow: '→', name: 'Read' },
  [Verb.EDIT]: { arrow: '←', name: 'Edit' },
  [Verb.WRITE]: { arrow: '←', name: 'Write' },
  [Verb.BASH]: { arrow: '$', name: 'bash' },
});

function openCodeTool(step) {
  const { arrow, name } = OPENCODE_TOOLS[step.verb];
  return [
    line(Row.PLAIN, [Seg.DIM, `${arrow} `], [Seg.TOOL, name], [Seg.TEXT, ` ${step.arg}`]),
    ...(step.result ? [line(Row.PLAIN, [Seg.OK, `  ${step.result}`])] : []),
  ];
}

const CLAUDE_TOOL_NAMES = Object.freeze({
  [Verb.READ]: 'Read', [Verb.EDIT]: 'Update', [Verb.WRITE]: 'Write', [Verb.BASH]: 'Bash',
});

function claudeResult(step) {
  switch (step.verb) {
    case Verb.READ: return `Read ${plural(step.lines, 'line')}`;
    case Verb.WRITE: return `Wrote ${plural(step.add, 'line')}`;
    case Verb.EDIT: {
      const parts = [[step.add, 'addition'], [step.del, 'removal']].filter(([count]) => count > 0);
      return `Updated with ${parts.map(([count, word]) => plural(count, word)).join(' and ')}`;
    }
    default: return step.result;
  }
}

function claudeTool(step) {
  return [
    line(Row.BULLET, [Seg.OK, `${BULLET_GLYPH} `], [Seg.BOLD, CLAUDE_TOOL_NAMES[step.verb]], [Seg.TEXT, `(${step.arg})`]),
    line(Row.RESULT, [Seg.DIM, `  ${RESULT_GLYPH}  ${claudeResult(step)}`]),
  ];
}

const contextLine = (task) => [[Seg.DIM, [modelOf(task), `ctx ${task.ctxPercent}%`].filter(Boolean).join(SEPARATOR)]];
const compactFooter = (task) => [contextLine(task)];

// One entry per agent; transcripts, the canned reply and the footer all go through it.
const STYLES = Object.freeze({
  [AgentKind.PI]: {
    user: (value) => line(Row.PLAIN, [Seg.GLYPH, `${PROMPT_GLYPH} `], [Seg.PROMPT, value]),
    say: (segs) => line(Row.PLAIN, ...flatten(segs)),
    reply: (segs) => line(Row.PLAIN, ...segs),
    tool: piTool,
    footer: compactFooter,
  },
  [AgentKind.OPENCODE]: {
    user: (value) => line(Row.PLAIN, [Seg.DIM, `${OPENCODE_BAR} `], [Seg.PROMPT, value]),
    say: (segs) => line(Row.PLAIN, ...flatten(segs)),
    reply: (segs) => line(Row.PLAIN, ...segs),
    tool: openCodeTool,
    footer: compactFooter,
  },
  [AgentKind.CLAUDE]: {
    user: (value) => line(Row.USER, [Seg.GLYPH, `${PROMPT_GLYPH} `], [Seg.TEXT, value]),
    say: (segs) => line(Row.BULLET, [Seg.BULLET, `${BULLET_GLYPH} `], ...segs),
    reply: (segs) => line(Row.BULLET, [Seg.BULLET, `${BULLET_GLYPH} `], ...segs),
    tool: claudeTool,
    footer: (task) => [contextLine(task), [[Seg.WARN, AUTO_MODE_LABEL], [Seg.DIM, AUTO_MODE_HINT]]],
  },
});

const styleOf = (agent) => STYLES[agent] ?? STYLES[AgentKind.PI];

export const footerLines = (task) => styleOf(task.agent).footer(task);

function renderStep(style, step) {
  switch (step.kind) {
    case Step.USER: return [style.user(step.value)];
    case Step.SAY: return [style.say(step.segs)];
    case Step.TOOL: return style.tool(step);
    case Step.PERMISSION: return [
      line(Row.PLAIN, [Seg.WARN, `${WARNING_GLYPH} ${PERMISSION_TITLE}`]),
      line(Row.PLAIN, [Seg.TEXT, `  bash: ${step.command}`]),
      line(Row.PLAIN, [Seg.WARN, PERMISSION_CHOICES]),
    ];
    default: return [blank()];
  }
}

const script = (agent, steps, summary) => ({ lines: steps.flatMap((step) => renderStep(styleOf(agent), step)), summary });

const SCRIPTS = {
  networking: {
    steps: [
      user('Extract the networking layer into a dedicated module with testable protocols.'),
      gap,
      say("I'll start by reading the current networking code."),
      gap,
      tool(Verb.READ, 'Sources/App/Network/APIClient.swift', { lines: 142 }),
      tool(Verb.READ, 'Sources/App/Network/Endpoint.swift', { lines: 58 }),
      tool(Verb.EDIT, 'Sources/App/Network/HTTPClient.swift', { add: 5, del: 0 }),
      tool(Verb.EDIT, 'Sources/App/Network/APIClient.swift', { add: 5, del: 3 }),
      tool(Verb.BASH, 'swift test --filter NetworkingTests', { result: '14 tests passed' }),
      gap,
      say(code('APIClient'), ' now sends requests through an ', code('HTTPClient'), ' protocol it takes as a dependency, so tests pass a stub instead of hitting the network.'),
    ],
    summary: 'APIClient now sends requests through an HTTPClient protocol it takes as a dependency, so tests pass a stub instead of hitting the network.',
  },
  auth: {
    steps: [
      user('Auth tokens are not refreshed before expiry; add a refresh check before each request.'),
      gap,
      say('I will look at how tokens are stored and where requests are signed.'),
      tool(Verb.READ, 'Sources/Auth/TokenStore.swift', { lines: 84 }),
      tool(Verb.READ, 'Sources/Auth/RequestSigner.swift', { lines: 61 }),
      tool(Verb.EDIT, 'Sources/Auth/RequestSigner.swift', { add: 9, del: 1 }),
      tool(Verb.BASH, 'swift test --filter AuthTests', { result: '9 tests passed' }),
      gap,
      say(bold('Result: '), 'requests now refresh the token when it is within 60 seconds of expiry, and concurrent requests share one refresh call in ', code('Sources/Auth/RequestSigner.swift'), '.'),
    ],
    summary: 'Requests now refresh the token when it is within 60 seconds of expiry.',
  },
  thumbnails: {
    steps: [
      user('Cache decoded image thumbnails so scrolling the gallery stays smooth.'),
      gap,
      say('Looking at how the gallery loads thumbnails.'),
      gap,
      tool(Verb.READ, 'Sources/Gallery/ThumbnailLoader.swift', { lines: 97 }),
      tool(Verb.EDIT, 'Sources/Gallery/ThumbnailLoader.swift', { add: 18, del: 6 }),
      tool(Verb.EDIT, 'Sources/Gallery/ThumbnailCache.swift', { add: 24, del: 0 }),
      tool(Verb.BASH, 'swift test --filter GalleryTests', { result: '11 tests passed' }),
      gap,
      say('Thumbnails are decoded once and kept in an ', code('NSCache'), ' keyed by asset id and size; scrolling no longer re-decodes visible cells.'),
    ],
    summary: 'Thumbnails are decoded once and kept in an NSCache keyed by asset id and size.',
  },
  notifications: {
    steps: [
      user('Ask for notification permission after the first completed task instead of at launch.'),
      gap,
      tool(Verb.READ, 'Sources/Notifications/PermissionPrompter.swift', { lines: 73 }),
      tool(Verb.READ, 'Sources/App/AppDelegate.swift', { lines: 120 }),
      tool(Verb.EDIT, 'Sources/App/AppDelegate.swift', { add: 4, del: 7 }),
      tool(Verb.EDIT, 'Sources/Notifications/PermissionPrompter.swift', { add: 12, del: 2 }),
      gap,
      permission('swift test --filter NotificationTests'),
    ],
    summary: 'Waiting for permission to run the notification tests.',
  },
  ci: {
    steps: [
      user('Configure CI to run build and tests on every push.'),
      gap,
      tool(Verb.WRITE, '.github/workflows/ci.yml', { add: 32, del: 0 }),
      tool(Verb.BASH, 'make test', { result: 'all tests passed' }),
      gap,
      say('The workflow builds and runs the test suite on every push to ', code('main'), '.'),
    ],
    summary: 'The workflow builds and runs the test suite on every push to main.',
  },
};

const GENERIC_SUMMARY = 'The change is in place and the tests pass.';

function genericSteps(title, taskPrompt) {
  return [
    user(taskPrompt || title),
    gap,
    say(`Let me look at the code behind "${title}".`),
    gap,
    tool(Verb.READ, 'Sources/App/Feature.swift', { lines: 112 }),
    tool(Verb.EDIT, 'Sources/App/Feature.swift', { add: 14, del: 3 }),
    tool(Verb.BASH, 'make test', { result: 'all tests passed' }),
    gap,
    say(GENERIC_SUMMARY),
  ];
}

export function scriptFor(task) {
  const known = task.scriptKey && SCRIPTS[task.scriptKey];
  if (known) return script(task.agent, known.steps, known.summary);
  return script(task.agent, genericSteps(task.title, task.prompt), GENERIC_SUMMARY);
}

const RESUME_SUMMARY = 'Picked the session back up; nothing else needed changing.';

export function resumeScript(agent) {
  const steps = [gap, say('Resuming the previous session.'), say(RESUME_SUMMARY)];
  const { lines, summary } = script(agent, steps, RESUME_SUMMARY);
  return { lines: [lines[0], line(Row.PLAIN, [Seg.DIM, `${AGENTS[agent].title} resumed`]), ...lines.slice(1)], summary };
}

export const exitLine = (agent) => line(Row.PLAIN, [Seg.DIM, `${AGENTS[agent].title} exited`]);
export const interruptLines = () => [line(Row.PLAIN, [Seg.DIM, '^C']), line(Row.PLAIN, [Seg.DIM, 'Interrupted. Waiting for your next message.'])];
export const echoLine = (agent, value) => styleOf(agent).user(value);
export const demoReply = (agent) => styleOf(agent).reply([
  [Seg.DIM, 'This is a demo, so no agent is listening. '],
  [Seg.LINK, 'Download PiBoard', Links.releases],
  [Seg.DIM, ' to run one on your own projects.'],
]);

export function lineLength(row) {
  return row.segs.reduce((sum, seg) => sum + seg[1].length, 0) + 1;
}

export function scriptLength(lines) {
  return lines.reduce((sum, row) => sum + lineLength(row), 0);
}

// Returns the lines of `lines` visible when `chars` characters have been typed.
export function visibleLines(lines, chars) {
  const out = [];
  let left = chars;
  for (const row of lines) {
    if (left <= 0) break;
    const shown = [];
    let lineLeft = left;
    for (const seg of row.segs) {
      if (lineLeft <= 0) break;
      shown.push([seg[0], seg[1].slice(0, lineLeft), seg[2]]);
      lineLeft -= seg[1].length;
    }
    out.push({ row: row.row, segs: shown });
    left -= lineLength(row);
  }
  return out;
}
