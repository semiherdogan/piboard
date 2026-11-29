import Foundation

/// Reads the agent names Claude Code finds as files: `~/.claude/agents/*.md` and `<cwd>/.claude/agents/*.md`.
/// Built-in and plugin agents are not files, so a name missing here is a warning, never a refusal.
enum ClaudeAgentDefinitions {
    private static let agentsRelativePath = ".claude/agents"
    private static let definitionExtension = "md"
    private static let frontmatterDelimiter = "---"
    private static let nameKey = "name:"
    private static let quoteCharacters = CharacterSet(charactersIn: "\"'")

    static func directories(cwd: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [home, cwd].map { $0.appendingPathComponent(agentsRelativePath, isDirectory: true) }
    }

    /// Blocking file reads; call off the main actor.
    static func names(in directories: [URL]) -> Set<String> {
        let fileManager = FileManager.default
        var names = Set<String>()
        for directory in directories {
            guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == definitionExtension {
                guard let text = try? String(contentsOf: file, encoding: .utf8), let name = name(fromDefinition: text) else { continue }
                names.insert(name)
            }
        }
        return names
    }

    /// The `name` field of the leading YAML frontmatter, or nil when there is none.
    static func name(fromDefinition text: String) -> String? {
        // `.newlines` also splits "\r\n", which Swift treats as one Character.
        var lines = text.components(separatedBy: .newlines).makeIterator()
        guard lines.next()?.trimmingCharacters(in: .whitespaces) == frontmatterDelimiter else { return nil }
        while let line = lines.next() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == frontmatterDelimiter { return nil }
            guard trimmed.hasPrefix(nameKey) else { continue }
            let value = trimmed.dropFirst(nameKey.count).trimmingCharacters(in: .whitespaces).trimmingCharacters(in: quoteCharacters)
            return value.isEmpty ? nil : value
        }
        return nil
    }
}
