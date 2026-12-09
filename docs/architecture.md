# Architecture

PiBoard is a single-target SwiftUI app (`PiBoard/`) with one unit test bundle (`PiBoardTests/`). Code is split into layers by folder; there are no Swift packages of its own. External dependencies: SwiftTerm (terminal emulator view and PTY process), Sparkle (self-update) and the system `libsqlite3`.

## Layers

| Layer | Folder | Responsibility |
| --- | --- | --- |
| App | `PiBoard/App` | Composition root, window and scene setup, app delegate (quit confirmation), file locations, user preferences. `BoardModel` lives in `AppModel.swift`. |
| Domain | `PiBoard/Domain` | Plain value types and pure logic: `Project`, `BoardTask`, `TaskStatus`, `RunContext`, `TaskRuntimeState`, `PTYRuntimeState`, `TaskOrdering`, `PromptComposer`, `ProjectExportDocument`, `SemanticVersion`; `Domain/Conversation` holds the chat model (`ConversationEvent`, `ConversationState`, `SessionInterface`) and `ConversationReducer`, which folds events into state. No I/O. |
| Persistence | `PiBoard/Persistence` | SQLite wrapper (`Database`, `Connection`), repositories for projects, tasks and settings, numbered migrations. |
| Services | `PiBoard/Services` | Processes, Git, files and the network: PTY sessions, Pi process lifecycle, Pi runtime install, Git and worktrees, external apps, export files, updates. |
| Features | `PiBoard/Features` | SwiftUI views and their small view models, one folder per screen: Board, Preparation, Projects, Settings, TaskDetail, Terminal. |
| Shared | `PiBoard/Shared` | Reusable view components (banner, status badge, prompt editor) and utilities (`Diagnostics` loggers, preview sample data). |

### App: composition root

`AppEnvironment` (`PiBoard/App/AppEnvironment.swift`) builds every long-lived object once and is injected into SwiftUI with `.environment(...)`:

- Opens `piboard.sqlite` and runs migrations. If that fails it falls back to an in-memory database and sets `startupError`, so the UI still works but nothing persists.
- Creates `BoardModel`, `AppPreferences`, `PiRuntimeManager`, `AgentRegistry`, `AgentProcessManager`, `GitService`, `WorktreeService`, `ExternalAppActions`, `WorktreeActions` and `UpdateService`.
- Wires `PiRuntimeManager.versionsInUse` to the process manager, so a runtime version used by a live session is never deleted.
- Re-applies terminal preferences to every live session when they change.
- Detects hosted unit tests (`XCTestConfigurationFilePath`) and then skips the npm registry check and Sparkle.

