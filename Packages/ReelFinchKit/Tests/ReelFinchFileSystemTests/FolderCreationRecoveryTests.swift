import CryptoKit
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("Folder creation recovery", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct FolderCreationRecoveryTests {
    @Test("Reviewed folders are created once and Undo restores files while retaining the folders", arguments: [
        ["Movie (2024)"], ["Show", "Season 01"], ["Artist", "Album"]
    ])
    func creationAndUndo(components: [String]) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let names = components.first == "Artist"
            ? ["One.flac": "01 - First.flac", "Two.flac": "02 - Second.flac"]
            : ["One.mkv": "Renamed.mkv", "One.en.srt": "Renamed.en.srt"]
        for source in names.keys { try fixture.write("Inbox/\(source)", contents: "fixture bytes for \(source)") }
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture, components: components, names: names)
        let destinationPath = (["Library"] + components).joined(separator: "/")
        let reviewedDigest = plan.digest
        #expect(!fixture.exists(destinationPath))

        let report = try await engine.execute(roots: roots, plan: plan)
        try #require(report.isComplete)
        #expect(report.entries.allSatisfy { $0.outcome == .completed })
        #expect(plan.digest == reviewedDigest)
        #expect(plan.validateDigest())
        #expect(plan.entries.allSatisfy { $0.destination?.parentIdentity == nil })
        #expect(try folderCreationNames(fixture, "Inbox").isEmpty)
        for (source, destination) in names {
            #expect(try fixture.contents("\(destinationPath)/\(destination)") == "fixture bytes for \(source)")
        }
        let records = try folderCreationRecords(fixture, operationID: report.operationID)
        #expect(records.first?.schema == 3)
        #expect(records.first?.plan?.digest == reviewedDigest)
        #expect(records.count(where: { $0.kind == "directoryOutcome" }) == components.count)
        let lastDirectory = try #require(records.lastIndex { $0.kind == "directoryOutcome" })
        let firstMove = try #require(records.firstIndex { $0.kind == "intent" })
        #expect(lastDirectory < firstMove)

        let inverse = try await engine.undoPlan(roots: roots, operationID: report.operationID)
        #expect(inverse.plannedDirectories == nil)
        #expect(try await engine.execute(roots: roots, plan: inverse).isComplete)
        for source in names.keys {
            #expect(try fixture.contents("Inbox/\(source)") == "fixture bytes for \(source)")
        }
        #expect(fixture.exists(destinationPath))
        #expect(try folderCreationNames(fixture, destinationPath).isEmpty)
    }

    @Test("An absent folder or a durably identified folder can continue safely", arguments: [
        "beforeDirectoryIntent", "afterDirectoryIntent", "beforeMkdir", "afterDirectoryOutcome"
    ])
    func resumableCreationBoundary(event: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "resumable creation fixture")
        let fault = FolderCreationRecoveryFault(event: event)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture)
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "resumable creation fixture")
        #expect(fixture.exists("Library/Movie (2024)") == (event == "afterDirectoryOutcome"))
        #expect(try folderCreationRecords(fixture, operationID: interrupted.operationID).allSatisfy { $0.kind != "intent" })

        let recovery = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        #expect(recovery.issues.isEmpty)
        if event == "afterDirectoryOutcome" { #expect(recovery.plannedDirectories == nil) }
        else { #expect(recovery.plannedDirectories?.count == 1) }
        let recovered = try await engine.execute(roots: roots, plan: recovery)
        #expect(recovered.isComplete)
        #expect(try fixture.contents("Library/Movie (2024)/Renamed.mkv") == "resumable creation fixture")
        #expect(try folderCreationNames(fixture, "Inbox").isEmpty)
        #expect(try await engine.history().first { $0.id == interrupted.operationID }?.isResolved == true)
        let inverse = try await engine.undoPlan(roots: roots, operationID: recovered.operationID)
        #expect(try await engine.execute(roots: roots, plan: inverse).isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "resumable creation fixture")
        #expect(try folderCreationNames(fixture, "Library/Movie (2024)").isEmpty)
    }

    @Test("An unrecorded created folder is never adopted and untouched sources can be restored", arguments: [
        "afterMkdir", "afterDirectorySync", "beforeDirectoryOutcome"
    ])
    func unknownCreatedDirectory(event: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "unknown folder fixture")
        let fault = FolderCreationRecoveryFault(event: event)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture)
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        #expect(fixture.exists("Library/Movie (2024)"))
        let records = try folderCreationRecords(fixture, operationID: interrupted.operationID)
        #expect(records.contains { $0.kind == "directoryIntent" })
        #expect(records.allSatisfy { $0.kind != "directoryOutcome" && $0.kind != "intent" })
        await #expect(throws: (any Error).self) {
            try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        }
        #expect(try fixture.contents("Inbox/Original.mkv") == "unknown folder fixture")

        // Restore may reconcile untouched source identities without claiming ownership of this folder.
        try fixture.write("Library/Movie (2024)/Foreign.txt", contents: "retained foreign folder contents")
        let restoration = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .restoreOriginalNames)
        #expect(restoration.issues.isEmpty)
        #expect(restoration.plannedDirectories == nil)
        #expect(restoration.entries.allSatisfy { $0.isUnchanged })
        #expect(try await engine.execute(roots: roots, plan: restoration).isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "unknown folder fixture")
        #expect(try fixture.contents("Library/Movie (2024)/Foreign.txt") == "retained foreign folder contents")
        #expect(!fixture.exists("Library/Movie (2024)/Renamed.mkv"))
        #expect(try await engine.history().first { $0.id == interrupted.operationID }?.isResolved == true)
    }

    @Test("Nested recovery reuses the verified prefix and creates only the missing child")
    func nestedCreationRecovery() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "nested folder fixture")
        let fault = FolderCreationRecoveryFault(event: "beforeMkdir", step: 2)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture, components: ["Show", "Season 01"])
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        #expect(fixture.exists("Library/Show"))
        #expect(!fixture.exists("Library/Show/Season 01"))
        let prefix = fixture.root.appendingPathComponent("Library/Show", isDirectory: true)
        let before = try await engine.scan(root: prefix, request: ScanRequest(rootID: UUID()))
        let recovery = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        #expect(recovery.issues.isEmpty)
        let pending = try #require(recovery.plannedDirectories)
        #expect(pending.count == 1)
        #expect(pending.first?.components == ["Show", "Season 01"])
        #expect(pending.first?.ancestorComponents == ["Show"])
        #expect(pending.first?.ancestorIdentity.matchesObject(before.rootIdentity, allowDeviceChange: true) == true)
        let recovered = try await engine.execute(roots: roots, plan: recovery)
        #expect(recovered.isComplete)
        let after = try await engine.scan(root: prefix, request: ScanRequest(rootID: UUID()))
        #expect(before.rootIdentity.matchesObject(after.rootIdentity, allowDeviceChange: true))
        #expect(try folderCreationRecords(fixture, operationID: recovered.operationID).count(where: { $0.kind == "directoryOutcome" }) == 1)
        #expect(try fixture.contents("Library/Show/Season 01/Renamed.mkv") == "nested folder fixture")
        #expect(try folderCreationNames(fixture, "Inbox").isEmpty)
    }

    @Test("A foreign folder appearing at mkdir is preserved and never adopted")
    func concurrentDirectoryCreation() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "raced folder source fixture")
        let injected = Mutex(false)
        let hooks = FileSystemHooks { event, step in
            guard event == "beforeMkdir", step == 1 else { return }
            let shouldCreate = injected.withLock { value in
                guard !value else { return false }
                value = true
                return true
            }
            if shouldCreate { try fixture.write("Library/Movie (2024)/Foreign.txt", contents: "foreign race fixture") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture)
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        #expect(injected.withLock { $0 })
        #expect(try folderCreationRecords(fixture, operationID: interrupted.operationID).allSatisfy { $0.kind != "directoryOutcome" && $0.kind != "intent" })
        await #expect(throws: (any Error).self) {
            try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        }
        let restoration = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .restoreOriginalNames)
        #expect(restoration.entries.allSatisfy { $0.isUnchanged })
        #expect(try await engine.execute(roots: roots, plan: restoration).isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "raced folder source fixture")
        #expect(try fixture.contents("Library/Movie (2024)/Foreign.txt") == "foreign race fixture")
        #expect(!fixture.exists("Library/Movie (2024)/Renamed.mkv"))
    }

    @Test("A replacement for a durably identified directory blocks Continue without changing either directory")
    func replacementCreatedDirectory() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "replaced folder source fixture")
        let fault = FolderCreationRecoveryFault(event: "afterDirectoryOutcome")
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture)
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        #expect(try folderCreationRecords(fixture, operationID: interrupted.operationID).contains { $0.kind == "directoryOutcome" })
        try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Library/Movie (2024)"),
            to: fixture.root.appendingPathComponent("Library/Saved Movie"))
        try fixture.write("Library/Movie (2024)/Foreign.txt", contents: "replacement directory fixture")
        await #expect(throws: (any Error).self) {
            try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        }
        let restoration = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .restoreOriginalNames)
        #expect(try await engine.execute(roots: roots, plan: restoration).isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "replaced folder source fixture")
        #expect(try fixture.contents("Library/Movie (2024)/Foreign.txt") == "replacement directory fixture")
        #expect(try folderCreationNames(fixture, "Library/Saved Movie").isEmpty)
        #expect(!fixture.exists("Library/Movie (2024)/Renamed.mkv"))
    }

    @Test("Restore cannot bypass a replaced folder once a file intent exists")
    func changedDirectoryAfterFileIntent() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "staged media fixture")
        let fault = FolderCreationRecoveryFault(event: "afterRename")
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await folderCreationPlan(engine: engine, fixture: fixture)
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        #expect(try folderCreationRecords(fixture, operationID: interrupted.operationID).contains { $0.kind == "intent" })
        let staged = try #require(try folderCreationNames(fixture, "Inbox").first)
        #expect(staged.hasPrefix(".reelfinch-"))
        try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Library/Movie (2024)"),
            to: fixture.root.appendingPathComponent("Library/Saved Movie"))
        try fixture.write("Library/Movie (2024)/Foreign.txt", contents: "replacement after file intent")
        for direction in [RecoveryDirection.continueRenaming, .restoreOriginalNames] {
            await #expect(throws: (any Error).self) {
                try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: direction)
            }
        }
        #expect(try fixture.contents("Inbox/\(staged)") == "staged media fixture")
        #expect(try fixture.contents("Library/Movie (2024)/Foreign.txt") == "replacement after file intent")
        #expect(try folderCreationNames(fixture, "Library/Saved Movie").isEmpty)
        #expect(try await engine.history().first { $0.id == interrupted.operationID }?.isResolved == false)
    }
}

