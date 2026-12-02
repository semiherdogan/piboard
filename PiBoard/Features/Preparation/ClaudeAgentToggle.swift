import SwiftUI

/// "Start with agent <name>" for a new Claude Code session, with a warning when no agent file has that name.
/// Shared by the preparation and migration sheets; `isFound` is exposed so a fixed-height sheet can make room.
struct ClaudeAgentToggle: View {
    let agentName: String
    let projectPath: URL
    @Binding var isOn: Bool
    @Binding var isFound: Bool?
    var isDisabled = false

    static func showsWarning(isOn: Bool, isFound: Bool?) -> Bool {
        isOn && isFound == false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Start with agent \(agentName)", isOn: $isOn)
                .toggleStyle(.checkbox)
                .disabled(isDisabled)
                .accessibilityIdentifier(AccessibilityID.claudeAgentToggle)
            if Self.showsWarning(isOn: isOn, isFound: isFound) {
                Text("No \(agentName) in ~/.claude/agents or this project's .claude/agents. Claude Code exits at once if it does not know the agent.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: CheckKey(agentName: agentName, projectPath: projectPath)) {
            await check()
        }
    }

    private struct CheckKey: Equatable {
        let agentName: String
        let projectPath: URL
    }

    // A worktree checks out the same .claude/agents, so the project root stands for both run contexts.
    private func check() async {
        isFound = nil
        let directories = ClaudeAgentDefinitions.directories(cwd: projectPath)
        let names = await Task.detached(priority: .utility) { ClaudeAgentDefinitions.names(in: directories) }.value
        guard !Task.isCancelled else { return }
        isFound = names.contains(agentName)
    }
}
