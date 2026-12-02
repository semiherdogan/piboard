import Foundation
import Testing
@testable import PiBoard

@MainActor
struct BoardModelTests {
    private func makeSeededModel() throws -> BoardModel {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        return model
    }

    @Test func unsupportedAgentTaskIsHiddenAndFlaggedOnLoad() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let project = Project(id: UUID(), name: "My App", path: URL(fileURLWithPath: "/tmp/my-app"), defaultAgent: .default, createdAt: Date(), updatedAt: Date())
        try ProjectRepository(database: database).insert(project)
        let task = BoardTask(
            id: UUID(),
            projectId: project.id,
            agent: .default,
            title: "Task",
            prompt: "",
            status: .backlog,
            position: 0,
            sessionID: nil,
            runContext: nil,
            worktreePath: nil,
            worktreeBranch: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
        try TaskRepository(database: database).insert(task)
        try database.perform { connection in
            let statement = try connection.prepare("UPDATE tasks SET agent = ? WHERE id = ?;")
            statement.bind("future-agent", at: 1)
            statement.bind(task.id.uuidString.uppercased(), at: 2)
            try statement.step()
        }

        let model = BoardModel(database: database)

        #expect(model.tasks.isEmpty)
        #expect(model.lastError == BoardModel.unsupportedAgentTasksMessage(count: 1))
    }

