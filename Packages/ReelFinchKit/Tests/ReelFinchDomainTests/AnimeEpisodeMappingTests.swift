import Foundation
import Testing
import ReelFinchDomain

@Suite("Explicit anime episode mapping")
struct AnimeEpisodeMappingTests {
    private func source(numbers: [Int] = [1, 2], title: String? = "First") -> MetadataSelection {
        let ids = numbers.map { "42:\($0)" }
        let identity = CatalogIdentity(provider: .jikan, kind: .episode, recordID: "42", seriesID: "42",
            episodeIDs: ids, order: .absolute, orderRawValue: "myanimelist-entry")
        return MetadataSelection(kind: .episode, title: "Example Anime Part Two", year: 2024,
            episodes: zip(numbers, ids).map { EpisodeMetadata(number: $0.0, title: title, id: $0.1) },
            order: .absolute, provenance: .catalog(identity: identity, retrievedAt: Date(timeIntervalSince1970: 1)),
            confirmed: false, anime: .init(sourceEpisodeNumbers: numbers, seasonMappingConfirmed: false,
                episodeFacts: [.init(number: 1, isFiller: false, isRecap: true)]))
    }

    @Test func explicitMappingRetainsOriginalCatalogAndFlags() throws {
        let original = source()
        let mapped = try AnimeEpisodeMapping.confirm(original, seriesTitle: "Example Anime", seriesYear: 2020,
            season: 2, episodeNumbers: [13, 14], userReviewed: true)
        #expect(mapped.hasConfirmedAnimeSeasonMapping)
        #expect(mapped.provenance == original.provenance)
        #expect(mapped.order == .absolute)
        #expect(mapped.anime?.sourceEpisodeNumbers == [1, 2])
        #expect(mapped.anime?.episodeFacts == original.anime?.episodeFacts)
        #expect(mapped.episodes.map(\.id) == ["42:1", "42:2"])
        #expect(mapped.episodes.map(\.number) == [13, 14])
        #expect(try NamingEngine.destinationLeaf(for: DomainFixtures().file("source.mkv"), metadata: mapped,
            policy: NamingPreset.plex.policy) == "Example Anime (2020) - S02E13-E14 - First + First.mkv")
    }

    @Test func unreviewedMappingNeverConfirms() {
        #expect(throws: AnimeMappingError.reviewRequired) {
            try AnimeEpisodeMapping.confirm(source(), seriesTitle: "Example", seriesYear: 2020,
                season: 1, episodeNumbers: [1, 2], userReviewed: false)
        }
    }

    @Test(arguments: [[1], [1, 1], [2, 1], [0, 1], [9999, 10000]])
    func invalidMappingCannotDropOrInventEpisodeIdentity(numbers: [Int]) {
        #expect(throws: AnimeMappingError.invalidEpisodes) {
            try AnimeEpisodeMapping.confirm(source(), seriesTitle: "Example", seriesYear: 2020,
                season: 1, episodeNumbers: numbers, userReviewed: true)
        }
    }

    @Test func missingCatalogTitleStaysUnknown() throws {
        let mapped = try AnimeEpisodeMapping.confirm(source(numbers: [1], title: nil), seriesTitle: "Example",
            seriesYear: 2020, season: 0, episodeNumbers: [1], userReviewed: true)
        #expect(mapped.episodes.first?.title == nil)
        #expect(mapped.hasConfirmedAnimeSeasonMapping)
        #expect(throws: NamingError.self) { try NamingEngine.basename(metadata: mapped, policy: NamingPreset.plex.policy) }
    }

    @Test func unrelatedOrIncompleteMetadataCannotClaimAnimeMapping() {
        #expect(throws: AnimeMappingError.invalidSource) {
            try AnimeEpisodeMapping.confirm(.init(kind: .episode, title: "Manual", season: 1, episodes: [.init(number: 1)]),
                seriesTitle: "Example", seriesYear: 2020, season: 1, episodeNumbers: [1], userReviewed: true)
        }
    }

    @Test func sparseTargetCannotMasqueradeAsServerRange() throws {
        let mapped = try AnimeEpisodeMapping.confirm(source(), seriesTitle: "Example", seriesYear: 2020,
            season: 1, episodeNumbers: [1, 3], userReviewed: true)
        #expect(throws: NamingError.self) { try NamingEngine.basename(metadata: mapped, policy: NamingPreset.jellyfin.policy) }
    }
}
