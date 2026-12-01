import Foundation

/// Reads Pi's session JSONL into a `SessionSummary`. Read-only: the file belongs to Pi.
enum PiSessionReader {
    // JSON keys and values of the Pi session format; see docs/session-format.md in the Pi repository.
    private enum Key {
        static let type = "type"
        static let message = "message"
        static let role = "role"
        static let content = "content"
        static let text = "text"
        static let model = "model"
        static let modelId = "modelId"
        static let usage = "usage"
        static let name = "name"
        static let timestamp = "timestamp"
        static let input = "input"
        static let output = "output"
        static let cacheRead = "cacheRead"
        static let cacheWrite = "cacheWrite"
        static let totalTokens = "totalTokens"
        static let cost = "cost"
        static let total = "total"
        static let arguments = "arguments"
        static let path = "path"
        static let customType = "customType"
        static let data = "data"
    }

    // Written by agent extensions such as pi-open-agents; `data.name` is null when the agent is cleared.
    private static let activeAgentCustomType = "active_agent"

    private enum EntryType {
        static let message = "message"
        static let sessionInfo = "session_info"
        static let modelChange = "model_change"
        static let usage = "usage"
        static let compaction = "compaction"
        static let branchSummary = "branch_summary"
        static let custom = "custom"
    }

    private enum Role {
        static let user = "user"
        static let assistant = "assistant"
    }

    private enum BlockType {
        static let text = "text"
        static let toolCall = "toolCall"
    }

    private enum PiTool {
        static let edit = "edit"
        static let write = "write"
    }

    private struct ParseState {
        var summary = SessionSummary()
        var sawModelChange = false
    }

