import Foundation
import Observation

let defaultPlanFirstSuffix = "Önce sadece bir plan çıkar. Ben onayladıktan sonra koda başlayacağız."

@MainActor
@Observable
final class AppPreferences {
    private let settingsRepository: SettingsRepository

    var planFirstSuffix: String {
        didSet {
            guard planFirstSuffix != oldValue else { return }
            try? settingsRepository.set(.planFirstSuffix, value: planFirstSuffix)
        }
    }

    var planFirstEnabled: Bool {
        didSet {
            guard planFirstEnabled != oldValue else { return }
            try? settingsRepository.setBool(.planFirstEnabled, value: planFirstEnabled)
        }
    }

    var defaultSessionInterface: SessionInterface {
        didSet {
            guard defaultSessionInterface != oldValue else { return }
            try? settingsRepository.set(.defaultSessionInterface, value: defaultSessionInterface.rawValue)
        }
    }

    var projectLayout: ProjectLayout {
        didSet {
            guard projectLayout != oldValue else { return }
            try? settingsRepository.set(.projectLayout, value: projectLayout.rawValue)
        }
    }

    var chatEnabled: Bool {
        didSet {
            guard chatEnabled != oldValue else { return }
            try? settingsRepository.setBool(.chatEnabled, value: chatEnabled)
        }
    }

    var chatThinkingDisplay: ChatThinkingDisplay {
        didSet {
            guard chatThinkingDisplay != oldValue else { return }
            try? settingsRepository.set(.chatThinkingDisplay, value: chatThinkingDisplay.rawValue)
        }
    }

    var chatShowsToolDetails: Bool {
        didSet {
            guard chatShowsToolDetails != oldValue else { return }
            try? settingsRepository.setBool(.chatShowsToolDetails, value: chatShowsToolDetails)
        }
    }

    var terminalFontName: String {
        didSet {
            guard terminalFontName != oldValue else { return }
            try? settingsRepository.set(.terminalFontName, value: terminalFontName)
        }
    }

    var terminalFontSize: Double {
        didSet {
            // Re-assigning the clamped value re-enters didSet once with an in-range value.
            let clamped = terminalFontSize.clamped(to: TerminalFontChoice.sizeRange)
            guard clamped == terminalFontSize else {
                terminalFontSize = clamped
                return
            }
            guard terminalFontSize != oldValue else { return }
            try? settingsRepository.setDouble(.terminalFontSize, value: terminalFontSize)
        }
    }

    var terminalLineHeightMultiplier: Double {
        didSet {
            let clamped = terminalLineHeightMultiplier.clamped(to: TerminalLineHeight.range)
            guard clamped == terminalLineHeightMultiplier else {
                terminalLineHeightMultiplier = clamped
                return
            }
            guard terminalLineHeightMultiplier != oldValue else { return }
            try? settingsRepository.setDouble(.terminalLineHeightMultiplier, value: terminalLineHeightMultiplier)
        }
    }

    var terminalCursorStyle: TerminalCursorStyleChoice {
        didSet {
            guard terminalCursorStyle != oldValue else { return }
            try? settingsRepository.set(.terminalCursorStyle, value: terminalCursorStyle.rawValue)
        }
    }

    var terminalScrollbackLines: Int {
        didSet {
            guard terminalScrollbackLines != oldValue else { return }
            try? settingsRepository.setInt(.terminalScrollbackLines, value: terminalScrollbackLines)
        }
    }

    var terminalOptionAsMeta: Bool {
        didSet {
            guard terminalOptionAsMeta != oldValue else { return }
            try? settingsRepository.setBool(.terminalOptionAsMeta, value: terminalOptionAsMeta)
        }
    }

    var terminalSelectsWithoutShift: Bool {
        didSet {
            guard terminalSelectsWithoutShift != oldValue else { return }
            try? settingsRepository.setBool(.terminalSelectsWithoutShift, value: terminalSelectsWithoutShift)
        }
    }

    var terminalCopyOnSelect: Bool {
        didSet {
            guard terminalCopyOnSelect != oldValue else { return }
            try? settingsRepository.setBool(.terminalCopyOnSelect, value: terminalCopyOnSelect)
        }
    }

    var terminalShowsLastPrompt: Bool {
        didSet {
            guard terminalShowsLastPrompt != oldValue else { return }
            try? settingsRepository.setBool(.terminalShowsLastPrompt, value: terminalShowsLastPrompt)
        }
    }

