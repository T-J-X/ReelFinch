import Foundation
import Testing
import ReelFinchDomain

@Suite("Sidecar association and planning")
struct RenamePlannerTests {
    let fixtures = DomainFixtures()

    @Test
    func `Sidecars preserve recognized language and flag suffixes`() throws {
        let video = fixtures.file("Film.2020.mkv")
        let subtitles = fixtures.file("Film.2020.en.forced.SRT", kind: .sidecar, inode: 101)
        let nfo = fixtures.file("Film.2020.nfo", kind: .sidecar, inode: 102)
        let groups = SidecarAssociator.groups(in: [video, subtitles, nfo])
        let group = try #require(groups.first { $0.primaryID == video.id })
        #expect(Set(group.sidecars.map(\.fileID)) == Set([subtitles.id, nfo.id]))
        #expect(group.sidecars.first { $0.fileID == subtitles.id }?.suffix == ".en.forced")
        #expect(group.sidecars.first { $0.fileID == nfo.id }?.suffix == "")
    }

    @Test
    func `VobSub associates only complete pairs`() throws {
        let video = fixtures.file("Film.mkv")
        let sub = fixtures.file("Film.en.sub", kind: .sidecar, inode: 101)
        let idx = fixtures.file("Film.en.idx", kind: .sidecar, inode: 102)
        let paired = try #require(SidecarAssociator.groups(in: [video, sub, idx]).first)
        #expect(Set(paired.sidecars.map(\.fileID)) == Set([sub.id, idx.id]))
        let orphaned = try #require(SidecarAssociator.groups(in: [video, sub]).first)
        #expect(orphaned.sidecars.isEmpty)
    }

    @Test
    func `Competing encodes leave ambiguous sidecars unassigned`() {
        let first = fixtures.file("Film.mkv")
        let second = fixtures.file("Film.mp4", inode: 101)
        let sidecar = fixtures.file("Film.en.srt", kind: .sidecar, inode: 102)
        #expect(SidecarAssociator.groups(in: [first, second, sidecar]).allSatisfy { $0.sidecars.isEmpty })
    }

    @Test
    func `Association does not cross folders or guess unrelated suffixes`() throws {
        let video = fixtures.file("Film.mkv", folder: ["One"])
        let foreign = fixtures.file("Film.en.srt", folder: ["Two"], kind: .sidecar, inode: 101)
        let unrelated = fixtures.file("Film.alternate-release.srt", folder: ["One"], kind: .sidecar, inode: 102)
        let generic = fixtures.file("season.nfo", folder: ["One"], kind: .sidecar, inode: 103)
        let group = try #require(SidecarAssociator.groups(in: [video, foreign, unrelated, generic]).first)
        #expect(group.sidecars.isEmpty)
    }

    @Test
    func `Selecting a primary includes the reviewed sidecar group`() {
        let video = fixtures.file("Film.2020.mkv")
        let subtitle = fixtures.file("Film.2020.en.forced.SRT", kind: .sidecar, inode: 101)
        let metadata = MetadataSelection(kind: .movie, title: "New Film", year: 2020)
        let plan = fixtures.plan(files: [video, subtitle], selections: [video.id: metadata], selectedIDs: [video.id])
        #expect(plan.canApply)
        #expect(plan.entries.count == 2)
        #expect(plan.entries.first { $0.source.id == video.id }?.destinationLeaf == "New Film (2020).mkv")
        #expect(plan.entries.first { $0.source.id == subtitle.id }?.destinationLeaf == "New Film (2020).en.forced.SRT")
        #expect(Set(plan.entries.map(\.groupID)).count == 1)
        #expect(plan.entries.allSatisfy { $0.source.parentComponents.isEmpty })
    }

    @Test
    func `Unresolved selected rows prevent Apply until explicitly deselected`() {
        let resolved = fixtures.file("first.mkv")
        let unresolved = fixtures.file("second.mkv", inode: 101)
        let selections = [resolved.id: MetadataSelection(kind: .movie, title: "Film", year: 2020)]
        let blocked = fixtures.plan(files: [resolved, unresolved], selections: selections)
        #expect(!blocked.canApply)
        #expect(blocked.issues.contains { $0.fileID == unresolved.id })
        let selected = fixtures.plan(files: [resolved, unresolved], selections: selections, selectedIDs: [resolved.id])
        #expect(selected.canApply)
        #expect(selected.entries.count == 1)
    }

