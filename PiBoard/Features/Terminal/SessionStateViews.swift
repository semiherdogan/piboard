import SwiftUI

private let exitedOverlayPadding: CGFloat = 24
private let exitedOverlayCornerRadius: CGFloat = 12
private let exitedOverlayMaxWidth: CGFloat = 320
private let stateViewSpacing: CGFloat = 12
private let notRunningSystemImage = "terminal"
private let exitedSystemImage = "xmark.circle"
private let treeLockSystemImage = "lock.fill"
private let treeLockUnknownOwnerTitle = "Another task"
private let treeLockResumeAnywayCaption = "Resume Anyway runs both agents on the same files. Use it for questions, not for changes."
private let treeLockTitleLineLimit = 2
private let treeLockMaxWidth: CGFloat = 520

/// A resume refused by `CurrentTreeLock`, with the ways out the workspace offers.
struct SessionTreeLock {
    let ownerTaskID: UUID
    let onStopOwnerAndResume: () -> Void
    let onResumeAnyway: () -> Void
}

/// What the workspace shows in place of a terminal or chat when no process is running; shared by both interfaces.
struct SessionNotRunningView: View {
    let task: BoardTask
    let isCheckingResume: Bool
    var treeLock: SessionTreeLock? = nil
    let onResume: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let treeLock {
            SessionTreeLockedView(task: task, lock: treeLock, isCheckingResume: isCheckingResume)
        } else {
            notRunningContent
        }
    }

    private var notRunningContent: some View {
        VStack(spacing: stateViewSpacing) {
            ContentUnavailableView(
                AgentStrings.notRunning(task.agent),
                systemImage: notRunningSystemImage,
                description: Text(
                    task.sessionID != nil
                        ? (isCheckingResume
                            ? "Resuming the previous session..."
                            : "Resume to continue the previous session.")
                        : "\(AgentStrings.start(task.agent)) from the task preparation."
                )
            )
            if task.sessionID != nil {
                Button(AgentStrings.resume(task.agent), action: onResume)
                    .buttonStyle(.borderedProminent)
                    .disabled(isCheckingResume)
                    .accessibilityIdentifier(AccessibilityID.terminalResume)
            } else {
                Button("Prepare and Start") {
                    environment.board.pendingPreparationTaskID = task.id
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The not-running state when another task holds the working tree: stop that task and resume, resume alongside it, or go look at it.
private struct SessionTreeLockedView: View {
    let task: BoardTask
    let lock: SessionTreeLock
    let isCheckingResume: Bool
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmsStoppingOwner = false

    private var owner: BoardTask? {
        environment.board.tasks.first { $0.id == lock.ownerTaskID }
    }

    private var ownerTitle: String { owner?.title ?? treeLockUnknownOwnerTitle }
    private var ownerAgent: AgentKind { owner?.agent ?? task.agent }

    var body: some View {
        VStack(spacing: stateViewSpacing) {
            ContentUnavailableView(
                AgentStrings.notRunning(task.agent),
                systemImage: treeLockSystemImage,
                description: Text(isCheckingResume ? "Resuming the previous session..." : AgentStrings.alreadyRunningInTree(owner: ownerTitle, ownerAgent))
            )
            Button(AgentStrings.stopOwnerAndResume(owner: ownerTitle, ownerAgent)) {
                // Only a turn in flight needs a confirmation; an idle owner loses nothing.
                switch environment.processes.agentActivity(for: lock.ownerTaskID) {
                case .working, .needsInput: confirmsStoppingOwner = true
                case .idle, nil: lock.onStopOwnerAndResume()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isCheckingResume)
            .accessibilityIdentifier(AccessibilityID.treeLockStopOwnerAndResume)
            HStack {
                Button("Resume Anyway", action: lock.onResumeAnyway)
                    .disabled(isCheckingResume)
                    .accessibilityIdentifier(AccessibilityID.treeLockResumeAnyway)
                if owner != nil {
                    Button("Show \u{201C}\(ownerTitle)\u{201D}") {
                        environment.board.openTerminal(for: lock.ownerTaskID)
                    }
                    .disabled(isCheckingResume)
                    .accessibilityIdentifier(AccessibilityID.treeLockShowOwner)
                }
            }
            Text(treeLockResumeAnywayCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .lineLimit(treeLockTitleLineLimit)
        .frame(maxWidth: treeLockMaxWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(
            AgentStrings.ownerStillWorkingQuestion(owner: ownerTitle, ownerAgent),
            isPresented: $confirmsStoppingOwner
        ) {
            Button(AgentStrings.stopOwnerAndResume(owner: ownerTitle, ownerAgent), role: .destructive, action: lock.onStopOwnerAndResume)
        }
    }
}

/// Shown over a session whose process has ended; shared by the terminal and the chat.
struct SessionExitedOverlay: View {
    let task: BoardTask?
    let agentKind: AgentKind
    let exitCode: Int32?
    let isCheckingResume: Bool
    let onResume: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(spacing: stateViewSpacing) {
            Image(systemName: exitedSystemImage)
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(AgentStrings.exited(agentKind, code: exitCode))
                .font(.headline)
            HStack {
                if let task, task.sessionID != nil {
                    Button(AgentStrings.resume(task.agent), action: onResume)
                        .buttonStyle(.borderedProminent)
                        .disabled(isCheckingResume)
                        .accessibilityIdentifier(AccessibilityID.terminalResume)
                }
                Button("Back to Board") {
                    environment.board.openTerminalTaskID = nil
                }
            }
        }
        .padding(exitedOverlayPadding)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: exitedOverlayCornerRadius))
        .frame(maxWidth: exitedOverlayMaxWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pointerStyle(.default)
    }
}
