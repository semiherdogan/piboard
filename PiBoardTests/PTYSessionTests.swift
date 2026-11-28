import Foundation
import Testing
@testable import PiBoard

@MainActor
struct PTYSessionTests {
    @Test func runsProcessAndCapturesExitCodeAndOutput() async throws {
        let session = PTYSession()
        session.start(executable: "/bin/sh", args: ["-c", "printf hello-pty; exit 3"], currentDirectory: nil)

        var attempts = 0
        while session.state != .exited(3), attempts < 50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            attempts += 1
        }

        #expect(session.state == .exited(3))
        #expect(session.receivedBytes > 0)
    }

    @Test(arguments: [nil, ""] as [String?])
    func piChildGetsTelemetryDefaultWithoutReplacingAnInheritedValue(_ inherited: String?) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("check-environment.sh")
        let telemetryKey = "PI_TELEMETRY"
        let inheritedKey = "PIBOARD_TEST_INHERITED"
        let inheritedValue = "value with spaces=kept"
        let expectedTelemetry = inherited ?? "0"
        let body = """
        test "${\(telemetryKey)-unset}" = '\(expectedTelemetry)' &&
        test "$\(inheritedKey)" = '\(inheritedValue)'
        """
        try Data(body.utf8).write(to: script)

        var environment = [inheritedKey: inheritedValue]
        environment[telemetryKey] = inherited
        let session = PTYSession(launchEnvironment: environment)
        defer { session.forceKill() }
        let command = PiLaunchCommand.build(
            node: URL(fileURLWithPath: "/bin/sh"),
            piEntry: script,
            mode: .newSession(sessionID: UUID(), name: nil, initialPrompt: nil),
            cwd: directory
        )
        session.start(command: command.agentCommand)

        try #require(await waitUntil { isExited(session.state) })
        #expect(session.state == .exited(0))
    }

    @Test func terminateForceKillsAProcessThatIgnoresSIGTERM() async throws {
        let session = PTYSession(gracefulStopTimeout: 0.3)
        session.start(executable: "/bin/sh", args: ["-c", "trap '' TERM; sleep 30"], currentDirectory: nil)

        var startAttempts = 0
        while session.state != .running, startAttempts < 50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            startAttempts += 1
        }

        session.terminate()

        var attempts = 0
        while !isExited(session.state), attempts < 30 {
            try await Task.sleep(nanoseconds: 100_000_000)
            attempts += 1
        }

        #expect(isExited(session.state))
    }

    @Test func terminateExitsPromptlyViaSIGTERMWhenNotIgnored() async throws {
        let session = PTYSession(gracefulStopTimeout: 5.0)
        session.start(executable: "/bin/sh", args: ["-c", "sleep 30"], currentDirectory: nil)

        var startAttempts = 0
        while session.state != .running, startAttempts < 50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            startAttempts += 1
        }

        session.terminate()

        var attempts = 0
        while !isExited(session.state), attempts < 30 {
            try await Task.sleep(nanoseconds: 100_000_000)
            attempts += 1
        }

        #expect(isExited(session.state))
    }

    @Test func interruptSendsSIGINTToTheForegroundProcess() async throws {
        let session = PTYSession()
        // Without job control the shell is the foreground group, so it receives the signal itself;
        // the trap turns SIGINT into a distinct exit code, and the background sleep ignores it.
        // The echo runs after the trap is installed, so its bytes mean the shell is ready: a fixed
        // sleep was too short on a loaded CI runner and the signal killed the shell before the trap.
        session.start(executable: "/bin/sh", args: ["-c", "trap 'exit 42' INT; echo ready; sleep 30 & wait"], currentDirectory: nil)

        var readyAttempts = 0
        while session.receivedBytes == 0, readyAttempts < 100 {
            try await Task.sleep(nanoseconds: 100_000_000)
            readyAttempts += 1
        }
        #expect(session.receivedBytes > 0)

        session.interrupt()

        var attempts = 0
        while !isExited(session.state), attempts < 50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            attempts += 1
        }

        #expect(session.state == .exited(42))
    }

    /// Regression test for the first-launch black terminal bug: the pty must get a sane
    /// window size even when started before the terminal view has ever had a real frame.
    @Test func reportsNonZeroWindowSizeWhenStartedBeforeViewHasAFrame() async throws {
        let session = PTYSession()
        #expect(session.terminalView.frame == .zero)
        session.start(executable: "/bin/sh", args: ["-c", "stty size; exit 0"], currentDirectory: nil)

        var attempts = 0
        while !isExited(session.state), attempts < 50 {
            try await Task.sleep(nanoseconds: 100_000_000)
            attempts += 1
        }

        #expect(isExited(session.state))
        let terminal = session.terminalView.getTerminal()
        let lines = (0..<terminal.rows).compactMap { terminal.getLine(row: $0)?.translateToString(trimRight: true) }
        let output = lines.joined(separator: "\n")
        #expect(output.contains("25 80"))
    }

    @Test func appliesDefaultTerminalAppearance() {
        let session = PTYSession()
        #expect(session.terminalView.nativeForegroundColor == TerminalAppearance.default.foreground)
    }

    private func isExited(_ state: PTYRuntimeState) -> Bool {
        if case .exited = state { return true }
        return false
    }
}
