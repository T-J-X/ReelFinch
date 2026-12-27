import Foundation
import Testing
import ReelFinchDomain

@Suite("Workspace membership across rescans")
struct ScanMembershipTests {
    private let fixture = DomainFixtures()

    @Test(arguments: [("Pier (2020) {tmdb-42}.mkv", "Pier (2020) {tmdb-84}.mkv"),
                      ("Café (2019).mp4", "Cafe\u{301} (2019).mp4"), ("Film.MKV", "Film.mkv")])
    func aChangedLeafRetiresOnlyTransientSearchEvidence(before: String, after: String) {
        let file = fixture.file(before)
        let same = FileSnapshot(id: file.id, rootID: file.rootID, relativeComponents: ["New", before],
                                identity: file.identity, parentIdentity: fixture.identity(inode: 52))
        let renamed = FileSnapshot(id: file.id, rootID: file.rootID, relativeComponents: ["New", after],
                                   identity: file.identity, parentIdentity: same.parentIdentity)
        var membership = ScanMembership()
        #expect(membership.observe([file], includeNew: true).renamed.isEmpty)
        #expect(membership.observe([same], includeNew: true).renamed.isEmpty)
        let changed = membership.observe([renamed], includeNew: false)
        #expect(changed.included == [file.id])
        #expect(changed.invalidated.isEmpty)
        #expect(changed.renamed == [file.id])
        // Progress and the complete scan may report the same leaf twice.
        #expect(membership.observe([renamed], includeNew: true).renamed.isEmpty)
        membership.setIncluded(false, for: [file.id])
        let reverted = membership.observe([file], includeNew: true)
        #expect(reverted.included.isEmpty && reverted.renamed == [file.id])
        let replacement = FileSnapshot(id: file.id, rootID: file.rootID, relativeComponents: [after],
                                       identity: fixture.identity(inode: 99), parentIdentity: file.parentIdentity)
        let replaced = membership.observe([replacement], includeNew: true)
        #expect(replaced.invalidated == [file.id] && replaced.renamed.isEmpty)
    }

    @Test
    func interruptedFolderRescanDoesNotTreatPreviouslyExcludedFilesAsNew() {
        let files = (0..<260).map { fixture.file("File-\($0).mkv", inode: UInt64($0 + 100)) }
        let excluded = files[240].id
        var membership = ScanMembership()
        #expect(membership.observe(files, includeNew: true).included.count == 260)
        membership.setIncluded(false, for: [excluded])
        // The scanner publishes progress in batches of 128. Neither partial
        // batch can make a choice for File-240.
        let partial = membership.observe(Array(files.prefix(128)), includeNew: true)
        #expect(partial.included.count == 128)
        membership.setIncluded(false, for: [files[17].id])
        _ = membership.observe([], includeNew: true)
        let newcomer = fixture.file("New.mkv", inode: 901)
        let retry = membership.observe(files + [newcomer], includeNew: true)
        #expect(retry.included == Set(files.map(\.id)).subtracting([excluded, files[17].id]).union([newcomer.id]))
        #expect(retry.invalidated.isEmpty)
    }

    @Test
    func selectedFilesSurviveAnIncompleteRescanAndNeverExpandToNewSiblings() {
        let first = fixture.file("A.mkv")
        let second = fixture.file("B.mkv", inode: 201)
        let sibling = fixture.file("C.mkv", inode: 202)
        let subtitle = fixture.file("A.srt", kind: .sidecar, inode: 203)
        var membership = ScanMembership()
        let original = membership.observe([first, second, subtitle], includeNew: false, importedIDs: [first.id, subtitle.id])
        #expect(original.included == [first.id])
        #expect(membership.observe([second], includeNew: false).included.isEmpty)
        #expect(membership.observe([first, second, sibling], includeNew: false).included == [first.id])
        membership.resetChoices()
        _ = membership.observe([second], includeNew: false, importedIDs: [second.id])
        #expect(membership.observe([first, second, sibling], includeNew: false).included == [second.id])
        membership.resetChoices()
        #expect(membership.observe([first, second, subtitle], includeNew: true).included == [first.id, second.id])
    }

    @Test
    func aMovePreservesTheReviewButAChangedObjectOrContentRequiresANewOne() {
        let first = fixture.file("Old.mkv")
        let moved = FileSnapshot(id: first.id, rootID: first.rootID, relativeComponents: ["Movies", "New.mkv"],
                                 identity: fixture.identity(device: 8), parentIdentity: fixture.identity(inode: 7))
        for changed in [fixture.identity(size: 999), fixture.identity(inode: 500),
                        fixture.identity(modificationNanoseconds: 42), fixture.identity(linkCount: 2)] {
            var membership = ScanMembership()
            _ = membership.observe([first], includeNew: true)
            let renamed = membership.observe([moved], includeNew: true)
            #expect(renamed.included == [first.id] && renamed.invalidated.isEmpty)
            let replacement = FileSnapshot(id: first.id, rootID: first.rootID, relativeComponents: moved.relativeComponents,
                                           identity: changed, parentIdentity: moved.parentIdentity)
            let review = membership.observe([replacement], includeNew: true)
            #expect(review.included.isEmpty && review.invalidated == [first.id])
            #expect(membership.observe([replacement], includeNew: true).included.isEmpty)
            membership.setIncluded(true, for: [first.id])
            let explicit = membership.observe([replacement], includeNew: false).included
            #expect(explicit == (changed.linkCount == 1 ? [first.id] : []))
        }
    }

    @Test
    func aNewKindOrGrantCannotReusePriorReview() {
        let first = fixture.file("A.mkv")
        var membership = ScanMembership()
        _ = membership.observe([first], includeNew: true)
        let audio = FileSnapshot(id: first.id, rootID: first.rootID, relativeComponents: ["A.m4a"],
                                 identity: first.identity, parentIdentity: first.parentIdentity, kind: .audio)
        #expect(membership.observe([audio], includeNew: true).invalidated == [first.id])
        let other = FileSnapshot(id: first.id, rootID: UUID(), relativeComponents: audio.relativeComponents,
                                 identity: audio.identity, parentIdentity: audio.parentIdentity, kind: .audio)
        #expect(membership.observe([other], includeNew: true).invalidated == [first.id])
    }
}