private func folderCreationPlan(engine: RenameCoordinator, fixture: FileSystemFixture,
                                components: [String] = ["Movie (2024)"],
                                names: [String: String] = ["Original.mkv": "Renamed.mkv"]) async throws -> (RenamePlan, [UUID: URL]) {
    try #require(!components.isEmpty)
    let inbox = fixture.root.appendingPathComponent("Inbox", isDirectory: true)
    let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
    try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    let source = try await engine.scan(root: inbox, request: ScanRequest(rootID: UUID()))
    let target = try await engine.scan(root: library, request: ScanRequest(rootID: UUID()))
    let destination = RenameDestination(rootID: target.rootID, parentComponents: components, parentIdentity: nil)
    let groupID = UUID()
    let entries = source.files.compactMap { file -> RenameEntry? in
        guard let leaf = names[file.relativePath] else { return nil }
        return RenameEntry(source: file, destinationLeaf: leaf, groupID: groupID, destination: destination)
    }
    try #require(entries.count == names.count)
    let directories = (1...components.count).map { length in
        PlannedDirectory(rootID: target.rootID, components: Array(components.prefix(length)),
            ancestorComponents: [], ancestorIdentity: target.rootIdentity)
    }
    let plan = RenamePlan(rootID: source.rootID, rootIdentity: source.rootIdentity, generation: source.generation, entries: entries,
        additionalRoots: [RenameRoot(id: target.rootID, identity: target.rootIdentity)], plannedDirectories: directories)
    return (plan, [source.rootID: inbox, target.rootID: library])
}

