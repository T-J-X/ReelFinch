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

    @Test func categoryNamesNeedEvidenceBeforeTheyCanStandForShowsOrArtists() {
        func show(_ title: String) -> MetadataSelection {
            .init(kind: .episode, title: title, year: 2022, season: 1, episodes: [.init(number: 2)])
        }
        let track = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Record", albumArtist: "Movies"))
        for item in [show("Movies"), track] {
            let blocked = organize(item, context: ["Media", "Movies"])
            #expect(blocked.requestedPaths.isEmpty)
            #expect(blocked.issues.map(\.code) == ["libraryOrganization"])
        }
        let tv = organize(show("TV"), context: ["Media", "TV"])
        #expect(tv.requestedPaths.values.first == ["TV (2022)", "Season 01"])
        #expect(organize(track, context: ["Music", "Movies"]).requestedPaths.values.first == ["Record"])
        #expect(organize(show("Movies"), context: ["TV", "Movies"]).requestedPaths.values.first == ["Season 01"])
        #expect(organize(show("Movies"), context: ["TV", "Movies", "Season 01"]).requestedPaths.values.first == [])
        let series = organize(show("Movies"), context: ["Media", "Movies"], directories: [directory([], names: ["Season 1"])])
        #expect(series.requestedPaths.values.first == ["Season 1"])
    }

    @Test func namesakeArtistsAndSeriesStillRequireTheMatchingLibrary() {
        let track = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Season 01", albumArtist: "TV"))
        let namesake = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Record", albumArtist: "Music"))
        let series = MetadataSelection(kind: .episode, title: "Music", year: 2022, season: 1, episodes: [.init(number: 2)])
        #expect(organize(namesake, context: ["Media", "Music"]).requestedPaths.values.first == ["Music", "Record"])
        #expect(organize(namesake, context: ["Music", "Music"]).requestedPaths.values.first == ["Record"])
        #expect(organize(namesake, context: ["Music", "Music", "Record"]).requestedPaths.values.first == [])
        #expect(organize(track, context: ["Media", "TV"]).requestedPaths.isEmpty)
        #expect(organize(track, context: ["Music", "TV"]).requestedPaths.values.first == ["Season 01"])
        #expect(organize(track, context: ["Music", "TV", "Season 01"]).requestedPaths.values.first == [])
        #expect(organize(track, context: ["TV", "TV", "Season 01"]).requestedPaths.isEmpty)
        #expect(organize(series, context: ["Media", "Music"]).requestedPaths.isEmpty)
        #expect(organize(series, context: ["TV", "Music", "Season 01"]).requestedPaths.values.first == [])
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

    @Test(arguments: [false, true])
    func `A series or season grant never nests another media library for a mixed batch`(seasonRoot: Bool) {
        let episode = fixtures.file("one.mkv")
        let movie = fixtures.file("two.mkv", inode: 101)
        let track = fixtures.file("three.flac", kind: .audio, inode: 102)
        var context = ["Media", "TV Shows", "Example Series (2022)"]
        if seasonRoot { context.append("Season 03") }
        let result = LibraryOrganization.plan(files: [episode, movie, track], selections: [
            episode.id: episodeMetadata(),
            movie.id: .init(kind: .movie, title: "Example Series", year: 2022),
            track.id: .init(kind: .music, title: "Track", music: .init(album: "Record", albumArtist: "Season 03"))
        ], selectedIDs: [episode.id, movie.id, track.id], preset: .jellyfin, root: root,
            rootPathComponents: context, directories: [directory([], names: [])])
        #expect(result.requestedPaths == [episode.id: seasonRoot ? [] : ["Season 03"]])
        #expect(Set(result.issues.compactMap(\.fileID)) == [movie.id, track.id])
    }

    @Test(arguments: [
        ["TV Shows", "Another Series (2022)"],
        ["TV Shows", "Another Series (2022) {tvdb-42}"],
        ["Movies", "Example Series (2022)"]
    ])
    func `An incompatible title root cannot acquire a new TV hierarchy`(context: [String]) {
        let result = organize(episodeMetadata(), context: context)
        #expect(result.requestedPaths.isEmpty)
        #expect(result.issues.map(\.code) == ["libraryOrganization"])
    }

    @Test
    func `A title-only series with seasons is distinct from a custom shared root`() {
        let inventory = [directory([], names: ["Season 3"])]
        let other = organize(episodeMetadata(), context: ["TV", "Other Title"], directories: inventory)
        #expect(other.requestedPaths.isEmpty)
        #expect(!other.issues.isEmpty)
        let same = organize(episodeMetadata(), context: ["TV", "Example Series"], directories: inventory)
        #expect(same.requestedPaths.values.first == ["Season 3"])
        let custom = organize(episodeMetadata(), context: ["Movies", "Personal Library"])
        #expect(custom.issues.isEmpty)
        #expect(custom.requestedPaths.values.first == ["TV Shows", "Example Series (2022)", "Season 03"])
    }

    @Test
    func `Explicit custom category spelling survives similar names and incompatible categories are blocked`() {
        let movie = fixtures.file("source.mkv")
        let chosen = directory(["My Cinema"], names: ["FILM (2020)"], inode: 31)
        let other = directory(["TV"], names: [], inode: 32)
        let inventory = [directory([], names: ["My Cinema", "MY CINEMA", "TV"]), chosen, other]
        func plan(_ route: RenameDestination) -> LibraryOrganizationPlan {
            LibraryOrganization.plan(files: [movie], selections: [movie.id: .init(kind: .movie, title: "Film", year: 2020)],
                selectedIDs: [movie.id], preset: .plex, root: root, rootPathComponents: ["Media"],
                directories: inventory, categoryDirectories: [.movie: route])
        }
        let correct = plan(chosen.destination)
        #expect(correct.issues.isEmpty)
        #expect(correct.requestedPaths[movie.id] == ["My Cinema", "FILM (2020)"])
        let wrong = plan(other.destination)
        #expect(wrong.requestedPaths.isEmpty)
        #expect(wrong.issues.map(\.fileID) == [movie.id])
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

    @Test
    func `Large existing libraries reuse the correct movie and series folders across repeated episodes`() {
        var files: [FileSnapshot] = []
        var selections: [UUID: MetadataSelection] = [:]
        var expected: [UUID: [String]] = [:]
        var movies: [String] = []
        var shows: [String] = []
        var inventory = [directory([], names: ["Films", "TV Series", "Music"])]
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        for number in 1...2_000 {
            let file = fixtures.file("Film-\(number).mkv", inode: UInt64(10_000 + number))
            let title = "Archive \(number)"
            let folder = "ARCHIVE \(number) (2020)" + (number.isMultiple(of: 2) ? " [tmdbid-\(number)]" : "")
            files.append(file)
            movies.append(folder)
            selections[file.id] = .init(kind: .movie, title: title, year: 2020,
                provenance: .catalog(identity: .init(provider: .tmdb, kind: .movie, recordID: String(number)), retrievedAt: date))
            expected[file.id] = ["Films", folder]
        }
        for number in 1...100 {
            let title = "Series \(number)"
            let folder = "\(title) (2022) {tvdb-\(number)}"
            shows.append(folder)
            inventory.append(directory(["TV Series", folder], names: ["Season 1", "SEASON_02"], inode: UInt64(100 + number)))
            for episode in 1...10 {
                let file = fixtures.file("Show-\(number)-\(episode).mp4", inode: UInt64(20_000 + files.count))
                files.append(file)
                selections[file.id] = .init(kind: .episode, title: title, year: 2022, season: 2,
                    episodes: [.init(number: episode)], provenance: .catalog(identity: .init(provider: .tvdb, kind: .episode,
                        recordID: "\(number)-\(episode)", seriesID: String(number)), retrievedAt: date))
                expected[file.id] = ["TV Series", folder, "SEASON_02"]
            }
        }
        inventory.append(directory(["Films"], names: movies.reversed(), inode: 30))
        inventory.append(directory(["TV Series"], names: shows.reversed(), inode: 31))
        let result = LibraryOrganization.plan(files: files, selections: selections, selectedIDs: Set(selections.keys),
            preset: .plex, root: root, rootPathComponents: ["Media"], directories: inventory)
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths == expected)
    }

    @Test(arguments: [
        ["Example Series (2022)", "EXAMPLE SERIES (2022)"],
        ["Example Series (2022)", "Example Series (2022) {tvdb-42}"],
        ["Example Series (2022) (TVDBID-42)", "EXAMPLE SERIES (2022) [tvdb-42]"],
        ["Example Series (2022) [unknown catalog]"]
    ])
    func `Ambiguous titles and unfamiliar annotations cannot become new folders`(names: [String]) {
        let result = organize(episodeMetadata(provider: .tvdb), context: ["TV Shows"],
                              directories: [directory([], names: names)])
        #expect(result.requestedPaths.isEmpty)
        #expect(result.issues.map(\.code) == ["libraryOrganization"])
    }

    @Test
    func `A provider match is scoped to its parent and does not collapse equivalent season aliases`() {
        let title = "Example Series (2022)"
        let tagged = "\(title) {tvdb-42}"
        let other = "\(title) {tvdb-99}"
        let inventory = [directory([], names: [other, tagged]), directory([other], names: ["Season 03"], inode: 31)]
        let metadata = episodeMetadata(provider: .tvdb)
        let correct = organize(metadata, context: ["TV"], directories: inventory + [
            directory([tagged], names: ["Season 3"], inode: 32)
        ])
        #expect(correct.issues.isEmpty)
        #expect(correct.requestedPaths.values.first == [tagged, "Season 3"])
        let ambiguous = organize(metadata, context: ["TV"], directories: inventory + [
            directory([tagged], names: ["Season 3", "SEASON-03"], inode: 32)
        ])
        #expect(ambiguous.requestedPaths.isEmpty)
        #expect(ambiguous.issues.map(\.code) == ["libraryOrganization"])
    }

    @Test func labeledMediaAndCompanionsAreNotConflictingTitleFolders() {
        let names = ["Film (2020) [tmdbid-42].mkv", "Film (2020) {tmdb-42}.en.srt", "Film (2020) (tvdb-1).nfo",
                     "Film (2020) {tmdb-99.MkV", "Film (2020) [tmdbid-42.en.forced.SRT"]
        let movie = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let result = organize(movie, context: ["Movies"], directories: [directory([], names: names)])
        #expect(result.issues.isEmpty && result.requestedPaths.values.first == ["Film (2020)"])
        let conflicting = directory([], names: names + ["Film (2020) [tmdbid-42]"])
        #expect(organize(movie, context: ["Movies"], directories: [conflicting]).requestedPaths.isEmpty)
    }

    @Test func onlyKnownDirectoriesCanSupplyFolderEvidence() throws {
        let movie = MetadataSelection(kind: .movie, title: "Café", year: 2020,
            provenance: .catalog(identity: .init(provider: .tmdb, kind: .movie, recordID: "42"), retrievedAt: .distantPast))
        let folder = "Cafe\u{301} (2020) {tmdb-42}"
        let damaged = "Café (2020) [tmdbid-99.mkv"
        let names = [folder, "Café (2020) {tmdb-42}", damaged]
        func plan(_ directories: [String]) -> LibraryOrganizationPlan {
            let inventory = LibraryDirectorySnapshot(destination: directory([], names: []).destination,
                occupantNames: names, directoryNames: Set(directories.map { Data($0.utf8) }))
            return organize(movie, context: ["Movies"], directories: [inventory])
        }
        let exact = try #require(plan([folder]).requestedPaths.values.first?.last)
        #expect(exact.utf8.elementsEqual(folder.utf8))
        #expect(plan([]).requestedPaths.values.first == ["Café (2020)"])
        #expect(plan([damaged]).requestedPaths.isEmpty)
    }

    @Test(arguments: ["Example Series (2022) {tvdb-99}", "Example Series (2022) [tmdbid-42]",
                      "Example Series (2022) {tvdb-99", "Example Series (2022) [TVDBID-42",
                      "Example Series (2022) (tvdb-99", "Example Series (2022) {tvdb-42} [tmdb-99",
                      "Example Series (2022) (TVDBID-99)", "Example Series (2022) (tmdb-42)",
                      "Example Series (2022) (imdbid-tt42)",
                      "Example Series (2022) {tvdb-42} [imdbid-tt0000099]",
                      "Example Series (2022) [tmdbid-99] {tvdb-42}",
                      "Example Series (2022) (tvdb-42) (TVDBID-99)"])
    func `Conflicting or stacked identifiers cannot authorize an existing show folder`(name: String) {
        expectBlockedFolder(name, for: episodeMetadata(provider: .tvdb))
    }

    @Test(arguments: [MediaKind.movie, .episode])
    func `A shared title folder cannot merge distinct records from one catalog`(kind: MediaKind) {
        let first = fixtures.file("First.mkv")
        let second = fixtures.file("Second.mp4", inode: 101)
        let movie = kind == .movie
        let provider: ProviderID = movie ? .tmdb : .tvdb
        let category = movie ? "Movies" : "TV"
        let title = "North Pier (2020)"
        let both: Set<UUID> = [first.id, second.id]
        func selection(_ record: String, season: Int, catalog: ProviderID) -> MetadataSelection {
            let identity = CatalogIdentity(provider: catalog, kind: kind, recordID: movie ? record : "10\(season)",
                seriesID: movie ? nil : record)
            return .init(kind: kind, title: "North Pier", year: 2020, season: movie ? nil : season,
                episodes: movie ? [] : [.init(number: 1)], provenance: .catalog(identity: identity, retrievedAt: .distantPast))
        }
        func plan(_ other: MetadataSelection, names: [String], included: Set<UUID>? = nil) -> LibraryOrganizationPlan {
            LibraryOrganization.plan(files: [first, second],
                selections: [first.id: selection("42", season: 1, catalog: provider), second.id: other],
                selectedIDs: both, preset: .plex, root: root, rootPathComponents: [category],
                directories: [directory([], names: names)], includedIDsForReview: included)
        }
        let distinct = selection("99", season: 2, catalog: provider)
        for names in [[String](), [title]] {
            let blocked = plan(distinct, names: names)
            #expect(blocked.requestedPaths.isEmpty)
            #expect(Set(blocked.issues.compactMap(\.fileID)) == both)
            #expect(blocked.issues.map(\.code) == ["libraryOrganization", "libraryOrganization"])
        }
        let excluded = plan(distinct, names: [title], included: [first.id])
        #expect(excluded.issues.isEmpty && excluded.requestedPaths.count == 2)
        let same = plan(selection("42", season: 2, catalog: provider), names: [title])
        #expect(same.issues.isEmpty && same.requestedPaths.count == 2)
        let mixed = plan(selection("99", season: 2, catalog: movie ? .tvdb : .tmdb), names: [title])
        #expect(mixed.issues.isEmpty && mixed.requestedPaths.count == 2)
        #expect(plan(selection("042", season: 2, catalog: provider), names: [title]).issues.isEmpty)
        let left = "\(title) {\(provider.rawValue)-42}"
        let right = "\(title) [\(provider.rawValue)id-99]"
        let separate = plan(distinct, names: [right, left])
        #expect(separate.issues.isEmpty)
        #expect(separate.requestedPaths[first.id] == (movie ? [left] : [left, "Season 01"]))
        #expect(separate.requestedPaths[second.id] == (movie ? [right] : [right, "Season 02"]))
    }

    @Test(arguments: [MediaKind.movie, .episode])
    func equivalentNewFolderSpellingsCannotMergeDistinctCatalogRecords(kind: MediaKind) {
        let first = fixtures.file("First.mkv")
        let second = fixtures.file("Second.mp4", inode: 101)
        let both: Set<UUID> = [first.id, second.id]
        let movie = kind == .movie
        func selection(_ title: String, id: String, season: Int) -> MetadataSelection {
            let identity = CatalogIdentity(provider: .tmdb, kind: movie ? .movie : .series, recordID: id)
            return .init(kind: kind, title: title, year: 2020, season: movie ? nil : season,
                episodes: movie ? [] : [.init(number: 1)], provenance: .catalog(identity: identity, retrievedAt: .distantPast))
        }
        func plan(_ title: String) -> LibraryOrganizationPlan {
            LibraryOrganization.plan(files: [first, second], selections: [
                first.id: selection("Café", id: "42", season: 1), second.id: selection(title, id: "99", season: 2)
            ], selectedIDs: both, preset: .jellyfin, root: root, rootPathComponents: [movie ? "Movies" : "TV"],
                directories: [directory([], names: [])])
        }
        let conflict = plan("CAFE\u{301}")
        #expect(conflict.requestedPaths.isEmpty)
        #expect(Set(conflict.issues.compactMap(\.fileID)) == both)
        let separate = plan("CAFE")
        #expect(separate.issues.isEmpty)
        #expect(separate.requestedPaths[first.id]?.first == "Café (2020)")
        #expect(separate.requestedPaths[second.id]?.first == "CAFE (2020)")
    }

    @Test(arguments: [
        CatalogIdentity(provider: .tvdb, kind: .episode, recordID: "42"),
        CatalogIdentity(provider: .tvdb, kind: .series, recordID: "99", seriesID: "42"),
        CatalogIdentity(provider: .tvdb, kind: .movie, recordID: "42", seriesID: "99")
    ])
    func `Missing or conflicting series evidence cannot authorize a matching numeric label`(identity: CatalogIdentity) {
        let movie = identity.kind == .movie
        let metadata = MetadataSelection(kind: movie ? .movie : .episode, title: "Example", year: 2022,
            season: movie ? nil : 3, episodes: movie ? [] : [.init(number: 2)],
            provenance: .catalog(identity: identity, retrievedAt: .distantPast))
        expectBlockedFolder("Example (2022) {tvdb-42}", for: metadata)
    }

    @Test(arguments: ["0", "042", "٤٢", "18446744073709551616"])
    func `A matching but noncanonical record number cannot authorize a movie folder`(record: String) {
        let identity = CatalogIdentity(provider: .tmdb, kind: .movie, recordID: record)
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020,
            provenance: .catalog(identity: identity, retrievedAt: .distantPast))
        expectBlockedFolder("Film (2020) [tmdbid-\(record)]", for: metadata)
    }

    private func expectBlockedFolder(_ name: String, for metadata: MetadataSelection) {
        let category = metadata.kind == .movie ? "Movies" : "Series"
        let inventory = [directory([], names: [category]), directory([category], names: [name], inode: 30)]
        let discovered = organize(metadata, context: ["Media"], directories: inventory)
        // A direct grant outside a recognized category must also prevent a nested hierarchy.
        let selected = organize(metadata, context: ["Media", name])
        for plan in [discovered, selected] {
            #expect(plan.requestedPaths.isEmpty)
            #expect(plan.issues.map(\.code) == ["libraryOrganization"])
        }
    }

    @Test(arguments: ["(tvdb-42)", "(TVDBID-42)", "[tvdbid-42]", "{tvdb-42}"])
    func `Catalog matching normalizes for comparison only and reuses exact folder spelling`(label: String) throws {
        let annotated = "Cafe\u{301} (2022) \(label)"
        let record = MetadataSelection(kind: .movie, title: "Café", year: 2022,
            provenance: .catalog(identity: .init(provider: .tvdb, kind: .movie, recordID: "42"), retrievedAt: Date()))
        let inventory = [directory([], names: ["Films"]), directory(["Films"], names: [annotated], inode: 30)]
        let result = organize(record, directories: inventory)
        let title = try #require(result.requestedPaths.values.first?.last)
        #expect(result.issues.isEmpty)
        #expect(title.utf8.elementsEqual(annotated.utf8))
        let manual = organize(.init(kind: .movie, title: "Café", year: 2022), directories: inventory)
        #expect(manual.requestedPaths.isEmpty)
        #expect(!manual.issues.isEmpty)
    }

    @Test(arguments: [
        CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42"),
        CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42", seriesID: "42"),
        CatalogIdentity(provider: .tvdb, kind: .episode, recordID: "42", seriesID: "42"),
        CatalogIdentity(provider: .tvdb, kind: .episode, recordID: "99", seriesID: "42")
    ])
    func `A parenthesized catalog marker can identify the selected series above a season`(identity: CatalogIdentity) {
        let context = ["TV", "Example Series (2022) (TVDBID-42)", "Season 03"]
        let metadata = MetadataSelection(kind: .episode, title: "Example Series", year: 2022, season: 3,
            episodes: [.init(number: 2)], provenance: .catalog(identity: identity, retrievedAt: .distantPast))
        let result = organize(metadata, context: context)
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == [])
        #expect(organize(episodeMetadata(provider: .tmdb), context: context).requestedPaths.isEmpty)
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

    @Test
    func `Music lookup preserves original Unicode bytes and refuses alternate album spellings`() throws {
        let artist = "CAFE\u{301}"
        let album = "de\u{301}but"
        let metadata = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Début", albumArtist: "Café"))
        func plan(_ names: [String]) -> LibraryOrganizationPlan {
            organize(metadata, context: ["Music"], directories: [
                directory([], names: [artist, "Other"]), directory([artist], names: names, inode: 31),
                directory(["Other"], names: ["DÉBUT"], inode: 32)
            ])
        }
        let result = plan([album])
        let path = try #require(result.requestedPaths.values.first)
        #expect(result.issues.isEmpty)
        #expect(path.joined(separator: "/").utf8.elementsEqual("\(artist)/\(album)".utf8))
        let ambiguous = plan([album, "DÉBUT"])
        #expect(ambiguous.requestedPaths.isEmpty)
        #expect(ambiguous.issues.map(\.code) == ["libraryOrganization"])
    }

    @Test(arguments: [false, true])
    func `A self-titled release distinguishes the artist from its identically named album`(albumRoot: Bool) {
        let metadata = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Artist", albumArtist: "Artist"))
        let context = albumRoot ? ["Music", "Artist", "ARTIST"] : ["Music", "Artist"]
        let result = organize(metadata, context: context, directories: [directory([], names: ["ARTIST"])])
        #expect(result.issues.isEmpty)
        #expect(result.requestedPaths.values.first == (albumRoot ? [] : ["ARTIST"]))
    }

    @Test
    func `A self-titled album still requires the correct artist and release`() {
        let same = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Artist", albumArtist: "Artist"))
        let other = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Other", albumArtist: "Artist"))
        let wrongArtist = organize(same, context: ["Music", "Someone Else", "Artist"])
        let wrongAlbum = organize(other, context: ["Music", "Artist", "Artist"])
        #expect(wrongArtist.requestedPaths.isEmpty && !wrongArtist.issues.isEmpty)
        #expect(wrongAlbum.requestedPaths.isEmpty && !wrongAlbum.issues.isEmpty)
    }

    @Test(arguments: [["Music", "Other Artist", "Record"], ["Music", "Artist", "Other Record"],
                      ["Music", "Other Artist", "Other Record"], ["Music", "Other Artist", "Artist"],
                      ["Music", "Other Artist"]])
    func `Choosing a different album or album artist cannot start another hierarchy`(context: [String]) {
        let metadata = MetadataSelection(kind: .music, title: "Track", music: .init(album: "Record", albumArtist: "Artist"))
        let result = organize(metadata, context: context)
        #expect(result.requestedPaths.isEmpty)
        #expect(result.issues.map(\.code) == ["libraryOrganization"])
    }

    @Test(arguments: [["Music", "Artist"], ["Music", "Artist", "Film (2020)"]])
    func `A mixed batch cannot put movies or shows inside a music item`(context: [String]) {
        for metadata in [MetadataSelection(kind: .movie, title: "Film", year: 2020), episodeMetadata()] {
            let result = organize(metadata, context: context)
            #expect(result.requestedPaths.isEmpty)
            #expect(result.issues.map(\.code) == ["libraryOrganization"])
        }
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
