import Foundation
import Observation

// Set when a task whose Pi process is running/starting is moved out of In Progress; the
// confirmation dialog is presented once from BoardView.
struct PendingMoveConfirmation: Equatable {
    let taskID: UUID
    let targetStatus: TaskStatus
    let targetIndex: Int
}

@MainActor
@Observable
final class BoardModel {
    struct PendingMigration: Equatable, Sendable, Identifiable {
        let taskID: UUID
        let target: AgentKind
        var id: UUID { taskID }
    }

    var projects: [Project]
    var tasks: [BoardTask]
    var selectedProjectID: UUID? {
        didSet {
            guard selectedProjectID != oldValue else { return }
            closeTerminalIfOutsideSelectedProject()
            persistSelectedProjectID()
        }
    }
    var selectedTaskID: UUID?
    // The task shown in the task details sheet; nil while the sheet is closed.
    var taskDetailID: UUID? {
        didSet {
            guard taskDetailID != oldValue else { return }
            if let taskDetailID {
                Diagnostics.ui.notice("task details present task=\(taskDetailID.uuidString, privacy: .public)")
            } else {
                Diagnostics.ui.notice("task details dismiss")
            }
        }
    }
    // Run by the sheet's onDismiss so a follow-up sheet or dialog never stacks on the task details sheet.
    // Only needed between the migration write and a failed launch, so it never outlives the session.
    @ObservationIgnored private var interfaceBeforeMigration: [BoardTask.ID: SessionInterface] = [:]
    @ObservationIgnored private var afterTaskDetailDismiss: (@MainActor () -> Void)?
    var isCommandPalettePresented = false {
        didSet {
            guard isCommandPalettePresented != oldValue else { return }
            Diagnostics.ui.notice("command palette \(self.isCommandPalettePresented ? "presented" : "dismissed", privacy: .public)")
            // A pick whose onDismiss never ran must not fire when this palette closes.
            if isCommandPalettePresented { afterCommandPaletteDismiss = nil }
        }
    }
    // Run by the palette's onDismiss, the same way as afterTaskDetailDismiss.
    @ObservationIgnored private var afterCommandPaletteDismiss: (@MainActor () -> Void)?
    // Lifted out of BoardView so a recorded shortcut can open the sheet.
    var isNewTaskSheetPresented = false
    // Set by New Session while its sheet is still up; the sheet's onDismiss moves it into pendingPreparationTaskID.
    private(set) var taskToPrepareAfterNewTask: UUID?
    // The terminal screen's Changes side panel. Kept here so the
    // window toolbar can toggle it without reaching into the terminal view.
    var isChangesPanelPresented = false {
        didSet {
            guard isChangesPanelPresented != oldValue else { return }
            Diagnostics.ui.notice("changes panel \(self.isChangesPanelPresented ? "presented" : "dismissed", privacy: .public)")
        }
    }
    var isTerminalDrawerPresented = false {
        didSet {
            guard isTerminalDrawerPresented != oldValue else { return }
            Diagnostics.ui.notice("terminal drawer \(self.isTerminalDrawerPresented ? "presented" : "dismissed", privacy: .public)")
        }
    }
    var taskPendingDeletion: BoardTask?
    var taskPendingStop: BoardTask?
    var projectPendingDeletion: Project?
    var doneTasksPendingClear: Project?
    // Set after a Backlog -> In Progress move; consumed by TaskPreparationView.
    var pendingPreparationTaskID: UUID? {
        didSet {
            guard pendingPreparationTaskID != oldValue else { return }
            if let pendingPreparationTaskID {
                Diagnostics.ui.notice("preparation sheet present task=\(pendingPreparationTaskID.uuidString, privacy: .public)")
            } else {
                Diagnostics.ui.notice("preparation sheet dismiss")
            }
        }
    }
    // Set from the card menu or the task details sheet; consumed by SessionMigrationView.
    var pendingMigration: PendingMigration? {
        didSet {
            guard pendingMigration != oldValue else { return }
            if let pendingMigration {
                Diagnostics.ui.notice("migration sheet present task=\(pendingMigration.taskID.uuidString, privacy: .public) target=\(pendingMigration.target.rawValue, privacy: .public)")
            } else {
                Diagnostics.ui.notice("migration sheet dismiss")
            }
        }
    }
    // Set by TaskPreparationView on success, before dismiss; moved into openTerminalTaskID
    // by the sheet's onDismiss so the detail swap happens after the sheet is gone.
    var terminalToOpenAfterPreparation: UUID?
    // Set when the terminal workspace should replace the board in the detail column.
    var openTerminalTaskID: UUID? {
        didSet {
            guard openTerminalTaskID != oldValue, openTerminalTaskID == nil else { return }
            // The Changes panel belongs to the terminal screen, so it must not outlive it.
            isChangesPanelPresented = false
        }
    }
    var pendingMoveConfirmation: PendingMoveConfirmation?
    // Projects whose session rows the user folded away in the sidebar; expanded is the default.
    private(set) var collapsedProjectIDs: Set<UUID> = []
    // Set when a task with a worktree is moved to Done; BoardView shows a banner until dismissed.
    var worktreeReminderTaskID: UUID?
    // Non-blocking banner for a failed write or a load notice.
    var lastError: String?

