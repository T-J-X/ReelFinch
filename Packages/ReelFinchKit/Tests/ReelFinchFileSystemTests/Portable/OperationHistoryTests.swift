import Foundation
import Testing
import ReelFinchDomain
@testable import ReelFinchFileSystem

@Suite("Reviewed recovery and Undo history")
struct OperationHistoryTests {
    private let fixture = HistoryFixture()

    private func complete(_ plan: RenamePlan, time: TimeInterval, parent: UUID? = nil,
                          origin: UUID? = nil) throws -> JournalContents {
        let header = fixture.header(plan, schema: origin == nil ? 1 : 2, time: time, parent: parent, restoration: origin)
        return try fixture.decode(fixture.completed(header))
    }

    @Test
    func aNoOpRestoreRetiresBothTheInterruptedParentAndItsOlderContinuePreview() throws {
        let header = fixture.header(fixture.plan(legacy: true))
        let initial = try fixture.decode([header])
        let history = try OperationHistory([initial])
        let reviewed = try history.review(of: initial.operationID, undo: false)
        #expect(try history.review(of: initial.operationID, undo: false) == reviewed)
        let continuation = fixture.plan()
        let prepared = PreparedRecovery(review: reviewed, digest: continuation.digest, restorationOperationID: initial.operationID)
        let allowed = try history.permittedOperations(for: continuation, preparation: prepared)
        #expect(allowed == [initial.operationID])
        #expect(!history.requiresRecovery(before: continuation, permitting: allowed))
        #expect(history.requiresRecovery(before: continuation, permitting: []))

        // A durable completed child is sufficient if the process stopped before appending "resolved".
        let restored = try complete(fixture.plan("A.mkv", "A.mkv"), time: 1,
                                    parent: initial.operationID, origin: initial.operationID)
        let current = try OperationHistory([restored, initial])
        #expect(!initial.isResolved && current.isResolved(initial))
        #expect(!current.requiresRecovery(before: fixture.plan(), permitting: []))
        #expect(throws: FileSystemError.self) { try current.permittedOperations(for: continuation, preparation: prepared) }
        #expect(throws: FileSystemError.self) { try current.review(of: initial.operationID, undo: false) }
        #expect(throws: FileSystemError.self) { try current.review(of: restored.operationID, undo: false) }
    }

    @Test
    func interruptedChildrenMustBeRecoveredBeforeTheirAncestors() throws {
        let first = fixture.header(fixture.plan())
        let parent = try fixture.decode([first])
        let child = fixture.header(fixture.plan(), schema: 2, time: 1,
                                   parent: first.operationID, restoration: first.operationID)
        let interrupted = try fixture.decode([child])
        let history = try OperationHistory([interrupted, parent])
        #expect(!history.isResolved(parent))
        #expect(throws: FileSystemError.self) { try history.review(of: parent.operationID, undo: false) }
        #expect(throws: FileSystemError.self) { try history.review(of: child.operationID, undo: true) }
        let review = try history.review(of: child.operationID, undo: false)
        #expect(review.familyIDs == [parent.operationID, child.operationID])
        #expect(!history.requiresRecovery(before: fixture.plan(), permitting: review.familyIDs))
        let last = try complete(fixture.plan(), time: 2, parent: child.operationID, origin: first.operationID)
        let marked = try fixture.decode([first, fixture.record(first, "resolved", 2, related: last.operationID)])
        let final = try OperationHistory([last, marked, interrupted])
        #expect(final.isResolved(marked) && final.isResolved(interrupted))
        #expect(!final.isResolved(last))
        #expect(try final.review(of: last.operationID, undo: true).familyIDs.count == 3)
    }

