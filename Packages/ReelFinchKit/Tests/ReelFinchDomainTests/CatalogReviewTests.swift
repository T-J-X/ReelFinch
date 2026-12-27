import Foundation
import Testing
import ReelFinchDomain

@Suite("Catalog selection and provider reset")
struct CatalogReviewTests {
    private let movie = MetadataSelection(kind: .movie, title: "Film", year: 2021, language: "fr",
        provenance: .catalog(identity: .init(provider: .tmdb, kind: .movie, recordID: "42"),
                             retrievedAt: Date(timeIntervalSince1970: 1_700_000_000)),
        confirmed: false, actualTitleLanguage: "en", catalogURL: URL(string: "https://example.invalid/film/42"))
    private let parsed = ParsedMediaName(title: "Film", year: 2021, kind: .movie, edition: "Extended", part: 3)

    @Test
    func reviewedQualifiersRemainSeparateFromTheOriginalProviderSelection() throws {
        let edited = MetadataSelection(kind: .movie, title: "Local title", year: 2020, edition: "Festival", part: 2)
        let match = CatalogReview(confirmed: movie, parsed: parsed, previous: edited)
        #expect(match.selection.title == "Film" && match.selection.year == 2021)
        #expect(match.selection.edition == "Festival" && match.selection.part == 2)
        #expect(match.selection.overrides == ["edition": "Festival", "part": "2"])
        #expect(match.provider.edition == nil && match.provider.part == nil && match.provider.overrides.isEmpty)
        for item in [match.provider, match.selection] {
            #expect(item.confirmed && item.provenance == movie.provenance)
            #expect(item.language == "fr" && item.actualTitleLanguage == "en" && item.catalogURL == movie.catalogURL)
        }
        let file = DomainFixtures().file("Input.mkv")
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: match.provider, policy: NamingPolicy()) == "Film (2021).mkv")
    }

    @Test
    func yearlessMultipartMoviesKeepDistinctNamesAfterCatalogConfirmation() throws {
        let fixtures = DomainFixtures()
        let names = try [1, 2].map { part in
            let file = fixtures.file("Film {tmdb-42} {edition-Festival} - pt\(part).mkv", inode: UInt64(100 + part))
            let hints = FilenameParser.parse(file.leafName)
            #expect(hints.year == nil && hints.kind == .unknown)
            #expect(hints.edition == "Festival" && hints.part == part)
            let match = CatalogReview(confirmed: movie, parsed: hints, previous: nil)
            #expect(match.selection.confirmed && match.selection.provenance == movie.provenance)
            #expect(match.provider.edition == nil && match.provider.part == nil && match.provider.overrides.isEmpty)
            return try NamingEngine.destinationLeaf(for: file, metadata: match.selection)
        }
        #expect(names == ["Film (2021) [Festival] - Part 1.mkv", "Film (2021) [Festival] - Part 2.mkv"])
    }

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func reimportingASplitSequelPreservesEachPartAndSubtitle(preset: NamingPreset) throws {
        let fixtures = DomainFixtures()
        let source = fixtures.file("Incoming.mkv")
        let resolved = MetadataSelection(kind: .movie, title: "North Pier Part 2", year: 2020,
                                         provenance: movie.provenance, confirmed: false)
        var files: [FileSnapshot] = []
        var selections: [UUID: MetadataSelection] = [:]
        for part in [1, 2] {
            let selection = MetadataSelection(kind: .movie, title: resolved.title, year: 2020, part: part)
            let leaf = try NamingEngine.destinationLeaf(for: source, metadata: selection, policy: preset.policy)
            let video = fixtures.file(leaf, inode: UInt64(100 + part))
            files.append(video)
            files.append(fixtures.file(video.basename + ".en.srt", kind: .sidecar, inode: UInt64(200 + part)))
            let parsed = FilenameParser.parse(leaf)
            #expect(parsed.title == resolved.title && parsed.part == part && parsed.year == 2020)
            let match = CatalogReview(confirmed: resolved, parsed: parsed, previous: nil)
            #expect(match.selection.part == part && match.provider.part == nil)
            selections[video.id] = match.selection
        }
        let preview = ReadOnlyNamePreview.make(files: files, selections: selections,
            selectedIDs: Set(selections.keys), policy: preset.policy)
        #expect(preview.count == 4)
        #expect(preview.allSatisfy { $0.isUnchanged == true && $0.proposedName == $0.file.leafName && $0.issues.isEmpty })
    }

    @Test func catalogTitleDisambiguatesLegacyPartMarkers() throws {
        let resolved = MetadataSelection(kind: .movie, title: "North Pier Part 2", year: 2020,
                                         provenance: movie.provenance, confirmed: false)
        let file = DomainFixtures().file("North.Pier.Part.2.2020.{tmdb-42}.mkv")
        let parsed = FilenameParser.parse(file.leafName)
        #expect(parsed.title == "North Pier" && parsed.part == 2 && parsed.year == 2020)
        let matched = CatalogReview(confirmed: resolved, parsed: parsed, previous: nil)
        #expect(matched.selection.part == nil && matched.provider.part == nil)
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: matched.selection) == "North Pier Part 2 (2020).mkv")

        let abbreviated = FilenameParser.parse("north_pier_pt_02_2020.mkv")
        #expect(abbreviated.part == 2)
        #expect(CatalogReview(confirmed: resolved, parsed: abbreviated, previous: nil).selection.part == nil)
        let corrected = MetadataSelection(kind: .movie, title: "Local", part: 3)
        #expect(CatalogReview(confirmed: resolved, parsed: parsed, previous: corrected).selection.part == 3)
        for leaf in ["North.Pier.2020.Part.2.mkv", "North.Pier.2020.pt2.mkv", "North.Pier.CD2.2020.mkv",
                     "Other.Part.2.2020.mkv", "North Pier Part 2 (2020) - Part 2.mkv"] {
            let hints = FilenameParser.parse(leaf)
            #expect(CatalogReview(confirmed: resolved, parsed: hints, previous: nil).selection.part == 2)
        }
    }

    @Test func legacyParsedMovieWithoutMarkerEvidenceKeepsItsPart() throws {
        let payload = Data(#"{"title":"North Pier","year":2020,"kind":"movie","episodes":[],"part":2,"warnings":[]}"#.utf8)
        let hints = try JSONDecoder().decode(ParsedMediaName.self, from: payload)
        let resolved = MetadataSelection(kind: .movie, title: "North Pier Part 2", year: 2020,
                                         provenance: movie.provenance, confirmed: false)
        #expect(CatalogReview(confirmed: resolved, parsed: hints, previous: nil).selection.part == 2)
    }

    @Test func aYearlessSequelTitleDoesNotDuplicateItsNumberAsASplitPart() throws {
        let file = DomainFixtures().file("Harbor Part 2.mkv")
        let resolved = MetadataSelection(kind: .movie, title: "Harbor Part 2", year: 2021,
                                         provenance: movie.provenance, confirmed: false)
        let match = CatalogReview(confirmed: resolved, parsed: FilenameParser.parse(file.leafName), previous: nil)
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: match.selection) == "Harbor Part 2 (2021).mkv")
    }

    @Test
    func aReviewedClearSurvivesRematchingWithoutReinstatingAFilenameHint() {
        let cleared = MetadataSelection(kind: .movie, title: "Film", provenance: movie.provenance,
                                        overrides: ["edition": "", "part": ""])
        let match = CatalogReview(confirmed: movie, parsed: parsed, previous: cleared)
        #expect(match.selection.edition == nil && match.selection.part == nil)
        #expect(match.selection.overrides == cleared.overrides && match.provider.overrides.isEmpty)
        let initial = CatalogReview(confirmed: movie, parsed: parsed, previous: nil)
        #expect(initial.selection.edition == "Extended" && initial.selection.part == 3)
        #expect(initial.provider.edition == nil && initial.provider.part == nil)
    }

    @Test
    func motorsportLabelsAndPreviousMediaKindsCannotSupplyMovieQualifiers() {
        let racing = FilenameParser.parse("Formula.1.2024.Round01.Bahrain.Grand.Prix.Race.mkv")
        #expect(racing.kind == .episode && racing.edition != nil)
        let matchedMovie = CatalogReview(confirmed: movie, parsed: racing, previous: nil)
        #expect(matchedMovie.selection.edition == nil && matchedMovie.selection.part == nil)
        let episode = MetadataSelection(kind: .episode, title: "Series", season: 1,
            episodes: [.init(number: 1, title: "Pilot")],
            provenance: .catalog(identity: .init(provider: .tvdb, kind: .episode, recordID: "7"), retrievedAt: .distantPast),
            confirmed: false)
        let matchedTV = CatalogReview(confirmed: episode, parsed: parsed,
                                      previous: .init(kind: .movie, title: "Film", edition: "Festival", part: 2))
        #expect(matchedTV.selection.edition == nil && matchedTV.selection.part == nil)
        #expect(matchedTV.selection.episodes == episode.episodes && matchedTV.selection == matchedTV.provider)
    }

    @Test
    func trackAndReleaseEvidenceSurvivesCatalogConfirmation() {
        let music = MusicMetadata(artist: "Artist", album: "Album", albumArtist: "Artist", trackNumber: 4, discNumber: 2)
        let resolved = MetadataSelection(kind: .music, title: "Track",
            provenance: .catalog(identity: .init(provider: .musicBrainz, kind: .music, recordID: "record",
                releaseID: "release", trackID: "track"), retrievedAt: .distantPast), confirmed: false, music: music)
        let match = CatalogReview(confirmed: resolved, parsed: parsed, previous: nil)
        #expect(match.selection == match.provider && match.selection.confirmed)
        #expect(match.selection.music == music && match.selection.provenance == resolved.provenance)
        #expect(match.selection.edition == nil && match.selection.part == nil)
    }
}
