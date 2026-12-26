import Foundation
import Testing
import ReelFinchDomain

@Suite("Confirmed server library organization")
struct LibraryOrganizationTests {
    let fixtures = DomainFixtures()
    let rootID = UUID()

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func `Confirmed metadata creates the documented movie television and music hierarchy`(preset: NamingPreset) {
        let movie = fixtures.file("already-renamed-by-another-tool.mkv")
        let episode = fixtures.file("UnknownSource.mp4", inode: 101)
        let music = fixtures.file("old.mp3", kind: .audio, inode: 102)
        let result = LibraryOrganization.plan(files: [movie, episode, music], selections: [
            movie.id: .init(kind: .movie, title: "Example Film", year: 2020),
            episode.id: episodeMetadata(),
            music.id: .init(kind: .music, title: "Track", music: .init(artist: "Performer", album: "Album", albumArtist: "Album Artist"))
        ], selectedIDs: [movie.id, episode.id, music.id], preset: preset, root: root,
        rootPathComponents: ["Media"], directories: [directory([], names: [])])
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths[movie.id] == ["Movies", "Example Film (2020)"])
        #expect(result.requestedPaths[episode.id] == ["TV Shows", "Example Series (2022)", "Season 03"])
        #expect(result.requestedPaths[music.id] == ["Music", "Album Artist", "Album"])
    }

    @Test(arguments: ["TV", "Series", "TV Series", "TV Shows"])
    func `An already selected television category does not nest another category`(name: String) {
        let result = organize(episodeMetadata(), context: ["Media", name])
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == ["Example Series (2022)", "Season 03"])
    }

    @Test(arguments: [false, true])
    func `Matching selected series and season contexts do not duplicate hierarchy`(seasonRoot: Bool) {
        var context = ["Media", "TV", "Example Series (2022)"]
        if seasonRoot { context.append("Season 3") }
        let result = organize(episodeMetadata(), context: context)
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == (seasonRoot ? [] : ["Season 03"]))
    }

    @Test(arguments: [["TV", "Example Series (2022)", "Season 04"], ["TV", "Example Series (1999)"],
                      ["TV", "Another Series (2022)", "Season 03"]])
    func `A mismatched selected show or season requires a different granted root`(context: [String]) {
        let result = organize(episodeMetadata(), context: context)
        #expect(result.requestedPaths.isEmpty)
        #expect(!result.issues.isEmpty)
    }

    @Test
    func `Ambiguous category aliases require the explicit selected category`() {
        let file = fixtures.file("Film.mkv")
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let films = directory(["Films"], names: [], inode: 30)
        let inventory = [directory([], names: ["Movies", "Films"]), films]
        let blocked = LibraryOrganization.plan(files: [file], selections: [file.id: metadata], selectedIDs: [file.id],
            preset: .plex, root: root, rootPathComponents: ["Media"], directories: inventory)
        #expect(blocked.requestedPaths.isEmpty)
        #expect(!blocked.issues.isEmpty)
        let chosen = LibraryOrganization.plan(files: [file], selections: [file.id: metadata], selectedIDs: [file.id],
            preset: .plex, root: root, rootPathComponents: ["Media"], directories: inventory,
            categoryDirectories: [.movie: films.destination])
        #expect(chosen.issues.isEmpty)
        #expect(chosen.requestedPaths[file.id] == ["Films", "Film (2020)"])
    }

    @Test
    func `Known provider annotations and existing season spelling are reused exactly`() {
        let annotated = "Example Series (2022) {tvdb-42}"
        let inventory = [directory([], names: ["TV Series"]),
                         directory(["TV Series"], names: [annotated], inode: 30),
                         directory(["TV Series", annotated], names: ["Season 3"], inode: 31)]
        let result = organize(episodeMetadata(provider: .tvdb), context: ["Media"], directories: inventory)
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == ["TV Series", annotated, "Season 3"])
    }

    @Test(arguments: ["Example Series (2022) {tvdb-99}", "Example Series (2022) [tmdbid-42]"])
    func `A different provider identifier cannot silently authorize an existing show folder`(name: String) {
        let inventory = [directory([], names: ["Series"]), directory(["Series"], names: [name], inode: 30)]
        let result = organize(episodeMetadata(provider: .tvdb), context: ["Media"], directories: inventory)
        #expect(result.requestedPaths.isEmpty)
        #expect(!result.issues.isEmpty)
    }

    @Test(arguments: [
        MetadataSelection(kind: .movie, title: "Film"),
        MetadataSelection(kind: .episode, title: "Series", season: 1, episodes: [.init(number: 1)]),
        MetadataSelection(kind: .music, title: "Track", music: .init(artist: "Performer", album: "Album")),
        MetadataSelection(kind: .music, title: "Track", music: .init(albumArtist: "Album Artist"))
    ])
    func `Required hierarchy facts never come from guesses or substitute fields`(metadata: MetadataSelection) {
        let result = organize(metadata)
        #expect(result.requestedPaths.isEmpty)
        #expect(!result.issues.isEmpty)
    }

    @Test
    func `Unconfirmed values and recognizable filenames never authorize directories`() {
        let file = fixtures.file("Example.Series.2022.S03E02.mkv")
        let result = LibraryOrganization.plan(files: [file], selections: [:], selectedIDs: [file.id], preset: .plex,
            root: root, rootPathComponents: ["Media"], directories: [directory([], names: [])])
        #expect(result.requestedPaths.isEmpty)
        #expect(!result.issues.isEmpty)
        let unconfirmed = organize(.init(kind: .movie, title: "Film", year: 2020, confirmed: false))
        #expect(unconfirmed.requestedPaths.isEmpty)
    }

    @Test
    func `Metadata characters remain within visibly sanitized components`() {
        let result = organize(.init(kind: .music, title: "Track", music: .init(album: "C:D", albumArtist: "A/B")))
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == ["Music", "A - B", "C - D"])
    }

    @Test(arguments: [false, true])
    func `Existing artist and album roots are reused without another Music folder`(albumRoot: Bool) {
        let metadata = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Album", albumArtist: "Artist"))
        let context = albumRoot ? ["Music", "Artist", "Album"] : ["Music", "Artist"]
        let result = organize(metadata, context: context)
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == (albumRoot ? [] : ["Album"]))
    }

    @Test(arguments: [false, true])
    func `Anime hierarchy requires the explicit season mapping while retaining absolute order`(mapped: Bool) {
        let metadata = MetadataSelection(kind: .episode, title: "Anime", year: 2020, season: 2,
            episodes: [.init(number: 1, id: "1:13")], order: .absolute,
            provenance: .catalog(identity: .init(provider: .jikan, kind: .episode, recordID: "1", episodeIDs: ["1:13"],
                                                 order: .absolute, orderRawValue: "myanimelist-entry"), retrievedAt: Date()),
            anime: .init(sourceEpisodeNumbers: [13], seasonMappingConfirmed: mapped))
        let result = organize(metadata)
        #expect(result.issues.isEmpty == mapped)
        #expect(result.requestedPaths.isEmpty == !mapped)
        #expect(metadata.order == .absolute)
        #expect(metadata.anime?.sourceEpisodeNumbers == [13])
    }

    @Test
    func `Standard naming does not implicitly opt into server organization`() {
        let file = fixtures.file("Film.mkv")
        let result = LibraryOrganization.plan(files: [file], selections: [file.id: .init(kind: .movie, title: "Film", year: 2020)],
            selectedIDs: [file.id], preset: .standard, root: root, rootPathComponents: ["Media"], directories: [directory([], names: [])])
        #expect(result.requestedPaths.isEmpty)
        #expect(!result.issues.isEmpty)
    }

    @Test
    func `Package-like album names block before directory creation is planned`() {
        let result = organize(.init(kind: .music, title: "Track", music: .init(album: "Album.app", albumArtist: "Artist")))
        #expect(result.requestedPaths.isEmpty)
        #expect(!result.issues.isEmpty)
    }

    private var root: RenameRoot { RenameRoot(id: rootID, identity: fixtures.identity(inode: 20)) }
    private func directory(_ components: [String], names: [String], inode: UInt64 = 20) -> LibraryDirectorySnapshot {
        .init(destination: .init(rootID: rootID, parentComponents: components, parentIdentity: fixtures.identity(inode: inode)), occupantNames: names)
    }
    private func organize(_ metadata: MetadataSelection, context: [String] = ["Media"],
                          directories: [LibraryDirectorySnapshot]? = nil) -> LibraryOrganizationPlan {
        let file = fixtures.file(metadata.kind == .music ? "source.mp3" : "source.mkv", kind: metadata.kind == .music ? .audio : .video)
        return LibraryOrganization.plan(files: [file], selections: [file.id: metadata], selectedIDs: [file.id], preset: .plex,
            root: root, rootPathComponents: context, directories: directories ?? [directory([], names: [])])
    }
    private func episodeMetadata(provider: ProviderID? = nil) -> MetadataSelection {
        let provenance: MetadataProvenance = provider.map {
            .catalog(identity: .init(provider: $0, kind: .episode, recordID: "42", seriesID: "42"), retrievedAt: Date())
        } ?? .manual(selectionID: UUID(), revision: 1)
        return .init(kind: .episode, title: "Example Series", year: 2022, season: 3,
                     episodes: [.init(number: 2, title: "Second")], provenance: provenance)
    }
}
