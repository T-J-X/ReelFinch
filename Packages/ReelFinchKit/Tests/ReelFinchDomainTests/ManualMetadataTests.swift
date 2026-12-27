import Foundation
import Testing
import ReelFinchDomain

@Suite("Manual metadata editing")
struct ManualMetadataTests {
    @Test
    func explicitTVKindRequiresNumberingAndNeverBecomesAMovie() throws {
        var draft = ManualMetadataDraft(kind: .episode)
        draft.title = "Example Series"
        #expect(throws: ManualMetadataError.missingSeason) { try resolve(draft) }
        draft.season = "0"
        #expect(throws: ManualMetadataError.missingEpisodeNumbers) { try resolve(draft) }
        draft.episodes = "1"
        let selection = try resolve(draft)
        #expect(selection.kind == .episode)
        #expect(selection.season == 0)
    }

    @Test(arguments: ["1, 1", "1, two", "-1", "0", "10000", "1,,3", "1,  ,3", ",1", "1,", "+1", "1 +2"])
    func invalidEpisodeNumberingCannotConfirm(episodes: String) {
        var draft = ManualMetadataDraft(kind: .episode)
        draft.title = "Series"
        draft.season = "1"
        draft.episodes = episodes
        #expect(throws: ManualMetadataError.invalidEpisodeNumbers) { try resolve(draft) }
    }

