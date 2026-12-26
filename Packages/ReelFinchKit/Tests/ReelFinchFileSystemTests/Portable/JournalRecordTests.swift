import Foundation
import Testing
import ReelFinchDomain
@testable import ReelFinchFileSystem

@Suite("Portable production journal frames and history")
struct JournalRecordTests {
    private let fixture = HistoryFixture()

    @Test(arguments: [1, 2, 3])
    func existingSchemasRoundTripWithoutChangingThePlanDigest(schema: Int) throws {
        let plan = fixture.plan(legacy: schema == 1)
        let header = fixture.header(plan, schema: schema)
        let records = fixture.completed(header)
        let bytes = try fixture.bytes(records)
        let headerLength = Int(bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) })
        let payload = bytes[36..<(36 + headerLength)]
        #expect(evidenceDigest(payload) == Array(bytes[4..<36]))
        let journal = try JournalContents.decode(bytes, operationID: header.operationID)
        let readPlan = try #require(journal.header.plan)
        #expect(readPlan.digest == plan.digest)
        #expect(readPlan.validateDigest())
        #expect((readPlan.rootIdentity == nil) == (schema == 1))
        #expect(journal.validBytes == bytes.count)
        #expect(journal.isComplete && !journal.isResolved)
        let result = try #require(journal.entryResults.first)
        #expect(result.outcome == .completed)
        #expect(result.lastRecordedLeaf == "B.mkv")
        #expect((result.lastRecordedLocation == nil) == (schema == 1))
    }

    @Test
    func pendingIntentsAndStagingAreNeverReportedAsFinished() throws {
        let header = fixture.header(fixture.plan())
        let records = fixture.completed(header)
        let untouched = try #require(fixture.decode([header]).entryResults.first)
        #expect(untouched.outcome == .notStarted && untouched.lastRecordedLeaf == "A.mkv")
        let pending = try #require(fixture.decode(Array(records.prefix(2))).entryResults.first)
        #expect(pending.outcome == .recoveryRequired && pending.lastRecordedLeaf == "A.mkv")
        let staging = try #require(fixture.decode(Array(records.prefix(4))).entryResults.first)
        #expect(staging.outcome == .recoveryRequired)
        #expect(staging.lastRecordedLeaf == records[2].to)
    }

    @Test
    func incompleteTailRetainsOnlyTheVerifiedPrefix() throws {
        let header = fixture.header(fixture.plan())
        let records = fixture.completed(header)
        let prefix = try fixture.bytes(Array(records.dropLast()))
        let complete = try #require(records.last).encodedFrame()
        for length in [1, 4, 16, 35, 36, complete.count - 1] {
            let journal = try JournalContents.decode(prefix + complete.prefix(length), operationID: header.operationID)
            #expect(!journal.isComplete && journal.validBytes == prefix.count)
            #expect(journal.entryResults.first?.outcome == .completed)
        }
        var badTail = complete
        badTail[4] ^= 1
        let previous = try JournalContents.decode(prefix + badTail, operationID: header.operationID)
        #expect(previous.validBytes == prefix.count)
        #expect(throws: FileSystemError.self) {
            try JournalContents.decode(prefix + badTail + complete, operationID: header.operationID)
        }
    }

    @Test
    func corruptOrMisaddressedFramesCannotAuthorizeRecovery() throws {
        let header = fixture.header(fixture.plan())
        let bytes = try header.encodedFrame()
        #expect(throws: FileSystemError.self) { try JournalContents.decode(Data(), operationID: header.operationID) }
        #expect(throws: FileSystemError.self) { try JournalContents.decode(bytes, operationID: UUID()) }
        #expect(throws: FileSystemError.self) { try fixture.decode([header, header]) }
        #expect(throws: FileSystemError.self) { try fixture.decode([header, fixture.record(header, "stopped", 3)]) }
        #expect(throws: FileSystemError.self) { try fixture.decode([fixture.header(fixture.plan(), schema: 4)]) }
        let invalidLength = Data([255, 255, 255, 255] + Array(repeating: 0, count: 32))
        #expect(throws: FileSystemError.self) {
            try JournalContents.decode(bytes + invalidLength, operationID: header.operationID)
        }
        let sliced = (Data([0]) + bytes).dropFirst()
        #expect(try JournalContents.decode(sliced, operationID: header.operationID).validBytes == bytes.count)
    }

    @Test
    func destinationAwareFramesRequireBothVerifiedParents() throws {
        let other = RenameDestination(rootID: fixture.rootID, parentComponents: ["Movies"], parentIdentity: fixture.identity(5))
        let plan = fixture.plan(directory: other)
        let header = fixture.header(plan, schema: 2)
        let records = fixture.completed(header)
        let result = try #require(fixture.decode(records).entryResults.first)
        #expect(result.lastRecordedLocation?.parent == other && result.outcome == .completed)
        var incomplete = records
        incomplete[4].toParent = nil
        #expect(throws: FileSystemError.self) { try fixture.decode(incomplete) }
        #expect(throws: FileSystemError.self) { try fixture.decode([fixture.header(plan, schema: 1)]) }
    }

    @Test(arguments: [1, 2, 3])
    func onlyMatchingIntentsCanBeReportedAsOutcomes(schema: Int) throws {
        let header = fixture.header(fixture.plan(legacy: schema == 1), schema: schema)
        let observed = fixture.move(header, "outcome", 2, from: "A.mkv", to: "B.mkv")
        #expect(throws: FileSystemError.self) { try fixture.decode([header, observed]) }
        let intent = fixture.move(header, "intent", 2, from: "A.mkv", to: "B.mkv")
        let wrongLeaf = fixture.move(header, "outcome", 3, from: "A.mkv", to: "b.mkv")
        #expect(throws: FileSystemError.self) { try fixture.decode([header, intent, wrongLeaf]) }
        var changed = fixture.completed(header)
        changed[1].expected = fixture.identity(42, mtime: 9)
        #expect(throws: FileSystemError.self) { try fixture.decode(changed) }
        let resolved = try fixture.decode([header, intent, fixture.record(header, "resolved", 3, related: UUID())])
        #expect(resolved.isResolved && !resolved.isComplete)
        #expect(resolved.entryResults.first?.outcome == .recoveryRequired)
    }

    @Test
    func exactRecordedAddressesMustAgreeEvenOnCaseInsensitiveVolumes() throws {
        let destination = RenameDestination(rootID: fixture.rootID, parentComponents: ["Movies"], parentIdentity: fixture.identity(8))
        let header = fixture.header(fixture.plan(directory: destination), schema: 2)
        var frames = fixture.completed(header)
        frames[4].toParent = sourceDirectory(header.plan!.entries[0].source)
        #expect(throws: FileSystemError.self) { try fixture.decode(frames) }
        let composed = fixture.move(header, "intent", 2, from: "A.mkv", to: "Café.mkv", parent: destination)
        let decomposed = fixture.move(header, "outcome", 3, from: "A.mkv", to: "Cafe\u{301}.mkv", parent: destination)
        #expect(throws: FileSystemError.self) { try fixture.decode([header, composed, decomposed]) }
    }

    @Test
    func terminalAndUnknownRecordsCannotExtendTheReviewedOperation() throws {
        let header = fixture.header(fixture.plan())
        let records = fixture.completed(header)
        let count = records.count + 1
        #expect(throws: FileSystemError.self) { try fixture.decode([header, fixture.record(header, "futureMove", 2)]) }
        var duplicate = fixture.record(header, "componentComplete", 2)
        duplicate.plan = fixture.plan()
        #expect(throws: FileSystemError.self) { try fixture.decode([header, duplicate]) }
        let late = fixture.move(header, "intent", count, from: "B.mkv", to: "C.mkv")
        #expect(throws: FileSystemError.self) { try fixture.decode(records + [late]) }
        let marker = fixture.record(header, "resolved", count, related: UUID())
        #expect(try fixture.decode(records + [marker]).isResolved)
        #expect(throws: FileSystemError.self) {
            try fixture.decode(records + [marker, fixture.record(header, "complete", count + 1)])
        }
    }

    @Test
    func folderCreationMustBeProvenBeforeRecordingAnyMediaStep() throws {
        let ancestor = RenameDestination(rootID: fixture.rootID, parentComponents: [], parentIdentity: fixture.root)
        let path = ["Movies"]
        let folder = PlannedDirectory(rootID: fixture.rootID, components: path, ancestorComponents: [], ancestorIdentity: fixture.root)
        let target = RenameDestination(rootID: fixture.rootID, parentComponents: path, parentIdentity: nil)
        let created = RenameDestination(rootID: fixture.rootID, parentComponents: path, parentIdentity: fixture.identity(8))
        let plan = fixture.plan(directory: target, planned: [folder])
        let header = fixture.header(plan, schema: 3)
        let id = UUID()
        var create = fixture.record(header, "directoryIntent", 2)
        create.directoryCreation = .init(id: id, parent: ancestor, leafName: "Movies", createdIdentity: nil)
        var done = fixture.record(header, "directoryOutcome", 3)
        done.directoryCreation = .init(id: id, parent: ancestor, leafName: "Movies", createdIdentity: created.parentIdentity)
        let pending = try fixture.decode([header, create])
        #expect(pending.pendingDirectoryCreations.map(\.id) == [id])
        let early = fixture.move(header, "intent", 3, from: "A.mkv", to: "B.mkv", parent: created)
        #expect(throws: FileSystemError.self) { try fixture.decode([header, create, early]) }
        #expect(throws: FileSystemError.self) { try fixture.decode([header, create, fixture.record(header, "complete", 3)]) }
        let intent = fixture.move(header, "intent", 4, from: "A.mkv", to: "B.mkv", parent: created)
        let outcome = fixture.move(header, "outcome", 5, from: "A.mkv", to: "B.mkv", parent: created)
        let journal = try fixture.decode([header, create, done, intent, outcome, fixture.record(header, "complete", 6)])
        #expect(journal.pendingDirectoryCreations.isEmpty)
        #expect(journal.directoryIdentities[folder.id] == created.parentIdentity)
        #expect(journal.entryResults.first?.outcome == .completed)
    }
}
