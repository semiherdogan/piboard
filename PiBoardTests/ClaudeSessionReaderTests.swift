import Foundation
import Testing
@testable import PiBoard

struct ClaudeSessionReaderTests {
    private let lines = [
        #"{"type":"custom-title","customTitle":"spike","sessionId":"s"}"#,
        #"{"type":"user","timestamp":"2026-10-29T19:26:50.000Z","message":{"role":"user","content":"Run ls"}}"#,
        #"{"type":"assistant","timestamp":"2026-10-29T19:26:55.473Z","message":{"role":"assistant","model":"claude-opus-5-5","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{}}],"usage":{"input_tokens":2,"cache_creation_input_tokens":5816,"cache_read_input_tokens":11910,"output_tokens":76}}}"#,
        #"{"type":"user","timestamp":"2026-10-29T19:26:56.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}"#,
        #"{"type":"assistant","timestamp":"2026-10-29T19:26:57.670Z","message":{"role":"assistant","model":"claude-opus-5-5","content":[{"type":"text","text":"I ran it."}],"usage":{"input_tokens":2,"cache_creation_input_tokens":5019,"cache_read_input_tokens":17726,"output_tokens":147}}}"#,
        #"{"type":"cost-state","totalCostUSD":0.0970832}"#,
        "not json"
    ]

    @Test func summarizesAFixture() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let summary = try ClaudeSessionReader.read(file: file)

