import Foundation
import ReelFinchDomain
import Testing

@Suite("Load Files through organized review")
struct ImportOrganizationWorkflowTests {
    private let fixture = DomainFixtures()

    @Test(arguments: [NamingPreset.plex, .jellyfin], [false, true])
    func `Mixed imports preserve reviewed paths and block a second subtitle owner`(
        preset: NamingPreset, competingVideo: Bool
    ) throws {
        let movie = fixture.file("Rough.2020.MkV")
        let episode = fixture.file("Paper.Cranes.S02E03.mp4", inode: 101)
        let track = fixture.file("07 - River - First Light.FLAC", kind: .audio, inode: 102)
        let subtitle = fixture.file("Paper.Cranes.S02E03.en.forced.SRT", kind: .sidecar, inode: 103)
        let picks = [movie, episode, track].map { (leaf: $0.leafName, identity: $0.identity) }
        let selection = try #require(SelectedMediaFiles(picks))
        let scan = [subtitle, track, fixture.file("Unselected.mkv", inode: 104), episode, movie]
        let included = try #require(selection.matchingIDs(in: scan, complete: true))
        #expect(included == [movie.id, episode.id, track.id])

        let metadata = try [
            movie.id: review(movie) { $0.title = "Harbor Glass" },
            episode.id: review(episode) { $0.year = "2022"; $0.episodeTitles[3] = "New Wings" },
            track.id: review(track) { $0.albumArtist = "North Channel"; $0.album = "North Channel" }
        ]
        let library = RenameRoot(id: UUID(), identity: fixture.identity(inode: 10))
        func folder(_ components: [String], _ inode: UInt64, _ names: [String]) -> LibraryDirectorySnapshot {
            let destination = RenameDestination(rootID: library.id, parentComponents: components,
                                                parentIdentity: fixture.identity(inode: inode))
            return LibraryDirectorySnapshot(destination: destination, occupantNames: names)
        }
        let show = "Paper Cranes (2022)"
        let episodeStem = "\(show) - S02E03 - New Wings"
        let season = folder(["TV", show, "Season 2"], 14, competingVideo ? ["\(episodeStem).mkv"] : [])
        let inventory = [
            folder([], 10, ["Films", "TV", "Music"]), folder(["Films"], 11, []),
            folder(["TV"], 12, [show]), folder(["TV", show], 13, ["Season 2"]), season,
            folder(["Music"], 15, ["North Channel"]), folder(["Music", "North Channel"], 16, [])
        ]
        let organization = LibraryOrganization.plan(files: scan, selections: metadata, selectedIDs: included,
            preset: preset, root: library, rootPathComponents: ["Media"], directories: inventory)
        try #require(organization.issues.isEmpty)
        #expect(Set(organization.requestedPaths.keys) == included)

        // Synthetic discovery evidence for one existing season and two missing leaf directories.
        let targets = organization.requestedPaths.mapValues { path in
            path == season.destination.parentComponents ? season.destination :
                RenameDestination(rootID: library.id, parentComponents: path, parentIdentity: nil)
        }
        let folders = [
            PlannedDirectory(rootID: library.id, components: ["Films", "Harbor Glass (2020)"],
                             ancestorComponents: ["Films"], ancestorIdentity: fixture.identity(inode: 11)),
            PlannedDirectory(rootID: library.id, components: ["Music", "North Channel", "North Channel"],
                             ancestorComponents: ["Music", "North Channel"], ancestorIdentity: fixture.identity(inode: 16))
        ]
        let occupants = season.occupantNames.map { DestinationOccupant(destination: season.destination, leafName: $0) }
        let rows = ReadOnlyNamePreview.make(files: scan, selections: metadata, selectedIDs: included,
            policy: preset.policy, rootIdentity: movie.parentIdentity, destinations: targets, additionalRoots: [library],
            destinationOccupants: occupants, plannedDirectories: folders)
        let plan = RenamePlanner.plan(rootID: fixture.rootID, rootIdentity: movie.parentIdentity,
            generation: fixture.generation, files: scan, selections: metadata, selectedIDs: included,
            policy: preset.policy, destinations: targets, additionalRoots: [library],
            destinationOccupants: occupants, plannedDirectories: folders)
        let frozen = try JSONDecoder().decode(RenamePlan.self, from: JSONEncoder().encode(plan))
        #expect(frozen == plan)
        #expect(frozen.validateDigest())
        #expect(frozen.canApply == !competingVideo)
        #expect(frozen.plannedDirectories == folders)
        #expect(frozen.additionalRoots == [library])

        let expected = [
            movie.id: "Films/Harbor Glass (2020)/Harbor Glass (2020).MkV",
            episode.id: "TV/\(show)/Season 2/\(episodeStem).mp4",
            subtitle.id: "TV/\(show)/Season 2/\(episodeStem).en.forced.SRT",
            track.id: "Music/North Channel/North Channel/07 - First Light.FLAC"
        ]
        #expect(Set(rows.map(\.id)) == Set(expected.keys))
        #expect(rows.map(\.id) == frozen.entries.map(\.source.id))
        for (row, entry) in zip(rows, frozen.entries) {
            #expect(!row.usesFilenameHints)
            #expect(row.destinationRootID == library.id && entry.destinationRootID == library.id)
            #expect(row.destinationRelativePath == expected[row.id])
            #expect(entry.destinationRelativePath == expected[row.id])
            let owner = row.id == subtitle.id ? episode.id : row.id
            #expect(entry.groupID == owner)
            #expect(entry.metadata == metadata[owner])
        }
        let blocked = Set(rows.filter { !$0.issues.isEmpty }.map(\.id))
        if competingVideo {
            #expect(frozen.issues.map(\.code) == ["companionOwner"])
            #expect(frozen.issues.first?.fileID == episode.id)
            #expect(blocked == [episode.id, subtitle.id])
        } else {
            #expect(frozen.issues.isEmpty)
            #expect(blocked.isEmpty)
        }
    }

    private func review(_ file: FileSnapshot, edit: (inout ManualMetadataDraft) -> Void) throws -> MetadataSelection {
        var draft = ManualMetadataDraft(parsed: FilenameParser.parse(file.leafName), selection: nil)
        edit(&draft)
        return try draft.selection(previous: nil, language: "en", order: .aired)
    }
}
