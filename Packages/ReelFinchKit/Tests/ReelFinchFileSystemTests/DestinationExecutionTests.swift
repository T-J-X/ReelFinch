import Foundation
import Darwin
import ReelFinchDomain
import ReelFinchFileSystem
import Testing

@Suite("Existing destination folders", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct DestinationExecutionTests {
    @Test("Discovery includes every occupant but skips linked, hidden and packaged destination folders")
    func destinationInventoryIsReadOnlyAndComplete() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Movies/Film.mkv", contents: "media fixture")
        try fixture.write("Movies/notes.txt", contents: "unrelated fixture")
        try fixture.write("Movies/.hidden", contents: "hidden occupant")
        try fixture.write(".Hidden/Secret.mkv", contents: "hidden tree")
        try fixture.write("Bundle.app/Inside.mkv", contents: "package fixture")
        try FileManager.default.createDirectory(at: fixture.root.appendingPathComponent("Movies/Occupied.mkv"), withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("Movies/Linked.mkv"),
            withDestinationURL: fixture.root.appendingPathComponent("Movies/Film.mkv"))
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("TV"),
            withDestinationURL: fixture.root.appendingPathComponent("Movies"))
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let inventory = try await engine.destinationInventory(root: fixture.root, rootID: UUID())
        #expect(inventory.applyEligibility == nil)
        #expect(inventory.directories.map { $0.destination.parentComponents } == [[], ["Movies"]])
        let movieFolder = try #require(inventory.directories.last)
        #expect(Set(movieFolder.occupantNames) == ["Film.mkv", "notes.txt", ".hidden", "Occupied.mkv", "Linked.mkv"])
        #expect(try fixture.contents("Movies/Film.mkv") == "media fixture")
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.journals.path).isEmpty)
    }

    @Test("Cross-directory dependency cycles stage every source before publishing")
    func crossDirectoryCycleAndUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "first identity")
        try fixture.write("Library/Two.mkv", contents: "second identity")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let inbox = fixture.root.appendingPathComponent("Inbox")
        let library = fixture.root.appendingPathComponent("Library")
        let first = try await engine.scan(root: inbox, request: ScanRequest(rootID: UUID()))
        let second = try await engine.scan(root: library, request: ScanRequest(rootID: UUID()))
        let firstFile = try #require(first.files.first)
        let secondFile = try #require(second.files.first)
        let entries = [
            RenameEntry(source: firstFile, destinationLeaf: "Two.mkv", groupID: UUID(),
                destination: .init(rootID: second.rootID, parentComponents: [], parentIdentity: second.rootIdentity)),
            RenameEntry(source: secondFile, destinationLeaf: "One.mkv", groupID: UUID(),
                destination: .init(rootID: first.rootID, parentComponents: [], parentIdentity: first.rootIdentity))
        ]
        let plan = RenamePlan(rootID: first.rootID, rootIdentity: first.rootIdentity, generation: UUID(), entries: entries,
            additionalRoots: [.init(id: second.rootID, identity: second.rootIdentity)])
        let roots = [first.rootID: inbox, second.rootID: library]
        #expect(try await engine.preflight(roots: roots, plan: plan).isEmpty)
        let applied = try await engine.execute(roots: roots, plan: plan)
        try #require(applied.isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "second identity")
        #expect(try fixture.contents("Library/Two.mkv") == "first identity")
        let inverse = try await engine.undoPlan(roots: roots, operationID: applied.operationID)
        #expect(try await engine.execute(roots: roots, plan: inverse).isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "first identity")
        #expect(try fixture.contents("Library/Two.mkv") == "second identity")
    }

    @Test("A destination created after review is never overwritten during a cross-folder move")
    func exclusiveCrossFolderDestinationRace() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, _ in
            if event == "afterPreflight" { try fixture.write("Library/New.mkv", contents: "foreign bytes") }
        })
        let (plan, roots) = try await movingPlan(engine: engine, fixture: fixture)
        let report = try await engine.execute(roots: roots, plan: plan)
        #expect(!report.isComplete)
        #expect(report.lastDurableSequence == 1)
        #expect(report.entries.first?.outcome == .notStarted)
        #expect(try fixture.contents("Library/New.mkv") == "foreign bytes")
        let remaining = try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("Inbox").path)
        #expect(remaining == ["One.mkv"])
        #expect(try fixture.contents("Inbox/One.mkv") == "reviewed bytes")
    }

    @Test("A replaced destination stops staging or publication at the next write", arguments: [0, 1, 2])
    func destinationRootSubstitutionStopsBeforeMutation(_ boundary: Int) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, step in
            if event == (boundary == 0 ? "afterPreflight" : "afterIntent"), step == boundary {
                try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Library"),
                    to: fixture.root.appendingPathComponent("Displaced"))
                try FileManager.default.createDirectory(at: fixture.root.appendingPathComponent("Library"), withIntermediateDirectories: false)
            }
        })
        let (plan, roots) = try await movingPlan(engine: engine, fixture: fixture)
        let report = try await engine.execute(roots: roots, plan: plan)
        #expect(!report.isComplete)
        #expect(report.lastDurableSequence == [1, 2, 4][boundary])
        for folder in ["Library", "Displaced"] {
            #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent(folder).path).isEmpty)
        }
        let remaining = try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("Inbox").path)
        try #require(remaining.count == 1)
        let leaf = try #require(remaining.first)
        if boundary == 2 { #expect(leaf.hasPrefix(".reelfinch-")) }
        else { #expect(leaf == "One.mkv") }
        #expect(try fixture.contents("Inbox/" + leaf) == "reviewed bytes")
        let operation = try #require(try await engine.history().first)
        #expect(operation.outcomes.first?.lastRecordedLeaf == leaf)
        #expect(operation.outcomes.first?.outcome == (boundary == 0 ? .notStarted : .recoveryRequired))
    }

    @Test("An enclosing folder changed only in case invalidates a reviewed destination")
    func changedAncestorSpellingBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        try fixture.write("Library/Series/Season 01/Marker.txt", contents: "retained")
        let inbox = fixture.root.appendingPathComponent("Inbox")
        let library = fixture.root.appendingPathComponent("Library")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let scan = try await engine.scan(root: inbox, request: ScanRequest(rootID: UUID()))
        let inventory = try await engine.resolveDestinations(root: library, rootID: UUID(),
            requestedPaths: [["Series", "Season 01"]])
        let destination = try #require(inventory.directories.first?.destination)
        let source = try #require(scan.files.first)
        let entry = RenameEntry(source: source, destinationLeaf: "New.mkv", groupID: UUID(), destination: destination)
        let plan = RenamePlan(rootID: scan.rootID, rootIdentity: scan.rootIdentity, generation: UUID(), entries: [entry],
            additionalRoots: [.init(id: inventory.rootID, identity: inventory.rootIdentity)])
        let roots = [scan.rootID: inbox, inventory.rootID: library]
        try #require(try await engine.preflight(roots: roots, plan: plan).isEmpty)
        let moved = library.appendingPathComponent("Intermediate")
        try FileManager.default.moveItem(at: library.appendingPathComponent("Series"), to: moved)
        try FileManager.default.moveItem(at: moved, to: library.appendingPathComponent("series"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.path) == ["series"])
        let issues = try await engine.preflight(roots: roots, plan: plan)
        #expect(issues.contains { $0.fileID == source.id && $0.code == "preflight" })
        await #expect(throws: (any Error).self) { try await engine.execute(roots: roots, plan: plan) }
        #expect(try await engine.history().isEmpty)
        #expect(try fixture.contents("Inbox/One.mkv") == "reviewed bytes")
        #expect(try fixture.contents("Library/series/Season 01/Marker.txt") == "retained")
        #expect(!fixture.exists("Library/series/Season 01/New.mkv"))
    }

    @Test("Missing destination grants and linked target roots fail before mutation")
    func missingGrantAndSymlinkCannotBecomeDestinations() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await movingPlan(engine: engine, fixture: fixture)
        let sourceURL = try #require(roots[plan.rootID])
        await #expect(throws: (any Error).self) { try await engine.execute(roots: [plan.rootID: sourceURL], plan: plan) }
        let linked = fixture.root.appendingPathComponent("Linked")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: fixture.root.appendingPathComponent("Library"))
        await #expect(throws: (any Error).self) { try await engine.destinationInventory(root: linked, rootID: UUID()) }
        #expect(try fixture.contents("Inbox/One.mkv") == "reviewed bytes")
        #expect(!fixture.exists("Library/New.mkv"))
    }

    @Test("New hard links invalidate a reviewed cross-folder move")
    func newlyLinkedSourceCannotMove() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await movingPlan(engine: engine, fixture: fixture)
        try FileManager.default.linkItem(at: fixture.root.appendingPathComponent("Inbox/One.mkv"),
            to: fixture.root.appendingPathComponent("Alias.mkv"))
        await #expect(throws: (any Error).self) { try await engine.execute(roots: roots, plan: plan) }
        #expect(try fixture.contents("Inbox/One.mkv") == "reviewed bytes")
        #expect(!fixture.exists("Library/New.mkv"))
    }

    @Test("A constructed destination plan cannot move into a package root")
    func packageRootIsBlockedByTheEngine() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, originalRoots) = try await movingPlan(engine: engine, fixture: fixture)
        let destinationID = try #require(plan.additionalRoots?.first?.id)
        let package = fixture.root.appendingPathComponent("Protected.app")
        try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Library"), to: package)
        var roots = originalRoots
        roots[destinationID] = package
        await #expect(throws: (any Error).self) { try await engine.execute(roots: roots, plan: plan) }
        #expect(try fixture.contents("Inbox/One.mkv") == "reviewed bytes")
        #expect(!fixture.exists("Protected.app/New.mkv"))
    }

    @Test("A root hidden after preflight is rejected before the source is staged")
    func hiddenRootChangeStopsTheOperation() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "reviewed bytes")
        let target = fixture.root.appendingPathComponent("Library")
        defer { _ = chflags(target.path, 0) }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, _ in
            if event == "afterPreflight", chflags(target.path, UInt32(UF_HIDDEN)) != 0 {
                throw FileSystemError.failure("Could not set synthetic destination flag")
            }
        })
        let (plan, roots) = try await movingPlan(engine: engine, fixture: fixture)
        let result = try await engine.execute(roots: roots, plan: plan)
        #expect(!result.isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "reviewed bytes")
        #expect(!fixture.exists("Library/New.mkv"))
    }

    private func movingPlan(engine: RenameCoordinator, fixture: FileSystemFixture) async throws -> (RenamePlan, [UUID: URL]) {
        let inbox = fixture.root.appendingPathComponent("Inbox")
        let library = fixture.root.appendingPathComponent("Library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let scan = try await engine.scan(root: inbox, request: ScanRequest(rootID: UUID()))
        let target = try await engine.destinationInventory(root: library, rootID: UUID())
        let source = try #require(scan.files.first)
        let destination = try #require(target.directories.first?.destination)
        let entry = RenameEntry(source: source, destinationLeaf: "New.mkv", groupID: UUID(), destination: destination)
        let plan = RenamePlan(rootID: scan.rootID, rootIdentity: scan.rootIdentity, generation: UUID(), entries: [entry],
            additionalRoots: [.init(id: target.rootID, identity: target.rootIdentity)])
        return (plan, [scan.rootID: inbox, target.rootID: library])
    }
}
