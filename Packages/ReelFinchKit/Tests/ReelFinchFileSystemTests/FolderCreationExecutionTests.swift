import CryptoKit
import Foundation
import Darwin
import Synchronization
import ReelFinchDomain
import ReelFinchFileSystem
import Testing

@Suite("Reviewed folder creation", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct FolderCreationExecutionTests {
    @Test("Exact hierarchy resolution records missing prefixes without creating them")
    func readOnlyHierarchyResolution() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Library/Movies/Existing/notes.txt", contents: "occupant")
        try fixture.write("Library/Movies/Existing/.hidden", contents: "hidden")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let root = fixture.root.appendingPathComponent("Library")
        let inventory = try await engine.resolveDestinations(root: root, rootID: UUID(),
            requestedPaths: [["Movies", "Existing"], ["Series", "Sample (2026)", "Season 01"]])
        #expect(inventory.directories.count == 2)
        #expect(Set(inventory.directories[0].occupantNames) == ["notes.txt", ".hidden"])
        #expect(inventory.directories[0].destination.parentIdentity != nil)
        #expect(inventory.directories[1].destination.parentIdentity == nil)
        #expect(inventory.plannedDirectories.map(\.components) == [["Series"], ["Series", "Sample (2026)"], ["Series", "Sample (2026)", "Season 01"]])
        #expect(!fixture.exists("Library/Series"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.journals.path).isEmpty)
    }

    @Test("Files and companions share one reviewed hierarchy; Undo retains the directories")
    func hierarchyApplyAndUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "video bytes")
        try fixture.write("Inbox/One.en.srt", contents: "subtitle bytes")
        let events = Mutex<[String]>([])
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, _ in
            events.withLock { $0.append(event) }
        })
        let (plan, roots) = try await hierarchyPlan(engine: engine, fixture: fixture)
        #expect(try await engine.preflight(roots: roots, plan: plan).isEmpty)
        let report = try await engine.execute(roots: roots, plan: plan)
        try #require(report.isComplete)
        let observed = events.withLock { $0 }
        #expect(observed.filter { $0 == "afterDirectoryOutcome" }.count == 3)
        let lastCreation = try #require(observed.lastIndex(of: "afterDirectoryOutcome"))
        let firstMedia = try #require(observed.firstIndex(of: "beforeIntent"))
        #expect(lastCreation < firstMedia)
        #expect(try fixture.contents("Library/Series/Sample (2026)/Season 01/One.mkv") == "video bytes")
        #expect(try fixture.contents("Library/Series/Sample (2026)/Season 01/One.en.srt") == "subtitle bytes")
        let undo = try await engine.undoPlan(roots: roots, operationID: report.operationID)
        #expect(undo.plannedDirectories == nil)
        #expect(try await engine.execute(roots: roots, plan: undo).isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "video bytes")
        #expect(try fixture.contents("Inbox/One.en.srt") == "subtitle bytes")
        #expect(fixture.exists("Library/Series/Sample (2026)/Season 01"))
    }

    @Test("A folder appearing after review is never silently adopted")
    func occupiedFolderRace() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "media bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, step in
            if event == "beforeMkdir", step == 1 { try fixture.write("Library/Series/foreign.txt", contents: "foreign bytes") }
        })
        let (plan, roots) = try await hierarchyPlan(engine: engine, fixture: fixture)
        let report = try await engine.execute(roots: roots, plan: plan)
        #expect(!report.isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "media bytes")
        #expect(try fixture.contents("Library/Series/foreign.txt") == "foreign bytes")
        #expect(!fixture.exists("Library/Series/Sample (2026)"))
    }

    @Test("An empty replacement for a just-created parent blocks descendants and every media move", arguments: [
        "afterMkdir", "afterDirectoryOutcome"
    ])
    func createdParentReplacement(event replacementEvent: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "media bytes")
        try fixture.write("Inbox/One.en.srt", contents: "subtitle bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, step in
            if event == replacementEvent, step == 1 {
                try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Library/Series"),
                    to: fixture.root.appendingPathComponent("Library/Displaced"))
                try FileManager.default.createDirectory(at: fixture.root.appendingPathComponent("Library/Series"),
                    withIntermediateDirectories: false)
            }
        })
        let (plan, roots) = try await hierarchyPlan(engine: engine, fixture: fixture)
        let report = try await engine.execute(roots: roots, plan: plan)
        #expect(!report.isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "media bytes")
        #expect(try fixture.contents("Inbox/One.en.srt") == "subtitle bytes")
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("Inbox").path).sorted()
            == ["One.en.srt", "One.mkv"])
        #expect(!fixture.exists("Library/Displaced/Sample (2026)"))
        #expect(!fixture.exists("Library/Series/Sample (2026)"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("Library/Displaced").path).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("Library/Series").path).isEmpty)

        let displaced = try await engine.scan(root: fixture.root.appendingPathComponent("Library/Displaced"),
            request: ScanRequest(rootID: UUID()))
        let replacement = try await engine.scan(root: fixture.root.appendingPathComponent("Library/Series"),
            request: ScanRequest(rootID: UUID()))
        #expect(!displaced.rootIdentity.matchesObject(replacement.rootIdentity))
        let records = try folderExecutionRecords(fixture, operationID: report.operationID)
        #expect(records.count(where: { $0.kind == "directoryIntent" }) == 1)
        #expect(records.allSatisfy { $0.kind != "intent" && $0.kind != "outcome" })
        let outcomes = records.filter { $0.kind == "directoryOutcome" }
        if replacementEvent == "afterMkdir" {
            #expect(outcomes.isEmpty)
        } else {
            try #require(outcomes.count == 1)
            let recordedIdentity = try #require(outcomes.first?.directoryCreation?.createdIdentity)
            #expect(recordedIdentity.matchesObject(displaced.rootIdentity))
            #expect(!recordedIdentity.matchesObject(replacement.rootIdentity))
        }
    }

    @Test("Linked and occupied hierarchy components fail during read-only resolution")
    func invalidExistingComponent() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Library/Movies.txt", contents: "ordinary file")
        try fixture.write("Elsewhere/foreign.txt", contents: "outside")
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("Library/Series"),
            withDestinationURL: fixture.root.appendingPathComponent("Elsewhere"))
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        for path in [["Movies.txt", "Film"], ["Series", "Show"], ["New.app", "Subfolder"]] {
            await #expect(throws: (any Error).self) {
                try await engine.resolveDestinations(root: fixture.root.appendingPathComponent("Library"), rootID: UUID(), requestedPaths: [path])
            }
        }
        #expect(!fixture.exists("Elsewhere/Show"))
        #expect(!fixture.exists("Library/New.app"))
        #expect(try fixture.contents("Library/Movies.txt") == "ordinary file")
    }

    @Test("An incomplete folder graph is rejected before any mutation")
    func missingPrefixCannotBeCreatedImplicitly() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "media bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await hierarchyPlan(engine: engine, fixture: fixture)
        let invalid = RenamePlan(rootID: plan.rootID, rootIdentity: plan.rootIdentity, generation: UUID(), entries: plan.entries,
            additionalRoots: plan.additionalRoots, plannedDirectories: plan.plannedDirectories.map { Array($0.dropFirst()) })
        await #expect(throws: (any Error).self) { try await engine.execute(roots: roots, plan: invalid) }
        #expect(!fixture.exists("Library/Series"))
        #expect(try fixture.contents("Inbox/One.mkv") == "media bytes")
    }

    @Test("Cancellation between directory creations leaves all media at its original path")
    func directoryCancellationPrecedesMedia() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "media bytes")
        let cancellation = FileOperationCancellation()
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: FileSystemHooks { event, step in
            if event == "afterDirectoryOutcome", step == 1 { cancellation.cancel() }
        })
        let (plan, roots) = try await hierarchyPlan(engine: engine, fixture: fixture)
        let report = try await engine.execute(roots: roots, plan: plan, cancellation: cancellation)
        #expect(!report.isComplete)
        #expect(fixture.exists("Library/Series"))
        #expect(!fixture.exists("Library/Series/Sample (2026)"))
        #expect(try fixture.contents("Inbox/One.mkv") == "media bytes")
    }

    private func hierarchyPlan(engine: RenameCoordinator, fixture: FileSystemFixture) async throws -> (RenamePlan, [UUID: URL]) {
        let sourceRoot = fixture.root.appendingPathComponent("Inbox")
        let targetRoot = fixture.root.appendingPathComponent("Library")
        try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
        let source = try await engine.scan(root: sourceRoot, request: ScanRequest(rootID: UUID()))
        let destination = try await engine.resolveDestinations(root: targetRoot, rootID: UUID(),
            requestedPaths: [["Series", "Sample (2026)", "Season 01"]])
        let target = try #require(destination.directories.first?.destination)
        let groupID = UUID()
        let entries = source.files.map { RenameEntry(source: $0, destinationLeaf: $0.leafName, groupID: groupID, destination: target) }
        let plan = RenamePlan(rootID: source.rootID, rootIdentity: source.rootIdentity, generation: UUID(), entries: entries,
            additionalRoots: [.init(id: destination.rootID, identity: destination.rootIdentity)], plannedDirectories: destination.plannedDirectories)
        return (plan, [source.rootID: sourceRoot, destination.rootID: targetRoot])
    }
}

private struct FolderExecutionJournalEvidence: Decodable {
    struct DirectoryCreation: Decodable {
        let createdIdentity: FileIdentity?
    }
    let kind: String
    let directoryCreation: DirectoryCreation?
}

private func folderExecutionRecords(_ fixture: FileSystemFixture, operationID: UUID) throws -> [FolderExecutionJournalEvidence] {
    let data = try Data(contentsOf: fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog"))
    var records: [FolderExecutionJournalEvidence] = []
    var offset = 0
    while offset < data.count {
        try #require(data.count - offset >= 36)
        let length = data[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let end = offset + 36 + Int(length)
        try #require(end <= data.count)
        let payload = data[(offset + 36)..<end]
        try #require(Data(SHA256.hash(data: payload)) == Data(data[(offset + 4)..<(offset + 36)]))
        records.append(try JSONDecoder().decode(FolderExecutionJournalEvidence.self, from: payload))
        offset = end
    }
    return records
}
