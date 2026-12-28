import Foundation
import Testing
import ReelFinchDomain

@Suite("Preview and review of names expected to become free")
struct ReviewCollisionTests {
    let fixtures = DomainFixtures()

    @Test(arguments: ["café (2020).mkv", "Cafe\u{301} (2020).mkv"], [false, true])
    func `A spelling-only rename cannot vacate a directory that replaced its source`(
        original: String, replacedByDirectory: Bool
    ) throws {
        let file = fixtures.file(original)
        let folder = RenameDestination(rootID: fixtures.rootID, parentComponents: [], parentIdentity: file.parentIdentity)
        let occupant = DestinationOccupant(destination: folder, leafName: original, isDirectory: replacedByDirectory)
        let metadata = MetadataSelection(kind: .movie, title: "Café", year: 2020)
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: file.parentIdentity,
            generation: fixtures.generation, files: [file], selections: [file.id: metadata], selectedIDs: [file.id],
            destinations: [file.id: folder], destinationOccupants: [occupant])
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [file.id: metadata],
            selectedIDs: [file.id], policy: NamingPolicy(), rootIdentity: file.parentIdentity,
            destinations: [file.id: folder], destinationOccupants: [occupant]).first)
        let proposed = try #require(row.proposedName)
        #expect(proposed.utf8.elementsEqual("Café (2020).mkv".utf8))
        #expect(!proposed.utf8.elementsEqual(original.utf8))
        #expect(row.isUnchanged == false)
        #expect(plan.validateDigest())
        #expect(plan.canApply == !replacedByDirectory)
        #expect(plan.issues.contains { $0.code == "occupied" && $0.fileID == file.id } == replacedByDirectory)
        #expect(row.issues == plan.issues.map(\.message))
    }

    @Test(arguments: ["reviewedFile", "directory", "differentSpelling"])
    func `An incoming subtitle needs the exact outgoing file even under an overlapping grant`(occupant: String) throws {
        let incoming = fixtures.file("Incoming.mkv")
        let subtitle = fixtures.file("Incoming.en.srt", kind: .sidecar, inode: 101)
        let outgoing = fixtures.file("Cafe\u{301} (2020).mkv", folder: ["Movies"], inode: 102)
        let previous = fixtures.file("Cafe\u{301} (2020).en.srt", folder: ["Movies"], kind: .sidecar, inode: 103)
        let files = [incoming, subtitle, outgoing, previous]
        let alias = RenameRoot(id: UUID(), identity: outgoing.parentIdentity)
        let target = RenameDestination(rootID: alias.id, parentComponents: [], parentIdentity: alias.identity)
        let observed = occupant == "differentSpelling" ? "Café (2020).en.srt" : previous.leafName
        let inventory = [DestinationOccupant(destination: target, leafName: outgoing.leafName),
                         DestinationOccupant(destination: target, leafName: observed, isDirectory: occupant == "directory")]
        let selections = [incoming.id: MetadataSelection(kind: .movie, title: "Café", year: 2020),
                          outgoing.id: MetadataSelection(kind: .movie, title: "Other", year: 2021)]
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: incoming.parentIdentity,
            generation: fixtures.generation, files: files, selections: selections, selectedIDs: [incoming.id, outgoing.id],
            destinations: [incoming.id: target], additionalRoots: [alias], destinationOccupants: inventory)
        let rows = ReadOnlyNamePreview.make(files: files, selections: selections, selectedIDs: [incoming.id, outgoing.id],
            policy: NamingPolicy(), rootIdentity: incoming.parentIdentity, destinations: [incoming.id: target],
            additionalRoots: [alias], destinationOccupants: inventory)
        let primary = try #require(rows.first { $0.id == incoming.id })
        let track = try #require(rows.first { $0.id == subtitle.id })
        #expect(plan.entries.count == 4 && rows.count == 4)
        #expect(track.destinationRootID == alias.id)
        #expect(track.destinationRelativePath == "Café (2020).en.srt")
        #expect(plan.canApply == (occupant == "reviewedFile"))
        let blockers = plan.issues.filter { $0.code == "occupied" && $0.fileID == subtitle.id }
        #expect(blockers.count == (occupant == "reviewedFile" ? 0 : 1))
        #expect(track.issues == primary.issues)
        #expect(track.issues == blockers.map(\.message))
    }

    @Test
    func `A selected row without a confirmed proposal still occupies its current filename`() throws {
        let incoming = fixtures.file("Incoming.mkv")
        let occupied = fixtures.file("Harbor (2020).mkv", inode: 101)
        let files = [incoming, occupied]
        let selections = [incoming.id: MetadataSelection(kind: .movie, title: "HARBOR", year: 2020),
                          occupied.id: MetadataSelection(kind: .movie, title: "Other", year: 2021, confirmed: false)]
        let plan = fixtures.plan(files: files, selections: selections)
        let rows = ReadOnlyNamePreview.make(files: files, selections: selections,
            selectedIDs: [incoming.id, occupied.id], policy: NamingPolicy())
        let blocked = try #require(rows.first { $0.id == incoming.id })
        let incomplete = try #require(rows.first { $0.id == occupied.id })
        #expect(!plan.canApply)
        #expect(plan.entries.map(\.source.id) == [incoming.id])
        #expect(plan.issues.contains { $0.code == "occupied" && $0.fileID == incoming.id })
        #expect(plan.issues.contains { $0.code == "unconfirmed" && $0.fileID == occupied.id })
        #expect(blocked.proposedName == "HARBOR (2020).mkv" && !blocked.issues.isEmpty)
        #expect(incomplete.proposedName == nil && incomplete.isUnchanged == nil)
        #expect(!incomplete.usesFilenameHints && !incomplete.issues.isEmpty)
    }
}
