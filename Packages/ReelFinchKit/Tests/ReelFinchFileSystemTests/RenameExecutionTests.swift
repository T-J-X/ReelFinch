import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("APFS rename execution", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct RenameExecutionTests {
    @Test("A reviewed rename preserves bytes and supports a validated Undo")
    func renameAndUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.MKV", contents: "synthetic original bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.MKV": "Movie (2024).MKV"])
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)

        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(report.isComplete)
        #expect(report.entries.allSatisfy { $0.outcome == .completed })
        #expect(try fixture.names() == ["Movie (2024).MKV"])
        #expect(try fixture.contents("Movie (2024).MKV") == "synthetic original bytes")

        let inverse = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
        let undo = try await engine.execute(root: fixture.root, plan: inverse)
        #expect(undo.isComplete)
        #expect(try fixture.names() == ["Original.MKV"])
        #expect(try fixture.contents("Original.MKV") == "synthetic original bytes")
    }

    @Test("Swaps and cycles preserve identities through Apply and Undo", arguments: [2, 3])
    func cycles(length: Int) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        var names: [String: String] = [:]
        for index in 0..<length {
            try fixture.write("Movie-\(index).mkv", contents: "identity-\(index)")
            names["Movie-\(index).mkv"] = "Movie-\((index + 1) % length).mkv"
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: names)
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(report.isComplete)
        for index in 0..<length {
            #expect(try fixture.contents("Movie-\((index + 1) % length).mkv") == "identity-\(index)")
        }
        #expect(try fixture.names().allSatisfy { !$0.hasPrefix(".reelfinch-") })

        let inverse = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
        #expect(try await engine.execute(root: fixture.root, plan: inverse).isComplete)
        for index in 0..<length {
            #expect(try fixture.contents("Movie-\(index).mkv") == "identity-\(index)")
        }
    }

    @Test("Case-only renames record the requested directory spelling")
    func caseOnlyRename() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("movie.mkv", contents: "same bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["movie.mkv": "Movie.mkv"])
        #expect(try await engine.execute(root: fixture.root, plan: plan).isComplete)
        #expect(try fixture.names() == ["Movie.mkv"])
        #expect(try fixture.contents("Movie.mkv") == "same bytes")
    }

    @Test("Unicode-equivalent rename preserves the requested UTF-8 spelling")
    func normalizationOnlyRename() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let original = "Cafe\u{301}.mkv"
        let destination = "Caf\u{e9}.mkv"
        try fixture.write(original, contents: "unicode fixture")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: [original: destination])
        #expect(plan.entries.first?.isUnchanged == false)
        #expect(try await engine.execute(root: fixture.root, plan: plan).isComplete)
        let spelling = try #require(try fixture.names().first)
        #expect(Array(spelling.utf8) == Array(destination.utf8))
        #expect(try fixture.contents(destination) == "unicode fixture")
    }

    @Test("A destination occupied by an unselected file blocks without mutation")
    func existingDestinationBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        try fixture.write("Foreign.mkv", contents: "foreign")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Foreign.mkv"])
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty == false)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.contents("Original.mkv") == "source")
        #expect(try fixture.contents("Foreign.mkv") == "foreign")
    }

    @Test("Duplicate destinations block the entire reviewed plan")
    func duplicateDestinationsBlock() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "one")
        try fixture.write("Two.mkv", contents: "two")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["One.mkv": "Same.mkv", "Two.mkv": "Same.mkv"])
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty == false)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.names() == ["One.mkv", "Two.mkv"])
    }

    @Test("Changed media invalidate the frozen preview")
    func sourceChangeBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "old")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        try fixture.write("Original.mkv", contents: "externally changed content")
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "externally changed content")
    }

    @Test("Exclusive rename preserves a destination created after preflight")
    func concurrentDestinationCreation() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let hooks = FileSystemHooks { event, _ in
            if event == "afterPreflight" { try fixture.write("New.mkv", contents: "concurrent foreign bytes") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(try fixture.contents("New.mkv") == "concurrent foreign bytes")
        let remaining = try fixture.names().filter { $0 != "New.mkv" }
        #expect(remaining.count == 1)
        if let preserved = remaining.first { #expect(try fixture.contents(preserved) == "source") }
    }

    @Test("Source substitution at the syscall boundary is detected and preserves available bytes")
    func sourceSubstitutionIsDetected() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "reviewed source bytes")
        let hooks = FileSystemHooks { event, step in
            if event == "beforeRename", step == 1 {
                try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Original.mkv"),
                                                to: fixture.root.appendingPathComponent("External saved.mkv"))
                try fixture.write("Original.mkv", contents: "externally substituted bytes")
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(report.entries.contains { $0.outcome == .recoveryRequired })
        #expect(!fixture.exists("New.mkv"))
        #expect(try fixture.contents("External saved.mkv") == "reviewed source bytes")
        let others = try fixture.names().filter { $0 != "External saved.mkv" }
        #expect(others.count == 1)
        if let substituted = others.first {
            #expect(try fixture.contents(substituted) == "externally substituted bytes")
        }
        let recovery = try await engine.recoveryPlan(root: fixture.root, operationID: report.operationID, direction: .continueRenaming)
        #expect(!recovery.issues.isEmpty)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: recovery) }
    }

    @Test("Undo cannot overwrite a foreign file at the original name")
    func undoConflictBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        try fixture.write("Original.mkv", contents: "foreign")
        do {
            let inverse = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
            await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: inverse) }
        } catch { }
        #expect(try fixture.contents("Original.mkv") == "foreign")
        #expect(try fixture.contents("New.mkv") == "source")
    }

    @Test("Cancellation finishes the active group and does not start another")
    func cancellationBetweenComponents() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "one")
        try fixture.write("Two.mkv", contents: "two")
        let cancellation = FileOperationCancellation()
        let hooks = FileSystemHooks { event, _ in
            if event == "afterComponent" { cancellation.cancel() }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["One.mkv": "New One.mkv", "Two.mkv": "New Two.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan, cancellation: cancellation)
        #expect(!report.isComplete)
        #expect(report.entries.count(where: { $0.outcome == .completed }) == 1)
        #expect(report.entries.count(where: { $0.outcome == .notStarted }) == 1)
        #expect(try fixture.names().allSatisfy { !$0.hasPrefix(".reelfinch-") })
        let history = try #require(try await engine.history().first { $0.id == report.operationID })
        #expect(history.outcomes.count(where: { $0.outcome == .completed }) == 1)
        #expect(history.outcomes.count(where: { $0.outcome == .notStarted }) == 1)
        for entry in plan.entries {
            let outcome = try #require(history.outcomes.first { $0.id == entry.id })
            #expect(outcome.lastRecordedLeaf == (outcome.outcome == .completed ? entry.destinationLeaf : entry.source.leafName))
        }
    }

    @Test("A coordinator rejects concurrent Apply while its worker is active")
    func concurrentApplyIsRejected() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let entered = HookSignal()
        let hooks = FileSystemHooks { event, _ in
            if event == "afterHeaderFlush" {
                entered.markEntered()
                // This hook runs on the dedicated worker, never a cooperative executor.
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let first = Task { try await engine.execute(root: fixture.root, plan: plan) }
        for _ in 0..<1_000 {
            if entered.isEntered { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(entered.isEntered)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try await first.value.isComplete)
        #expect(try fixture.contents("New.mkv") == "source")
    }
}

private final class HookSignal: Sendable {
    private let state = Mutex(false)
    var isEntered: Bool { state.withLock { $0 } }
    func markEntered() { state.withLock { $0 = true } }
}