`AppDelegate` owns the quit confirmation (see [Process and terminal model](#process-and-terminal-model)).

`PiBoardApp.init` calls `ScrollerStylePolicy.apply()`, which writes the app-domain `AppleShowScrollBars = WhenScrolling` default before any window exists. AppKit reads it once at launch, so every scroll view (SwiftUI, `NSScrollView`, the composer) gets overlay scrollers whatever the system setting; SwiftTerm's own scroller defaults to overlay and is left alone.

### Persistence

- `Database` serializes all access to one SQLite connection on a private serial queue. Pragmas: `foreign_keys = ON`, `journal_mode = WAL` (file databases only), `busy_timeout = 5000`.
- Repositories: `ProjectRepository`, `TaskRepository` (including `applyOrdering`, which rewrites positions of the affected columns in one transaction) and `SettingsRepository` (typed key/value access keyed by the `SettingKey` enum).
- Migrations: `MigrationRunner.all` is an ordered list of `Migration(version:sql:)`. The runner reads `PRAGMA user_version` and applies every newer migration inside its own transaction, bumping `user_version` with it.

| Version | File | Change |
| --- | --- | --- |
| 1 | `Migration001_InitialSchema.swift` | `projects`, `tasks`, `settings` tables from spec section 11, plus index `tasks(project_id, status, position)` |
| 2 | `Migration002_NormalizeTaskPositions.swift` | Renumbers positions to `0..<N` per project and status (backfill for an old ordering bug) |
| 3 | `Migration003_AgentColumns.swift` | `tasks.agent` and `projects.default_agent`, both `TEXT NOT NULL DEFAULT 'pi'` |
| 8 | `Migration008_SessionInterfaceAndTrust.swift` | `tasks.interface` (`terminal` or `chat`, default `terminal`) and `projects.trusts_pi_resources` (0 or 1, default 0) |

See [development.md](development.md#adding-a-migration) for how to add one.

### Services

| Service | File | What it does |
| --- | --- | --- |
| `PTYSession` | `Services/PTYSession.swift` | Owns one SwiftTerm `LocalProcess` (PTY child) and one `PiBoardTerminalView`. Starts the child, forwards output to the view, resizes the PTY, stops with SIGTERM then SIGKILL, decodes the `waitpid` status into an exit code. |
| `AgentProcessManager` | `Services/AgentProcessManager.swift` | One `PTYSession` or one `ConversationSession` per task. Enforces the current-tree lock, asks the task's `AgentAdapter` for the launch command and session checks, tracks `runtimeStates` per task and the runtime version each session launched with. Implements `stopAll()` for quit; `ProcessQuitPolicy` holds the grace period it shares with `ShellSessions`. |
| `ConversationDriver`, `PiRPCDriver` | `Services/Conversation/` | `ConversationDriver` is the agent-neutral protocol for a process that speaks a structured chat channel (start, prompt, abort, state and history queries, dialog answers, shutdown). `PiRPCDriver` implements it for `pi --mode rpc`: one child under the bundled Node, JSONL over stdin and stdout, responses matched by command id with a timeout, stdin close then SIGTERM then SIGKILL on shutdown. |
| `ConversationSession` | `Services/Conversation/ConversationSession.swift` | `@MainActor @Observable` chat session over one driver: folds driver events into `ConversationState` through `ConversationReducer`, exposes `runtimeState` (a `PTYRuntimeState`, so the manager observes it like a pty), `agentActivity` and the settled callback, and turns driver failures into `lastError`. |
| `PiRPCCodec`, `JSONLineFramer` | `Services/Conversation/` | `JSONLineFramer` splits stdout on LF only (never U+2028 or U+2029). `PiRPCCodec` encodes commands and decodes Pi's records into `ConversationEvent`, `ConversationMessage` and the payload types. |
| `SessionInterfaceSwitcher` | `Services/SessionInterfaceSwitcher.swift` | Moves a live task between terminal and chat: stops the process (force-kill after the grace period, failing if it still runs), records `BoardTask.interface`, then resumes the same session through `AgentSessionResumer`. |
| `AgentSessionResumer` | `Services/AgentSessionResumer.swift` | Resume for both the preparation sheet and the terminal workspace: validates the worktree (`WorktreeResumeCheck`), asks the adapter whether the session still exists, launches through `AgentProcessManager.resume` (or `resumeConversation` for a `.chat` task) and maps the launch errors to one `ResumeOutcome`. |
| `AgentAdapter`, `PiAgent`, `AgentRegistry` | `Services/` | What PiBoard needs from a coding agent: session id, session preparation, launch command, session existence, deletion, summary, activity source. A new tool is a new adapter, not a change to the manager |
| `OpenCodeAgent` | `Services/OpenCodeAgent.swift` | OpenCode v2: user-installed binary launched with `--session <id> [--prompt <text>] <cwd>`, sessions created, read and deleted through the shared background server, activity source `.serverEvents`. |
| `OpenCodeService` | `Services/OpenCodeService.swift` | Discovers the shared OpenCode server once (`OpenCodeServiceLocator`), caches an `OpenCodeClient`, and drops it after a 401 so the password is re-read from `service.json`. |
| `ClaudeCodeAgent` | `Services/ClaudeCodeAgent.swift` | Claude Code: user-installed native binary launched with `--session-id <uuid> --name <title> [--settings <hooks json>] -- <prompt>`, or `--resume <id> [--agent=<name>]`; sessions found by `ClaudeSessionLocator` under `~/.claude/projects`, summary by `ClaudeSessionReader`, deletion removes the session file; activity source `.ptyTitleWithHooks`. See `docs/agents/claude-code.md`. |
| `ShellSessions` | `Services/ShellSessions.swift` | One login shell `PTYSession` per project for the board's terminal drawer, independent of Pi. |
| `TerminalProgressScanner`, `TerminalTitleScanner`, `AgentActivityTracker` | `Services/` | Reads Pi's OSC 9;4 progress sequences from the pty bytes and debounces them into working, idle and settled. Both scanners implement `TerminalActivityScanning`; the title scanner reads Claude Code's terminal title glyph (busy spinner frames versus the idle asterisk) because Claude Code emits no OSC 9;4 in a pty; the manager picks the scanner per session. |
| `PiSessionReader`, `ClaudeSessionReader`, `SessionSummaryStore` | `Services/` | Read-only parse of a task's Pi session JSONL (or Claude Code's JSONL: custom-title, user, assistant deduplicated by message id, cost-state) into `SessionSummary` (turns, model, tokens, cost, last message); refreshed when the agent settles, the process exits, or a card or the task details sheet appears. The same readers have `transcript(_:)` and `transcript(file:)` (text only; changed files from Pi `edit` and `write`, Claude Code `Edit`, `Write`, `MultiEdit` and `NotebookEdit`), and `OpenCodeClient.transcript(sessionID:)` reads OpenCode's messages oldest first, with `snapshot.files` as changed files; all surface through `AgentAdapter.readSessionTranscript` |
| `SessionTranscript`, `SessionHandoff`, `SessionHandoffRenderer` | `Domain/` | Domain, no I/O. A text-only conversation plus changed files, what a task hands to its next agent, and the Markdown renderer that clips by turns, per message and total bytes |
| `TaskAttention` | `Services/TaskAttention.swift` | In-memory set of tasks whose agent settled while the user was looking elsewhere (the blue dot). |
| `LiveProcessRegistry` | `Services/LiveProcessRegistry.swift` | On-disk list of spawned Pi children so a crash or force-quit can be cleaned up on the next launch. |
| `GitTerminalRunner`, `PiCommitMessageGenerator`, `ClaudeCodeCommitMessageGenerator`, `OpenCodeCommitMessageGenerator`, `CommitMessageGeneratorRouter` | `Services/` | Git push inside a pty so credential prompts reach the user; headless Pi run that drafts a commit message; headless `claude -p` run that does the same; a throwaway OpenCode session whose `generate` endpoint drafts the message; the router that picks one by the agent chosen in Settings. |
| `RuntimeSetupRunner`, `RuntimeSetupCommand`, `ScriptDownloader` | `Services/RuntimeSetup.swift` | Install and Update for user-installed agents (OpenCode and Claude Code), driven by `AgentPackage.recipe`. The https-only downloader saves the vendor script into a fresh temp directory; it is run by `/bin/bash` with its path as an argument (never piped), or the update command runs the found binary, in a pty shown in a Settings sheet. One setup at a time. |
| `PiRuntimeManager` | `Services/PiRuntimeManager.swift` | Implements `AgentRuntime`, parameterised by an `AgentPackage` (npm name, entry, runtime folder). Installs, verifies, activates, rolls back and removes versioned Pi installs under Application Support. Checks the npm registry for the latest version (at most once per 24 hours in the background). Keeps the newest 3 versions plus active and in-use ones. |
| `UserInstalledRuntime`, `ExecutableLocator` | `Services/UserInstalledRuntime.swift`, `Services/ExecutableLocator.swift` | Implements `AgentRuntime` for a user-installed agent (`AgentPackage.opencode` and `AgentPackage.claudeCode`): tries the package's known paths, then the login-shell `PATH`, and reads `--version` off the main actor. Installs and removes nothing. |
| `PiLauncher`, `PiEngineLaunch` | `Services/PiLauncher.swift` | How a Pi task is started: Pi's npm entry under the bundled Node. `PiEngineLaunch.pi` builds the launcher from the Pi runtime. |
| `OpenCodeEventStream` | `Services/OpenCodeEventStream.swift` | One SSE connection per run to the OpenCode server, demultiplexed by session id into `AgentProcessManager.setExternalActivity` and one `AgentActivityTracker` per task; reconnects with backoff and resyncs Working from `/api/session/active`. Registered through the manager's `onExternalSessionStarted` and `onExternalSessionEnded`. |
| `ClaudeCodeHooks`, `LoopbackHookServer` | `Services/` | Loopback HTTP listener (Network framework) that receives Claude Code's hook POSTs; `ClaudeCodeHooks` mints one URL token per session for the `--settings` JSON, maps `PermissionRequest` to needsInput and `UserPromptSubmit`, `Stop`, `StopFailure` and `SessionEnd` to clearing it, and feeds `AgentProcessManager.setExternalActivity`. Started asynchronously at app launch and in `prepareSession`; when it is not up, `--settings` is omitted and only needs-input is lost. |
| `ClaudeCodeLoginProbe` | `Services/ClaudeCodeLoginProbe.swift` | Runs `claude auth status` off the main actor for the Settings tab; informational only. |
| `OpenCodeClient`, `OpenCodeServiceLocator`, `SSEParser` | `Services/` | Typed client for the OpenCode v2 background server (create, read, delete sessions, active set, message text, SSE events) and discovery of its URL and password; see `docs/agents/opencode.md` |
| `GitService` | `Services/GitService.swift` | Runs `/usr/bin/git` with a 15 s timeout: repository info (top level, HEAD branch), `status --porcelain` parsing, current branch, branch sync against the upstream and the remote default branch. |
| `WorktreeService` | `Services/WorktreeService.swift` | Creates, validates, removes and prunes managed worktrees; owns branch naming and managed paths. |
| `ExternalAppService` | `Services/ExternalAppService.swift` | Resolves installed apps by bundle identifier and opens a folder with `NSWorkspace`. Finder uses `selectFile`. |
| `UpdateService` | `Services/UpdateService.swift` | Wraps Sparkle's `SPUStandardUpdaterController`; stores the update channel; reports "not configured" when `SUPublicEDKey` is missing or the placeholder. |
| Others | `BundledNode`, `PiLaunchCommand`, `AgentRuntimePaths`, `PiRuntimeCommandRunner`, `ProjectExportService`, `ProjectPathService`, `ShellResolver` | Bundled Node lookup, argument array construction, on-disk runtime layout, subprocess runner for npm and verification, export/import, path canonicalization. |

### Features

| Folder | Main types |
| --- | --- |
| `Board` | `BoardView`, `BoardColumnView`, `TaskCardView`, `ProjectSessionListView` (the List layout, chosen by `AppPreferences.projectLayout`; ordering in `Domain/SessionListOrdering`), `BoardDragController` and `BoardDragTargeting` (custom drag), `ProjectGitStatusRow`, `ExternalAppActions`, `WorktreeActions` |
| `Preparation` | `TaskPreparationView`: prompt, Plan first, run context, Open in (Terminal or Chat) and Pi trust toggle, preflight, launch |
| `Conversation` | `ConversationView` (timeline, follow-the-bottom scrolling, drop target), `ConversationTimelineLayout` and `ConversationTurnView` ("Worked for" groups), `ConversationItemRow`, `ConversationComposer` (send, queue, attachments, model and thinking pickers), `ConversationDialogCard`, `ChatAttachment`, `MarkdownBlocks` |
| `Projects` | `ProjectSidebarView` (folder and export-file drop), `NewProjectSheet`, `EditProjectSheet`, export/import panels |
| `TaskDetail` | `TaskDetailView` |
| `Terminal` | `TerminalWorkspaceView`, `TerminalHostView` (`NSViewRepresentable`), `PiBoardTerminalView` (context menu), appearance and preferences |
| `Settings` | `SettingsView` (General), `TerminalSettingsView`, `PiRuntimeSettingsView` |

## Adding an agent

1. `AgentKind`: a new case plus `title`, `shortTitle` and `systemImage`.
2. An `AgentAdapter`; the compiler then demands every method, including `readSessionSummary` and `readSessionTranscript`, which the migration between agents relies on. `readSessionTranscript` makes the agent a migration source; nothing else is needed to be a target. Chat is opt-in: `supportsConversation` plus `conversationLaunchCommand` put the agent in the chat UI; the defaults (false and nil) mean terminal only, and a chat launch throws `conversationUnsupported`.
3. An `AgentRuntime` and a Settings tab that starts with `AgentEnabledToggle`.
4. Registration in `AppEnvironment`: `AgentRegistry`, `runtime(for:)`, and the commit message generator in `makeCommitActions` if the tool has a headless path.
5. `AgentActivitySource` wiring in `wireServices`.
6. A `Fake<Kind>` binary for `make ui-test` and `FakeAgentAdapter` coverage.
7. `docs/agents/<kind>.md` with the verified version range.
8. `docs/user-guide.md` and `AGENTS.md`.

## Key invariants

From spec section 10.3, with where the code enforces them.

| Invariant | Enforcement |
| --- | --- |
| Done is never automatic | Nothing writes `status = done` except a user move. A Pi exit only changes `runtimeStates`. |
| In Progress is not Running | Workflow state (`BoardTask.status`, persisted) and runtime state (`AgentProcessManager.runtimeStates`, memory only) are separate. Moving to In Progress opens the preparation sheet; it never spawns Pi. After a restart every task is `notStarted` at runtime. |
| One current-tree session per project | `AgentProcessManager.CurrentTreeLock` maps canonical path to owner task. A second current-tree launch throws `currentTreeBusy`; the preparation sheet shows the block before that. Worktree launches skip the lock. The lock is released when the session exits. The user can override with Start Anyway or Resume Anyway (`sharesCurrentTree`): that session never takes or releases the lock, so the first owner keeps it. |
| Session id is never dropped | The UUID is written to `tasks.pi_session_id` before spawn. It is cleared only by an explicit, confirmed Start Fresh. For OpenCode the server-side session is created before the id is written, so a failed server call leaves no dangling id. Removing a worktree keeps the session id (and `run_context = worktree`) so the missing-worktree flow can explain why resume is impossible. |
| Closing the terminal does not kill Pi | The PTY belongs to `PTYSession`, which belongs to `AgentProcessManager`, not to the view. |
| Never resume a worktree session in the project root | `AgentProcessManager.launch` throws `worktreeMissing` for a missing worktree; the preparation sheet validates path and branch first. |

Moving a running task out of In Progress asks "Pi is still running for this task. Stop it and move?". Stop and Move stops the process and then moves the card; Cancel leaves both alone.

## Process and terminal model

```
TerminalWorkspaceView
  └── TerminalHostView (NSViewRepresentable, container NSView)
        └── PiBoardTerminalView (SwiftTerm TerminalView)   <- owned by PTYSession
AgentProcessManager   (asks AgentRegistry -> AgentAdapter for launch and session checks)
  └── sessions[taskID] = PTYSession
        ├── LocalProcess (PTY master fd, child pid)
        └── PTYBridge (delegate for LocalProcess and TerminalView)
```

- **Ownership.** `PTYSession` creates the terminal view once and keeps it for the life of the session. Scrollback and screen state survive leaving the terminal.
- **Attach and detach.** `TerminalHostView.updateNSView` moves the session's view into a fresh container when the workspace appears and makes it first responder. When the same host receives a new session for the task (Resume after an exit, Start Fresh) the previous view is removed first, so swaps never stack terminals. `dismantleNSView` removes it and resigns first responder. The process is unaffected. Both events are logged in the `ui` category.
- **Sizing.** The container lays out the terminal view from its bounds. On the first real layout `syncWindowSize()` pushes rows and columns to the PTY, because SwiftTerm does not report a size change when the computed size equals the startup size.
- **Stop.** `terminate()` sends SIGTERM directly to the child and arms a 5 s fallback that sends SIGKILL. It does not call `LocalProcess.terminate()`, because that cancels SwiftTerm's exit monitor and the exit would never be observed.
- **Quit.** `AppDelegate.applicationShouldTerminate` counts active sessions. If any exist it shows "Quit PiBoard?" with "Stop and Quit" and "Cancel". On confirm, `AgentProcessManager.stopAll()` sends SIGTERM to every session, waits up to 2 s for exits, then SIGKILLs survivors. Tasks keep their workflow state and can be resumed.
- **Focus mode.** The expand button switches the split view to detail only. Same PTY, same view.

### Conversation model

A task with `interface = .chat` runs `pi --mode rpc` instead of a pty; there is no terminal view.

```
AgentProcessManager
  └── conversations[taskID] = ConversationSession   <- owned by the manager, not a view
        └── PiRPCDriver (ConversationDriver)
              └── Process: Node + Pi entry, JSONL on stdin and stdout
```

- **Ownership.** `ConversationSession` belongs to `AgentProcessManager`, like `PTYSession`, so leaving a chat never stops Pi. The manager builds it through an injected factory, so tests use a fake driver.
- **Runtime state.** The session's `runtimeState` is mapped into the same `runtimeStates` as a pty, with the same lock, version and live-process bookkeeping. `AgentProcessManager.launchConversation` and `launch` share those helpers.
- **Activity.** A conversation always records `.rpcEvents` as its `activitySources` entry, whatever the adapter's pty source is; `agentActivity(for:)` reads `ConversationSession.agentActivity` (working, or needs-input while a dialog waits).
- **Stop.** `stop` closes stdin, then the driver escalates to SIGTERM and SIGKILL. `interrupt` aborts the current run without ending the session. `stopAll` waits for the grace period, then force-kills survivors in both maps.
- **One live session per task.** A task holds at most one live session of either interface. Starting or resuming one while the other is starting, running or stopping throws `otherInterfaceActive`; a finished session is replaced.

## Launch data flow

What happens when a task goes from Backlog to a running Pi session.

1. **Drag.** `BoardDragController` tracks the card and computes the target column and index. On drop `BoardModel.requestMove` calls `move`: `TaskOrdering.reorder` updates the in-memory list optimistically, `TaskRepository.applyOrdering` writes the new positions in one transaction, and the snapshot is restored if the write fails. A Backlog to In Progress move sets `pendingPreparationTaskID`.
2. **Preparation.** `BoardView` presents `TaskPreparationView`. The prompt is editable, Plan first comes from the stored preference, and the run context is always reset to Current Working Tree.
3. **Preflight.** Readiness checks run first: Pi runtime ready, project folder exists, current tree not owned by another task. Then `GitService.repositoryInfo` decides whether New Worktree is available, and for the current tree `git status --porcelain` produces the dirty file list. A dirty tree offers Use Worktree Instead and Run Anyway.
4. **Worktree create (worktree only).** `WorktreeService.create` runs `git worktree add -b <branch> <managed-path> HEAD`, or checks out the existing branch if a previous worktree for the task was removed. Path and branch are saved to the task. On failure the task stays In Progress and the error is shown inline.
5. **Session id and preparation.** The adapter makes the id (a UUID for Pi and Claude Code, `ses_` plus hex for OpenCode); `prepareSession` creates it on the agent's server when needed (OpenCode, `POST /api/session`; for Claude Code it starts the hook listener; a no-op for Pi). A failure is shown inline and nothing is written.
6. **DB write.** `pi_session_id`, `run_context` and the edited prompt are written to SQLite before any process exists.
7. **Spawn.** `AgentProcessManager.start` validates the working directory, asks the task's `AgentAdapter` for the launch command (the Pi adapter requires a ready runtime and resolves the bundled Node and the active Pi entry), takes the current-tree lock if needed and starts a new `PTYSession`. The task becomes `starting`.
8. **Observe.** `withObservationTracking` on `PTYSession.state` maps PTY state into `runtimeStates` (`running`, then `exited(code)`), re-arming until exit, and releases the lock on exit. The sheet dismisses and the terminal workspace replaces the board.

Resume (`Resume Pi` in the sheet or the terminal workspace) goes through `AgentSessionResumer` and follows steps 3, 7 and 8 with `--session <uuid>` in the context the session was started in. A worktree session is validated (path exists, is a worktree, branch matches) before resuming; the views only map the `ResumeOutcome` to their banners. For Claude Code the manager installs `TerminalTitleScanner` on the session and suppresses the settled callback while a needs-input from the hooks is pending.

### Migration between agents

`SessionMigrationView` hands a task with a session to another agent. It runs the launch flow above for the target agent.

0. **Stop.** If the source runtime is active, confirming the sheet runs `AgentProcessManager.stopAndWait` (stop, poll, force-kill a survivor); the dialog appears only while the agent is working. Opening the sheet stops nothing. On failure nothing is written; on success an unedited summary is re-read so it includes the last turn. This keeps one live session per task and frees the current-tree lock before step 4.
1. **Read.** The source adapter's `readSessionTranscript` returns the text conversation and the changed files, using the cwd rule of `SessionSummaryStore.refresh`.
2. **Render.** `SessionHandoffRenderer` turns it into Markdown; the user can edit it or toggle replies and changed files.
3. **DB write.** The target adapter makes the id and runs `prepareSession`, then `BoardModel.migrateTask` writes the new agent and id and moves the old pair into `previous_agent` and `previous_session_id`, all before any process exists.
4. **Spawn.** `AgentProcessManager.start` launches the target with the handoff (plus the plan-first suffix) as the initial prompt. The current-tree lock applies, with Start Anyway as the override.
5. **Worktree.** A worktree task keeps its worktree; the target runs there.
6. **Rollback.** If the launch fails, `BoardModel.undoMigration` restores the old pair and the target's new session is deleted. The source session is never modified.

## Runtime layout on disk

```
PiBoard.app/Contents/Resources/node/            bundled Node 24 (copied from Runtime/node)
├── bin/node
└── lib/node_modules/npm/bin/npm-cli.js

~/Library/Application Support/PiBoard/
├── piboard.sqlite                              (+ -wal, -shm)
├── runtime/
│   ├── npm-cache/                              npm cache used for Pi installs
│   └── pi/
│       ├── current.json                        {"activeVersion": "...", "previousVersion": "..."}
│       └── versions/<x.y.z>/node_modules/@earendil-works/pi-coding-agent/dist/bundle/cli.js
└── worktrees/<project-uuid>/<task-uuid>/       managed Git worktrees
```

Each agent kind gets its own `runtime/<kind>/` tree; the npm cache is shared.

The spec placed Node under `Resources/runtime/node`; xcodegen copies the folder reference by name, so it is `Resources/node`.

Install sequence (`PiRuntimeManager.install`):

1. `node npm-cli.js install --prefix versions/<v> --no-audit --no-fund @earendil-works/pi-coding-agent@<v>` with a private npm cache. `NODE_OPTIONS` and npm prefix variables are stripped from the environment.
2. Verify: `node <entry> --version` must exit 0 and print the version, then `node <entry> --help` must exit 0 (20 s timeout each).
3. Activate: write `current.json` through a temp file and `replaceItemAt`.
4. Retention: delete installs beyond the newest 3, never the active one or one a live session uses.

A failed install deletes its version directory and leaves the active version untouched. Changing the active version never affects a running session; the entry path is resolved at launch only.

## How Pi is launched

- Executable: the absolute path of the bundled `node`. Pi is never looked up on `PATH`.
- Arguments (an array, never a shell string):
  - New: `<entry> --session-id <uuid> --name <task title> [<prompt>]`
  - Resume: `<entry> --session <uuid>`
- Chat sessions (`PiAgent.conversationLaunchCommand`, details in [agents/pi-rpc.md](agents/pi-rpc.md)):
  - New: `<entry> --mode rpc --session-id <uuid> [--name <task title>] [--approve]`; the prompt is sent as an RPC command after start, never on argv.
  - Resume: `<entry> --mode rpc --session <uuid> [--approve]`; `--approve` is passed when the project `trustsPiResources`.
- Working directory: the project folder (current tree) or the task worktree.
- Environment: `LaunchEnvironment.shared`, which is the inherited process environment overlaid with what the user's login shell reports (`$SHELL -l -i -c env`, resolved once at startup with a 3 s timeout, see `Services/LaunchEnvironment.swift`), plus `TERM=xterm-256color` and `COLORTERM=truecolor`. `PI_CODING_AGENT_DIR` is never set, so Pi uses `~/.pi/agent` exactly like a normal terminal. PiBoard reads that folder to locate session files (`PiSessionLocator`) and deletes a task's session file when the task is deleted (`DeletionActions`); it never writes there otherwise.
- Pi is the direct child of the PTY, not a shell. When Pi exits, the terminal shows the exit overlay with Resume; there is no shell prompt afterwards. This differs from spec section 42.3, which asked for a user login shell. `PTYSession.startLoginShell` serves the board's terminal drawer (`ShellSessions`), not Pi.

## Concurrency

- Swift 6 language mode with `SWIFT_STRICT_CONCURRENCY: complete`.
- Models and services that UI reads are `@MainActor @Observable` (`BoardModel`, `AgentProcessManager`, `PiRuntimeManager`, `PTYSession`, `UpdateService`, `AppPreferences`).
- Blocking work leaves the main actor explicitly: npm install and verification in `Task.detached`, the registry request in a `@concurrent nonisolated` function, Git through `async` calls on a runner that uses its own queue.
- SwiftTerm's delegate protocols are synchronous and not actor isolated. `PTYBridge` is a plain object that implements `LocalProcessDelegate` and `TerminalViewDelegate`. `LocalProcess` is created without a queue, so it delivers output and exit on the main queue and paces its pty reads by how fast `dataReceived` returns; the bridge therefore uses `MainActor.assumeIsolated` rather than a `Task` hop, which would defeat that backpressure and copy every chunk. View callbacks that may arrive later (link clicks) still hop with `Task { @MainActor ... }`. The PTY window size is cached in a lock-protected `WindowSizeBox` because `getWindowSize()` can be called off the main thread.
- Sparkle and KVO callbacks arrive on the main thread and use `MainActor.assumeIsolated`.
- `Database` is `@unchecked Sendable`; its safety comes from the serial queue.
- `withObservationTracking` fires once, so observers (`observeState`, `observeTerminalPreferences`) re-arm themselves after each change.

## Diagnostics

All logs use subsystem `dev.piboard` (`PiBoard/Shared/Utilities/Diagnostics.swift`).

| Category | Logged events |
| --- | --- |
| `ui` | Task details present and dismiss, preparation sheet present and dismiss, open and close terminal, drag begin and end, agent settled, terminal attach, detach and initial layout (frame, bounds, first responder). Logged at notice level, which macOS persists, so they survive a quit; the other categories log at info level and are only in the live buffer. |
| `git` | Preflight result, worktree create and validate, launch context and working directory |
| `runtime` | Pi install, activate, remove, retention cleanup |
| `process` | Session file check before resume, live process registry write failures |

```sh
log show --predicate 'subsystem == "dev.piboard"' --info --last 30m
log show --predicate 'subsystem == "dev.piboard" AND category == "ui"' --last 1d   # persisted, works after a quit
log stream --predicate 'subsystem == "dev.piboard" AND category == "ui"'
```