    @Test
    func reusedPlansAndSubstitutedRecoveryDigestsAreRejected() throws {
        let first = fixture.plan()
        let done = try complete(first, time: 0)
        let history = try OperationHistory([done])
        #expect(throws: FileSystemError.self) { try history.permittedOperations(for: first, preparation: nil) }
        let inverse = fixture.plan("B.mkv", "A.mkv")
        let review = try history.review(of: done.operationID, undo: true)
        let preparation = PreparedRecovery(review: review, digest: inverse.digest, restorationOperationID: nil)
        #expect(try history.permittedOperations(for: inverse, preparation: preparation) == [done.operationID])
        #expect(throws: FileSystemError.self) {
            try history.permittedOperations(for: fixture.plan("B.mkv", "Other.mkv"), preparation: preparation)
        }
    }

    @Test
    func aRoundTripInSeparateOperationsBlocksBothExistingAndFreshEarlierUndo() throws {
        let first = try complete(fixture.plan(), time: 0)
        let inverse = fixture.plan("B.mkv", "A.mkv")
        let original = try OperationHistory([first])
        let preparation = PreparedRecovery(review: try original.review(of: first.operationID, undo: true),
                                           digest: inverse.digest, restorationOperationID: nil)
        let away = try complete(fixture.plan("B.mkv", "C.mkv", device: 8, grant: UUID()), time: 10)
        let back = try complete(fixture.plan("C.mkv", "B.mkv", device: 8, grant: UUID()), time: 20)
        let current = try OperationHistory([away, back, first])
        #expect(throws: FileSystemError.self) { try current.permittedOperations(for: inverse, preparation: preparation) }
        #expect(throws: FileSystemError.self) { try current.review(of: first.operationID, undo: true) }
        #expect(current.actionBlock(for: back.operationID) == nil)
    }

    @Test
    func anIndependentUndoAllowsFreshEarlierReviewButNeverRevivesTheOldPreview() throws {
        let first = try complete(fixture.plan(), time: 0)
        let history = try OperationHistory([first])
        let review = try history.review(of: first.operationID, undo: true)
        let inverse = fixture.plan("B.mkv", "A.mkv")
        let prepared = PreparedRecovery(review: review, digest: inverse.digest, restorationOperationID: nil)
        let away = try complete(fixture.plan("B.mkv", "C.mkv"), time: 1)
        let returned = try complete(fixture.plan("C.mkv", "B.mkv"), time: 2, parent: away.operationID)
        let current = try OperationHistory([returned, away, first])
        #expect(throws: FileSystemError.self) { try current.permittedOperations(for: inverse, preparation: prepared) }
        let fresh = try current.review(of: first.operationID, undo: true)
        #expect(fresh != review && fresh.familyIDs == [first.operationID])
    }

    @Test
    func aCompletedContinuationWithNoRemainingMovesStillDependsOnTheForwardOperation() throws {
        let earlier = try complete(fixture.plan("Start.mkv", "A.mkv"), time: 0)
        let header = fixture.header(fixture.plan(), time: 1)
        let stopped = try fixture.decode(Array(fixture.completed(header).dropLast()))
        let continuation = try complete(fixture.plan("B.mkv", "B.mkv"), time: 2,
                                        parent: stopped.operationID, origin: stopped.operationID)
        let history = try OperationHistory([stopped, earlier, continuation])
        #expect(history.actionBlock(for: earlier.operationID) != nil)
        #expect(try history.review(of: continuation.operationID, undo: true).familyIDs.count == 2)
        #expect(history.isResolved(stopped))
    }

    @Test
    func unrelatedMovesAndUnchangedRowsDoNotInvalidateUndo() throws {
        let first = try complete(fixture.plan(), time: 0)
        let earlier = try OperationHistory([first]).review(of: first.operationID, undo: true)
        let sameFolder = try complete(fixture.plan("C.mkv", "D.mkv", inode: 33), time: 1)
        let untouched = try complete(fixture.plan("B.mkv", "B.mkv"), time: 2)
        let history = try OperationHistory([untouched, sameFolder, first])
        #expect(try history.review(of: first.operationID, undo: true) == earlier)
    }

    @Test
    func unknownOrConflictingAncestryCannotResolveAnotherOperation() throws {
        let head = fixture.header(fixture.plan())
        let parent = try fixture.decode([head])
        let first = try complete(fixture.plan(), time: 1, parent: head.operationID)
        let second = try complete(fixture.plan(), time: 2, parent: head.operationID)
        #expect(throws: FileSystemError.self) { try OperationHistory([first]) }
        #expect(throws: FileSystemError.self) { try OperationHistory([parent, first, second]) }
        let wrongFile = try complete(fixture.plan(inode: 99), time: 1, parent: head.operationID)
        #expect(throws: FileSystemError.self) { try OperationHistory([parent, wrongFile]) }
        let changed = try complete(fixture.plan(mtime: 4), time: 1, parent: head.operationID)
        #expect(throws: FileSystemError.self) { try OperationHistory([parent, changed]) }
        let wrongRoot = try complete(fixture.plan(grant: UUID()), time: 1, parent: head.operationID)
        #expect(throws: FileSystemError.self) { try OperationHistory([parent, wrongRoot]) }
        let wrongOrigin = try complete(fixture.plan(), time: 1, parent: head.operationID, origin: UUID())
        #expect(throws: FileSystemError.self) { try OperationHistory([parent, wrongOrigin]) }
        let falseMarker = try fixture.decode([head, fixture.record(head, "resolved", 2, related: UUID())])
        #expect(throws: FileSystemError.self) { try OperationHistory([falseMarker]) }
        let cycle = fixture.header(fixture.plan(), id: head.operationID, parent: head.operationID)
        #expect(throws: FileSystemError.self) { try OperationHistory([fixture.decode([cycle])]) }
        let falseComplete = try fixture.decode([head, fixture.record(head, "complete", 2)])
        #expect(throws: FileSystemError.self) { try OperationHistory([falseComplete]) }
    }

    @Test
    func unresolvedFilesStillOverlapAfterAMoveToAnUnrelatedGrant() throws {
        let initial = try fixture.decode([fixture.header(fixture.plan())])
        let history = try OperationHistory([initial])
        let newRoot = UUID()
        let folder = fixture.identity(600)
        func fresh(_ inode: UInt64) -> RenamePlan {
            let file = FileSnapshot(rootID: newRoot, relativeComponents: ["Elsewhere.mkv"],
                                    identity: fixture.identity(inode, device: 9), parentIdentity: folder)
            let entry = RenameEntry(source: file, destinationLeaf: "Proposed.mkv", groupID: file.id)
            return RenamePlan(rootID: newRoot, rootIdentity: folder, generation: UUID(), entries: [entry])
        }
        #expect(history.requiresRecovery(before: fresh(42), permitting: []))
        #expect(!history.requiresRecovery(before: fresh(43), permitting: []))
    }

    @Test
    func exactFinalAddressIsRequiredForUndoIncludingNewFolders() throws {
        let target = RenameDestination(rootID: fixture.rootID, parentComponents: ["Movies"], parentIdentity: nil)
        let plan = fixture.plan("A.mkv", "Café.mkv", directory: target)
        let entry = try #require(plan.entries.first)
        let key = directoryAddressKey(rootID: fixture.rootID, components: ["Movies"])
        let created = [key: fixture.identity(22)]
        func location(_ leaf: String, inode: UInt64 = 22) -> RecordedFileLocation {
            let parent = RenameDestination(rootID: UUID(), parentComponents: [], parentIdentity: fixture.identity(inode, device: 4))
            return .init(parent: parent, leafName: leaf)
        }
        #expect(isRecordedDestination(location("Café.mkv"), for: entry, created: created))
        #expect(!isRecordedDestination(location("Café.mkv"), for: entry, created: [:]))
        #expect(!isRecordedDestination(location("Cafe\u{301}.mkv"), for: entry, created: created))
        #expect(!isRecordedDestination(location("CAFÉ.mkv"), for: entry, created: created))
        #expect(!isRecordedDestination(location("A.mkv", inode: 2), for: entry, created: created))
        #expect(!isRecordedDestination(location("Café.mkv", inode: 23), for: entry, created: created))
    }
}
