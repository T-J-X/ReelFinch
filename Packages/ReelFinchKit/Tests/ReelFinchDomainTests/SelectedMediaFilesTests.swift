import Foundation
import ReelFinchDomain
import Testing

@Suite("Load Files selection evidence")
struct SelectedMediaFilesTests {
    private let fixture = DomainFixtures()

    @Test
    func `Matching requires all chosen primaries and never expands to siblings or companions`() throws {
        let video = fixture.file("A.mkv")
        let track = fixture.file("B.flac", kind: .audio, inode: 200)
        let selected = try #require(SelectedMediaFiles([(video.leafName, video.identity), (track.leafName, track.identity)]))
        let partial = [video, fixture.file("Other.mkv", inode: 300),
                       fixture.file("A.en.srt", kind: .sidecar, inode: 400)]
        #expect(selected.matchingIDs(in: partial, complete: false) == [video.id])
        #expect(selected.matchingIDs(in: partial, complete: true) == nil)
        #expect(selected.matchingIDs(in: partial + [track], complete: true) == [video.id, track.id])
    }

    @Test
    func `A same-name replacement or changed file cannot satisfy the original import`() throws {
        let original = fixture.file("Example.mkv")
        let selected = try #require(SelectedMediaFiles([(original.leafName, original.identity)]))
        let replacements = [
            fixture.identity(inode: 101), fixture.identity(device: 7), fixture.identity(size: 513),
            fixture.identity(modificationNanoseconds: 123_456_790), fixture.identity(linkCount: 2)
        ]
        for identity in replacements {
            let candidate = FileSnapshot(id: original.id, rootID: original.rootID,
                                         relativeComponents: original.relativeComponents, identity: identity,
                                         parentIdentity: original.parentIdentity, kind: .video)
            #expect(selected.matchingIDs(in: [candidate], complete: false)?.isEmpty == true)
            #expect(selected.matchingIDs(in: [candidate], complete: true) == nil)
        }
    }

    @Test
    func `Exact relative name survives cancellation but not a rename or a move`() throws {
        let original = fixture.file("Café.mkv")
        let selected = try #require(SelectedMediaFiles([(original.leafName, original.identity)]))
        let wrong = [fixture.file("Café.mkv", folder: ["Subfolder"]), fixture.file("CAFE\u{301}.mkv"),
                     fixture.file("Cafe\u{301}.mkv"), fixture.file("Café.mkv", kind: .sidecar)]
        #expect(selected.matchingIDs(in: wrong, complete: false)?.isEmpty == true)
        #expect(selected.matchingIDs(in: wrong, complete: true) == nil)
        #expect(selected.matchingIDs(in: [original], complete: true) == [original.id])
        #expect(selected.matchingIDs(in: [original, original], complete: true) == nil)
    }

    @Test
    func `Invalid or conflicting picks never authorize the whole folder`() {
        let identity = fixture.identity()
        #expect(SelectedMediaFiles([]) == nil)
        #expect(SelectedMediaFiles([("A.mkv", identity), ("A.mkv", fixture.identity(inode: 200))]) == nil)
        #expect(SelectedMediaFiles([("Linked.mkv", fixture.identity(linkCount: 2))]) == nil)
        for invalid in [".hidden.mkv", "Nested/A.mkv", "", "a\0b"] {
            #expect(SelectedMediaFiles([(invalid, identity)]) == nil)
        }
    }

    @Test
    func `Exclusions during interrupted import survive a retry with fresh row identifiers`() throws {
        let first = fixture.file("A.mkv")
        let second = fixture.file("B.mkv", inode: 200)
        var selected = try #require(SelectedMediaFiles([(first.leafName, first.identity), (second.leafName, second.identity)]))
        #expect(selected.matchingIDs(in: [first], complete: false) == [first.id])
        selected.setIncluded(false, for: [first])
        #expect(selected.matchingIDs(in: [], complete: false)?.isEmpty == true)
        let reappeared = fixture.file("A.mkv")
        #expect(reappeared.id != first.id)
        #expect(selected.matchingIDs(in: [reappeared, second], complete: true) == [second.id])
        #expect(selected.matchingIDs(in: [second], complete: true) == nil)
        selected.setIncluded(true, for: [reappeared])
        #expect(selected.matchingIDs(in: [first, second], complete: true) == [first.id, second.id])
    }

    @Test
    func `Explicit additions are bound to the same relative path and identity across retries`() throws {
        let first = fixture.file("A.mkv")
        let sibling = fixture.file("B.mkv", folder: ["Bonus"], inode: 200)
        let subtitle = fixture.file("A.srt", kind: .sidecar, inode: 300)
        var selected = try #require(SelectedMediaFiles([(first.leafName, first.identity)]))
        selected.setIncluded(true, for: [sibling, subtitle])
        #expect(selected.matchingIDs(in: [first, sibling, subtitle], complete: true) == [first.id, sibling.id])
        #expect(selected.matchingIDs(in: [first, fixture.file("B.mkv", inode: 200)], complete: true) == nil)
        let replaced = fixture.file("B.mkv", folder: ["Bonus"], inode: 400)
        #expect(selected.matchingIDs(in: [first, replaced], complete: true) == nil)
        selected.setIncluded(false, for: [sibling])
        #expect(selected.matchingIDs(in: [first, replaced], complete: true) == [first.id])
    }
}