    var terminalMacEditingKeys: Bool {
        didSet {
            guard terminalMacEditingKeys != oldValue else { return }
            try? settingsRepository.setBool(.terminalMacEditingKeys, value: terminalMacEditingKeys)
        }
    }

    var changesPanelWidth: Double {
        didSet {
            let clamped = changesPanelWidth.clamped(to: ChangesPanelWidth.minimum...ChangesPanelWidth.maximum)
            guard clamped == changesPanelWidth else {
                changesPanelWidth = clamped
                return
            }
            guard changesPanelWidth != oldValue else { return }
            try? settingsRepository.setDouble(.changesPanelWidth, value: changesPanelWidth)
        }
    }

    var terminalDrawerHeight: Double {
        didSet {
            let clamped = terminalDrawerHeight.clamped(to: TerminalDrawerHeight.minimum...TerminalDrawerHeight.maximum)
            guard clamped == terminalDrawerHeight else {
                terminalDrawerHeight = clamped
                return
            }
            guard terminalDrawerHeight != oldValue else { return }
            try? settingsRepository.setDouble(.terminalDrawerHeight, value: terminalDrawerHeight)
        }
    }

    var preferredEditor: ExternalApp {
        didSet {
            guard preferredEditor != oldValue else { return }
            try? settingsRepository.set(.preferredEditor, value: preferredEditor.rawValue)
        }
    }

    var preferredTerminal: ExternalApp {
        didSet {
            guard preferredTerminal != oldValue else { return }
            try? settingsRepository.set(.preferredTerminal, value: preferredTerminal.rawValue)
        }
    }

    var keyboardShortcuts: [ShortcutAction: KeyboardShortcut] {
        didSet {
            guard keyboardShortcuts != oldValue else { return }
            // Keyed by raw value: a dictionary with enum keys would encode as a flat array.
            let stored = Dictionary(uniqueKeysWithValues: keyboardShortcuts.map { ($0.key.rawValue, $0.value) })
            guard let data = try? JSONEncoder().encode(stored), let json = String(data: data, encoding: .utf8) else { return }
            try? settingsRepository.set(.keyboardShortcuts, value: json)
        }
    }

    var promptTemplates: [PromptTemplate] {
        didSet {
            guard promptTemplates != oldValue else { return }
            guard let data = try? JSONEncoder().encode(promptTemplates), let json = String(data: data, encoding: .utf8) else { return }
            try? settingsRepository.set(.promptTemplates, value: json)
        }
    }

    var commitMessageModel: String {
        didSet {
            guard commitMessageModel != oldValue else { return }
            try? settingsRepository.set(.commitMessageModel, value: commitMessageModel)
        }
    }

    var commitMessageAgent: AgentKind {
        didSet {
            guard commitMessageAgent != oldValue else { return }
            try? settingsRepository.set(.commitMessageAgent, value: commitMessageAgent.rawValue)
        }
    }

    var claudeCommitMessageModel: String {
        didSet {
            guard claudeCommitMessageModel != oldValue else { return }
            try? settingsRepository.set(.claudeCommitMessageModel, value: claudeCommitMessageModel)
        }
    }

    /// Agent name passed as `--agent` to new interactive Claude Code sessions, as typed in Settings.
    var claudeDefaultAgent: String {
        didSet {
            guard claudeDefaultAgent != oldValue else { return }
            try? settingsRepository.set(.claudeDefaultAgent, value: claudeDefaultAgent)
        }
    }

    /// One path per line, as typed in Settings.
    var headlessExtensionPaths: String {
        didSet {
            guard headlessExtensionPaths != oldValue else { return }
            try? settingsRepository.set(.headlessExtensionPaths, value: headlessExtensionPaths)
        }
    }

    /// Set by Don't Show Again on the board's showTerminalProgress banner.
    var terminalProgressHintDismissed: Bool {
        didSet {
            guard terminalProgressHintDismissed != oldValue else { return }
            try? settingsRepository.setBool(.terminalProgressHintDismissed, value: terminalProgressHintDismissed)
        }
    }

    /// Agents offered in the pickers. Never empty: a change that would empty it is undone.
    var enabledAgents: Set<AgentKind> {
        didSet {
            guard !enabledAgents.isEmpty else {
                enabledAgents = oldValue
                return
            }
            guard enabledAgents != oldValue else { return }
            // A disabled agent is no longer offered in Settings, so the stored choice must not keep driving commit messages.
            if !enabledAgents.contains(commitMessageAgent) {
                commitMessageAgent = defaultAgent
            }
            let raw = enabledAgents.map(\.rawValue).sorted()
            guard let data = try? JSONEncoder().encode(raw), let json = String(data: data, encoding: .utf8) else { return }
            try? settingsRepository.set(.enabledAgents, value: json)
        }
    }