    private var pendingCloseTaskID: UUID?
    private let projectRepository: ProjectRepository
    private let taskRepository: TaskRepository
    private let settingsRepository: SettingsRepository

    init(database: Database) {
        let projectRepository = ProjectRepository(database: database)
        let taskRepository = TaskRepository(database: database)
        let settingsRepository = SettingsRepository(database: database)
        self.projectRepository = projectRepository
        self.taskRepository = taskRepository
        self.settingsRepository = settingsRepository

        let loadedProjects = (try? projectRepository.fetchAll()) ?? []
        var loadedTasks: [BoardTask] = []
        for project in loadedProjects {
            loadedTasks.append(contentsOf: (try? taskRepository.fetchAll(projectID: project.id)) ?? [])
        }
        projects = loadedProjects
        tasks = loadedTasks

        let hiddenCount = (try? taskRepository.unsupportedAgentTaskCount()) ?? 0

        if let savedIDString = settingsRepository.get(.lastOpenedProjectID),
           let savedID = UUID(uuidString: savedIDString),
           loadedProjects.contains(where: { $0.id == savedID }) {
            selectedProjectID = savedID
        } else {
            selectedProjectID = loadedProjects.first?.id
        }

        if hiddenCount > 0 {
            lastError = Self.unsupportedAgentTasksMessage(count: hiddenCount)
        }
        collapsedProjectIDs = Self.decodeProjectIDs(settingsRepository.get(.collapsedSidebarProjects))
    }

    func toggleSidebarExpansion(for projectID: UUID) {
        if collapsedProjectIDs.contains(projectID) {
            collapsedProjectIDs.remove(projectID)
        } else {
            collapsedProjectIDs.insert(projectID)
        }
        do {
            let data = try JSONEncoder().encode(collapsedProjectIDs.map(\.uuidString).sorted())
            try settingsRepository.set(.collapsedSidebarProjects, value: String(decoding: data, as: UTF8.self))
        } catch {
            lastError = "Could not save the sidebar state: \(error)"
        }
    }

    /// A click that brings a project's board on screen opens its sessions but never folds them.
    func expandSidebar(for projectID: UUID) {
        guard collapsedProjectIDs.contains(projectID) else { return }
        toggleSidebarExpansion(for: projectID)
    }

    func isBoardShown(for projectID: UUID) -> Bool {
        selectedProjectID == projectID && openTerminalTaskID == nil
    }

    func reorderProjects(_ orderedIDs: [UUID]) {
        let byID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        let reordered = orderedIDs.compactMap { byID[$0] }
        guard reordered.count == projects.count else { return }
        do {
            try projectRepository.updatePositions(orderedIDs)
            projects = reordered
        } catch {
            lastError = "Could not save the project order: \(error)"
        }
    }

    private static func decodeProjectIDs(_ json: String?) -> Set<UUID> {
        guard let data = json?.data(using: .utf8),
              let strings = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(strings.compactMap(UUID.init(uuidString:)))
    }

    /// A sidebar session row: its project becomes the selected one and its terminal opens.
    func openSessionFromSidebar(taskID: UUID) {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        selectedProjectID = task.projectId
        selectedTaskID = taskID
        openTerminal(for: taskID)
    }

