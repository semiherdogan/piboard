export const TaskStatus = Object.freeze({
  BACKLOG: 'backlog',
  IN_PROGRESS: 'in_progress',
  DONE: 'done',
});

export const STATUS_ORDER = Object.freeze([TaskStatus.BACKLOG, TaskStatus.IN_PROGRESS, TaskStatus.DONE]);

export const STATUS_TITLE = Object.freeze({
  [TaskStatus.BACKLOG]: 'Backlog',
  [TaskStatus.IN_PROGRESS]: 'In Progress',
  [TaskStatus.DONE]: 'Done',
});

export const EMPTY_TEXT = Object.freeze({
  [TaskStatus.BACKLOG]: 'Nothing in Backlog',
  [TaskStatus.IN_PROGRESS]: 'Drag a task here to start it',
  [TaskStatus.DONE]: 'Nothing finished yet',
});

export const Runtime = Object.freeze({ NONE: 'none', RUNNING: 'running', EXITED: 'exited' });
export const Activity = Object.freeze({ WORKING: 'working', IDLE: 'idle', NEEDS_INPUT: 'needs_input' });
export const RunContext = Object.freeze({ CURRENT: 'current', WORKTREE: 'worktree' });
export const RUN_CONTEXT_TITLE = Object.freeze({
  [RunContext.CURRENT]: 'Current Working Tree',
  [RunContext.WORKTREE]: 'New Worktree',
});

export const AgentKind = Object.freeze({ PI: 'pi', OPENCODE: 'opencode', CLAUDE: 'claude-code' });
export const AGENTS = Object.freeze({
  [AgentKind.PI]: { title: 'Pi', shortTitle: 'Pi', icon: 'agentPi', stopTitle: 'Stop Pi', resumeTitle: 'Resume Pi', model: 'claude-sonnet-5-5' },
  [AgentKind.OPENCODE]: { title: 'OpenCode', shortTitle: 'OpenCode', icon: 'agentOpenCode', stopTitle: 'Stop OpenCode', resumeTitle: 'Resume OpenCode' },
  [AgentKind.CLAUDE]: { title: 'Claude Code', shortTitle: 'Claude', icon: 'agentClaude', stopTitle: 'Stop Claude Code', resumeTitle: 'Resume Claude Code', model: 'claude-opus-5-5' },
});

// Undefined for an agent with no known sample model; callers drop it.
export const modelOf = (task) => task.model ?? AGENTS[task.agent].model;

// Added to a task's session figures when its fake run finishes.
export const RunUsage = Object.freeze({ turns: 1, tokensIn: 4200, tokensOut: 900, ctxPercent: 3 });
export const LAST_REPLY_NOW = 'just now';

export const Badge = Object.freeze({
  WORKING: { icon: 'play', label: 'Working' },
  IDLE: { icon: 'pause', label: 'Idle' },
  NEEDS_INPUT: { icon: 'question', label: 'Needs input' },
  EXITED: { icon: 'check', label: 'Exited' },
});

export const DotKind = Object.freeze({
  WORKING: 'working',
  IDLE: 'idle',
  FINISHED: 'finished',
  NEEDS_INPUT: 'needs_input',
});
export const DOT_LABEL = Object.freeze({
  [DotKind.WORKING]: 'Agent working',
  [DotKind.IDLE]: 'Agent idle',
  [DotKind.FINISHED]: 'Agent finished',
  [DotKind.NEEDS_INPUT]: 'Agent needs input',
});

export const ProjectId = Object.freeze({ MY_APP: 'my-app', WEBSITE: 'website', API: 'api' });

export const Keys = Object.freeze({
  ESCAPE: 'Escape',
  ENTER: 'Enter',
  SPACE: ' ',
  TAB: 'Tab',
  ARROW_UP: 'ArrowUp',
  ARROW_DOWN: 'ArrowDown',
  ARROW_LEFT: 'ArrowLeft',
  ARROW_RIGHT: 'ArrowRight',
  HOME: 'Home',
  END: 'End',
  CONTEXT_MENU: 'ContextMenu',
});