    /// User-chosen executable per user-installed agent; a missing entry means auto-detect. Pi itself is managed by PiBoard and has no entry.
    private(set) var agentExecutablePaths: [AgentKind: String] {
        didSet {
            guard agentExecutablePaths != oldValue else { return }
            let raw = Dictionary(uniqueKeysWithValues: agentExecutablePaths.map { ($0.key.rawValue, $0.value) })
            guard let data = try? JSONEncoder().encode(raw), let json = String(data: data, encoding: .utf8) else { return }
            try? settingsRepository.set(.agentExecutablePaths, value: json)
        }
    }

    func executablePath(for kind: AgentKind) -> String? {
        agentExecutablePaths[kind]
    }

    func setExecutablePath(_ path: String, for kind: AgentKind) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        agentExecutablePaths[kind] = trimmed.isEmpty ? nil : trimmed
    }

    var agentChoices: [AgentKind] {
        AgentKind.allCases.filter { enabledAgents.contains($0) }
    }

    /// The agent a new project or picker starts with: the first enabled one in declaration order.
    var defaultAgent: AgentKind {
        agentChoices.first ?? AgentKind.default
    }

    /// The agent a new task in the project starts with: the project's default while enabled, else the first enabled agent.
    func newTaskAgent(for project: Project) -> AgentKind {
        TaskAgentResolver.agent(for: project, enabled: agentChoices, fallback: defaultAgent)
    }

    var claudeHeadlessModel: String? {
        let model = claudeCommitMessageModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? nil : model
    }

    var claudeLaunchAgent: String? {
        let name = claudeDefaultAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    var headlessOptions: PiHeadlessOptions {
        let model = commitMessageModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let extensions = headlessExtensionPaths
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { ($0 as NSString).expandingTildeInPath }
        return PiHeadlessOptions(model: model.isEmpty ? nil : model, extensions: extensions)
    }

    func shortcut(for action: ShortcutAction) -> KeyboardShortcut? {
        keyboardShortcuts[action]
    }

    func setShortcut(_ shortcut: KeyboardShortcut?, for action: ShortcutAction) {
        keyboardShortcuts[action] = shortcut
    }

    static let defaultEditor = ExternalApp.vsCode
    static let defaultTerminal = ExternalApp.terminal

    init(database: Database) {
        let settingsRepository = SettingsRepository(database: database)
        self.settingsRepository = settingsRepository
        let storedSuffix = settingsRepository.get(.planFirstSuffix)
        planFirstSuffix = (storedSuffix?.isEmpty == false) ? storedSuffix! : defaultPlanFirstSuffix
        planFirstEnabled = settingsRepository.getBool(.planFirstEnabled) ?? false
        defaultSessionInterface = settingsRepository.get(.defaultSessionInterface)
            .flatMap(SessionInterface.init(rawValue:)) ?? SessionInterface.default
        projectLayout = settingsRepository.get(.projectLayout)
            .flatMap(ProjectLayout.init(rawValue:)) ?? ProjectLayout.default
        chatEnabled = settingsRepository.getBool(.chatEnabled) ?? ChatEnabled.defaultValue
        chatThinkingDisplay = settingsRepository.get(.chatThinkingDisplay)
            .flatMap(ChatThinkingDisplay.init(rawValue:)) ?? ChatThinkingDisplay.default
        chatShowsToolDetails = settingsRepository.getBool(.chatShowsToolDetails) ?? ChatShowsToolDetails.defaultValue
        terminalFontName = settingsRepository.get(.terminalFontName) ?? TerminalFontChoice.systemMonospaced
        terminalFontSize = (settingsRepository.getDouble(.terminalFontSize) ?? TerminalFontChoice.defaultSize)
            .clamped(to: TerminalFontChoice.sizeRange)
        terminalLineHeightMultiplier = (settingsRepository.getDouble(.terminalLineHeightMultiplier) ?? TerminalLineHeight.defaultMultiplier)
            .clamped(to: TerminalLineHeight.range)
        terminalCursorStyle = settingsRepository.get(.terminalCursorStyle)
            .flatMap(TerminalCursorStyleChoice.init(rawValue:)) ?? .default
        let storedScrollback = settingsRepository.getInt(.terminalScrollbackLines)
        terminalScrollbackLines = storedScrollback.flatMap { TerminalScrollback.choices.contains($0) ? $0 : nil }
            ?? TerminalScrollback.defaultLines
        terminalOptionAsMeta = settingsRepository.getBool(.terminalOptionAsMeta) ?? TerminalOptionAsMeta.defaultValue
        terminalSelectsWithoutShift = settingsRepository.getBool(.terminalSelectsWithoutShift)
            ?? TerminalSelectsWithoutShift.defaultValue
        terminalCopyOnSelect = settingsRepository.getBool(.terminalCopyOnSelect) ?? TerminalCopyOnSelect.defaultValue
        terminalMacEditingKeys = settingsRepository.getBool(.terminalMacEditingKeys) ?? TerminalMacEditingKeys.defaultValue
        terminalShowsLastPrompt = settingsRepository.getBool(.terminalShowsLastPrompt) ?? TerminalShowsLastPrompt.defaultValue
        changesPanelWidth = settingsRepository.getDouble(.changesPanelWidth)
            .map { $0.clamped(to: ChangesPanelWidth.minimum...ChangesPanelWidth.maximum) } ?? ChangesPanelWidth.defaultValue
        terminalDrawerHeight = settingsRepository.getDouble(.terminalDrawerHeight)
            .map { $0.clamped(to: TerminalDrawerHeight.minimum...TerminalDrawerHeight.maximum) } ?? TerminalDrawerHeight.defaultValue
        preferredEditor = settingsRepository.get(.preferredEditor).flatMap(ExternalApp.init(rawValue:)) ?? Self.defaultEditor
        preferredTerminal = settingsRepository.get(.preferredTerminal).flatMap(ExternalApp.init(rawValue:)) ?? Self.defaultTerminal
        keyboardShortcuts = Self.decodeShortcuts(settingsRepository.get(.keyboardShortcuts))
        promptTemplates = Self.decodeTemplates(settingsRepository.get(.promptTemplates))
        commitMessageModel = settingsRepository.get(.commitMessageModel) ?? ""
        headlessExtensionPaths = settingsRepository.get(.headlessExtensionPaths) ?? ""
        commitMessageAgent = settingsRepository.get(.commitMessageAgent).flatMap(AgentKind.init(rawValue:)) ?? AgentKind.default
        claudeCommitMessageModel = settingsRepository.get(.claudeCommitMessageModel) ?? ""
        claudeDefaultAgent = settingsRepository.get(.claudeDefaultAgent) ?? ""
        terminalProgressHintDismissed = settingsRepository.getBool(.terminalProgressHintDismissed) ?? false
        enabledAgents = Self.decodeEnabledAgents(settingsRepository.get(.enabledAgents))
        agentExecutablePaths = Self.decodeExecutablePaths(settingsRepository.get(.agentExecutablePaths))
        // The enabled set can change while the app is closed, and observers do not fire during init.
        if !enabledAgents.contains(commitMessageAgent) {
            commitMessageAgent = defaultAgent
        }
    }

    static func decodeExecutablePaths(_ json: String?) -> [AgentKind: String] {
        guard let data = json?.data(using: .utf8),
              let stored = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        // Unknown raw values (an agent removed in a later version) and empty paths are dropped.
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in
            guard !value.isEmpty else { return nil }
            return AgentKind(rawValue: key).map { ($0, value) }
        })
    }

    static func decodeEnabledAgents(_ json: String?) -> Set<AgentKind> {
        let all = Set(AgentKind.allCases)
        guard let data = json?.data(using: .utf8),
              let stored = try? JSONDecoder().decode([String].self, from: data)
        else { return all }
        // Unknown raw values (an agent removed in a later version) are dropped.
        let kinds = Set(stored.compactMap(AgentKind.init(rawValue:)))
        return kinds.isEmpty ? all : kinds
    }

    private static func decodeTemplates(_ json: String?) -> [PromptTemplate] {
        guard let data = json?.data(using: .utf8),
              let templates = try? JSONDecoder().decode([PromptTemplate].self, from: data)
        else { return [] }
        return templates
    }

    private static func decodeShortcuts(_ json: String?) -> [ShortcutAction: KeyboardShortcut] {
        guard let data = json?.data(using: .utf8),
              let stored = try? JSONDecoder().decode([String: KeyboardShortcut].self, from: data)
        else { return [:] }
        // Unknown keys (an action removed in a later version) are dropped.
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in
            ShortcutAction(rawValue: key).map { ($0, value) }
        })
    }
}
