import Foundation
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("Selected root identity", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct RootIdentityRegressionTests {
    @Test("A new grant for the same physical root cannot bypass interrupted recovery")
    func newGrantCannotBypassInterruptedOperation() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "interrupted source bytes")
        try fixture.write("Later.mkv", contents: "untouched later source bytes")
        let hooks = FileSystemHooks { event, _ in
            if event == "afterRename" { throw FileSystemError.failure("Injected process-boundary failure") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let initial = try await makePlan(engine: engine, fixture: fixture,
                                         names: ["Original.mkv": "Renamed.mkv"])
        let interrupted = try await engine.execute(root: fixture.root, plan: initial)
        #expect(!interrupted.isComplete)

        // makePlan obtains a new scan/root UUID, as choosing the same folder again can.
        let later = try await makePlan(engine: engine, fixture: fixture,
                                       names: ["Later.mkv": "New Later.mkv"])
        #expect(initial.rootID != later.rootID)
        await #expect(throws: (any Error).self) {
            try await engine.execute(root: fixture.root, plan: later)
        }
        #expect(try fixture.contents("Later.mkv") == "untouched later source bytes")
        #expect(!fixture.exists("New Later.mkv"))
    }

    @Test("A replacement root blocks Apply even when a nested source parent is unchanged")
    func replacementRootCannotInheritReviewedPlan() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Season/Original.mkv", contents: "unchanged nested source bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture,
                                      names: ["Season/Original.mkv": "Renamed.mkv"])
        try #require(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)

        // Retain both the source inode and its immediate parent inode, while replacing
        // the selected root. Source and immediate-parent checks alone cannot catch this.
        let displacedRoot = fixture.directory.appendingPathComponent("displaced-root", isDirectory: true)
        try FileManager.default.moveItem(at: fixture.root, to: displacedRoot)
        try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: false)
        try FileManager.default.moveItem(at: displacedRoot.appendingPathComponent("Season"),
                                         to: fixture.root.appendingPathComponent("Season"))

        await #expect(throws: (any Error).self) {
            try await engine.execute(root: fixture.root, plan: plan)
        }
        #expect(try fixture.contents("Season/Original.mkv") == "unchanged nested source bytes")
        #expect(!fixture.exists("Season/Renamed.mkv"))
        #expect(try FileManager.default.contentsOfDirectory(atPath:
            fixture.root.appendingPathComponent("Season").path) == ["Original.mkv"])
    }
}

@Suite("Interrupted Undo intent", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct InterruptedUndoIntentTests {
    @Test("Continuing an interrupted Undo preserves the inverse operation's reviewed destination")
    func continueInterruptedUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "undo intent fixture bytes")
        let armed = Mutex(false)
        let hooks = FileSystemHooks { event, _ in
            if event == "afterRename" {
                let shouldFail = armed.withLock { active in
                    defer { active = false }
                    return active
                }
                if shouldFail { throw FileSystemError.failure("Injected interrupted Undo") }
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let initial = try await makePlan(engine: engine, fixture: fixture,
                                         names: ["Original.mkv": "Renamed.mkv"])
        let applied = try await engine.execute(root: fixture.root, plan: initial)
        try #require(applied.isComplete)
        let inverse = try await engine.undoPlan(root: fixture.root, operationID: applied.operationID)
        armed.withLock { $0 = true }
        let interrupted = try await engine.execute(root: fixture.root, plan: inverse)
        try #require(!interrupted.isComplete)

        let continuation = try await engine.recoveryPlan(root: fixture.root,
            operationID: interrupted.operationID, direction: .continueRenaming)
        #expect(continuation.entries.map(\.destinationLeaf) == ["Original.mkv"])
        let recovered = try await engine.execute(root: fixture.root, plan: continuation)
        #expect(recovered.isComplete)
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "undo intent fixture bytes")
    }
}
