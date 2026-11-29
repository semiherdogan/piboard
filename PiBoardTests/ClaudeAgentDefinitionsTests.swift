import Foundation
import Testing
@testable import PiBoard

struct ClaudeAgentDefinitionsTests {
    @Test func nameComesFromTheFrontmatter() {
        let text = "---\ndescription: Talks to the user.\nname: architect\nmodel: opus\n---\n\nname: not this one\n"
        #expect(ClaudeAgentDefinitions.name(fromDefinition: text) == "architect")
    }

    @Test func quotesAndCarriageReturnsAreStripped() {
        #expect(ClaudeAgentDefinitions.name(fromDefinition: "---\r\nname: \"reviewer\"\r\n---\r\n") == "reviewer")
    }

    @Test func noFrontmatterOrNoNameGivesNil() {
        #expect(ClaudeAgentDefinitions.name(fromDefinition: "name: architect\n") == nil)
        #expect(ClaudeAgentDefinitions.name(fromDefinition: "---\ndescription: x\n---\nname: architect\n") == nil)
        #expect(ClaudeAgentDefinitions.name(fromDefinition: "---\nname:\n---\n") == nil)
    }

    @Test func namesMergeHomeAndProjectAndSkipOtherFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home", isDirectory: true)
        let project = root.appendingPathComponent("project", isDirectory: true)
        let directories = ClaudeAgentDefinitions.directories(cwd: project, home: home)
        for directory in directories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try "---\nname: architect\n---\n".write(to: directories[0].appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try "---\nname: ignored\n---\n".write(to: directories[0].appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        try "---\nname: local-helper\n---\n".write(to: directories[1].appendingPathComponent("helper.md"), atomically: true, encoding: .utf8)

        #expect(ClaudeAgentDefinitions.names(in: directories) == ["architect", "local-helper"])
    }

    @Test func missingDirectoriesGiveNoNames() {
        let missing = URL(fileURLWithPath: "/nonexistent-root/\(UUID().uuidString)")
        #expect(ClaudeAgentDefinitions.names(in: ClaudeAgentDefinitions.directories(cwd: missing, home: missing)).isEmpty)
    }
}