    @Test func mixedEpisodeSeparatorsPreserveTitlesAndRejectEmptySlotsInBatch() throws {
        var draft = ManualMetadataDraft(kind: .episode)
        draft.title = "Harbour Lights"
        draft.season = "0"
        draft.episodes = " 03, 01 \n 02 "
        draft.episodeTitles = [1: "Dawn", 2: "Noon", 3: "Dusk"]
        let selection = try resolve(draft)
        #expect(selection.episodes.map(\.title) == ["Dawn", "Noon", "Dusk"])
        var malformed = draft
        malformed.episodes = "1, ,3"
        let edit = BatchMetadataEdit(kind: .episode, changes: [.year: .set("2026")])
        let review = edit.review(sources: [
            BatchMetadataSource(id: UUID(), draft: draft, previous: nil),
            BatchMetadataSource(id: UUID(), draft: malformed, previous: nil)
        ], language: "en", order: .aired)
        #expect(review.rows.first?.issues == [])
        #expect(review.rows.last?.selection == nil)
        #expect(throws: BatchMetadataEditError.invalidReview) {
            try review.confirmedSelections(userReviewed: true)
        }
    }

    @Test
    func `Four-digit seasons are supported through the documented upper bound`() throws {
        var draft = ManualMetadataDraft(kind: .episode)
        draft.title = "Series"
        draft.season = "9999"
        draft.episodes = "1"
        #expect(try resolve(draft).season == 9999)
        draft.season = "10000"
        #expect(throws: ManualMetadataError.invalidSeason) { try resolve(draft) }
        #expect(ManualMetadataError.invalidSeason.errorDescription?.contains("9999") == true)
    }

    @Test(arguments: ["Show.S01E02.Remastered.mkv", "Show.S01E01-E02.{edition-Extended}.mkv"])
    func `Edition labels cannot fill individual episode titles`(leaf: String) throws {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.edition != nil && parsed.episodeTitleHint == nil)
        let draft = ManualMetadataDraft(parsed: parsed, selection: nil)
        #expect(draft.episodeTitles.isEmpty && draft.edition.isEmpty)
        let selection = try resolve(draft)
        #expect(selection.episodes.map(\.number) == parsed.episodes)
        #expect(selection.episodes.allSatisfy { $0.title == nil })
    }

    @Test
    func `A numbered session title stays bound to its episode and never becomes a movie edition`() throws {
        let parsed = FilenameParser.parse("F1.2024.Round03.Bahrain.Qualifying.mkv")
        var draft = ManualMetadataDraft(parsed: parsed, selection: nil)
        #expect(draft.episodeTitles == [3: "Bahrain Grand Prix - Qualifying"])
        #expect(draft.edition.isEmpty)
        draft.episodes = "4"
        #expect(try resolve(draft).episodes.first?.title == nil)
        draft.kind = .movie
        let movie = try resolve(draft)
        #expect(movie.edition == nil && movie.episodes.isEmpty)
        #expect(ManualMetadataDraft(parsed: parsed, selection: movie).episodeTitles.isEmpty)
    }

    @Test
    func `Reopening a deliberately cleared session title cannot reapply its filename hint`() throws {
        let parsed = FilenameParser.parse("F1.2024.Round03.Bahrain.Qualifying.mkv")
        var draft = ManualMetadataDraft(parsed: parsed, selection: nil)
        draft.episodeTitles[3] = ""
        let saved = try resolve(draft)
        let reopened = ManualMetadataDraft(parsed: parsed, selection: saved)
        #expect(reopened.episodeTitles[3] == "")
        #expect(try resolve(reopened, previous: saved).episodes.first?.title == nil)
    }

    @Test
    func separateEpisodeTitlesRetainLiteralPlusAndTheirNumbering() throws {
        var draft = ManualMetadataDraft(kind: .episode)
        draft.title = "Series"
        draft.season = "1"
        draft.episodes = "3, 1"
        draft.episodeTitles = [1: "One + Two", 3: "Three"]
        let selection = try resolve(draft)
        #expect(selection.episodes.map(\.number) == [1, 3])
        #expect(selection.episodes.map(\.title) == ["One + Two", "Three"])
        let reopened = ManualMetadataDraft(parsed: .init(title: "Filename"), selection: selection)
        #expect(reopened.episodeTitles[1] == "One + Two")
        #expect(reopened.episodeTitles[3] == "Three")
        #expect(try NamingEngine.destinationLeaf(for: DomainFixtures().file("source.mkv"), metadata: selection)
            == "Series - S01E01E03 - One + Two + Three.mkv")
    }

    @Test
    func unknownEpisodeTitlesRemainUnknownAndBlockTemplatesThatRequireThem() throws {
        var draft = ManualMetadataDraft(kind: .episode)
        draft.title = "Series"
        draft.season = "1"
        draft.episodes = "1, 2"
        draft.episodeTitles = [1: "Pilot"]
        let selection = try resolve(draft)
        #expect(selection.episodes[1].title == nil)
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: DomainFixtures().file("source.mkv"), metadata: selection)
        }
    }

    @Test
    func movieEditionAndPartCanBeEditedAndClearedWithoutReturningOnReopen() throws {
        let parsed = ParsedMediaName(title: "Film", year: 2020, kind: .movie, edition: "Old Cut", part: 1)
        var draft = ManualMetadataDraft(parsed: parsed, selection: nil)
        draft.edition = "Final Cut"
        draft.part = "2"
        let edited = try resolve(draft)
        #expect(try NamingEngine.destinationLeaf(for: DomainFixtures().file("source.mkv"), metadata: edited,
            policy: NamingPreset.plex.policy) == "Film (2020) {edition-Final Cut} - pt2.mkv")
        draft.edition = ""
        draft.part = ""
        let cleared = try resolve(draft, previous: edited)
        #expect(cleared.edition == nil && cleared.part == nil)
        let reopened = ManualMetadataDraft(parsed: parsed, selection: cleared)
        #expect(reopened.edition.isEmpty && reopened.part.isEmpty)
        #expect(try NamingEngine.destinationLeaf(for: DomainFixtures().file("source.mkv"), metadata: cleared,
            policy: NamingPreset.plex.policy) == "Film (2020).mkv")
    }

    @Test
    func clearingMusicFieldsRetainsCatalogIdentityAndStorefront() throws {
        let identity = CatalogIdentity(provider: .iTunes, kind: .music, recordID: "track-7", releaseID: "release-2", trackID: "track-7")
        let previous = MetadataSelection(kind: .music, title: "Track", year: 2024, language: "fr",
            provenance: .catalog(identity: identity, retrievedAt: Date(timeIntervalSince1970: 1)),
            overrides: ["previousNote": "retained"], actualTitleLanguage: "fr",
            catalogURL: URL(string: "https://music.apple.com/gb/album/example/2"),
            music: .init(artist: "Artist", album: "Album", albumArtist: "Album Artist", trackNumber: 7,
                discNumber: 2, discCount: 2, releaseID: "release-2", storefront: "GB"))
        var draft = ManualMetadataDraft(parsed: .init(title: "Filename", kind: .music), selection: previous)
        draft.discCount = ""
        draft.albumArtist = ""
        draft.year = ""
        let edited = try resolve(draft, previous: previous)
        #expect(edited.music?.discCount == nil)
        #expect(edited.music?.albumArtist == nil)
        #expect(edited.year == nil)
        #expect(edited.music?.discNumber == 2)
        #expect(edited.music?.releaseID == "release-2")
        #expect(edited.music?.storefront == "GB")
        #expect(edited.provenance == previous.provenance)
        #expect(edited.catalogURL == previous.catalogURL)
        #expect(edited.language == "fr" && edited.actualTitleLanguage == "fr")
        #expect(edited.overrides["discCount"] == "")
        #expect(edited.overrides["previousNote"] == "retained")
        let reopened = ManualMetadataDraft(parsed: .init(title: "Filename", year: 2000, kind: .music,
            music: .init(albumArtist: "Inferred", discCount: 3)), selection: edited)
        #expect(reopened.discCount.isEmpty && reopened.albumArtist.isEmpty && reopened.year.isEmpty)
    }

    @Test
    func discCountValidationOnlyUsesTheCurrentDraft() throws {
        var draft = ManualMetadataDraft(kind: .music)
        draft.title = "Track"
        draft.disc = "3"
        draft.discCount = "2"
        #expect(throws: ManualMetadataError.discExceedsTotal) { try resolve(draft) }
        draft.discCount = ""
        #expect(try resolve(draft).music?.discCount == nil)
    }

    @Test
    func episodeEditsKeepSourceOrderAndOnlyRetainIDsForMatchingNumbersAndSeason() throws {
        let previous = MetadataSelection(kind: .episode, title: "Series", year: 2020, season: 1,
            episodes: [.init(number: 1, title: "Pilot", id: "episode-1", actualTitleLanguage: "de")],
            language: "de", order: .dvd,
            provenance: .catalog(identity: .init(provider: .tvdb, kind: .episode, recordID: "series-1", order: .dvd),
                retrievedAt: Date(timeIntervalSince1970: 1)))
        var draft = ManualMetadataDraft(parsed: .init(title: "Filename"), selection: previous)
        draft.episodes = "2, 1"
        draft.episodeTitles[2] = "Second"
        let edited = try resolve(draft, previous: previous)
        #expect(edited.language == "de" && edited.order == .dvd)
        #expect(edited.episodes[0].id == "episode-1")
        #expect(edited.episodes[1].id == nil)
        draft.season = "2"
        #expect(try resolve(draft, previous: previous).episodes.allSatisfy { $0.id == nil })
    }

    @Test
    func changingKindStartsManualIdentityInsteadOfReusingAnUnrelatedCatalogRecord() throws {
        let previous = MetadataSelection(kind: .episode, title: "Series", season: 1,
            episodes: [.init(number: 1, title: "Pilot")],
            provenance: .catalog(identity: .init(provider: .tmdb, kind: .episode, recordID: "123"),
                retrievedAt: Date(timeIntervalSince1970: 1)))
        var draft = ManualMetadataDraft(parsed: .init(title: "Filename"), selection: previous)
        draft.kind = .movie
        let edited = try resolve(draft, previous: previous)
        #expect(edited.kind == .movie)
        #expect(edited.season == nil && edited.episodes.isEmpty)
        if case .manual(_, let revision) = edited.provenance { #expect(revision == 1) }
        else { Issue.record("A changed media kind must begin Manual provenance") }
    }

    @Test
    func repeatedManualEditsKeepSelectionIdentityAndIncrementRevision() throws {
        var draft = ManualMetadataDraft(kind: .movie)
        draft.title = "Film"
        let first = try resolve(draft)
        draft.title = "Edited Film"
        let second = try resolve(draft, previous: first)
        guard case .manual(let firstID, let firstRevision) = first.provenance,
              case .manual(let secondID, let secondRevision) = second.provenance else {
            Issue.record("Both entries must retain Manual provenance")
            return
        }
        #expect(firstID == secondID)
        #expect(secondRevision == firstRevision + 1)
    }

    private func resolve(_ draft: ManualMetadataDraft, previous: MetadataSelection? = nil) throws -> MetadataSelection {
        try draft.selection(previous: previous, language: "en", order: .aired)
    }
}
