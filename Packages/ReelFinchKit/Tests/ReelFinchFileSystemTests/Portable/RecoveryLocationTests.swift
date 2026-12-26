import Foundation
import Testing
import ReelFinchDomain
@testable import ReelFinchFileSystem

@Suite("Indexed recovery evidence")
struct RecoveryLocationTests {
    private let fixture = HistoryFixture()

    @Test
    func legacyStagingAncestryRetainsTheOriginalSourceAndEveryObservedStep() throws {
        let header = fixture.header(fixture.plan(legacy: true))
        let first = try fixture.decode(Array(fixture.completed(header).prefix(3)))
        let staging = try #require(first.records.last?.to)
        let retry = fixture.plan(staging, "B.mkv")
        let child = try fixture.decode([fixture.header(retry, time: 1, parent: first.operationID)])
        let history = try OperationHistory([first, child])
        let index = try RecoveryLocations(selected: child, family: history.journals, created: [:], sourcesOnly: false)
        let source = try #require(retry.entries.first?.source)
        let original = try index.originalLocation(for: source, origin: child.operationID)
        #expect(original.leafName == "A.mkv" && original.parent.parentIdentity == fixture.root)
        let candidates = try index.candidateFolders(for: source)
        #expect(candidates.count == 1)
        #expect(candidates.first?.names == Set(["A.mkv", "B.mkv", staging].map { Data($0.utf8) }))
        #expect(throws: FileSystemError.self) { try index.originalLocation(for: source, origin: UUID()) }
    }

    @Test
    func overlappingGrantsKeepEachPathButShareOnlyExactPhysicalNames() throws {
        let alternate = RenameDestination(rootID: UUID(), parentComponents: ["Alias"], parentIdentity: fixture.root)
        let from = "Cafe\u{301}.mkv"
        let to = "Café.mkv"
        let plan = fixture.plan(from, to, directory: alternate)
        let header = fixture.header(plan, schema: 2)
        let journal = try fixture.decode([header])
        let index = try RecoveryLocations(selected: journal, family: [journal], created: [:], sourcesOnly: false)
        let source = try #require(plan.entries.first?.source)
        let candidates = try index.candidateFolders(for: source)
        #expect(candidates.map(\.parent.rootID) == [fixture.rootID, alternate.rootID])
        #expect(candidates.allSatisfy { $0.names == Set([Data(from.utf8), Data(to.utf8)]) })
        let untouched = try RecoveryLocations(selected: journal, family: [journal], created: [:], sourcesOnly: true)
        let only = try untouched.candidateFolders(for: source)
        #expect(only.count == 1 && only.first?.names == [Data(from.utf8)])
    }

    @Test
    func aPlannedFolderDoesNotBecomeACandidateUntilItsIdentityIsRecorded() throws {
        let path = ["TV Shows"]
        let destination = RenameDestination(rootID: fixture.rootID, parentComponents: path, parentIdentity: nil)
        let proposed = PlannedDirectory(rootID: fixture.rootID, components: path, ancestorComponents: [], ancestorIdentity: fixture.root)
        let plan = fixture.plan(directory: destination, planned: [proposed])
        let header = fixture.header(plan, schema: 3)
        let journal = try fixture.decode([header])
        let file = try #require(plan.entries.first?.source)
        let before = try RecoveryLocations(selected: journal, family: [journal], created: [:], sourcesOnly: false)
        #expect(try before.candidateFolders(for: file).count == 1)
        let identity = fixture.identity(16)
        let after = try RecoveryLocations(selected: journal, family: [journal], created: [proposed.id: identity], sourcesOnly: false)
        let candidates = try after.candidateFolders(for: file)
        #expect(candidates.map(\.parent.parentIdentity) == [fixture.root, identity])
        #expect(candidates.first?.names == [Data("A.mkv".utf8)])
        #expect(candidates.last?.names == [Data("B.mkv".utf8)])
    }

    @Test
    func tenThousandRecordedFilesRetainSeparateNamesAndIdentities() throws {
        let entries = (0..<10_000).map { index -> RenameEntry in
            let source = FileSnapshot(rootID: fixture.rootID, relativeComponents: ["Input-\(index).mkv"],
                identity: fixture.identity(UInt64(index + 50)), parentIdentity: fixture.root)
            return RenameEntry(source: source, destinationLeaf: "Output-\(index).mkv", groupID: source.id)
        }
        let plan = RenamePlan(rootID: fixture.rootID, rootIdentity: fixture.root, generation: UUID(), entries: entries)
        let header = fixture.header(plan)
        var records = [header]
        for entry in entries {
            var move = fixture.record(header, "intent", records.count + 1)
            move.entryID = entry.id
            move.expected = entry.source.identity
            move.from = entry.source.leafName
            move.to = ".reelfinch-\(entry.id).tmp"
            records.append(move)
        }
        let journal = JournalContents(records: records, validBytes: 0)
        let start = ContinuousClock.now
        let index = try RecoveryLocations(selected: journal, family: [journal], created: [:], sourcesOnly: false)
        var matched = 0
        for entry in entries {
            let folders = try index.candidateFolders(for: entry.source)
            let original = try index.originalLocation(for: entry.source, origin: journal.operationID)
            let expected = Set([entry.source.leafName, entry.destinationLeaf, ".reelfinch-\(entry.id).tmp"].map { Data($0.utf8) })
            if folders.count == 1, folders.first?.names == expected, original.leafName == entry.source.leafName { matched += 1 }
        }
        let elapsed = start.duration(to: .now)
        #expect(matched == entries.count)
        print("REELFINCH_RECOVERY_INDEX files=\(entries.count) matched=\(matched) indexAndLookup=\(elapsed)")
    }
}