private func folderCreationNames(_ fixture: FileSystemFixture, _ path: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent(path).path).sorted()
}

private struct FolderCreationJournalEvidence: Decodable {
    let schema: Int
    let kind: String
    let plan: RenamePlan?
}

/// Independently reads the fixture's complete frames to verify folder-before-media ordering.
private func folderCreationRecords(_ fixture: FileSystemFixture, operationID: UUID) throws -> [FolderCreationJournalEvidence] {
    let data = try Data(contentsOf: fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog"))
    var records: [FolderCreationJournalEvidence] = []
    var offset = 0
    while offset < data.count {
        try #require(data.count - offset >= 36)
        let length = data[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let end = offset + 36 + Int(length)
        try #require(end <= data.count)
        let payload = data[(offset + 36)..<end]
        try #require(Data(SHA256.hash(data: payload)) == Data(data[(offset + 4)..<(offset + 36)]))
        records.append(try JSONDecoder().decode(FolderCreationJournalEvidence.self, from: payload))
        offset = end
    }
    return records
}

private final class FolderCreationRecoveryFault: Sendable {
    private let armed = Mutex(true)
    private let event: String
    private let step: Int
    init(event: String, step: Int = 1) { self.event = event; self.step = step }
    var hooks: FileSystemHooks {
        FileSystemHooks { [self] event, step in
            guard event == self.event, step == self.step else { return }
            let shouldFail = armed.withLock { value in
                guard value else { return false }
                value = false
                return true
            }
            if shouldFail { throw FileSystemError.failure("Injected folder creation recovery boundary") }
        }
    }
}
