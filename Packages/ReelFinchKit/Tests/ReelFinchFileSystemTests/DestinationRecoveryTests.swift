import CryptoKit
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("Destination-aware recovery", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct DestinationRecoveryTests {
    @Test("Legacy history uses its persisted root when the embedded plan omitted it", arguments: [false, true])
    func legacyHeaderRootIdentity(complete: Bool) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "legacy header identity fixture")
        let fault = DestinationRecoveryFault(step: 1, armed: !complete)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let original = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: original)
        try #require(report.isComplete == complete)
        let legacy = RenamePlan(id: original.id, rootID: original.rootID, generation: original.generation,
            entries: original.entries, issues: original.issues, policy: original.policy, createdAt: original.createdAt)
        #expect(legacy.rootIdentity == nil)
        #expect(legacy.validateDigest())
        try replaceSyntheticJournalPlan(fixture: fixture, operationID: report.operationID, plan: legacy)
        let expectedRoot = try #require(original.rootIdentity)
        let history = try #require(try await engine.history().first { $0.id == report.operationID })
        #expect(history.rootID == legacy.rootID)
        #expect(history.requiredRootIDs == [legacy.rootID])
        #expect(history.rootIdentities == [legacy.rootID: expectedRoot])
        #expect(history.isComplete == complete)

        let wrongFolder = fixture.directory.appendingPathComponent("wrong-root", isDirectory: true)
        try FileManager.default.createDirectory(at: wrongFolder, withIntermediateDirectories: false)
        if complete {
            await #expect(throws: (any Error).self) { try await engine.undoPlan(root: wrongFolder, operationID: report.operationID) }
        } else {
            await #expect(throws: (any Error).self) {
                try await engine.recoveryPlan(root: wrongFolder, operationID: report.operationID, direction: .continueRenaming)
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: wrongFolder.path).isEmpty)
        let recovery: RenamePlan
        if complete {
            recovery = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
        } else {
            recovery = try await engine.recoveryPlan(root: fixture.root, operationID: report.operationID, direction: .continueRenaming)
        }
        #expect(recovery.issues.isEmpty)
        #expect(recovery.rootIdentity?.matchesObject(expectedRoot, allowDeviceChange: true) == true)
        #expect(try await engine.execute(root: fixture.root, plan: recovery).isComplete)
        #expect(try fixture.names() == [complete ? "Original.mkv" : "Renamed.mkv"])
        #expect(try fixture.contents(complete ? "Original.mkv" : "Renamed.mkv") == "legacy header identity fixture")
    }

    @Test("Both move stages recover at every write-ahead boundary", arguments: [
        "beforeIntent:1", "afterIntent:1", "beforeRename:1", "afterRename:1", "afterOutcomeWrite:3", "afterOutcomeFlush:3",
        "beforeIntent:2", "afterIntent:2", "beforeRename:2", "afterRename:2", "afterOutcomeWrite:5", "afterOutcomeFlush:5"
    ], [false, true])
    func moveBoundaries(checkpoint: String, restore: Bool) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "addressed boundary fixture")
        let parts = checkpoint.split(separator: ":")
        let value = try #require(Int(parts[1]))
        let fault = DestinationRecoveryFault(step: value, event: String(parts[0]))
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        let recovery = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID,
            direction: restore ? .restoreOriginalNames : .continueRenaming)
        #expect(recovery.issues.isEmpty)
        #expect(try await engine.execute(roots: roots, plan: recovery).isComplete)
        if restore {
            #expect(try fixture.contents("Inbox/Original.mkv") == "addressed boundary fixture")
            #expect(try destinationRecoveryNames(fixture, "Library").isEmpty)
        } else {
            #expect(try fixture.contents("Library/Renamed.mkv") == "addressed boundary fixture")
            #expect(try destinationRecoveryNames(fixture, "Inbox").isEmpty)
        }
    }

    @Test("A same-leaf move records its folder and Undo restores the original address")
    func sameLeafMoveAndUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "same-leaf destination fixture")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["One.mkv": "One.mkv"])
        #expect(plan.canApply)
        let report = try await engine.execute(roots: roots, plan: plan)
        try #require(report.isComplete)
        #expect(report.entries.first?.outcome == .completed)
        #expect(!fixture.exists("Inbox/One.mkv"))
        #expect(try fixture.contents("Library/One.mkv") == "same-leaf destination fixture")
        let history = try #require(try await engine.history().first)
        #expect(history.outcomes.first?.outcome == .completed)
        #expect(history.outcomes.first?.lastRecordedLocation?.parent.rootID == plan.entries.first?.destinationRootID)
        #expect(history.outcomes.first?.lastRecordedLocation?.leafName == "One.mkv")
        let inverse = try await engine.undoPlan(roots: roots, operationID: report.operationID)
        #expect(inverse.entries.first?.source.rootID == plan.entries.first?.destinationRootID)
        #expect(inverse.entries.first?.destinationRootID == plan.rootID)
        #expect(try await engine.execute(roots: roots, plan: inverse).isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "same-leaf destination fixture")
        #expect(!fixture.exists("Library/One.mkv"))
    }

    @Test("An interrupted group reconciles files split between source and destination", arguments: [false, true])
    func partialGroup(restore: Bool) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "group media fixture")
        try fixture.write("Inbox/One.en.srt", contents: "group subtitle fixture")
        let fault = DestinationRecoveryFault(step: 3)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture,
            names: ["One.mkv": "New.mkv", "One.en.srt": "New.en.srt"], groupID: UUID())
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        let recovery = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID,
            direction: restore ? .restoreOriginalNames : .continueRenaming)
        #expect(recovery.issues.isEmpty)
        #expect(Set(recovery.entries.map(\.source.rootID)).count == 2)
        let recovered = try await engine.execute(roots: roots, plan: recovery)
        #expect(recovered.isComplete)
        if restore {
            #expect(try fixture.contents("Inbox/One.mkv") == "group media fixture")
            #expect(try fixture.contents("Inbox/One.en.srt") == "group subtitle fixture")
            #expect(try destinationRecoveryNames(fixture, "Library").isEmpty)
        } else {
            #expect(try fixture.contents("Library/New.mkv") == "group media fixture")
            #expect(try fixture.contents("Library/New.en.srt") == "group subtitle fixture")
            #expect(try destinationRecoveryNames(fixture, "Inbox").isEmpty)
        }
        #expect(try await engine.history().first { $0.id == interrupted.operationID }?.isResolved == true)
        if !restore {
            let inverse = try await engine.undoPlan(roots: roots, operationID: recovered.operationID)
            #expect(try await engine.execute(roots: roots, plan: inverse).isComplete)
            #expect(try fixture.contents("Inbox/One.mkv") == "group media fixture")
            #expect(try fixture.contents("Inbox/One.en.srt") == "group subtitle fixture")
            #expect(try destinationRecoveryNames(fixture, "Library").isEmpty)
        }
    }

    @Test("Restore after an interrupted continuation returns previously completed members too")
    func restoreInterruptedContinuation() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/One.mkv", contents: "continued media fixture")
        try fixture.write("Inbox/One.en.srt", contents: "continued subtitle fixture")
        let fault = DestinationRecoveryFault(step: 3)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture,
            names: ["One.mkv": "New.mkv", "One.en.srt": "New.en.srt"], groupID: UUID())
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        let continuation = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        #expect(continuation.entries.contains { $0.isUnchanged })
        fault.arm(step: 1)
        let interruptedAgain = try await engine.execute(roots: roots, plan: continuation)
        try #require(!interruptedAgain.isComplete)
        let restoration = try await engine.recoveryPlan(roots: roots, operationID: interruptedAgain.operationID, direction: .restoreOriginalNames)
        #expect(restoration.issues.isEmpty)
        #expect(restoration.entries.allSatisfy { $0.destinationRootID == plan.rootID })
        #expect(try await engine.execute(roots: roots, plan: restoration).isComplete)
        #expect(try fixture.contents("Inbox/One.mkv") == "continued media fixture")
        #expect(try fixture.contents("Inbox/One.en.srt") == "continued subtitle fixture")
        #expect(try destinationRecoveryNames(fixture, "Library").isEmpty)
    }

    @Test("Continuing interrupted Undo keeps the inverse folder and filename")
    func interruptedUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "inverse destination fixture")
        let fault = DestinationRecoveryFault(step: 2, armed: false)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        let applied = try await engine.execute(roots: roots, plan: plan)
        try #require(applied.isComplete)
        let inverse = try await engine.undoPlan(roots: roots, operationID: applied.operationID)
        fault.arm()
        let interrupted = try await engine.execute(roots: roots, plan: inverse)
        try #require(!interrupted.isComplete)
        let continuation = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        #expect(continuation.entries.first?.destinationRootID == plan.rootID)
        #expect(continuation.entries.first?.destinationLeaf == "Original.mkv")
        #expect(try await engine.execute(roots: roots, plan: continuation).isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "inverse destination fixture")
        #expect(try destinationRecoveryNames(fixture, "Library").isEmpty)
    }

    @Test("Recovery rejects a replacement destination root without guessing by filename")
    func replacementDestinationRoot() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "root identity fixture")
        let fault = DestinationRecoveryFault(step: 2)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
        try FileManager.default.moveItem(at: library, to: fixture.root.appendingPathComponent("SavedLibrary", isDirectory: true))
        try fixture.write("Library/Renamed.mkv", contents: "foreign replacement fixture")
        await #expect(throws: (any Error).self) {
            try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        }
        #expect(try fixture.contents("SavedLibrary/Renamed.mkv") == "root identity fixture")
        #expect(try fixture.contents("Library/Renamed.mkv") == "foreign replacement fixture")
    }

    @Test("A new destination grant cannot bypass an interrupted move")
    func destinationGrantCannotBypassRecovery() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "interrupted fixture")
        try fixture.write("Library/Unrelated.mkv", contents: "unrelated fixture")
        let fault = DestinationRecoveryFault(step: 1)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        try #require(try await engine.execute(roots: roots, plan: plan).isComplete == false)
        let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
        let scan = try await engine.scan(root: library, request: ScanRequest(rootID: UUID()))
        let source = try #require(scan.files.first { $0.leafName == "Unrelated.mkv" })
        let fresh = RenamePlan(rootID: scan.rootID, rootIdentity: scan.rootIdentity, generation: scan.generation,
            entries: [RenameEntry(source: source, destinationLeaf: "Changed.mkv", groupID: UUID())])
        #expect(try await engine.preflight(root: library, plan: fresh).contains { $0.code == "recoveryRequired" })
        await #expect(throws: (any Error).self) { try await engine.execute(root: library, plan: fresh) }
        #expect(try fixture.contents("Library/Unrelated.mkv") == "unrelated fixture")
    }

    @Test("A new grant for a legacy root cannot bypass recovery in a different child folder")
    func legacyRootGrantCannotBypassRecovery() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "legacy interrupted fixture")
        try fixture.write("Other/Unrelated.mkv", contents: "unrelated legacy-root fixture")
        let fault = DestinationRecoveryFault(step: 1)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let original = try await makePlan(engine: engine, fixture: fixture, names: ["Inbox/Original.mkv": "Renamed.mkv"])
        let interrupted = try await engine.execute(root: fixture.root, plan: original)
        try #require(!interrupted.isComplete)
        let legacy = RenamePlan(id: original.id, rootID: original.rootID, generation: original.generation,
            entries: original.entries, issues: original.issues, policy: original.policy, createdAt: original.createdAt)
        try #require(legacy.rootIdentity == nil && legacy.validateDigest())
        try replaceSyntheticJournalPlan(fixture: fixture, operationID: interrupted.operationID, plan: legacy)

        let journalURL = fixture.journals.appendingPathComponent("\(interrupted.operationID.uuidString).rflog")
        let journalBefore = try Data(contentsOf: journalURL)
        let headerLength = journalBefore.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let header = try #require(try JSONSerialization.jsonObject(with: journalBefore[36..<(36 + Int(headerLength))]) as? [String: Any])
        let persistedPayload = try #require(header["plan"])
        let persistedPlan = try JSONDecoder().decode(RenamePlan.self, from: JSONSerialization.data(withJSONObject: persistedPayload))
        try #require(persistedPlan.rootIdentity == nil && persistedPlan.digest == legacy.digest && persistedPlan.validateDigest())
        let history = try #require(try await engine.history().first { $0.id == interrupted.operationID })
        try #require(!history.isComplete && !history.isResolved)

        let fresh = try await makePlan(engine: engine, fixture: fixture, names: ["Other/Unrelated.mkv": "Changed.mkv"])
        try #require(fresh.canApply && fresh.rootID != legacy.rootID)
        let legacyRoot = try #require(original.rootIdentity)
        let freshRoot = try #require(fresh.rootIdentity)
        try #require(freshRoot.matchesObject(legacyRoot, allowDeviceChange: true))
        let legacyParent = try #require(legacy.entries.first?.source.parentIdentity)
        let freshParent = try #require(fresh.entries.first?.source.parentIdentity)
        try #require(!freshParent.matchesObject(legacyParent, allowDeviceChange: true))
        let rootNames = try fixture.names()
        let inboxNames = try destinationRecoveryNames(fixture, "Inbox")
        let otherNames = try destinationRecoveryNames(fixture, "Other")
        let journalNames = try FileManager.default.contentsOfDirectory(atPath: fixture.journals.path).sorted()
        try #require(inboxNames.count == 1)
        let interruptedLeaf = try #require(inboxNames.first)
        try #require(interruptedLeaf.hasPrefix(".reelfinch-") && !fixture.exists("Inbox/Original.mkv"))

        let issues = try await engine.preflight(root: fixture.root, plan: fresh)
        #expect(issues.map(\.code) == ["recoveryRequired"])
        #expect(try Data(contentsOf: journalURL) == journalBefore)
        let error = await #expect(throws: FileSystemError.self) { try await engine.execute(root: fixture.root, plan: fresh) }
        #expect(error?.localizedDescription == "Resolve this folder's interrupted operation in History before applying another plan.")
        #expect(try Data(contentsOf: journalURL) == journalBefore)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.journals.path).sorted() == journalNames)
        #expect(try fixture.names() == rootNames)
        #expect(try destinationRecoveryNames(fixture, "Inbox") == inboxNames)
        #expect(try destinationRecoveryNames(fixture, "Other") == otherNames)
        #expect(try fixture.contents("Inbox/\(interruptedLeaf)") == "legacy interrupted fixture")
        #expect(try fixture.contents("Other/Unrelated.mkv") == "unrelated legacy-root fixture")
        #expect(fresh.validateDigest() && legacy.digest == persistedPlan.digest)
    }

    @Test("Undo preserves a foreign occupant at the original address")
    func inverseDestinationOccupied() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "moved fixture")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        let applied = try await engine.execute(roots: roots, plan: plan)
        try #require(applied.isComplete)
        try fixture.write("Inbox/Original.mkv", contents: "new foreign fixture")
        let inverse = try await engine.undoPlan(roots: roots, operationID: applied.operationID)
        await #expect(throws: (any Error).self) { try await engine.execute(roots: roots, plan: inverse) }
        #expect(try fixture.contents("Inbox/Original.mkv") == "new foreign fixture")
        #expect(try fixture.contents("Library/Renamed.mkv") == "moved fixture")
    }

    @Test("Destination journals retain verified history across a torn final frame")
    func tornDestinationJournalTail() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Inbox/Original.mkv", contents: "durable destination fixture")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let (plan, roots) = try await destinationRecoveryPlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Renamed.mkv"])
        let applied = try await engine.execute(roots: roots, plan: plan)
        try #require(applied.isComplete)
        let url = fixture.journals.appendingPathComponent("\(applied.operationID.uuidString).rflog")
        let data = try Data(contentsOf: url)
        let headerLength = data.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let header = try #require(try JSONSerialization.jsonObject(with: data[36..<(36 + Int(headerLength))]) as? [String: Any])
        #expect(header["schema"] as? Int == 2)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0, 0, 8]))
        try handle.close()
        let history = try #require(try await engine.history().first)
        #expect(history.isComplete)
        #expect(history.outcomes.first?.lastRecordedLocation?.parent.rootID == plan.entries.first?.destinationRootID)
        let inverse = try await engine.undoPlan(roots: roots, operationID: applied.operationID)
        #expect(try await engine.execute(roots: roots, plan: inverse).isComplete)
        #expect(try fixture.contents("Inbox/Original.mkv") == "durable destination fixture")
    }

    @Test("Overlapping grants locate one physical file without false ambiguity")
    func overlappingGrants() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Library/Original.mkv", contents: "overlapping grant fixture")
        let fault = DestinationRecoveryFault(step: 1)
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: fault.hooks)
        let source = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
        let target = try await engine.scan(root: library, request: ScanRequest(rootID: UUID()))
        let file = try #require(source.files.first)
        let destination = RenameDestination(rootID: target.rootID, parentComponents: [], parentIdentity: target.rootIdentity)
        let plan = RenamePlan(rootID: source.rootID, rootIdentity: source.rootIdentity, generation: source.generation,
            entries: [RenameEntry(source: file, destinationLeaf: "Renamed.mkv", groupID: UUID(), destination: destination)],
            additionalRoots: [RenameRoot(id: target.rootID, identity: target.rootIdentity)])
        let roots = [source.rootID: fixture.root, target.rootID: library]
        let interrupted = try await engine.execute(roots: roots, plan: plan)
        try #require(!interrupted.isComplete)
        let recovery = try await engine.recoveryPlan(roots: roots, operationID: interrupted.operationID, direction: .continueRenaming)
        #expect(recovery.issues.isEmpty)
        #expect(recovery.entries.count == 1)
        #expect(try await engine.execute(roots: roots, plan: recovery).isComplete)
        #expect(try fixture.contents("Library/Renamed.mkv") == "overlapping grant fixture")
        #expect(try destinationRecoveryNames(fixture, "Library") == ["Renamed.mkv"])
    }
}

