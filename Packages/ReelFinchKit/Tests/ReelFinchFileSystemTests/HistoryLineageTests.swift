import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("History lineage on disk", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct HistoryLineageTests {
    private func interrupted(_ fixture: FileSystemFixture, stopAfterComplete: Bool = false) async throws -> (RenameCoordinator, UUID) {
        try fixture.write("A.mkv", contents: "original video")
        let faults = Mutex<Set<String>>(stopAfterComplete ? ["beforeIntent", "afterComplete"] : ["beforeIntent"])
        let hooks = FileSystemHooks { event, _ in
            if faults.withLock({ $0.remove(event) != nil }) {
                throw FileSystemError.failure("Injected \(event)")
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["A.mkv": "B.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        try #require(!report.isComplete && report.lastDurableSequence == 1)
        try #require(report.message == "Injected beforeIntent")
        return (engine, report.operationID)
    }

    private func requireStale(_ plan: RenamePlan, engine: RenameCoordinator, fixture: FileSystemFixture) async throws {
        let issues = try await engine.preflight(root: fixture.root, plan: plan)
        try #require(issues.map(\.code) == ["staleReview"])
        let error = await #expect(throws: FileSystemError.self) {
            try await engine.execute(root: fixture.root, plan: plan)
        }
        #expect(error?.localizedDescription == issues.first?.message)
    }

    @Test("Restoring untouched originals invalidates an already reviewed Continue")
    func opposingChoices() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, parent) = try await interrupted(fixture)
        let resume = try await engine.recoveryPlan(root: fixture.root, operationID: parent, direction: .continueRenaming)
        let restore = try await engine.recoveryPlan(root: fixture.root, operationID: parent, direction: .restoreOriginalNames)
        try #require(resume.canApply && restore.issues.isEmpty && restore.entries.map(\.isUnchanged) == [true])
        try #require(try await engine.preflight(root: fixture.root, plan: resume).isEmpty)
        try #require(try await engine.preflight(root: fixture.root, plan: restore).isEmpty)
        let restored = try await engine.execute(root: fixture.root, plan: restore)
        try #require(restored.isComplete && restored.entries.map(\.outcome) == [.unchanged])
        try await requireStale(resume, engine: engine, fixture: fixture)
        #expect(try await engine.history().count == 2)
        #expect(try fixture.names() == ["A.mkv"])
        #expect(try fixture.contents("A.mkv") == "original video")
    }

    @Test("A durable child completion resolves its parent even if the resolution marker was never written")
    func completedChild() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, parent) = try await interrupted(fixture, stopAfterComplete: true)
        let parentLog = fixture.journals.appendingPathComponent(parent.uuidString + ".rflog")
        let before = try Data(contentsOf: parentLog)
        let resume = try await engine.recoveryPlan(root: fixture.root, operationID: parent, direction: .continueRenaming)
        let child = try await engine.execute(root: fixture.root, plan: resume)
        try #require(child.isComplete && child.message == "Injected afterComplete")
        let history = try await engine.history()
        let previous = try #require(history.first { $0.id == parent })
        let latest = try #require(history.first { $0.id == child.operationID })
        #expect(!previous.isComplete && previous.isResolved && !previous.canReview)
        #expect(latest.isComplete && latest.canReview)
        #expect(try Data(contentsOf: parentLog) == before)
        let next = try await makePlan(engine: engine, fixture: fixture, names: ["B.mkv": "C.mkv"])
        try #require(try await engine.preflight(root: fixture.root, plan: next).isEmpty)
        #expect(try await engine.execute(root: fixture.root, plan: next).isComplete)
        #expect(try fixture.contents("C.mkv") == "original video")
    }

    @Test("A changed parent log cannot turn a completed child into a reported media failure")
    func aMissingResolutionMarkerOnlyAddsAWarning() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("A.mkv", contents: "original video")
        let id = Mutex<UUID?>(nil)
        let hooks = FileSystemHooks { event, _ in
            let parent = id.withLock { $0 }
            if event == "beforeIntent", parent == nil { throw FileSystemError.failure("Stop before moving") }
            guard event == "afterComplete", let parent else { return }
            let url = fixture.journals.appendingPathComponent(parent.uuidString + ".rflog")
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data([1]))
            try handle.synchronize()
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["A.mkv": "B.mkv"])
        let first = try await engine.execute(root: fixture.root, plan: plan)
        try #require(!first.isComplete)
        id.withLock { $0 = first.operationID }
        let url = fixture.journals.appendingPathComponent(first.operationID.uuidString + ".rflog")
        let before = try Data(contentsOf: url)
        let next = try await engine.recoveryPlan(root: fixture.root, operationID: first.operationID, direction: .continueRenaming)
        let result = try await engine.execute(root: fixture.root, plan: next)
        #expect(result.isComplete && result.message?.contains("earlier History entry") == true)
        #expect(result.entries.map(\.outcome) == [.completed])
        #expect(try fixture.contents("B.mkv") == "original video")
        #expect(try Data(contentsOf: url) == before + Data([1]))
        let history = try await engine.history()
        #expect(history.first { $0.id == first.operationID }?.isResolved == true)
        #expect(history.first { $0.id == result.operationID }?.canReview == true)
    }

    @Test("Independent operations returning to the same filename still supersede an older Undo across grants")
    func newerOperations() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("A.mkv", contents: "same file")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let first = try await makePlan(engine: engine, fixture: fixture, names: ["A.mkv": "B.mkv"])
        let applied = try await engine.execute(root: fixture.root, plan: first)
        try #require(applied.isComplete)
        let undo = try await engine.undoPlan(root: fixture.root, operationID: applied.operationID)
        try #require(try await engine.preflight(root: fixture.root, plan: undo).isEmpty)
        var grants: Set<UUID> = [first.rootID]
        for names in [["B.mkv": "C.mkv"], ["C.mkv": "B.mkv"]] {
            let fresh = try await makePlan(engine: engine, fixture: fixture, names: names)
            grants.insert(fresh.rootID)
            try #require(try await engine.execute(root: fixture.root, plan: fresh).isComplete)
        }
        #expect(grants.count == 3)
        try await requireStale(undo, engine: engine, fixture: fixture)
        await #expect(throws: FileSystemError.self) {
            try await engine.undoPlan(root: fixture.root, operationID: applied.operationID)
        }
        let history = try await engine.history()
        #expect(history.count == 3)
        #expect(history.first { $0.id == applied.operationID }?.canReview == false)
        #expect(try fixture.names() == ["B.mkv"])
        #expect(try fixture.contents("B.mkv") == "same file")
    }

    @Test("A subtitle externally returned to its original address blocks Undo of its whole group")
    func externallyReturnedMember() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("A.mkv", contents: "video")
        try fixture.write("A.en.srt", contents: "subtitle")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture,
            names: ["A.mkv": "B.mkv", "A.en.srt": "B.en.srt"], groupID: UUID())
        let subtitle = try #require(plan.entries.first { $0.source.kind == .sidecar })
        let applied = try await engine.execute(root: fixture.root, plan: plan)
        try #require(applied.isComplete)
        try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("B.en.srt"),
                                         to: fixture.root.appendingPathComponent("A.en.srt"))
        let scan = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: plan.rootID))
        let returned = try #require(scan.files.first { $0.leafName == "A.en.srt" })
        try #require(subtitle.source.identity.matchesContent(returned.identity))
        let undo = try await engine.undoPlan(root: fixture.root, operationID: applied.operationID)
        #expect(!undo.canApply)
        #expect(undo.issues.map(\.code) == ["recovery"])
        #expect(undo.issues.first?.fileID == subtitle.source.id)
        await #expect(throws: FileSystemError.self) { try await engine.execute(root: fixture.root, plan: undo) }
        #expect(try await engine.history().count == 1)
        #expect(try fixture.names() == ["A.en.srt", "B.mkv"])
        #expect(try fixture.contents("A.en.srt") == "subtitle")
        #expect(try fixture.contents("B.mkv") == "video")
    }
}
