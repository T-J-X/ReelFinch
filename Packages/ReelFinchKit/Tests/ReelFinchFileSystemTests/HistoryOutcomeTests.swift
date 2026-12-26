import Foundation
import ReelFinchFileSystem
import Testing

@Suite("Durable per-file history", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct HistoryOutcomeTests {
    @Test("Interrupted history reports verified journal progress without guessing current locations",
          arguments: HistoryFailurePoint.allCases)
    func interruptedHistory(point: HistoryFailurePoint) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "history fixture bytes")
        let hooks = FileSystemHooks { event, step in
            if point.matches(event: event, step: step) {
                throw FileSystemError.failure("Injected durable-history boundary failure")
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        try #require(!report.isComplete)
        let operation = try #require(try await engine.history().first { $0.id == report.operationID })
        let outcome = try #require(operation.outcomes.first)
        #expect(operation.outcomes.count == 1)
        #expect(outcome.id == plan.entries[0].id)
        #expect(outcome.outcome == .recoveryRequired)
        #expect(outcome.message != nil)
        switch point {
        case .afterFirstRename:
            // The syscall happened, but no durable outcome proves its new location.
            #expect(outcome.lastRecordedLeaf == "Original.mkv")
            #expect(!fixture.exists("Original.mkv"))
        case .afterStageOutcome:
            let recorded = try #require(outcome.lastRecordedLeaf)
            #expect(recorded.hasPrefix(".reelfinch-"))
            #expect(try fixture.contents(recorded) == "history fixture bytes")
        case .afterFinalRename:
            // The final bytes exist, but history must retain the pending-step status.
            #expect(outcome.lastRecordedLeaf?.hasPrefix(".reelfinch-") == true)
            #expect(try fixture.contents("New.mkv") == "history fixture bytes")
        }
    }

    @Test("Completed and unchanged entries retain their reviewed entry identities")
    func completedAndUnchangedHistory() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "changed fixture")
        try fixture.write("Unchanged.mkv", contents: "unchanged fixture")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture,
                                      names: ["Original.mkv": "New.mkv", "Unchanged.mkv": "Unchanged.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        try #require(report.isComplete)
        let operation = try #require(try await engine.history().first { $0.id == report.operationID })
        #expect(operation.outcomes.count == 2)
        for entry in plan.entries {
            let outcome = try #require(operation.outcomes.first { $0.id == entry.id })
            #expect(outcome.outcome == (entry.isUnchanged ? .unchanged : .completed))
            #expect(outcome.lastRecordedLeaf == entry.destinationLeaf)
        }
    }
}

enum HistoryFailurePoint: CaseIterable, Sendable {
    case afterFirstRename, afterStageOutcome, afterFinalRename

    func matches(event: String, step: Int) -> Bool {
        switch self {
        case .afterFirstRename: event == "afterRename" && step == 1
        case .afterStageOutcome: event == "afterOutcomeFlush"
        case .afterFinalRename: event == "afterRename" && step == 2
        }
    }
}