export const PointerKind = Object.freeze({ MOUSE: 'mouse', TOUCH: 'touch', PEN: 'pen' });

export const Timings = Object.freeze({
  runDurationMs: 6000,
  resumeDurationMs: 3000,
  tickMs: 50,
  settleMs: 140,
  flipMs: 160,
  touchHoldMs: 300,
  announceClearMs: 4000,
});

export const Thresholds = Object.freeze({
  dragDistancePx: 4,
  touchSlopPx: 10,
  ghostScale: 1.03,
  zonePaddingPx: 8,
  edgeScrollPx: 40,
  edgeScrollStepPx: 12,
  popoverMarginPx: 6,
  minFlipDeltaPx: 0.5,
});

export const Ids = Object.freeze({
  root: 'demo-root',
  live: 'demo-live',
  prepTitle: 'demo-prep-title',
  settingsTitle: 'demo-settings-title',
  prepPrompt: 'demo-prep-prompt',
  prepPlan: 'demo-prep-plan',
  tabPrefix: 'demo-tab-',
  settingsPanel: 'demo-settings-panel',
});

export const WORKTREE_BRANCH_PREFIX = 'piboard/';

export const Links = Object.freeze({
  releases: 'https://github.com/semiherdogan/piboard/releases',
});

export const MISSING_FOLDER_TITLE = 'Project folder not found';
export const DEMO_ONLY_HINT = 'Not available in this demo';
export const PLAN_FIRST_CAPTION = 'Plan first, then wait for my approval before writing code.';

export const Projects = Object.freeze([
  { id: ProjectId.MY_APP, name: 'My App', path: '~/Developer/my-app', exists: true, branch: 'main', changes: 3 },
  { id: ProjectId.WEBSITE, name: 'Website', path: '~/Developer/website', exists: true, branch: 'main', changes: 0 },
  { id: ProjectId.API, name: 'API', path: '/tmp/piboard-sample-missing/api', exists: false, branch: null, changes: 0 },
]);

const task = (fields) => ({
  prompt: '',
  lastPrompt: null,
  agent: AgentKind.PI,
  hasSession: false,
  runContext: RunContext.CURRENT,
  runtime: Runtime.NONE,
  activity: null,
  attention: false,
  lastMessage: '',
  ago: '',
  branch: null,
  scriptKey: null,
  model: null,
  agentProfile: null,
  turns: 0,
  tokensIn: 0,
  tokensOut: 0,
  ctxPercent: 0,
  lastReplyAt: '',
  ...fields,
});