    @Test
    func `Suggested metadata never authorizes a rename`() {
        let file = fixtures.file("source.mkv")
        let suggestion = MetadataSelection(kind: .movie, title: "Film", year: 2020, confirmed: false)
        let plan = fixtures.plan(files: [file], selections: [file.id: suggestion])
        #expect(!plan.canApply)
        #expect(plan.issues.contains { $0.fileID == file.id })
    }

    @Test(arguments: [("Film", "film"), ("Café", "Cafe\u{301}")])
    func `Equivalent planned destinations block both encodes`(firstTitle: String, secondTitle: String) {
        let first = fixtures.file("first.mkv")
        let second = fixtures.file("second.mkv", inode: 101)
        let plan = fixtures.plan(files: [first, second], selections: [
            first.id: .init(kind: .movie, title: firstTitle, year: 2020),
            second.id: .init(kind: .movie, title: secondTitle, year: 2020)
        ])
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `An unselected existing media file blocks its destination`() {
        let first = fixtures.file("source.mkv")
        let occupied = fixtures.file("Film (2020).mkv", inode: 101)
        let plan = fixtures.plan(files: [first, occupied], selections: [
            first.id: .init(kind: .movie, title: "Film", year: 2020)
        ], selectedIDs: [first.id])
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `Identical destinations in different folders remain independent`() {
        let first = fixtures.file("first.mkv", folder: ["One"])
        let second = fixtures.file("second.mkv", folder: ["Two"], inode: 101)
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let plan = fixtures.plan(files: [first, second], selections: [first.id: metadata, second.id: metadata])
        #expect(plan.canApply)
        #expect(plan.entries.count == 2)
    }

    @Test
    func `Case-only renames are visible changes`() throws {
        let file = fixtures.file("film (2020).mkv")
        let plan = fixtures.plan(files: [file], selections: [file.id: .init(kind: .movie, title: "Film", year: 2020)])
        let entry = try #require(plan.entries.first)
        #expect(plan.canApply)
        #expect(!entry.isUnchanged)
    }

    @Test
    func `Unchanged names cannot start an empty mutation`() {
        let file = fixtures.file("Film (2020).mkv")
        let plan = fixtures.plan(files: [file], selections: [file.id: .init(kind: .movie, title: "Film", year: 2020)])
        #expect(plan.issues.isEmpty)
        #expect(plan.entries.count == 1)
        #expect(plan.changedEntries.isEmpty)
        #expect(!plan.canApply)
    }

    @Test
    func `Sidecar suffix length can block an otherwise valid primary`() {
        let video = fixtures.file("Film.mkv")
        let subtitle = fixtures.file("Film.en.forced.srt", kind: .sidecar, inode: 101)
        let metadata = MetadataSelection(kind: .movie, title: "Long Film Title", year: 2020)
        let plan = fixtures.plan(files: [video, subtitle], selections: [video.id: metadata],
                                 policy: NamingPolicy(maximumNameBytes: 30))
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `Plan leaves and ordering do not depend on scan or dictionary order`() {
        let first = fixtures.file("zebra.mkv")
        let second = fixtures.file("alpha.mkv", inode: 101)
        let firstSelection = MetadataSelection(kind: .movie, title: "Zebra", year: 2020)
        let secondSelection = MetadataSelection(kind: .movie, title: "Alpha", year: 2021)
        let forward = fixtures.plan(files: [first, second], selections: [first.id: firstSelection, second.id: secondSelection])
        let reversed = fixtures.plan(files: [second, first], selections: [second.id: secondSelection, first.id: firstSelection])
        #expect(forward.entries.map(\.source.id) == reversed.entries.map(\.source.id))
        #expect(forward.entries.map(\.destinationLeaf) == reversed.entries.map(\.destinationLeaf))
    }
}
