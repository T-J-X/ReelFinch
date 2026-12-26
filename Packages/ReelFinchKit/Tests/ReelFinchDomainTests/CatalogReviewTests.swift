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
