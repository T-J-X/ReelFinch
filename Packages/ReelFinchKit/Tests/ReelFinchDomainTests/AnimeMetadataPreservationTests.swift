import Foundation
import Testing
import ReelFinchDomain

@Suite("Anime source facts and mapping edits")
struct AnimeMetadataPreservationTests {
    private var mapped: MetadataSelection {
        .init(kind: .episode, title: "Anime", year: 2020, season: 2,
            episodes: [.init(number: 1, title: "Episode", id: "1:13")], order: .absolute,
            provenance: .catalog(identity: .init(provider: .jikan, kind: .episode, recordID: "1", episodeIDs: ["1:13"],
                                                 order: .absolute, orderRawValue: "myanimelist-entry"), retrievedAt: Date()),
            anime: .init(sourceEpisodeNumbers: [13], seasonMappingConfirmed: true,
                         episodeFacts: [.init(number: 13, isFiller: false, isRecap: true)]))
    }

    @Test
    func `Literal episode title edits retain the source mapping and optional catalog flags`() throws {
        let previous = mapped
        var draft = ManualMetadataDraft(parsed: .init(title: ""), selection: previous)
        draft.episodeTitles[1] = "A + B"
        let result = try draft.selection(previous: previous, language: "en", order: .aired)
        #expect(result.hasConfirmedAnimeSeasonMapping)
        #expect(result.anime == previous.anime)
        #expect(result.order == .absolute)
        #expect(result.episodes.first?.id == "1:13")
        #expect(result.episodes.first?.title == "A + B")
    }

    @Test(arguments: ["title", "year", "season", "episodes"])
    func `Identity and number edits require anime mapping review again`(field: String) throws {
        let previous = mapped
        var draft = ManualMetadataDraft(parsed: .init(title: ""), selection: previous)
        switch field {
        case "title": draft.title = "Different Series"
        case "year": draft.year = "2021"
        case "season": draft.season = "3"
        default: draft.episodes = "2"
        }
        let result = try draft.selection(previous: previous, language: "en", order: .aired)
        #expect(!result.hasConfirmedAnimeSeasonMapping)
        #expect(result.anime?.seasonMappingConfirmed == false)
        #expect(result.anime?.sourceEpisodeNumbers == [13])
        #expect(result.anime?.episodeFacts == previous.anime?.episodeFacts)
        #expect(result.order == .absolute)
        #expect(throws: NamingError.self) { try NamingEngine.basename(metadata: result, policy: NamingPreset.plex.policy) }
    }

    @Test(arguments: [BatchMetadataField.title, .year, .season])
    func `Batch edits preserve catalog flags and require changed mappings to be reviewed`(field: BatchMetadataField) throws {
        let previous = mapped
        let id = UUID()
        let source = BatchMetadataSource(id: id, draft: .init(parsed: .init(title: ""), selection: previous), previous: previous)
        let value = field == .title ? "Different Series" : (field == .year ? "2021" : "3")
        let review = BatchMetadataEdit(kind: .episode, changes: [field: .set(value)]).review(sources: [source], language: "en", order: .aired)
        let result = try #require(try review.confirmedSelections(userReviewed: true)[id])
        #expect(result.anime?.seasonMappingConfirmed == false)
        #expect(result.anime?.sourceEpisodeNumbers == [13])
        #expect(result.anime?.episodeFacts == previous.anime?.episodeFacts)
        #expect(result.order == .absolute)
    }

    @Test(arguments: ["kind", "order", "rawOrder", "missingIDs", "mismatchedID", "sourceRange"])
    func `A persisted mapping flag cannot replace complete catalog evidence`(failure: String) {
        let identity = CatalogIdentity(provider: .jikan, kind: failure == "kind" ? .movie : .episode, recordID: "1",
            episodeIDs: failure == "missingIDs" ? [] : ["1:13"], order: failure == "order" ? .aired : .absolute,
            orderRawValue: failure == "rawOrder" ? "aired" : "myanimelist-entry")
        let metadata = MetadataSelection(kind: .episode, title: "Anime", year: 2020, season: 2,
            episodes: [.init(number: 1, title: "Episode", id: failure == "mismatchedID" ? "1:14" : "1:13")],
            order: .absolute, provenance: .catalog(identity: identity, retrievedAt: Date()),
            anime: .init(sourceEpisodeNumbers: [failure == "sourceRange" ? 100000 : 13], seasonMappingConfirmed: true))
        #expect(!metadata.hasConfirmedAnimeSeasonMapping)
        #expect(throws: NamingError.self) { try NamingEngine.basename(metadata: metadata, policy: NamingPreset.plex.policy) }
    }
}