    /// Task details from the sidebar go through the board, which hosts the dialogs its actions open.
    func openTaskDetailsOnBoard(taskID: UUID) {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        selectedProjectID = task.projectId
        selectedTaskID = taskID
        showBoard(for: task.projectId)
        // Queued behind showBoard's deferred close so the board is in place before the sheet is up.
        Task { @MainActor in
            self.taskDetailID = taskID
        }
    }

    func hiddenTaskCount(projectID: UUID) -> Int {
        (try? taskRepository.unsupportedAgentTaskCount(projectID: projectID)) ?? 0
    }

    static func projectHasHiddenTasksMessage(count: Int) -> String {
        let subject = count == 1 ? "1 task" : "\(count) tasks"
        return "This project has \(subject) from a newer PiBoard version. Update PiBoard before deleting the project."
    }

    static func unsupportedAgentTasksMessage(count: Int) -> String {
        let subject = count == 1 ? "1 task uses" : "\(count) tasks use"
        return "\(subject) an agent this PiBoard version does not support. Such tasks stay hidden and unchanged until PiBoard is updated."
    }

    /// The selected card, if it belongs to the board on screen; the selection survives a project switch.
    var selectedBoardTaskID: UUID? {
        guard let selectedTaskID,
              tasks.contains(where: { $0.id == selectedTaskID && $0.projectId == selectedProjectID }) else { return nil }
        return selectedTaskID
    }

    func closeTaskDetail(then action: @escaping @MainActor () -> Void) {
        afterTaskDetailDismiss = action
        taskDetailID = nil
    }

    func runAfterTaskDetailDismiss() {
        let action = afterTaskDetailDismiss
        afterTaskDetailDismiss = nil
        action?()
    }

    var hasPendingPaletteAction: Bool {
        afterCommandPaletteDismiss != nil
    }

    func closeCommandPalette(then action: @escaping @MainActor () -> Void) {
        afterCommandPaletteDismiss = action
        isCommandPalettePresented = false
    }

    func runAfterCommandPaletteDismiss() {
        let action = afterCommandPaletteDismiss
        afterCommandPaletteDismiss = nil
        action?()
    }

    // Dismisses the task details sheet before the detail column swaps to the terminal so the
    // terminal never appears behind it.
    func openTerminal(for taskID: UUID) {
        Diagnostics.ui.notice("openTerminal task=\(taskID.uuidString, privacy: .public) taskDetailsWerePresented=\(self.taskDetailID != nil, privacy: .public)")
        taskDetailID = nil
        // Deferred so the triggering click finishes before the board leaves the hierarchy;
        // removing it mid-event can leave the hosting view tracking a gesture that never ends.
        Task { @MainActor in
            self.openTerminalTaskID = taskID
        }
    }

    // Only the detail swap is undone; the task's PTY process keeps running.
    private func closeTerminalIfOutsideSelectedProject() {
        guard let openTerminalTaskID,
              let task = tasks.first(where: { $0.id == openTerminalTaskID }),
              task.projectId != selectedProjectID else { return }
        closeTerminal(taskID: openTerminalTaskID, reason: "projectChanged")
    }

    /// Sidebar click on the project that is already selected: the list fires no selection
    /// change, so the terminal is closed here to land on the board like any other project click.
    func showBoard(for projectID: UUID) {
        guard projectID == selectedProjectID, let openTerminalTaskID else { return }
        closeTerminal(taskID: openTerminalTaskID, reason: "projectReselected")
    }

    // Both callers run inside the sidebar's selection change, i.e. while the list is still
    // tracking the click, so the swap is deferred like in `openTerminal`. The guard keeps a
    // close that was queued before an `openTerminal` for another task from undoing it.
    // A close already queued for the same task is not logged or queued again.
    private func closeTerminal(taskID: UUID, reason: String) {
        guard pendingCloseTaskID != taskID else { return }
        pendingCloseTaskID = taskID
        Diagnostics.ui.notice("closeTerminal task=\(taskID.uuidString, privacy: .public) reason=\(reason, privacy: .public)")
        Task { @MainActor in
            self.pendingCloseTaskID = nil
            guard self.openTerminalTaskID == taskID else { return }
            self.openTerminalTaskID = nil
            self.terminalToOpenAfterPreparation = nil
        }
    }

    func tasks(for project: UUID, status: TaskStatus) -> [BoardTask] {
        tasks
            .filter { $0.projectId == project && $0.status == status }
            .sorted { $0.position < $1.position }
    }