    @Test func tasksForStatusReturnsSortedPositions() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }
        let backlog = model.tasks(for: project.id, status: .backlog)
        #expect(backlog == backlog.sorted { $0.position < $1.position })
    }

    @Test func addTaskAppendsAtEndOfBacklog() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }
        let countBefore = model.tasks(for: project.id, status: .backlog).count

        model.addTask(title: "New task", prompt: "Do the thing", to: project.id)

        let backlog = model.tasks(for: project.id, status: .backlog)
        #expect(backlog.count == countBefore + 1)
        #expect(backlog.last?.title == "New task")
        #expect(backlog.last?.position == countBefore)
    }

    @Test func addTaskUsesTheProjectDefaultAgent() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }

        model.addTask(title: "New task", prompt: "", to: project.id)

        #expect(model.tasks(for: project.id, status: .backlog).last?.agent == project.defaultAgent)
    }

    @Test func movingBacklogToInProgressSetsPendingPreparation() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .backlog).first else {
            Issue.record("expected a backlog task in the sample data")
            return
        }

        // Seeding itself moves a couple of tasks to In Progress, so reset the flag the
        // move below is actually asserting on.
        model.pendingPreparationTaskID = nil
        model.move(taskID: task.id, to: .inProgress, at: 0)
        #expect(model.pendingPreparationTaskID == task.id)
    }

    @Test func addTaskToPrepareMovesToInProgressAndOpensPreparationOnlyAfterTheSheetDismisses() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }
        model.pendingPreparationTaskID = nil

        model.addTaskToPrepare(title: "Session", prompt: "Go", to: project.id)

        guard let task = model.tasks.first(where: { $0.title == "Session" }) else {
            Issue.record("expected the new task")
            return
        }
        #expect(task.status == .inProgress)
        #expect(model.taskToPrepareAfterNewTask == task.id)
        #expect(model.pendingPreparationTaskID == nil)

        model.runAfterNewTaskDismiss()
        #expect(model.pendingPreparationTaskID == task.id)
        #expect(model.taskToPrepareAfterNewTask == nil)

        model.pendingPreparationTaskID = nil
        model.runAfterNewTaskDismiss()
        #expect(model.pendingPreparationTaskID == nil)
    }

    @Test func prepareSessionMovesABacklogTaskAndOpensPreparation() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .backlog).first else {
            Issue.record("expected a backlog task in the sample data")
            return
        }
        model.pendingPreparationTaskID = nil

        model.prepareSession(taskID: task.id)

        #expect(model.tasks.first { $0.id == task.id }?.status == .inProgress)
        #expect(model.pendingPreparationTaskID == task.id)
    }

    @Test func prepareSessionOnANonBacklogTaskKeepsItsStatus() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }
        model.pendingPreparationTaskID = nil

        model.prepareSession(taskID: task.id)

        #expect(model.tasks.first { $0.id == task.id }?.status == .inProgress)
        #expect(model.pendingPreparationTaskID == task.id)
    }

    @Test func prepareSessionOnADoneTaskOpensTaskDetailsInstead() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .done).first else {
            Issue.record("expected a done task in the sample data")
            return
        }
        model.pendingPreparationTaskID = nil
        model.taskDetailID = nil

        model.prepareSession(taskID: task.id)

        #expect(model.tasks.first { $0.id == task.id }?.status == .done)
        #expect(model.pendingPreparationTaskID == nil)
        #expect(model.taskDetailID == task.id)
    }

    @Test func prepareSessionAppendsABacklogTaskToTheEndOfInProgress() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .backlog).first else {
            Issue.record("expected a backlog task in the sample data")
            return
        }
        let others = model.tasks(for: project.id, status: .inProgress).map(\.id)

        model.prepareSession(taskID: task.id)

        #expect(model.tasks(for: project.id, status: .inProgress).map(\.id) == others + [task.id])
    }

    @Test func aTaskWaitingForTheNewSessionSheetCountsAsAPendingModal() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }
        model.pendingPreparationTaskID = nil
        #expect(!model.isOtherModalPresented)

        model.addTaskToPrepare(title: "Session", prompt: "Go", to: project.id)
        #expect(model.isOtherModalPresented)

        model.runAfterNewTaskDismiss()
        model.pendingPreparationTaskID = nil
        #expect(!model.isOtherModalPresented)
    }

    @Test func addTaskToPrepareDoesNotChainPreparationWhenTheMoveFails() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let project = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }
        model.pendingPreparationTaskID = nil
        try database.perform { connection in
            let statement = try connection.prepare(
                "CREATE TRIGGER block_task_updates BEFORE UPDATE ON tasks BEGIN SELECT RAISE(ABORT, 'blocked'); END;"
            )
            try statement.step()
        }

        model.addTaskToPrepare(title: "Session", prompt: "Go", to: project.id)

        #expect(model.taskToPrepareAfterNewTask == nil)
        #expect(model.pendingPreparationTaskID == nil)
        #expect(model.tasks.first { $0.title == "Session" }?.status == .backlog)
        #expect(model.lastError != nil)
    }

    @Test func taskDetailsAreNotPresentedByDefault() throws {
        let model = try makeSeededModel()
        #expect(model.taskDetailID == nil)
    }

    @Test func closeTaskDetailRunsTheFollowUpOnlyAfterDismissAndOnce() throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first else {
            Issue.record("expected a task in the sample data")
            return
        }
        model.taskDetailID = task.id
        var runs = 0

        model.closeTaskDetail { runs += 1 }

        #expect(model.taskDetailID == nil)
        #expect(runs == 0)
        model.runAfterTaskDetailDismiss()
        model.runAfterTaskDetailDismiss()
        #expect(runs == 1)
    }

    @Test func closeCommandPaletteRunsTheFollowUpOnlyAfterDismissAndOnce() throws {
        let model = try makeSeededModel()
        model.isCommandPalettePresented = true
        var runs = 0

        model.closeCommandPalette { runs += 1 }

        #expect(model.isCommandPalettePresented == false)
        #expect(model.hasPendingPaletteAction)
        #expect(runs == 0)
        model.runAfterCommandPaletteDismiss()
        model.runAfterCommandPaletteDismiss()
        #expect(runs == 1)
        #expect(model.hasPendingPaletteAction == false)
    }

    @Test func dismissingThePaletteWithoutAPickRunsNothing() throws {
        let model = try makeSeededModel()
        model.isCommandPalettePresented = true

        model.isCommandPalettePresented = false

        #expect(model.hasPendingPaletteAction == false)
        model.runAfterCommandPaletteDismiss()
    }

    @Test func reopeningThePaletteDropsAPickWhoseDismissNeverRan() throws {
        let model = try makeSeededModel()
        model.isCommandPalettePresented = true
        var runs = 0
        model.closeCommandPalette { runs += 1 }

        model.isCommandPalettePresented = true
        model.isCommandPalettePresented = false
        model.runAfterCommandPaletteDismiss()

        #expect(runs == 0)
    }

    @Test func selectedBoardTaskIDIgnoresASelectionFromAnotherProject() throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first,
              let otherProject = model.projects.first(where: { $0.id != task.projectId }) else {
            Issue.record("expected two projects and a task in the sample data")
            return
        }
        model.selectedProjectID = task.projectId
        model.selectedTaskID = task.id
        #expect(model.selectedBoardTaskID == task.id)

        model.selectedProjectID = otherProject.id
        #expect(model.selectedBoardTaskID == nil)
    }

    @Test func commandPaletteIsNotPresentedByDefault() throws {
        let model = try makeSeededModel()
        #expect(model.isCommandPalettePresented == false)
    }

    @Test func openTerminalClosesTaskDetailsAndSetsOpenTerminalTaskID() async throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first else {
            Issue.record("expected a task in the sample data")
            return
        }
        model.selectedTaskID = task.id
        model.taskDetailID = task.id

        model.openTerminal(for: task.id)

        #expect(model.taskDetailID == nil)
        let maxYields = 100
        for _ in 0..<maxYields where model.openTerminalTaskID == nil {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == task.id)
    }

    @Test func selectingAnotherProjectClosesTerminalButReselectingSameProjectKeepsIt() async throws {
        let model = try makeSeededModel()
        guard model.projects.count > 1,
              let task = model.tasks.first,
              let otherProject = model.projects.first(where: { $0.id != task.projectId }) else {
            Issue.record("expected two projects and a task in the sample data")
            return
        }
        model.selectedProjectID = task.projectId
        model.openTerminalTaskID = task.id

        model.selectedProjectID = task.projectId
        #expect(model.openTerminalTaskID == task.id)

        model.terminalToOpenAfterPreparation = task.id
        model.selectedProjectID = otherProject.id
        let maxYields = 100
        for _ in 0..<maxYields where model.openTerminalTaskID != nil {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == nil)
        #expect(model.terminalToOpenAfterPreparation == nil)

        model.openTerminalTaskID = task.id
        model.selectedProjectID = task.projectId
        let settleYields = 10
        for _ in 0..<settleYields {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == task.id)
    }

    @Test func closingTheTerminalHidesTheChangesPanel() throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first else {
            Issue.record("expected a task in the sample data")
            return
        }
        model.openTerminalTaskID = task.id
        model.isChangesPanelPresented = true

        model.openTerminalTaskID = nil

        #expect(model.isChangesPanelPresented == false)
    }

    @Test func showBoardForTheSelectedProjectClosesTheTerminal() async throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first else {
            Issue.record("expected a task in the sample data")
            return
        }
        model.selectedProjectID = task.projectId
        model.openTerminalTaskID = task.id

        model.showBoard(for: task.projectId)
        let maxYields = 100
        for _ in 0..<maxYields where model.openTerminalTaskID != nil {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == nil)
    }

    @Test func showBoardForAnotherProjectDoesNothing() async throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first,
              let otherProject = model.projects.first(where: { $0.id != task.projectId }) else {
            Issue.record("expected two projects and a task in the sample data")
            return
        }
        model.selectedProjectID = task.projectId
        model.openTerminalTaskID = task.id

        model.showBoard(for: otherProject.id)
        let settleYields = 10
        for _ in 0..<settleYields {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == task.id)
    }

    @Test func queuedCloseDoesNotUndoALaterOpenTerminal() async throws {
        let model = try makeSeededModel()
        guard let task = model.tasks.first,
              let otherTask = model.tasks.first(where: { $0.projectId != task.projectId }) else {
            Issue.record("expected tasks in two projects in the sample data")
            return
        }
        model.selectedProjectID = task.projectId
        model.openTerminalTaskID = task.id

        model.showBoard(for: task.projectId)
        model.openTerminal(for: otherTask.id)

        let maxYields = 100
        for _ in 0..<maxYields where model.openTerminalTaskID != otherTask.id {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == otherTask.id)
    }

    @Test func terminalToOpenAfterPreparationDefaultsToNil() throws {
        let model = try makeSeededModel()
        #expect(model.terminalToOpenAfterPreparation == nil)
    }

    @Test func setInterfacePersistsTheTaskInterface() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let task = model.tasks.first else {
            Issue.record("expected a task in the sample data")
            return
        }
        #expect(task.interface == .terminal)

        model.setInterface(.chat, for: task.id)

        #expect(model.tasks.first { $0.id == task.id }?.interface == .chat)
        let reloaded = BoardModel(database: database)
        #expect(reloaded.tasks.first { $0.id == task.id }?.interface == .chat)
    }

    @Test func setProjectTrustsPiResourcesPersistsTheFlag() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let project = model.projects.first else {
            Issue.record("expected a project in the sample data")
            return
        }
        #expect(project.trustsPiResources == false)

        model.setProjectTrustsPiResources(true, for: project.id)

        #expect(model.projects.first { $0.id == project.id }?.trustsPiResources == true)
        let reloaded = BoardModel(database: database)
        #expect(reloaded.projects.first { $0.id == project.id }?.trustsPiResources == true)
    }

    @Test func deleteTaskRemovesItAndClearsSelectionWhenSelected() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .backlog).first else {
            Issue.record("expected a backlog task in the sample data")
            return
        }
        model.selectedTaskID = task.id

        model.deleteTask(task.id)

        #expect(model.tasks.contains { $0.id == task.id } == false)
        #expect(model.selectedTaskID == nil)
    }

    @Test func deleteProjectCascadesTasksAndMovesSelectionToAnotherProject() throws {
        let model = try makeSeededModel()
        #expect(model.projects.count > 1)
        guard let projectToDelete = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }
        model.selectedProjectID = projectToDelete.id

        model.deleteProject(id: projectToDelete.id)

        #expect(model.projects.contains { $0.id == projectToDelete.id } == false)
        #expect(model.tasks.contains { $0.projectId == projectToDelete.id } == false)
        #expect(model.selectedProjectID == model.projects.first?.id)
        #expect(model.selectedProjectID != nil)
    }

    @Test func requestMoveOnRunningTaskSetsPendingMoveConfirmationAndDoesNotMove() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }

        model.requestMove(taskID: task.id, to: .done, at: 0, isRunning: { _ in true })

        #expect(model.pendingMoveConfirmation?.taskID == task.id)
        #expect(model.pendingMoveConfirmation?.targetStatus == .done)
        #expect(model.tasks.first { $0.id == task.id }?.status == .inProgress)
    }

    @Test func requestStopStopsAnIdleAgentWithoutAsking() throws {
        let model = try makeSeededModel()
        let task = try #require(model.tasks.first)
        var stopped: [UUID] = []

        model.requestStop(taskID: task.id, agentActivity: .idle) { stopped.append($0) }

        #expect(stopped == [task.id])
        #expect(model.taskPendingStop == nil)
    }

    @Test func requestStopAsksForAWorkingAgent() throws {
        let model = try makeSeededModel()
        let task = try #require(model.tasks.first)
        var stopped: [UUID] = []

        model.requestStop(taskID: task.id, agentActivity: .working) { stopped.append($0) }

        #expect(stopped.isEmpty)
        #expect(model.taskPendingStop?.id == task.id)
    }

    @Test func duplicateTaskCopiesTitleAndPromptToEndOfBacklog() throws {
        let model = try makeSeededModel()
        let project = try #require(model.projects.first)
        let original = try #require(model.tasks(for: project.id, status: .inProgress).first)
        model.setSessionID(UUID().uuidString, for: original.id)
        let backlogCount = model.tasks(for: project.id, status: .backlog).count

        let copyID = try #require(model.duplicateTask(original.id))

        let backlog = model.tasks(for: project.id, status: .backlog)
        let copy = try #require(backlog.last)
        #expect(copy.id == copyID)
        #expect(backlog.count == backlogCount + 1)
        #expect(copy.status == .backlog)
        #expect(copy.title == original.title)
        #expect(copy.prompt == original.prompt)
        #expect(copy.sessionID == nil)
        #expect(copy.runContext == nil)
        #expect(copy.worktreePath == nil)
        #expect(model.selectedTaskID == copyID)
    }

    @Test func duplicateUnknownTaskReturnsNil() throws {
        let model = try makeSeededModel()
        let countBefore = model.tasks.count

        #expect(model.duplicateTask(UUID()) == nil)
        #expect(model.tasks.count == countBefore)
    }

    @Test func requestMoveOnNonRunningTaskMovesImmediately() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }

        model.requestMove(taskID: task.id, to: .done, at: 0, isRunning: { _ in false })

        #expect(model.pendingMoveConfirmation == nil)
        #expect(model.tasks.first { $0.id == task.id }?.status == .done)
    }

    @Test func movingToDoneLeavesWorktreeFieldsIntact() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }
        let worktreePath = URL(fileURLWithPath: "/tmp/worktree")
        let branch = "piboard/abcdef12-task"
        model.setRunContext(.worktree, for: task.id)
        model.setWorktree(path: worktreePath, branch: branch, for: task.id)

        model.move(taskID: task.id, to: .done, at: 0)

        let moved = model.tasks.first { $0.id == task.id }
        #expect(moved?.status == .done)
        #expect(moved?.runContext == .worktree)
        #expect(moved?.worktreePath == worktreePath)
        #expect(moved?.worktreeBranch == branch)
    }

    @Test func movingAWorktreeTaskToDoneSetsTheReminder() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }
        model.setRunContext(.worktree, for: task.id)
        model.setWorktree(path: URL(fileURLWithPath: "/tmp/worktree"), branch: "piboard/abcdef12-task", for: task.id)

        model.move(taskID: task.id, to: .done, at: 0)

        #expect(model.worktreeReminderTaskID == task.id)
    }

    @Test func movingACurrentTreeTaskToDoneSetsNoReminder() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }
        model.setRunContext(.current, for: task.id)

        model.move(taskID: task.id, to: .done, at: 0)

        #expect(model.worktreeReminderTaskID == nil)
    }

    @Test func deletingTheReminderTaskClearsIt() throws {
        let model = try makeSeededModel()
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .inProgress).first else {
            Issue.record("expected an in-progress task in the sample data")
            return
        }
        model.setRunContext(.worktree, for: task.id)
        model.setWorktree(path: URL(fileURLWithPath: "/tmp/worktree"), branch: "piboard/abcdef12-task", for: task.id)
        model.move(taskID: task.id, to: .done, at: 0)

        model.deleteTask(task.id)

        #expect(model.worktreeReminderTaskID == nil)
    }

    @Test func deleteProjectOfLastProjectLeavesSelectedProjectIDNil() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "Only Project", path: URL(fileURLWithPath: "/tmp/only"))
        guard let project = model.projects.first else {
            Issue.record("expected the just-added project")
            return
        }

        model.deleteProject(id: project.id)

        #expect(model.projects.isEmpty)
        #expect(model.selectedProjectID == nil)
    }

    @Test func migrateTaskMovesTheCurrentPairIntoPrevious() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "P", path: URL(fileURLWithPath: "/tmp/migrate"))
        let projectID = try #require(model.projects.first?.id)
        model.addTask(title: "T", prompt: "", to: projectID)
        let taskID = try #require(model.tasks.first?.id)
        model.setSessionID("old-session", for: taskID)

        model.migrateTask(taskID, to: .claudeCode, newSessionID: "new-session")

        let task = try #require(model.tasks.first { $0.id == taskID })
        #expect(task.agent == .claudeCode)
        #expect(task.sessionID == "new-session")
        #expect(task.previousAgent == .pi)
        #expect(task.previousSessionID == "old-session")

        let reloaded = try #require(BoardModel(database: database).tasks.first { $0.id == taskID })
        #expect(reloaded.agent == .claudeCode)
        #expect(reloaded.sessionID == "new-session")
        #expect(reloaded.previousAgent == .pi)
        #expect(reloaded.previousSessionID == "old-session")
    }

    @Test func stagedMigrationKeepsTheColumnAndLeavesTheHandoffAsPrompt() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "P", path: URL(fileURLWithPath: "/tmp/stage-migrate"))
        let projectID = try #require(model.projects.first?.id)
        model.addTask(title: "T", prompt: "original", to: projectID)
        let taskID = try #require(model.tasks.first?.id)
        model.setSessionID("old-session", for: taskID)

        model.stageMigration(taskID, to: .claudeCode, handoff: "handoff")

        let reloaded = try #require(BoardModel(database: database).tasks.first { $0.id == taskID })
        #expect(reloaded.status == .backlog)
        #expect(reloaded.agent == .claudeCode)
        #expect(reloaded.sessionID == nil)
        #expect(reloaded.prompt == "handoff")
        #expect(reloaded.previousAgent == .pi)
        #expect(reloaded.previousSessionID == "old-session")
    }

    @Test func undoMigrationRestoresThePreviousPair() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "P", path: URL(fileURLWithPath: "/tmp/undo-migrate"))
        let projectID = try #require(model.projects.first?.id)
        model.addTask(title: "T", prompt: "", to: projectID)
        let taskID = try #require(model.tasks.first?.id)
        model.setSessionID("old-session", for: taskID)
        model.migrateTask(taskID, to: .claudeCode, newSessionID: "new-session")

        model.undoMigration(taskID)

        let reloaded = try #require(BoardModel(database: database).tasks.first { $0.id == taskID })
        #expect(reloaded.agent == .pi)
        #expect(reloaded.sessionID == "old-session")
        #expect(reloaded.previousAgent == nil)
        #expect(reloaded.previousSessionID == nil)
    }

    @Test func migrationOpensInTheTerminalAndUndoRestoresTheChat() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "P", path: URL(fileURLWithPath: "/tmp/migrate-interface"))
        let projectID = try #require(model.projects.first?.id)
        model.addTask(title: "T", prompt: "", to: projectID)
        let taskID = try #require(model.tasks.first?.id)
        model.setSessionID("old-session", for: taskID)
        model.setInterface(.chat, for: taskID)

        model.migrateTask(taskID, to: .claudeCode, newSessionID: "new-session")
        #expect(model.tasks.first { $0.id == taskID }?.interface == .terminal)

        model.undoMigration(taskID)
        #expect(model.tasks.first { $0.id == taskID }?.interface == .chat)
    }

    @Test func moveSurvivesReloadFromTheSameDatabase() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let project = model.projects.first,
              let task = model.tasks(for: project.id, status: .backlog).first else {
            Issue.record("expected a backlog task in the sample data")
            return
        }

        model.move(taskID: task.id, to: .done, at: 0)

        let reloaded = BoardModel(database: database)
        #expect(reloaded.tasks.first { $0.id == task.id }?.status == .done)
        #expect(reloaded.tasks.first { $0.id == task.id }?.position == 0)
    }

    @Test func collapsedSidebarProjectsSurviveReloadAndExpandAgain() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        let project = try #require(model.projects.first)
        #expect(model.collapsedProjectIDs.isEmpty)

        model.toggleSidebarExpansion(for: project.id)
        #expect(BoardModel(database: database).collapsedProjectIDs == [project.id])

        model.toggleSidebarExpansion(for: project.id)
        #expect(BoardModel(database: database).collapsedProjectIDs.isEmpty)
    }

    @Test func reorderedProjectsSurviveReloadAndNewProjectsGoToTheBottom() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        let reversed = Array(model.projects.map(\.id).reversed())

        model.reorderProjects(reversed)
        model.addProject(name: "Newest", path: URL(fileURLWithPath: "/tmp/newest"))

        let reloaded = BoardModel(database: database).projects.map(\.id)
        #expect(reloaded.dropLast() == reversed[...])
        #expect(reloaded.last == model.projects.last?.id)
    }

    @Test func reorderWithAnIncompleteOrderChangesNothing() throws {
        let model = try makeSeededModel()
        let before = model.projects.map(\.id)

        model.reorderProjects(Array(before.dropFirst()))

        #expect(model.projects.map(\.id) == before)
    }

    @Test func isBoardShownOnlyForTheSelectedProjectWithoutATerminal() throws {
        let model = try makeSeededModel()
        let task = try #require(model.tasks.first)
        model.selectedProjectID = task.projectId
        #expect(model.isBoardShown(for: task.projectId))

        model.openTerminalTaskID = task.id
        #expect(model.isBoardShown(for: task.projectId) == false)
    }

    @Test func expandSidebarOpensAFoldedProjectButNeverFoldsAnOpenOne() throws {
        let model = try makeSeededModel()
        let project = try #require(model.projects.first)

        model.expandSidebar(for: project.id)
        #expect(model.collapsedProjectIDs.isEmpty)

        model.toggleSidebarExpansion(for: project.id)
        model.expandSidebar(for: project.id)
        #expect(model.collapsedProjectIDs.isEmpty)
    }

    @Test func openSessionFromSidebarSelectsItsProjectAndOpensTheTerminal() async throws {
        let model = try makeSeededModel()
        let task = try #require(model.tasks.first)
        let otherProject = try #require(model.projects.first { $0.id != task.projectId })
        model.selectedProjectID = otherProject.id

        model.openSessionFromSidebar(taskID: task.id)

        #expect(model.selectedProjectID == task.projectId)
        #expect(model.selectedTaskID == task.id)
        let maxYields = 100
        for _ in 0..<maxYields where model.openTerminalTaskID != task.id {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == task.id)
    }

    @Test func openTaskDetailsOnBoardClosesTheTerminalAndPresentsTheSheet() async throws {
        let model = try makeSeededModel()
        let task = try #require(model.tasks.first)
        model.selectedProjectID = task.projectId
        model.openTerminalTaskID = task.id

        model.openTaskDetailsOnBoard(taskID: task.id)

        #expect(model.taskDetailID == nil)
        #expect(model.selectedTaskID == task.id)
        let maxYields = 100
        for _ in 0..<maxYields where model.taskDetailID == nil {
            await Task.yield()
        }
        #expect(model.openTerminalTaskID == nil)
        #expect(model.taskDetailID == task.id)
    }

    @Test func deleteProjectRemovesTasksFromAFreshModel() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let projectToDelete = model.projects.first else {
            Issue.record("expected at least one sample project")
            return
        }

        model.deleteProject(id: projectToDelete.id)

        let reloaded = BoardModel(database: database)
        #expect(reloaded.projects.contains { $0.id == projectToDelete.id } == false)
        #expect(reloaded.tasks.contains { $0.projectId == projectToDelete.id } == false)
    }

    @Test func addProjectStoresCanonicalPath() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)

        model.addProject(name: "Canonical", path: URL(fileURLWithPath: "/private/tmp/../tmp/"))

        #expect(model.projects.first?.path.path == "/tmp")
    }

    @Test func updateProjectPersistsNameAndCanonicalPathAcrossReload() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "Original", path: URL(fileURLWithPath: "/tmp"))
        guard let project = model.projects.first else {
            Issue.record("expected the just-added project")
            return
        }

        model.updateProject(id: project.id, name: "Renamed", path: URL(fileURLWithPath: "/private/tmp/../tmp/"))

        #expect(model.projects.first?.name == "Renamed")
        #expect(model.projects.first?.path.path == "/tmp")

        let reloaded = BoardModel(database: database)
        #expect(reloaded.projects.first?.name == "Renamed")
        #expect(reloaded.projects.first?.path.path == "/tmp")
    }

    @Test func setAgentPersists() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let task = model.tasks.first else {
            Issue.record("expected a sample task")
            return
        }

        model.setAgent(.opencode, for: task.id)

        #expect(model.tasks.first { $0.id == task.id }?.agent == .opencode)
        let reloaded = BoardModel(database: database)
        #expect(reloaded.tasks.first { $0.id == task.id }?.agent == .opencode)
    }

    @Test func updateProjectDefaultAgentPersists() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "Agents", path: URL(fileURLWithPath: "/tmp"))
        guard let project = model.projects.first else {
            Issue.record("expected the just-added project")
            return
        }

        model.updateProject(id: project.id, name: project.name, path: project.path, defaultAgent: .opencode)
        #expect(BoardModel(database: database).projects.first?.defaultAgent == .opencode)

        model.updateProject(id: project.id, name: "Renamed", path: project.path)
        #expect(BoardModel(database: database).projects.first?.defaultAgent == .opencode)
    }

    @Test func addTaskAfterPositionGapsLandsAtMaxPlusOneAndIsLast() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "Gappy", path: URL(fileURLWithPath: "/tmp/gappy"))
        guard let project = model.projects.first else {
            Issue.record("expected the just-added project")
            return
        }

        let repository = TaskRepository(database: database)
        let now = Date()
        for position in [0, 2, 4] {
            try repository.insert(BoardTask(
                id: UUID(),
                projectId: project.id,
                agent: .default,
                title: "Seed \(position)",
                prompt: "",
                status: .backlog,
                position: position,
                sessionID: nil,
                runContext: nil,
                worktreePath: nil,
                worktreeBranch: nil,
                createdAt: now,
                updatedAt: now
            ))
        }

        let reloaded = BoardModel(database: database)
        reloaded.addTask(title: "New task", prompt: "", to: project.id)

        let backlog = reloaded.tasks(for: project.id, status: .backlog)
        #expect(backlog.last?.title == "New task")
        #expect(backlog.last?.position == 5)
    }

    @Test func movingWithinTwoHundredTaskColumnCompletesWellUnderOneHundredMilliseconds() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "Big", path: URL(fileURLWithPath: "/tmp/big"))
        guard let project = model.projects.first else {
            Issue.record("expected the just-added project")
            return
        }
        for index in 0..<200 {
            model.addTask(title: "Task \(index)", prompt: "", to: project.id)
        }
        guard let moving = model.tasks(for: project.id, status: .backlog).first else {
            Issue.record("expected seeded tasks")
            return
        }

        let start = DispatchTime.now()
        model.move(taskID: moving.id, to: .backlog, at: 150)
        let elapsedMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000

        #expect(elapsedMilliseconds < 100)
    }

    @Test func selectedProjectIDRestoresFromSettingsOnReload() throws {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        SampleData.seed(into: model)
        guard let targetProject = model.projects.last, model.projects.count > 1 else {
            Issue.record("expected more than one sample project")
            return
        }
        model.selectedProjectID = targetProject.id

        let reloaded = BoardModel(database: database)

        #expect(reloaded.selectedProjectID == targetProject.id)
    }

    @Test func taskWithExternallyDeletedWorktreeLoadsAndReportsWorktreeMissing() throws {
        let worktree = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)

        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        let model = BoardModel(database: database)
        model.addProject(name: "Recovery", path: URL(fileURLWithPath: "/tmp/recovery"))
        guard let project = model.projects.first else {
            Issue.record("expected the just-added project")
            return
        }
        model.addTask(title: "Worktree task", prompt: "", to: project.id)
        guard let task = model.tasks(for: project.id).first else {
            Issue.record("expected the just-added task")
            return
        }
        model.move(taskID: task.id, to: .inProgress, at: 0)
        model.setSessionID(UUID().uuidString, for: task.id)
        model.setRunContext(.worktree, for: task.id)
        model.setWorktree(path: worktree, branch: "piboard/recovery", for: task.id)

        try FileManager.default.removeItem(at: worktree)
        let reloaded = BoardModel(database: database)

        guard let loaded = reloaded.tasks.first(where: { $0.id == task.id }) else {
            Issue.record("expected the task to survive the reload")
            return
        }
        #expect(loaded.worktreePath?.path == worktree.path)
        let exists = TaskPresentation.worktreeExists(for: loaded)
        #expect(exists == false)
        let badge = TaskPresentation.badge(for: loaded, runtimeState: .notStarted, worktreeExists: exists)
        #expect(badge?.label == TaskPresentation.worktreeMissingLabel)
    }
}