/// This disposable fixture represents the historical optional-plan-root encoding without changing
/// the durable header's root evidence or the actual observed namespace steps.
private func replaceSyntheticJournalPlan(fixture: FileSystemFixture, operationID: UUID, plan: RenamePlan) throws {
    let url = fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog")
    let bytes = try Data(contentsOf: url)
    let oldLength = bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    let oldEnd = 36 + Int(oldLength)
    var header = try #require(try JSONSerialization.jsonObject(with: bytes[36..<oldEnd]) as? [String: Any])
    try #require(header["schema"] as? Int == 1)
    try #require(header["rootIdentity"] != nil)
    header["plan"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan))
    let payload = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
    var length = UInt32(payload.count).bigEndian
    var modified = withUnsafeBytes(of: &length) { Data($0) }
    modified.append(contentsOf: SHA256.hash(data: payload))
    modified.append(payload)
    modified.append(bytes[oldEnd...])
    try modified.write(to: url)
}

private func destinationRecoveryPlan(engine: RenameCoordinator, fixture: FileSystemFixture,
                                     names: [String: String], groupID: UUID? = nil) async throws -> (RenamePlan, [UUID: URL]) {
    let inbox = fixture.root.appendingPathComponent("Inbox", isDirectory: true)
    let library = fixture.root.appendingPathComponent("Library", isDirectory: true)
    try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    let source = try await engine.scan(root: inbox, request: ScanRequest(rootID: UUID()))
    let target = try await engine.scan(root: library, request: ScanRequest(rootID: UUID()))
    let destination = RenameDestination(rootID: target.rootID, parentComponents: [], parentIdentity: target.rootIdentity)
    let entries = source.files.compactMap { file -> RenameEntry? in
        guard let leaf = names[file.relativePath] else { return nil }
        return RenameEntry(source: file, destinationLeaf: leaf, groupID: groupID ?? UUID(), destination: destination)
    }
    try #require(entries.count == names.count)
    let plan = RenamePlan(rootID: source.rootID, rootIdentity: source.rootIdentity, generation: source.generation, entries: entries,
        additionalRoots: [RenameRoot(id: target.rootID, identity: target.rootIdentity)])
    return (plan, [source.rootID: inbox, target.rootID: library])
}

private func destinationRecoveryNames(_ fixture: FileSystemFixture, _ folder: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent(folder).path).sorted()
}

private final class DestinationRecoveryFault: Sendable {
    private let state: Mutex<(armed: Bool, step: Int)>
    private let eventName: String
    init(step: Int, armed: Bool = true, event: String = "afterRename") {
        state = Mutex((armed: armed, step: step)); eventName = event
    }
    func arm(step: Int? = nil) {
        state.withLock { current in
            current.armed = true
            if let step { current.step = step }
        }
    }
    var hooks: FileSystemHooks {
        FileSystemHooks { [self] event, value in
            guard event == eventName else { return }
            let shouldFail = state.withLock { current in
                guard current.armed, value == current.step else { return false }
                current.armed = false
                return true
            }
            if shouldFail { throw FileSystemError.failure("Injected destination recovery boundary") }
        }
    }
}
