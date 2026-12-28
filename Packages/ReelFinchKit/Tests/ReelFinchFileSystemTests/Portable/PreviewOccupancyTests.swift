import Foundation
import ReelFinchDomain
@testable import ReelFinchFileSystem
import Testing

@Suite("Fresh source directory evidence in Preview Names")
struct PreviewOccupancyTests {
    private let rootID = UUID()
    private let movie = MetadataSelection(kind: .movie, title: "Film", year: 2020)

    private func identity(_ inode: UInt64, device: UInt64 = 1, modified: Int64 = 10,
                          volume: String = "preview-fixture") -> FileIdentity {
        FileIdentity(volumeUUID: volume, device: device, inode: inode, birthSeconds: 7, birthNanoseconds: 3,
                     modificationSeconds: modified, modificationNanoseconds: 1, size: 512, linkCount: 1)
    }

    private func file(_ leaf: String, _ inode: UInt64, folder: [String] = [], parent: UInt64 = 1,
                      kind: FileKind = .video, grant: UUID? = nil) -> FileSnapshot {
        FileSnapshot(rootID: grant ?? rootID, relativeComponents: folder + [leaf],
                     identity: identity(inode), parentIdentity: identity(parent), kind: kind)
    }

    @Test("An in-place preview catches a directory created after scanning even when the root timestamp changed")
    func inPlace() throws {
        let video = file("Incoming.mkv", 10)
        let target = "Film (2020).mkv"
        let occupants = try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: identity(1),
            actualRoot: identity(1, modified: 20), files: [video], includedIDs: [video.id],
            destinationOccupants: [], cancellation: FileOperationCancellation()) { parent in
                #expect(parent.rootID == rootID && parent.parentComponents.isEmpty)
                return ([video.leafName, target], [Data(target.utf8)])
            }
        #expect(occupants.contains { $0.leafName == target && $0.isDirectory })
        let row = try #require(ReadOnlyNamePreview.make(files: [video], selections: [video.id: movie],
            selectedIDs: [video.id], policy: NamingPolicy(), rootIdentity: identity(1),
            destinationOccupants: occupants).first)
        #expect(row.proposedName == target)
        #expect(row.issues.contains { $0.contains("occupies") })
    }

    @Test("A move through another grant cannot abandon a late subtitle", arguments: [false, true])
    func overlappingGrant(isDirectory: Bool) throws {
        let video = file("Incoming.mkv", 10, folder: ["Shared"], parent: 2)
        let alias = RenameRoot(id: UUID(), identity: identity(1))
        let target = RenameDestination(rootID: alias.id, parentComponents: ["Movies"], parentIdentity: identity(3))
        let existing = DestinationOccupant(destination: target, leafName: "Archive", isDirectory: true)
        let track = "Incoming.en.srt"
        let occupants = try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: identity(1),
            actualRoot: identity(1), files: [video], includedIDs: [video.id], destinationOccupants: [existing],
            cancellation: FileOperationCancellation()) { parent in
                #expect(parent.rootID == rootID && parent.parentComponents == ["Shared"])
                #expect(parent.parentIdentity == video.parentIdentity)
                return ([video.leafName, track], isDirectory ? [Data(track.utf8)] : [])
            }
        #expect(occupants.contains(existing))
        let row = try #require(ReadOnlyNamePreview.make(files: [video], selections: [video.id: movie],
            selectedIDs: [video.id], policy: NamingPolicy(), rootIdentity: identity(1),
            destinations: [video.id: target], additionalRoots: [alias], destinationOccupants: occupants).first)
        #expect(row.destinationRootID == alias.id && row.destinationRelativePath == "Movies/Film (2020).mkv")
        #expect(row.issues.isEmpty == isDirectory)
        #expect(row.issues.contains { $0.contains(track) } == !isDirectory)
    }

    @Test("A second source video arriving after the scan makes the reviewed subtitle ambiguous",
          arguments: ["Old.mp4", "Old.en.M4V"], [false, true])
    func lateSourceOwner(_ arrival: String, isDirectory: Bool) throws {
        let video = file("Old.mkv", 10)
        let track = file("Old.en.srt", 11, kind: .sidecar)
        let files = [video, track]
        let reviewed = RenamePlanner.plan(rootID: rootID, rootIdentity: identity(1), generation: UUID(),
            files: files, selections: [video.id: movie], selectedIDs: [video.id])
        try #require(reviewed.canApply && reviewed.changedEntries.count == 2)

        // A competitor can match the original video stem or the entire subtitle basename.
        let occupants = try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: identity(1),
            actualRoot: identity(1), files: files, includedIDs: [video.id], destinationOccupants: [],
            cancellation: FileOperationCancellation()) { _ in
                ([video.leafName, track.leafName, arrival], isDirectory ? [Data(arrival.utf8)] : [])
            }
        let rows = ReadOnlyNamePreview.make(files: files, selections: [video.id: movie], selectedIDs: [video.id],
            policy: NamingPolicy(), rootIdentity: identity(1), destinationOccupants: occupants)
        let primary = try #require(rows.first { $0.id == video.id })
        let subtitle = try #require(rows.first { $0.id == track.id })
        #expect(subtitle.proposedName == "Film (2020).en.srt")
        #expect(primary.issues.isEmpty == isDirectory)
        #expect(subtitle.issues == primary.issues)
        let live = RenamePlanner.liveCompanionIssues(for: reviewed, destinationOccupants: occupants)
        #expect(live.count == (isDirectory ? 0 : 1))
        if !isDirectory { #expect(live.first?.fileID == video.id) }
        #expect(live.map(\.message) == primary.issues)
        #expect(reviewed.validateDigest())
    }

    @Test("Each included primary parent is read once by exact spelling regardless of group size")
    func selectedParents() throws {
        let videos = (0..<1_000).map { file("\($0).mkv", UInt64(100 + $0), folder: ["Café"], parent: 2) }
        let audio = file("Track.flac", 10, folder: ["Cafe\u{301}"], parent: 3, kind: .audio)
        let orphan = file("Other.srt", 11, folder: ["Orphans"], parent: 4, kind: .sidecar)
        let excluded = file("Excluded.mkv", 12, folder: ["Excluded"], parent: 5)
        let included = videos + [audio, orphan]
        var reads: [Data] = []
        _ = try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: identity(1), actualRoot: identity(1),
            files: included + [excluded], includedIDs: Set(included.map(\.id)), destinationOccupants: [],
            cancellation: FileOperationCancellation()) { parent in
                reads.append(Data(parent.parentComponents.joined(separator: "/").utf8))
                return ([], [])
            }
        #expect(reads.count == 2)
        #expect(Set(reads) == [Data("Café".utf8), Data("Cafe\u{301}".utf8)])
    }

    @Test("Missing, remounted or inconsistent source evidence cannot produce a preview inventory")
    func changedBindings() {
        let first = file("First.mkv", 10, folder: ["Shared"], parent: 2)
        let replaced = file("Second.mkv", 11, folder: ["Shared"], parent: 3)
        let foreign = file("Foreign.mkv", 12, grant: UUID())
        for (root, files) in [(identity(1, volume: ""), [first]), (identity(1, device: 2), [first]),
                              (identity(7), [first]), (identity(1), [foreign]), (identity(1), [first, replaced])] {
            #expect(throws: FileSystemError.self) {
                _ = try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: identity(1), actualRoot: root,
                    files: files, includedIDs: Set(files.map(\.id)), destinationOccupants: [],
                    cancellation: FileOperationCancellation()) { _ in ([], []) }
            }
        }
    }

    @Test("Cancellation before or during the final listing discards the inventory", arguments: [false, true])
    func cancellation(beforeListing: Bool) {
        let video = file("Incoming.mkv", 10)
        let stop = FileOperationCancellation()
        if beforeListing { stop.cancel() }
        var listed = false
        #expect(throws: FileSystemError.self) {
            _ = try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: identity(1), actualRoot: identity(1),
                files: [video], includedIDs: [video.id], destinationOccupants: [], cancellation: stop) { _ in
                    listed = true
                    stop.cancel()
                    return ([video.leafName], [])
                }
        }
        #expect(listed == !beforeListing)
    }
}