        #expect(summary.name == "spike")
        #expect(summary.turnCount == 1)
        #expect(summary.assistantMessageCount == 2)
        #expect(summary.model == "claude-opus-5-5")
        #expect(summary.usage.input == 4)
        #expect(summary.usage.output == 223)
        #expect(summary.usage.cacheRead == 29636)
        #expect(summary.usage.cacheWrite == 10835)
        #expect(summary.usage.total == 4 + 223 + 29636 + 10835)
        #expect(summary.usage.cost == 0.0970832)
        #expect(summary.lastAssistantText == "I ran it.")
        #expect(summary.lastActivity == ISO8601Format.date(from: "2026-10-29T19:26:57.670Z"))
    }

    @Test func agentSettingGivesTheNewestAgent() throws {
        let entries = [#"{"type":"agent-setting","agentSetting":"explorer","sessionId":"s"}"#] + lines
            + [#"{"type":"agent-setting","agentSetting":"architect","sessionId":"s"}"#]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(entries.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(try ClaudeSessionReader.read(file: file).agentProfile == "architect")
    }

    @Test func noAgentSettingMeansNoAgent() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(try ClaudeSessionReader.read(file: file).agentProfile == nil)
    }

    @Test func lastReplyTimeBelongsToTheLastAssistantMessageWithText() throws {
        let entries = lines + [
            #"{"type":"user","timestamp":"2026-10-29T19:27:10.000Z","message":{"role":"user","content":"Again"}}"#,
            #"{"type":"assistant","timestamp":"2026-10-29T19:27:15.000Z","message":{"role":"assistant","id":"m9","content":[{"type":"tool_use","id":"t2","name":"Bash","input":{}}]}}"#
        ]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(entries.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(try ClaudeSessionReader.read(file: file).lastAssistantAt == ISO8601Format.date(from: "2026-10-29T19:26:57.670Z"))
    }

    @Test func lastPromptSkipsToolResultsMetaEntriesAndInjectedTags() throws {
        let entries = [
            #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Fix the login bug"}]}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}"#,
            #"{"type":"user","message":{"role":"user","content":"<task-notification>done</task-notification>"}}"#,
            #"{"type":"user","isMeta":true,"message":{"role":"user","content":[{"type":"text","text":"Caveat: injected"}]}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"<system-reminder>x</system-reminder>"}]}}"#,
        ]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(entries.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(try ClaudeSessionReader.read(file: file).lastUserText == "Fix the login bug")
    }

    @Test func lastPromptSkipsInterruptsAndCompactSummariesAndKeepsSlashCommands() throws {
        func lastPrompt(_ entries: [String]) throws -> String? {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
            try Data(entries.joined(separator: "\n").utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            return try ClaudeSessionReader.read(file: file).lastUserText
        }
        let typed = #"{"type":"user","message":{"role":"user","content":"Fix the login bug"}}"#
        let interrupt = #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]}}"#
        let compact = #"{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued from a previous conversation."}}"#
        let command = #"{"type":"user","message":{"role":"user","content":"<command-message>review</command-message>\n<command-name>/review</command-name>\n<command-args>the auth module</command-args>"}}"#

        #expect(try lastPrompt([typed, interrupt]) == "Fix the login bug")
        #expect(try lastPrompt([typed, compact]) == "Fix the login bug")
        #expect(try lastPrompt([typed, command]) == "/review the auth module")
    }

    @Test func entriesSharingAMessageIDCountOnce() throws {
        let usage = #""usage":{"input_tokens":3,"cache_creation_input_tokens":10,"cache_read_input_tokens":20,"output_tokens":7}"#
        let entries = [
            #"{"type":"assistant","timestamp":"2026-10-29T19:26:55.000Z","message":{"id":"msg_1","role":"assistant","model":"claude-opus-5-5","content":[{"type":"thinking","thinking":"hm"}],"#
                + usage + "}}",
            #"{"type":"assistant","timestamp":"2026-10-29T19:26:56.000Z","message":{"id":"msg_1","role":"assistant","model":"claude-opus-5-5","content":[{"type":"text","text":"Done."}],"#
                + usage + "}}",
        ]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(entries.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let summary = try ClaudeSessionReader.read(file: file)

        #expect(summary.assistantMessageCount == 1)
        #expect(summary.usage.input == 3)
        #expect(summary.usage.output == 7)
        #expect(summary.usage.cacheRead == 20)
        #expect(summary.usage.cacheWrite == 10)
        #expect(summary.lastAssistantText == "Done.")
    }

    @Test func transcriptSkipsToolOutputAndMergesAResponse() throws {
        let entries = [
            #"{"type":"custom-title","customTitle":"t"}"#,
            #"{"type":"user","timestamp":"2026-10-29T19:26:50.000Z","message":{"role":"user","content":"Fix it"}}"#,
            #"{"type":"assistant","message":{"id":"msg_1","role":"assistant","content":[{"type":"thinking","thinking":"hm"}]}}"#,
            #"{"type":"assistant","message":{"id":"msg_1","role":"assistant","content":[{"type":"text","text":"Looking"}]}}"#,
            #"{"type":"assistant","message":{"id":"msg_1","role":"assistant","content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/p/a.swift"}}]}}"#,
            #"{"type":"assistant","message":{"id":"msg_1","role":"assistant","content":[{"type":"text","text":"Edited"}]}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}"#,
            #"{"type":"attachment","message":{"content":"skip"}}"#,
            #"{"type":"assistant","message":{"id":"msg_2","role":"assistant","content":[{"type":"tool_use","id":"t2","name":"Write","input":{"file_path":"/p/b.swift"}},{"type":"tool_use","id":"t3","name":"NotebookEdit","input":{"notebook_path":"/p/n.ipynb"}},{"type":"tool_use","id":"t4","name":"Bash","input":{"file_path":"/p/no"}},{"type":"tool_use","id":"t5","name":"MultiEdit","input":{"file_path":"/p/a.swift"}}]}}"#,
            #"{"type":"user","timestamp":"2026-10-29T19:27:00.000Z","message":{"role":"user","content":[{"type":"text","text":"Thanks"}]}}"#,
            "not json"
        ]

        let transcript = ClaudeSessionReader.transcript(Data(entries.joined(separator: "\n").utf8))

        #expect(transcript.messages.map(\.role) == [.user, .assistant, .user])
        #expect(transcript.messages.map(\.text) == ["Fix it", "Looking\nEdited", "Thanks"])
        #expect(transcript.messages[0].timestamp == ISO8601Format.date(from: "2026-10-29T19:26:50.000Z"))
        #expect(transcript.changedFiles == ["/p/a.swift", "/p/b.swift", "/p/n.ipynb"])
    }

    @Test func transcriptReadsAFileFromDisk() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let transcript = try ClaudeSessionReader.transcript(file: file)

        #expect(transcript.messages.map(\.text) == ["Run ls", "I ran it."])
    }

    @Test func acceptsTimestampsWithoutFractionalSeconds() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("piboard-claude-\(UUID().uuidString).jsonl")
        try Data(#"{"type":"user","timestamp":"2026-10-29T19:26:50Z","message":{"content":"hi"}}"#.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let summary = try ClaudeSessionReader.read(file: file)

        #expect(summary.lastActivity == Date(timeIntervalSince1970: 1_793_302_010))
    }
}