// Order within a project and status is the array order.
export const SeedTasks = Object.freeze([
  task({ id: 't-dark-mode', projectId: ProjectId.MY_APP, status: TaskStatus.BACKLOG, title: 'Add dark mode toggle', prompt: 'Add a dark mode toggle to the settings screen.' }),
  task({ id: 't-sidebar-jitter', projectId: ProjectId.MY_APP, status: TaskStatus.BACKLOG, title: 'Fix sidebar scroll jitter', prompt: 'Investigate and fix the scroll jitter in the sidebar on resize.' }),
  task({ id: 't-onboarding', projectId: ProjectId.MY_APP, status: TaskStatus.BACKLOG, title: 'Write onboarding copy', prompt: 'Draft onboarding copy for first-run experience.' }),
  task({
    id: 't-networking', projectId: ProjectId.MY_APP, status: TaskStatus.IN_PROGRESS, title: 'Refactor networking layer',
    prompt: 'Extract the networking layer into a dedicated module with testable protocols.',
    agent: AgentKind.PI, hasSession: true, runtime: Runtime.RUNNING, activity: Activity.WORKING,
    lastMessage: 'I will start by reading the current networking code.', ago: 'now', scriptKey: 'networking',
    turns: 3, tokensIn: 41200, tokensOut: 5800, ctxPercent: 9, lastReplyAt: '14:02',
  }),
  task({
    id: 't-auth', projectId: ProjectId.MY_APP, status: TaskStatus.IN_PROGRESS, title: 'Fix auth token refresh',
    prompt: 'Auth tokens are not refreshed before expiry; add a refresh check before each request.',
    agent: AgentKind.CLAUDE, hasSession: true, runContext: RunContext.WORKTREE, branch: 'piboard/fix-auth-token-refresh',
    runtime: Runtime.RUNNING, activity: Activity.IDLE, ago: '4m', scriptKey: 'auth',
    lastMessage: 'Requests now refresh the token when it is within 60 seconds of expiry.',
    agentProfile: 'architect', turns: 14, tokensIn: 668600, tokensOut: 29400, ctxPercent: 8, lastReplyAt: '14:18',
  }),
  task({
    id: 't-thumbnails', projectId: ProjectId.MY_APP, status: TaskStatus.IN_PROGRESS, title: 'Cache image thumbnails',
    prompt: 'Cache decoded image thumbnails so scrolling the gallery stays smooth.',
    agent: AgentKind.PI, hasSession: true, runtime: Runtime.RUNNING, activity: Activity.IDLE, attention: true, ago: '12m', scriptKey: 'thumbnails',
    lastMessage: 'Thumbnails are decoded once and kept in an NSCache keyed by asset id and size.',
    turns: 6, tokensIn: 118300, tokensOut: 12700, ctxPercent: 21, lastReplyAt: '13:51',
  }),
  task({
    id: 't-notifications', projectId: ProjectId.MY_APP, status: TaskStatus.IN_PROGRESS, title: 'Ask for notification permission later',
    prompt: 'Ask for notification permission after the first completed task instead of at launch.',
    agent: AgentKind.OPENCODE, hasSession: true, runtime: Runtime.RUNNING, activity: Activity.NEEDS_INPUT, ago: '1m', scriptKey: 'notifications',
    lastMessage: 'Waiting for permission to run the notification tests.',
    turns: 2, tokensIn: 22100, tokensOut: 1900, ctxPercent: 4, lastReplyAt: '14:09',
  }),
  task({
    id: 't-ci', projectId: ProjectId.MY_APP, status: TaskStatus.DONE, title: 'Set up CI pipeline',
    prompt: 'Configure CI to run build and tests on every push.', hasSession: true, ago: '2d', scriptKey: 'ci',
    lastMessage: 'The workflow builds and runs the test suite on every push to main.',
    turns: 5, tokensIn: 96400, tokensOut: 8200, ctxPercent: 17, lastReplyAt: 'Dec 9, 16:40',
  }),
  task({ id: 't-swift6', projectId: ProjectId.MY_APP, status: TaskStatus.DONE, title: 'Migrate to Swift 6 concurrency', prompt: 'Adopt strict concurrency checking across the codebase.' }),
  task({ id: 't-icon', projectId: ProjectId.MY_APP, status: TaskStatus.DONE, title: 'Add project icon', prompt: 'Design and add an app icon.' }),
  task({ id: 't-hero', projectId: ProjectId.WEBSITE, status: TaskStatus.BACKLOG, title: 'Update landing page hero', prompt: 'Replace the hero image and update the copy for the new release.' }),
  task({ id: 't-mobile-nav', projectId: ProjectId.WEBSITE, status: TaskStatus.IN_PROGRESS, title: 'Fix mobile nav overflow', prompt: 'The mobile nav menu overflows on small screens.' }),
]);

// The app ships no default shortcuts; a few are shown as already recorded so the key caps are visible.
export const Shortcuts = Object.freeze([
  { title: 'Toggle Terminal', keys: ['⌥', '⌘', 'T'] },
  { title: 'New Task', keys: ['⌘', 'N'] },
  { title: 'Back to Board', keys: ['⌘', '['] },
  { title: 'Task Details', keys: null },
  { title: 'Toggle Changes Panel', keys: null },
  { title: 'Stop Pi', keys: null },
  { title: 'Command Palette...', keys: ['⇧', '⌘', 'P'] },
  { title: 'Copy Last Reply', keys: null },
]);