    @discardableResult
    func addTask(title: String, prompt: String, to project: UUID, agent: AgentKind) -> BoardTask.ID? {
        let position = (tasks(for: project, status: .backlog).map(\.position).max()).map { $0 + 1 } ?? 0
        let now = Date()
        let task = BoardTask(
            id: UUID(),
            projectId: project,
            agent: agent,
            title: title,
            prompt: prompt,
            status: .backlog,
            position: position,
            sessionID: nil,
            runContext: nil,
            worktreePath: nil,
            worktreeBranch: nil,
            createdAt: now,
            updatedAt: now
        )
        do {
            try taskRepository.insert(task)
            tasks.append(task)
            return task.id
        } catch {
            lastError = "Could not save the new task: \(error)"
            return nil
        }
    }

    /// New Session: the task lands in In Progress and its preparation sheet opens once the new-task sheet is gone.
    func addTaskToPrepare(title: String, prompt: String, to project: UUID, agent: AgentKind) {
        guard let taskID = addTask(title: title, prompt: prompt, to: project, agent: agent) else { return }
        let end = tasks(for: project, status: .inProgress).count
        guard move(taskID: taskID, to: .inProgress, at: end, opensPreparation: false) else { return }
        taskToPrepareAfterNewTask = taskID
    }

    /// A sheet chained after the New Session sheet counts as presented, so nothing stacks on it while it dismisses.
    var isOtherModalPresented: Bool {
        pendingPreparationTaskID != nil || taskToPrepareAfterNewTask != nil || pendingMigration != nil
            || isCommandPalettePresented || hasPendingPaletteAction || isNewTaskSheetPresented
            || taskPendingDeletion != nil || taskPendingStop != nil || pendingMoveConfirmation != nil
            || doneTasksPendingClear != nil || projectPendingDeletion != nil
    }

    func runAfterNewTaskDismiss() {
        guard let taskID = taskToPrepareAfterNewTask else { return }
        taskToPrepareAfterNewTask = nil
        pendingPreparationTaskID = taskID
    }

    /// Backlog moves to the end of In Progress and opens preparation, In Progress opens preparation, Done opens task details.
    func prepareSession(taskID: BoardTask.ID) {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        switch task.status {
        case .backlog:
            let end = tasks(for: task.projectId, status: .inProgress).count
            move(taskID: taskID, to: .inProgress, at: end)
        case .inProgress:
            pendingPreparationTaskID = taskID
        case .done:
            taskDetailID = taskID
        }
    }