    // Pi writes compact JSON without spaces; a line with none of these is skipped unread.
    private static let interestingMarkers: [Data] = [
        #""role":"user""#,
        #""role":"assistant""#,
        #""type":"session_info""#,
        #""type":"model_change""#,
        #""type":"usage""#,
        #""type":"compaction""#,
        #""type":"branch_summary""#,
        #""customType":"active_agent""#
    ].map { Data($0.utf8) }
    // A transcript only needs message entries; tool output lines are the large ones, so they are skipped unparsed.
    private static let messageMarker = Data(#""type":"message""#.utf8)
    private static let toolResultMarker = Data(#""role":"toolResult""#.utf8)
    private static let changingTools: Set<String> = [PiTool.edit, PiTool.write]
    private static let newline: UInt8 = 0x0A
    private static let textBlockSeparator = "\n"

    static func read(file: URL) throws -> SessionSummary {
        summarize(try Data(contentsOf: file))
    }

    static func summarize(_ data: Data) -> SessionSummary {
        var state = ParseState()
        for line in data.split(separator: newline, omittingEmptySubsequences: true) {
            apply(line: line, to: &state)
        }
        return state.summary
    }

    static func transcript(file: URL) throws -> SessionTranscript {
        transcript(try Data(contentsOf: file))
    }

    static func transcript(_ data: Data) -> SessionTranscript {
        var transcript = SessionTranscript()
        for line in data.split(separator: newline, omittingEmptySubsequences: true) {
            guard line.range(of: messageMarker) != nil,
                  line.range(of: toolResultMarker) == nil,
                  let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  entry[Key.type] as? String == EntryType.message,
                  let message = entry[Key.message] as? [String: Any]
            else { continue }
            let timestamp = (entry[Key.timestamp] as? String).flatMap(ISO8601Format.date(from:))
            switch message[Key.role] as? String {
            case Role.user:
                let text = (message[Key.content] as? String) ?? textBlocks(of: message[Key.content]).joined(separator: textBlockSeparator)
                transcript.append(.user, text: text, timestamp: timestamp)
            case Role.assistant:
                let text = textBlocks(of: message[Key.content]).joined(separator: textBlockSeparator)
                transcript.append(.assistant, text: text, timestamp: timestamp)
                noteChangedFiles(in: message[Key.content], to: &transcript)
            default:
                break
            }
        }
        return transcript
    }

    private static func noteChangedFiles(in content: Any?, to transcript: inout SessionTranscript) {
        guard let blocks = content as? [[String: Any]] else { return }
        for block in blocks where block[Key.type] as? String == BlockType.toolCall {
            guard let name = block[Key.name] as? String, changingTools.contains(name),
                  let path = (block[Key.arguments] as? [String: Any])?[Key.path] as? String
            else { continue }
            transcript.noteChangedFile(path)
        }
    }

    private static func apply(line: Data, to state: inout ParseState) {
        guard interestingMarkers.contains(where: { line.range(of: $0) != nil }),
              let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let type = entry[Key.type] as? String
        else { return }

        let timestamp = (entry[Key.timestamp] as? String).flatMap(ISO8601Format.date(from:))
        if let timestamp {
            state.summary.lastActivity = max(state.summary.lastActivity ?? timestamp, timestamp)
        }

        switch type {
        case EntryType.message:
            guard let message = entry[Key.message] as? [String: Any] else { return }
            applyMessage(message, at: timestamp, to: &state)
        case EntryType.sessionInfo:
            if let name = entry[Key.name] as? String, !name.isEmpty {
                state.summary.name = name
            }
        case EntryType.modelChange:
            if let modelId = entry[Key.modelId] as? String {
                state.summary.model = modelId
                state.sawModelChange = true
            }
        case EntryType.usage, EntryType.compaction, EntryType.branchSummary:
            addUsage(of: entry, to: &state)
        case EntryType.custom where entry[Key.customType] as? String == activeAgentCustomType:
            let name = (entry[Key.data] as? [String: Any])?[Key.name] as? String
            state.summary.agentProfile = name.flatMap { $0.isEmpty ? nil : $0 }
        default:
            break
        }
    }

    private static func applyMessage(_ message: [String: Any], at timestamp: Date?, to state: inout ParseState) {
        switch message[Key.role] as? String {
        case Role.user:
            if hasUserText(message[Key.content]) {
                state.summary.turnCount += 1
                let content = message[Key.content]
                state.summary.lastUserText = (content as? String) ?? textBlocks(of: content).joined(separator: textBlockSeparator)
            }
        case Role.assistant:
            state.summary.assistantMessageCount += 1
            let text = textBlocks(of: message[Key.content]).joined(separator: textBlockSeparator)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                state.summary.lastAssistantText = text
                state.summary.lastAssistantAt = timestamp
            }
            if !state.sawModelChange, let model = message[Key.model] as? String {
                state.summary.model = model
            }
            addUsage(of: message, to: &state)
        default:
            break
        }
    }

    private static func hasUserText(_ content: Any?) -> Bool {
        if let string = content as? String {
            return !string.isEmpty
        }
        return !textBlocks(of: content).isEmpty
    }

    private static func textBlocks(of content: Any?) -> [String] {
        guard let blocks = content as? [[String: Any]] else { return [] }
        return blocks.compactMap { block in
            guard block[Key.type] as? String == BlockType.text else { return nil }
            return block[Key.text] as? String
        }
    }

    private static func addUsage(of container: [String: Any], to state: inout ParseState) {
        guard let usage = container[Key.usage] as? [String: Any] else { return }
        let cost = usage[Key.cost] as? [String: Any]
        state.summary.usage = state.summary.usage + SessionSummary.Usage(
            input: int(usage[Key.input]),
            output: int(usage[Key.output]),
            cacheRead: int(usage[Key.cacheRead]),
            cacheWrite: int(usage[Key.cacheWrite]),
            total: int(usage[Key.totalTokens]),
            cost: double(cost?[Key.total])
        )
    }

    private static func int(_ value: Any?) -> Int {
        (value as? NSNumber)?.intValue ?? 0
    }

    private static func double(_ value: Any?) -> Double {
        (value as? NSNumber)?.doubleValue ?? 0
    }
}
