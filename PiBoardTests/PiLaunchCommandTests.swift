import Testing
@testable import PiBoard
import Foundation

struct PiLaunchCommandTests {
    private let node = URL(fileURLWithPath: "/fake/node")
    private let piEntry = URL(fileURLWithPath: "/fake/cli.js")
    private let cwd = URL(fileURLWithPath: "/fake/cwd")

    @Test func telemetryDefaultsForEveryMode() {
        let id = UUID()
        let modes: [PiLaunchCommand.Mode] = [
            .newSession(sessionID: id, name: nil, initialPrompt: nil),
            .resume(sessionID: id),
            .rpcNewSession(sessionID: id, name: nil, approveProject: false),
            .rpcResume(sessionID: id, approveProject: false),
            .headless(prompt: "prompt", systemPrompt: "system", model: nil, extensions: []),
        ]
        for mode in modes {
            let command = PiLaunchCommand.build(node: node, piEntry: piEntry, mode: mode, cwd: cwd).agentCommand
            #expect(command.resolvedEnvironment([:])["PI_TELEMETRY"] == "0")
            #expect(command.resolvedEnvironment(["PI_TELEMETRY": ""])["PI_TELEMETRY"] == "")
        }
    }

    @Test func telemetryOverridesTakePrecedence() {
        let command = AgentLaunchCommand(executable: node, arguments: [], currentDirectory: cwd,
                                         environment: ["PI_TELEMETRY": "custom"],
                                         environmentDefaults: AgentTelemetryDefaults.pi)
        #expect(command.resolvedEnvironment(["PI_TELEMETRY": "inherited"])["PI_TELEMETRY"] == "custom")
    }

    @Test func newSessionWithNameAndPrompt() {
        let sessionID = UUID()
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .newSession(sessionID: sessionID, name: "PiBoard spike", initialPrompt: "hello"),
            cwd: cwd
        )

        #expect(command.executable == node)
        #expect(command.currentDirectory == cwd)
        #expect(command.arguments == [
            piEntry.path,
            "--session-id", sessionID.uuidString,
            "--name", "PiBoard spike",
            "--", "hello"
        ])
    }

    @Test func newSessionWithoutNameOrPrompt() {
        let sessionID = UUID()
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .newSession(sessionID: sessionID, name: nil, initialPrompt: nil),
            cwd: cwd
        )

        #expect(command.arguments == [piEntry.path, "--session-id", sessionID.uuidString])
        #expect(!command.arguments.contains("--"))
    }

    @Test func resume() {
        let sessionID = UUID()
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .resume(sessionID: sessionID),
            cwd: cwd
        )

        #expect(command.arguments == [piEntry.path, "--session", sessionID.uuidString])
    }

    @Test func rpcNewSessionWithNameAndApproval() {
        let sessionID = UUID()
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .rpcNewSession(sessionID: sessionID, name: "Chat", approveProject: true),
            cwd: cwd
        )

        #expect(command.arguments == [
            piEntry.path, "--mode", "rpc", "--session-id", sessionID.uuidString, "--name", "Chat", "--approve"
        ])
    }

    @Test func rpcNewSessionWithoutNameOrApprovalHasNoPromptAndNoNegativeFlag() {
        let sessionID = UUID()
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .rpcNewSession(sessionID: sessionID, name: nil, approveProject: false),
            cwd: cwd
        )

        #expect(command.arguments == [piEntry.path, "--mode", "rpc", "--session-id", sessionID.uuidString])
        #expect(!command.arguments.contains("--no-approve"))
    }

    @Test func rpcResumeWithAndWithoutApproval() {
        let sessionID = UUID()
        let approved = PiLaunchCommand.build(
            node: node, piEntry: piEntry, mode: .rpcResume(sessionID: sessionID, approveProject: true), cwd: cwd
        )
        let plain = PiLaunchCommand.build(
            node: node, piEntry: piEntry, mode: .rpcResume(sessionID: sessionID, approveProject: false), cwd: cwd
        )

        #expect(approved.arguments == [piEntry.path, "--mode", "rpc", "--session", sessionID.uuidString, "--approve"])
        #expect(plain.arguments == [piEntry.path, "--mode", "rpc", "--session", sessionID.uuidString])
    }

    @Test func headless() {
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .headless(prompt: "prompt text", systemPrompt: "sys", model: nil, extensions: []),
            cwd: cwd
        )

        #expect(command.arguments == [
            piEntry.path,
            "--print", "--no-tools", "--no-extensions", "--no-skills", "--no-context-files", "--no-session",
            "--thinking", "off",
            "--system-prompt", "sys",
            "--", "prompt text",
        ])
    }

    @Test func headlessWithModelAndExtensions() {
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .headless(
                prompt: "prompt text",
                systemPrompt: "sys",
                model: "claude-bridge/claude-sonnet-5-5",
                extensions: ["/a/ext.ts", "/b/ext.js"]
            ),
            cwd: cwd
        )

        #expect(command.arguments == [
            piEntry.path,
            "--print", "--no-tools", "--no-extensions", "--no-skills", "--no-context-files", "--no-session",
            "--extension", "/a/ext.ts",
            "--extension", "/b/ext.js",
            "--thinking", "off",
            "--model", "claude-bridge/claude-sonnet-5-5",
            "--system-prompt", "sys",
            "--", "prompt text",
        ])
    }

    @Test func promptWithSpacesAndQuotesIsSingleArgvElement() {
        let sessionID = UUID()
        let prompt = "say \"hello\" and list files"
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .newSession(sessionID: sessionID, name: nil, initialPrompt: prompt),
            cwd: cwd
        )

        #expect(command.arguments.last == prompt)
        #expect(command.arguments == [piEntry.path, "--session-id", sessionID.uuidString, "--", prompt])
    }

    @Test func promptStartingWithADashIsNotAnOption() {
        let command = PiLaunchCommand.build(
            node: node,
            piEntry: piEntry,
            mode: .newSession(sessionID: UUID(), name: nil, initialPrompt: "- admin funnel"),
            cwd: cwd
        )

        #expect(command.arguments.suffix(2) == ["--", "- admin funnel"])
    }

    @Test func nodeLauncherCarriesNoEnvironment() {
        let command = PiLaunchCommand.build(
            launcher: .node(executable: node, entry: piEntry),
            mode: .resume(sessionID: UUID()),
            cwd: cwd
        )

        #expect(command.environment.isEmpty)
    }
}
