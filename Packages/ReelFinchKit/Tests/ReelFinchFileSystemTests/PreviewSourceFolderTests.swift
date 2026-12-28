import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Testing

@Suite("Read-only source folder preview", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct PreviewSourceFolderTests {
    @Test("The preview catches a late directory or subtitle and excludes unrelated source folders",
          arguments: [false, true])
    func lateSourceOccupant(isDirectory: Bool) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Films/Inbox/Original.mkv", contents: "original video")
        try fixture.write("Films/Excluded/Other.mkv", contents: "excluded video")
        try fixture.write("Library/Keep.txt", contents: "destination evidence")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let scan = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        try #require(scan.isComplete)
        try #require(Set(scan.files.map(\.relativePath)) == ["Films/Inbox/Original.mkv", "Films/Excluded/Other.mkv"])
        let video = try #require(scan.files.first { $0.leafName == "Original.mkv" })
        let selected: Set<UUID> = [video.id]
        let metadata = [video.id: MetadataSelection(kind: .movie, title: "North Pier", year: 2024)]
        let inventory = try await engine.resolveDestinations(root: fixture.root, rootID: scan.rootID,
                                                             requestedPaths: [["Library"]])
        let destination = try #require(inventory.directories.flatMap(\.occupants).first { $0.leafName == "Keep.txt" })
        let baseline = try #require(ReadOnlyNamePreview.make(files: scan.files, selections: metadata,
            selectedIDs: selected, policy: NamingPolicy(), rootIdentity: scan.rootIdentity,
            destinationOccupants: [destination]).first)
        try #require(baseline.issues.isEmpty)
        try #require(baseline.proposedName == "North Pier (2024).mkv")

        // These entries arrived after the scan. A subtitle still belongs to
        // the old video stem, even though it was never in the reviewed group.
        let leaf = isDirectory ? "North Pier (2024).mkv" : "Original.en.forced.srt"
        let marker = "Films/Inbox/" + leaf + (isDirectory ? "/Keep.txt" : "")
        try fixture.write(marker, contents: "late occupant")
        try fixture.write("Films/Excluded/Other.en.srt", contents: "excluded subtitle")
        let occupants = try await engine.previewOccupants(root: fixture.root, rootID: scan.rootID,
            expectedRoot: scan.rootIdentity, files: scan.files, includedIDs: selected,
            destinationOccupants: [destination])
        #expect(occupants.contains(destination))
        #expect(!occupants.contains { $0.destination.parentComponents == ["Films", "Excluded"] })
        let late = try #require(occupants.first { $0.leafName == leaf })
        #expect(late.isDirectory == isDirectory)
        #expect(late.destination.rootID == scan.rootID)
        #expect(late.destination.parentComponents == video.parentComponents)
        let parent = try #require(late.destination.parentIdentity)
        #expect(parent.matchesObject(video.parentIdentity))

        let rows = ReadOnlyNamePreview.make(files: scan.files, selections: metadata, selectedIDs: selected,
            policy: NamingPolicy(), rootIdentity: scan.rootIdentity, destinationOccupants: occupants)
        let plan = RenamePlanner.plan(rootID: scan.rootID, rootIdentity: scan.rootIdentity, generation: scan.generation,
            files: scan.files, selections: metadata, selectedIDs: selected, destinationOccupants: occupants)
        #expect(rows.map(\.id) == [video.id])
        #expect(rows.first?.proposedName == baseline.proposedName)
        #expect(plan.issues.map(\.code) == [isDirectory ? "occupied" : "companionOwner"])
        #expect(plan.issues.first?.fileID == video.id)
        #expect(rows.first?.issues == plan.issues.map(\.message))
        #expect(!plan.canApply)
        let inbox = fixture.root.appendingPathComponent("Films/Inbox")
        #expect(try FileManager.default.contentsOfDirectory(atPath: inbox.path).sorted() == ["Original.mkv", leaf].sorted())
        #expect(try fixture.contents("Films/Inbox/Original.mkv") == "original video")
        #expect(try fixture.contents(marker) == "late occupant")
        #expect(try fixture.contents("Films/Excluded/Other.mkv") == "excluded video")
        #expect(try fixture.contents("Films/Excluded/Other.en.srt") == "excluded subtitle")
        #expect(try fixture.contents("Library/Keep.txt") == "destination evidence")
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.journals.path).isEmpty)
    }

    @Test("A replacement source parent cannot inherit the scanned video's preview")
    func replacedSourceParent() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let source = try fixture.write("Films/Inbox/Original.mkv", contents: "retained video")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let scan = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        try #require(scan.isComplete)
        let video = try #require(scan.files.first)
        let before = try await engine.previewOccupants(root: fixture.root, rootID: scan.rootID,
            expectedRoot: scan.rootIdentity, files: scan.files, includedIDs: [video.id], destinationOccupants: [])
        try #require(before.map(\.leafName) == [video.leafName])

        // Keep both the selected root and the original file inode. Only
        // the directory reached by the reviewed parent path has changed.
        let inbox = source.deletingLastPathComponent()
        let displaced = fixture.root.appendingPathComponent("Films/Displaced", isDirectory: true)
        try FileManager.default.moveItem(at: inbox, to: displaced)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: false)
        try FileManager.default.moveItem(at: displaced.appendingPathComponent(video.leafName), to: source)

        let error = await #expect(throws: FileSystemError.self) {
            try await engine.previewOccupants(root: fixture.root, rootID: scan.rootID,
                expectedRoot: scan.rootIdentity, files: scan.files, includedIDs: [video.id], destinationOccupants: [])
        }
        guard case .failure? = error else {
            Issue.record("A stale source parent must stop the preview before returning its contents.")
            return
        }
        #expect(try fixture.contents("Films/Inbox/Original.mkv") == "retained video")
        #expect(try FileManager.default.contentsOfDirectory(atPath: inbox.path) == ["Original.mkv"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: displaced.path).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.journals.path).isEmpty)
    }
}