    /// A copy goes to the end of Backlog with the title and prompt only; session, run context
    /// and worktree belong to the original.
    @discardableResult
    func duplicateTask(_ taskID: BoardTask.ID) -> BoardTask.ID? {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return nil }
        let countBefore = tasks.count
        addTask(title: task.title, prompt: task.prompt, to: task.projectId, agent: task.agent)
        guard tasks.count > countBefore, let copy = tasks.last else { return nil }
        selectedTaskID = copy.id
        return copy.id
    }

    func addProject(name: String, path: URL, defaultAgent: AgentKind = .default) {
        let now = Date()
        let project = Project(id: UUID(), name: name, path: ProjectPathService.canonicalize(path), defaultAgent: defaultAgent, createdAt: now, updatedAt: now)
        do {
            try projectRepository.insert(project)
            projects.append(project)
            selectedProjectID = project.id
        } catch {
            lastError = "Could not save the new project: \(error)"
        }
    }

    @discardableResult
    func move(taskID: BoardTask.ID, to status: TaskStatus, at index: Int, opensPreparation: Bool = true) -> Bool {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return false }
        let wasBacklog = task.status == .backlog

        let snapshot = tasks
        var reordered = TaskOrdering.reorder(tasks: tasks, taskID: taskID, to: status, at: index)
        if let movedIndex = reordered.firstIndex(where: { $0.id == taskID }) {
            reordered[movedIndex].updatedAt = Date()
        }
        tasks = reordered

        do {
            try taskRepository.applyOrdering(reordered, movedTaskID: taskID)
        } catch {
            tasks = snapshot
            lastError = "Could not save the task move: \(error)"
            return false
        }

        if wasBacklog && status == .inProgress && opensPreparation {
            pendingPreparationTaskID = taskID
        }
        // A worktree outlives Done on purpose; the board tells the user once so it is not forgotten.
        if status == .done, task.runContext == .worktree, task.worktreePath != nil {
            worktreeReminderTaskID = taskID
        }
        return true
    }

    func deleteTask(_ taskID: BoardTask.ID) {
        do {
            try taskRepository.delete(id: taskID)
            tasks.removeAll { $0.id == taskID }
            if selectedTaskID == taskID {
                selectedTaskID = nil
            }
            if worktreeReminderTaskID == taskID {
                worktreeReminderTaskID = nil
            }
        } catch {
            lastError = "Could not delete the task: \(error)"
        }
    }

    /// Moves immediately unless the task is running/starting and being moved out of In
    /// Progress, in which case the move is deferred until the caller confirms it.
    func requestMove(taskID: BoardTask.ID, to status: TaskStatus, at index: Int, isRunning: (UUID) -> Bool) {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        if task.status == .inProgress, status != .inProgress, isRunning(taskID) {
            pendingMoveConfirmation = PendingMoveConfirmation(taskID: taskID, targetStatus: status, targetIndex: index)
            return
        }
        move(taskID: taskID, to: status, at: index)
    }

    func confirmPendingMove() {
        guard let pending = pendingMoveConfirmation else { return }
        pendingMoveConfirmation = nil
        move(taskID: pending.taskID, to: pending.targetStatus, at: pending.targetIndex)
    }

    func cancelPendingMove() {
        pendingMoveConfirmation = nil
    }

    /// Stop semantics shared by the card and the shortcut: an idle agent stops at once, a
    /// working one asks first through `taskPendingStop`.
    func requestStop(taskID: BoardTask.ID, agentActivity: AgentActivity?, stop: (UUID) -> Void) {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        if agentActivity == .idle {
            stop(taskID)
        } else {
            taskPendingStop = task
        }
    }

    func setSessionID(_ sessionID: String?, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.sessionID = sessionID
        }
    }

    /// Hands the task to another agent. The old pair is kept so task details can show it and the deletion plan can remove it.
    func migrateTask(_ taskID: BoardTask.ID, to agent: AgentKind, newSessionID: String) {
        updateTask(taskID) { task in
            // The launch goes through the terminal path, so the task must open there.
            interfaceBeforeMigration[task.id] = task.interface
            task.interface = .terminal
            task.previousAgent = task.agent
            task.previousSessionID = task.sessionID
            task.agent = agent
            task.sessionID = newSessionID
        }
    }

    /// Hands a task outside In Progress to another agent without a session; the handoff becomes the prompt
    /// the preparation sheet starts with. It already carries the original prompt, so nothing is lost.
    func stageMigration(_ taskID: BoardTask.ID, to agent: AgentKind, handoff: String) {
        updateTask(taskID) { task in
            task.previousAgent = task.agent
            task.previousSessionID = task.sessionID
            task.agent = agent
            task.sessionID = nil
            task.prompt = handoff
        }
    }

    /// Rolls back a migration whose launch failed; the source session was never touched.
    func undoMigration(_ taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            guard let previousAgent = task.previousAgent, let previousSessionID = task.previousSessionID else { return }
            task.agent = previousAgent
            task.sessionID = previousSessionID
            if let interface = interfaceBeforeMigration.removeValue(forKey: task.id) {
                task.interface = interface
            }
            task.previousAgent = nil
            task.previousSessionID = nil
        }
    }

    func setRunContext(_ runContext: RunContext, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.runContext = runContext
        }
    }

    func setInterface(_ interface: SessionInterface, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.interface = interface
        }
    }

    func setProjectTrustsPiResources(_ trusts: Bool, for projectID: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        var updated = projects[index]
        updated.trustsPiResources = trusts
        updated.updatedAt = Date()
        do {
            try projectRepository.update(updated)
            projects[index] = updated
        } catch {
            lastError = "Could not save the project: \(error)"
        }
    }

    func setAgent(_ agent: AgentKind, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.agent = agent
        }
    }

    func setWorktree(path: URL, branch: String, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.worktreePath = path
            task.worktreeBranch = branch
        }
    }

    func clearWorktree(for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.worktreePath = nil
            task.worktreeBranch = nil
            task.runContext = nil
        }
    }

    /// Clears the worktree fields after the worktree is gone. A task with a Pi session keeps
    /// `.worktree` so the missing-worktree recovery flow explains why it cannot resume.
    func detachWorktree(for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.worktreePath = nil
            task.worktreeBranch = nil
            if task.sessionID == nil {
                task.runContext = nil
            }
        }
    }

    func updatePrompt(_ prompt: String, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.prompt = prompt
        }
    }

    func updateTitle(_ title: String, for taskID: BoardTask.ID) {
        updateTask(taskID) { task in
            task.title = title
        }
    }

    func updateProject(id: UUID, name: String, path: URL) {
        guard let project = projects.first(where: { $0.id == id }) else { return }
        updateProject(id: id, name: name, path: path, defaultAgent: project.defaultAgent)
    }

    func updateProject(id: UUID, name: String, path: URL, defaultAgent: AgentKind) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        var updated = projects[index]
        updated.name = name
        updated.path = ProjectPathService.canonicalize(path)
        updated.defaultAgent = defaultAgent
        updated.updatedAt = Date()
        do {
            try projectRepository.update(updated)
            projects[index] = updated
        } catch {
            lastError = "Could not save the project: \(error)"
        }
    }

    func tasks(for projectID: UUID) -> [BoardTask] {
        tasks.filter { $0.projectId == projectID }
    }

    func exportDocument(projectID: UUID) -> ProjectExportDocument? {
        guard let project = projects.first(where: { $0.id == projectID }) else { return nil }
        return ProjectExporter.document(project: project, tasks: tasks(for: projectID))
    }

    /// Always creates a new project; names are not unique, so a collision keeps the name.
    /// A missing folder is kept as-is so the missing-path banner can offer Locate Folder.
    @discardableResult
    func importProject(from document: ProjectExportDocument) throws -> Project {
        let expanded = try ProjectExporter.expandedPath(document.project.path)
        let path = ProjectPathService.exists(expanded) ? ProjectPathService.canonicalize(expanded) : expanded
        let now = Date()
        let project = Project(
            id: UUID(),
            name: document.project.name.trimmingCharacters(in: .whitespacesAndNewlines),
            path: path,
            defaultAgent: document.project.defaultAgent,
            createdAt: now,
            updatedAt: now
        )

        var nextPosition: [TaskStatus: Int] = [:]
        let importedTasks = document.tasks.map { payload in
            let position = nextPosition[payload.status, default: 0]
            nextPosition[payload.status] = position + 1
            return BoardTask(
                id: UUID(),
                projectId: project.id,
                agent: payload.agent,
                title: payload.title,
                prompt: payload.prompt,
                status: payload.status,
                position: position,
                sessionID: nil,
                runContext: nil,
                worktreePath: nil,
                worktreeBranch: nil,
                createdAt: now,
                updatedAt: now
            )
        }

        try projectRepository.insert(project, tasks: importedTasks)
        projects.append(project)
        tasks.append(contentsOf: importedTasks)
        selectedProjectID = project.id
        return project
    }

    func deleteProject(id: UUID) {
        do {
            try projectRepository.delete(id: id)
        } catch {
            lastError = "Could not delete the project: \(error)"
            return
        }
        let taskIDsToDelete = tasks.filter { $0.projectId == id }.map(\.id)
        tasks.removeAll { $0.projectId == id }
        if selectedTaskID.map(taskIDsToDelete.contains) == true {
            selectedTaskID = nil
        }
        if worktreeReminderTaskID.map(taskIDsToDelete.contains) == true {
            worktreeReminderTaskID = nil
        }
        projects.removeAll { $0.id == id }
        if selectedProjectID == id {
            selectedProjectID = projects.first?.id
        }
    }

    private func updateTask(_ taskID: BoardTask.ID, mutate: (inout BoardTask) -> Void) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        var updated = tasks[index]
        mutate(&updated)
        updated.updatedAt = Date()
        do {
            try taskRepository.update(updated)
            tasks[index] = updated
        } catch {
            lastError = "Could not save the task: \(error)"
        }
    }

    private func persistSelectedProjectID() {
        guard let selectedProjectID else { return }
        do {
            try settingsRepository.set(.lastOpenedProjectID, value: selectedProjectID.uuidString.uppercased())
        } catch {
            lastError = "Could not save the selected project: \(error)"
        }
    }
}
