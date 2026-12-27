import Foundation
import ReelFinchDomain
import ReelFinchProviders
import Testing

/// Only the listed synthetic metadata routes are available. No image or media bytes are needed.
private actor WorkflowTransport: ProviderHTTPTransport {
    private let fixtures: [String: String]
    private(set) var requests: [ProviderHTTPRequest] = []

    init(_ fixtures: [String: String]) { self.fixtures = fixtures }

    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) throws -> ProviderHTTPResponse {
        try Task.checkCancellation()
        requests.append(request)
        guard let body = fixtures[request.url.path] else {
            Issue.record("Unexpected catalog request \(request.url.path)")
            throw ProviderError.invalidRequest
        }
        let data = Data(body.utf8)
        guard data.count <= maximumBytes else { throw ProviderError.responseTooLarge }
        return ProviderHTTPResponse(status: 200, data: data)
    }
}

@Suite("Catalog requests through reviewed library names")
struct CatalogSearchWorkflowTests {
    @Test func movieLeafHintsRespectTheSelectedNumericNamespace() throws {
        let examples: [(String, ProviderID, ProviderID)] = [
            ("North Pier (1999) {TmDb-42}.MkV", .tmdb, .tvdb),
            ("North Pier (1999) [TVDBid-42].mp4", .tvdb, .tmdb)
        ]
        for (leaf, provider, foreign) in examples {
            let hint = CatalogSearchRequest.movieIDHint(forLeafName: leaf, provider: provider, language: "fr-FR")
            let expected = try CatalogSearchRequest(provider: provider, kind: .movie, field: .recordID,
                                                    value: "42", language: "fr-FR")
            #expect(hint == expected)
            #expect(CatalogSearchRequest.movieIDHint(forLeafName: leaf, provider: foreign, language: "en") == nil)
            #expect(CatalogSearchRequest.movieIDHint(forLeafName: leaf, provider: provider, language: "en/42") == nil)
        }
    }

    @Test(arguments: [
        "North Pier {tmdb-1999}.mkv", "North Pier (1999) S00E01 {tmdb-42}.mkv",
        "North Pier (1999) S01E00 [imdbid-tt0000042].mkv", "North Pier (1999) {tmdb-42}.flac",
        "North Pier (1999) {tmdb-42}.srt", "North Pier (1999) {tmdb-42}.txt",
        "/Movies/North Pier (1999) {tmdb-42}.mkv", #"Movies\North Pier (1999) {tmdb-42}.mkv"#,
        "North Pier (1999) {tmdb-42} [tmdbid-42].mkv", "North Pier (1999) [tvdbid-9] {tmdb-42}.mkv",
        "North Pier (1999) {tmdb-042}.mkv", "North Pier (1999) [tvdbid-0].mkv",
        "North Pier (1999) [imdbid-0000042].mkv", "North Pier (1999) (tmdb-42].mkv",
        "North Pier (1999) {edition-Restored [tmdbid-42]}.mkv",
        "North Pier (1999) {edition-Cut {tmdb-42}}.mkv", "North Pier (1999) {EDITION-Cut [tmdbid-42].mkv",
        "North Pier (1999) [tmdbid-2024}.mkv", "North Pier (1999) {tmdb-42} [tmdb-3.mp4",
        "North Pier (1999) {tmdb- 42}.mkv", "North Pier (1999) [tmdbid-42 S01E02].mkv",
        "North Pier (1999) {tmdb-42}\n.mkv", "Unknown {tmdb-42}.mp4"
    ])
    func ambiguousOrNonMovieLeavesOfferNoID(leaf: String) {
        for provider in [ProviderID.tmdb, .tvdb] {
            #expect(CatalogSearchRequest.movieIDHint(forLeafName: leaf, provider: provider, language: "en") == nil)
        }
    }

    @Test func imdbMovieHintWaitsForSearchAndNeverFallsBackToSeriesOrTitle() async throws {
        let leaf = "Private Guess (1999) (IMDbID-TT0000042).mov"
        let transport = WorkflowTransport([
            "/3/find/tt0000042": #"{"movie_results":[],"tv_results":[{"id":42,"name":"Series only"}]}"#,
            "/v4/login": #"{"data":{"token":"dummy-session"}}"#,
            "/v4/search/remoteid/tt0000042": #"{"data":[{"series":{"id":42,"name":"Series only"}}]}"#
        ])
        let catalogs: [any MetadataProvider] = [
            TMDbProvider(token: "dummy-fixture-token", transport: transport),
            TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        ]
        let drafts = try catalogs.map { catalog in
            let hint = CatalogSearchRequest.movieIDHint(forLeafName: leaf, provider: catalog.identity, language: "en")
            let expected = try CatalogSearchRequest(provider: catalog.identity, kind: .movie, field: .imdbID,
                                                    value: "tt0000042", language: "en")
            #expect(hint == expected)
            return try #require(hint)
        }
        #expect(CatalogSearchRequest.movieIDHint(forLeafName: leaf, provider: .jikan, language: "en") == nil)
        #expect(await transport.requests.isEmpty)
        for (draft, catalog) in zip(drafts, catalogs) {
            let results = try await draft.search(using: catalog)
            #expect(results.candidates.isEmpty)
        }
        let requests = await transport.requests
        #expect(requests.map(\.url.path) == ["/3/find/tt0000042", "/v4/login", "/v4/search/remoteid/tt0000042"])
        #expect(requests.map(\.method) == ["GET", "POST", "GET"])
        #expect(requests.compactMap(\.url.query) == ["external_source=imdb_id&language=en"])
        #expect(requests.filter { $0.method == "GET" }.allSatisfy { $0.body == nil })
    }

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func movieIDDisclosesOnlyTheRecordAndLocaleUntilReview(preset: NamingPreset) async throws {
        let source = "Private.Guess.1999.MkV"
        let transport = WorkflowTransport([
            "/3/movie/42": #"{"id":42,"title":"La Brume","original_title":"Mist","release_date":"2021-06-01","poster_path":"/fixtureA42.jpg"}"#
        ])
        let catalog = TMDbProvider(token: "dummy-fixture-token", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tmdb, kind: .movie, field: .recordID,
            value: "42", language: "fr-FR", year: "1999", artist: source, album: "Private Guess")
        #expect(draft.year == nil && draft.artist == nil && draft.album == nil)
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.matches(for: draft).first)
        #expect(candidate.identity == CatalogIdentity(provider: .tmdb, kind: .movie, recordID: "42"))
        #expect(candidate.poster?.url(for: .thumbnail).absoluteString == "https://image.tmdb.org/t/p/w185/fixtureA42.jpg")
        let resolved = try await results.resolve(candidate, for: draft, using: catalog,
            season: nil, episodeNumbers: [], order: .aired)
        #expect(resolved.provenance == .catalog(identity: candidate.identity, retrievedAt: candidate.retrievedAt))
        try checkReview(resolved, source: source, preset: preset, expectedPath: "Movies/La Brume (2021)/La Brume (2021).MkV")

        let requests = await transport.requests
        #expect(requests.map(\.url.absoluteString) == ["https://api.themoviedb.org/3/movie/42?language=fr-FR"])
        #expect(requests.allSatisfy { $0.method == "GET" && $0.body == nil })
    }

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func tvdbSeriesIDNeedsExplicitAiredSpecialsBeforePlanning(preset: NamingPreset) async throws {
        let source = "Private.Guess.S08E09.mp4"
        let transport = WorkflowTransport([
            "/v4/login": #"{"data":{"token":"dummy-session"}}"#,
            "/v4/series/42/extended": #"""
            {"data":{"id":42,"name":"Glimmer","firstAired":"2022-01-01",
                     "image":"https://artworks.thetvdb.com/banners/series/42/posters/fixture42.jpg",
                     "seasons":[{"number":0,"type":{"id":1,"type":"official"}}]}}
            """#,
            "/v4/series/42/translations/fra": #"{"data":{"entityId":42,"name":"Lueur","language":"fra"}}"#,
            "/v4/seasons/types": #"{"data":[{"id":1,"type":"official"}]}"#,
            "/v4/series/42/episodes/official": #"""
            {"data":{"series":{"id":42},"episodes":[
                {"id":702,"seriesId":42,"seasonNumber":0,"number":2,"name":"Night"},
                {"id":701,"seriesId":42,"seasonNumber":0,"number":1,"name":"Dawn"}
            ]},"links":{"next":null}}
            """#,
            "/v4/episodes/701/translations/fra": #"{"data":{"entityId":701,"name":"Aube","language":"fra"}}"#,
            "/v4/episodes/702/translations/fra": #"{"data":{"entityId":702,"name":"Nuit","language":"fra"}}"#
        ])
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tvdb, kind: .episode, field: .recordID,
            value: "42", language: "fr-FR", year: "1999", artist: source, album: "Private Guess")
        #expect(draft.kind == .series && draft.year == nil && draft.artist == nil && draft.album == nil)
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.matches(for: draft).first)
        #expect(candidate.identity == CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42"))
        #expect(candidate.poster?.url(for: .preview).lastPathComponent == "fixture42.jpg")
        await #expect(throws: ProviderError.missingEpisode) {
            try await results.resolve(candidate, for: draft, using: catalog, season: nil, episodeNumbers: [], order: .aired)
        }
        await #expect(throws: ProviderError.unsupportedOrder) {
            try await results.resolve(candidate, for: draft, using: catalog, season: 0, episodeNumbers: [1, 2], order: .dvd)
        }
        #expect(await transport.requests.count == 3)
        let numbers = try #require(AiredEpisodeSelection(season: "00", episodes: "02, 01"))
        let resolved = try await results.resolve(candidate, for: draft, using: catalog,
            season: numbers.season, episodeNumbers: numbers.numbers, order: .aired)
        guard case .catalog(let identity, _) = resolved.provenance else {
            Issue.record("Missing TheTVDB provenance")
            return
        }
        #expect(identity == CatalogIdentity(provider: .tvdb, kind: .episode, recordID: "42", seriesID: "42",
                                           episodeIDs: ["701", "702"], order: .aired, orderRawValue: "official"))
        try checkReview(resolved, source: source, preset: preset,
            expectedPath: "TV Shows/Lueur (2022)/Season 00/Lueur (2022) - S00E01-E02 - Aube + Nuit.mp4")

        let requests = await transport.requests
        #expect(requests.map(\.url.path) == ["/v4/login", "/v4/series/42/extended", "/v4/series/42/translations/fra",
                                            "/v4/seasons/types", "/v4/series/42/episodes/official",
                                            "/v4/episodes/701/translations/fra", "/v4/episodes/702/translations/fra"])
        #expect(requests.allSatisfy { $0.url.host == "api4.thetvdb.com" })
        #expect(requests.compactMap(\.url.query) == ["page=0&season=0"])
        #expect(requests.dropFirst().allSatisfy { $0.method == "GET" && $0.body == nil })
        let login = try #require(requests.first?.body)
        let fields = try JSONDecoder().decode([String: String].self, from: login)
        #expect(fields == ["apikey": "dummy-api-key"])
    }

    @Test(arguments: [CatalogSearchRequest.Field.tvdbID, .imdbID])
    func externalSeriesIDStaysInTheSelectedTMDbCatalog(field: CatalogSearchRequest.Field) async throws {
        let value = field == .tvdbID ? "42" : "tt0000042"
        let namespace = field == .tvdbID ? "tvdb_id" : "imdb_id"
        let transport = WorkflowTransport([
            "/3/find/\(value)": #"{"movie_results":[{"id":301,"title":"Wrong kind"}],"tv_results":[{"id":301,"name":"Watchtower"}]}"#,
            "/3/tv/301": #"{"id":301,"name":"Watchtower","first_air_date":"2020-01-01"}"#,
            "/3/tv/301/season/1": #"{"season_number":1,"episodes":[{"show_id":301,"id":907,"season_number":1,"episode_number":7,"name":"Lookout"}]}"#
        ])
        let catalog = TMDbProvider(token: "dummy", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tmdb, kind: .episode, field: field, value: value,
                                             language: "en", year: "1999")
        let results = try await draft.search(using: catalog)
        #expect(results.matches(for: draft).map(\.title) == ["Watchtower"])
        let candidate = try #require(results.candidates.first)
        #expect(candidate.identity == CatalogIdentity(provider: .tmdb, kind: .series, recordID: "301"))
        let resolved = try await results.resolve(candidate, for: draft, using: catalog, season: 1, episodeNumbers: [7], order: .aired)
        #expect(!resolved.confirmed && resolved.episodes.first?.id == "907")
        guard case .catalog(let identity, _) = resolved.provenance else {
            Issue.record("Missing TMDb provenance")
            return
        }
        #expect(identity.provider == .tmdb && identity.recordID == "301" && identity.seriesID == "301")
        let requests = await transport.requests
        #expect(requests.map(\.url.path) == ["/3/find/\(value)", "/3/tv/301", "/3/tv/301/season/1"])
        #expect(requests.allSatisfy { $0.url.host == "api.themoviedb.org" && $0.body == nil })
        #expect(requests.compactMap(\.url.query) == ["external_source=\(namespace)&language=en", "language=en", "language=en"])
    }

    @Test func changedDraftOrCatalogAndUnlistedCandidatesCannotResolve() async throws {
        let transport = WorkflowTransport(["/3/search/movie": #"{"results":[{"id":42,"title":"North","release_date":"2022-01-01"}]}"#])
        let catalog = TMDbProvider(token: "dummy", transport: transport)
        let other = TVDBProvider(apiKey: "dummy", transport: transport)
        func draft(provider: ProviderID = .tmdb, kind: MediaKind = .movie, field: CatalogSearchRequest.Field = .title,
                   value: String = "42", language: String = "en", year: String? = "2022") throws -> CatalogSearchRequest {
            try CatalogSearchRequest(provider: provider, kind: kind, field: field, value: value, language: language, year: year)
        }
        let original = try draft()
        await #expect(throws: ProviderError.unsupportedLookup) { try await original.search(using: other) }
        let results = try await original.search(using: catalog)
        let candidate = try #require(results.matches(for: original).first)
        #expect(results.matches(for: nil).isEmpty)
        let changed = try [draft(provider: .tvdb), draft(kind: .episode), draft(field: .recordID),
                           draft(value: "43"), draft(language: "fr"), draft(year: "2023")]
        for edit in changed {
            #expect(results.matches(for: edit).isEmpty)
            await #expect(throws: ProviderError.invalidated) {
                try await results.resolve(candidate, for: edit, using: catalog, season: nil, episodeNumbers: [], order: .aired)
            }
        }
        await #expect(throws: ProviderError.invalidated) {
            try await results.resolve(candidate, for: original, using: other, season: nil, episodeNumbers: [], order: .aired)
        }
        let altered = MetadataCandidate(identity: candidate.identity, title: "Different", retrievedAt: candidate.retrievedAt)
        await #expect(throws: ProviderError.invalidated) {
            try await results.resolve(altered, for: original, using: catalog, season: nil, episodeNumbers: [], order: .aired)
        }
        #expect(await transport.requests.count == 1)
    }

    @Test func duplicateCatalogRecordsCannotBePresentedAsDistinctMatches() async throws {
        let transport = WorkflowTransport([
            "/3/search/tv": #"{"results":[{"id":42,"name":"North"},{"id":42,"name":"South"}]}"#
        ])
        let catalog = TMDbProvider(token: "dummy", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tmdb, kind: .series, value: "North", language: "en")
        await #expect(throws: ProviderError.malformedResponse) { try await draft.search(using: catalog) }
    }

    @Test(arguments: [true, false])
    func conflictingMusicRowsRequireDistinctReleaseIdentities(sameRelease: Bool) async throws {
        let secondRelease = sameRelease ? 19 : 20
        let transport = WorkflowTransport(["/search": #"""
        {"resultCount":2,"results":[
            {"wrapperType":"track","kind":"song","trackId":42,"collectionId":19,"trackName":"First Light","trackNumber":7},
            {"wrapperType":"track","kind":"song","trackId":42,"collectionId":\#(secondRelease),"trackName":"Other Mix","trackNumber":7}
        ]}
        """#])
        let catalog = ITunesProvider(transport: transport, rateLimiter: ProviderRequestLimiter(minimumInterval: 0))
        let draft = try CatalogSearchRequest(provider: .iTunes, kind: .music, value: "First Light", language: "en")
        if sameRelease {
            await #expect(throws: ProviderError.malformedResponse) { try await draft.search(using: catalog) }
        } else {
            let results = try await draft.search(using: catalog)
            #expect(results.matches(for: draft).compactMap(\.identity.releaseID) == ["19", "20"])
        }
        #expect(await transport.requests.count == 1)
    }

    @Test func airedEntriesRespectNamingBoundsAndDistinctEpisodeNumbers() throws {
        let specials = try #require(AiredEpisodeSelection(season: "0", episodes: "2, 01"))
        #expect(specials.season == 0 && specials.numbers == [1, 2])
        let upper = try #require(AiredEpisodeSelection(season: "9999", episodes: "9999"))
        #expect(upper.season == 9999 && upper.numbers == [9999])
        for season in ["-1", "10000", "1/2", ""] {
            #expect(AiredEpisodeSelection(season: season, episodes: "1") == nil)
        }
        for episodes in ["0", "10000", "1,01", "1,,2", "３", "1-3", ""] {
            #expect(AiredEpisodeSelection(season: "1", episodes: episodes) == nil)
        }
    }

    @Test func animeSourceNumbersStaySeparateFromReviewedAiredFields() async throws {
        let show = #"{"mal_id":42,"type":"TV","title":"Northern Lights","year":2024}"#
        let transport = WorkflowTransport([
            "/v4/anime": #"{"data":[\#(show)]}"#,
            "/v4/anime/42": #"{"data":\#(show)}"#,
            "/v4/anime/42/episodes/10000": #"{"data":{"mal_id":10000,"url":"https://myanimelist.net/anime/42/episode/10000","title":"Dawn"}}"#
        ])
        let catalog = JikanProvider(transport: transport, rateLimiter: ProviderRequestLimiter(minimumInterval: 0))
        #expect(CatalogSearchRequest.fields(for: .jikan, kind: .episode) == [.title])
        let draft = try CatalogSearchRequest(provider: .jikan, kind: .episode, value: "Northern Lights", language: "en")
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.matches(for: draft).first)
        let source = try await results.resolve(candidate, for: draft, using: catalog, season: nil,
                                               episodeNumbers: [10000], order: .absolute)
        #expect(!source.confirmed && source.season == nil && source.order == .absolute)
        #expect(source.anime?.sourceEpisodeNumbers == [10000] && source.anime?.seasonMappingConfirmed == false)
        #expect(throws: AnimeMappingError.reviewRequired) {
            try AnimeEpisodeMapping.confirm(source, seriesTitle: "Northern Lights", seriesYear: 2024,
                                             season: 2, episodeNumbers: [7], userReviewed: false)
        }
        let mapped = try AnimeEpisodeMapping.confirm(source, seriesTitle: "Northern Lights", seriesYear: 2024,
                                                      season: 2, episodeNumbers: [7], userReviewed: true)
        #expect(mapped.provenance == source.provenance && mapped.episodes.first?.id == "42:10000")
        let name = try NamingEngine.basename(metadata: mapped, policy: NamingPreset.plex.policy)
        #expect(name == "Northern Lights (2024) - S02E07 - Dawn")
    }

    @Test func musicSearchStillBindsArtistAlbumTrackAndStorefront() async throws {
        let song = #"""
        {"resultCount":1,"results":[{"wrapperType":"track","kind":"song","trackId":42,"collectionId":19,
        "trackName":"First Light","artistName":"North Channel","collectionName":"Open Water","trackNumber":7}]}
        """#
        let transport = WorkflowTransport(["/search": song, "/lookup": song])
        let catalog = ITunesProvider(transport: transport, rateLimiter: ProviderRequestLimiter(minimumInterval: 0))
        #expect(CatalogSearchRequest.fields(for: .iTunes, kind: .music) == [.title])
        let draft = try CatalogSearchRequest(provider: .iTunes, kind: .music, value: "First Light", language: "en",
                                             artist: "North Channel", album: "Open Water")
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.matches(for: draft).first)
        let edit = try CatalogSearchRequest(provider: .iTunes, kind: .music, value: "First Light", language: "en",
                                            artist: "North Channel", album: "Another Release")
        #expect(results.matches(for: edit).isEmpty)
        #expect(candidate.identity == CatalogIdentity(provider: .iTunes, kind: .music, recordID: "42", releaseID: "19", trackID: "42"))
        let resolved = try await results.resolve(candidate, for: draft, using: catalog,
                                                 season: nil, episodeNumbers: [], order: .aired)
        #expect(!resolved.confirmed && resolved.music?.releaseID == "19" && resolved.music?.storefront == "US")
        let reviewed = CatalogReview(confirmed: resolved, parsed: FilenameParser.parse("Unknown.flac"), previous: nil)
        let name = try NamingEngine.basename(metadata: reviewed.selection, policy: NamingPreset.plex.policy)
        #expect(name == "07 - First Light")
        let requests = await transport.requests
        #expect(requests.map(\.url.path) == ["/search", "/lookup"])
        let url = try #require(requests.first?.url)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(query?.first(where: { $0.name == "term" })?.value == "North Channel Open Water First Light")
    }

    @Test func oneSeasonSearchStillNeedsIndividualEpisodeReviews() async throws {
        let transport = WorkflowTransport([
            "/3/search/tv": #"{"results":[{"id":71,"name":"Blue Sound","first_air_date":"2022-02-01"}]}"#,
            "/3/tv/71": #"{"id":71,"name":"Blue Sound","first_air_date":"2022-02-01"}"#,
            "/3/tv/71/season/1": #"""
            {"season_number":1,"episodes":[
              {"episode_number":1,"season_number":1,"show_id":71,"id":101,"name":"First Current"},
              {"episode_number":2,"season_number":1,"show_id":71,"id":102,"name":"Evening Tide"}
            ]}
            """#
        ])
        let catalog = TMDbProvider(token: "offline-fixture", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tmdb, kind: .series, value: "Blue Sound", language: "en", year: "2022")
        let files = (1...24).map { _ in UUID() }
        var batch = CatalogSearchBatch()
        for file in files { try batch.append(draft, for: file) }
        #expect(batch.groups.count == 1)
        let group = try #require(batch.groups.first)
        #expect(group.fileIDs == files)
        let result = try await group.request.search(using: catalog)
        let candidate = try #require(result.candidates.first)
        var choices: [UUID: MetadataSelection] = [:]
        for (index, file) in group.fileIDs.prefix(2).enumerated() {
            let number = index + 1
            let resolved = try await result.resolve(candidate, for: draft, using: catalog, season: 1,
                                                    episodeNumbers: [number], order: .aired)
            #expect(!resolved.confirmed)
            choices[file] = CatalogReview(confirmed: resolved, parsed: FilenameParser.parse("Private.S01E0\(number).mkv"),
                                          previous: nil).selection
        }
        #expect(choices.count == 2)
        #expect(choices[files[0]]?.episodes.first?.id == "101")
        #expect(choices[files[1]]?.episodes.first?.id == "102")
        #expect(choices[files[2]] == nil)
        let requests = await transport.requests
        #expect(requests.map(\.url.path) == ["/3/search/tv", "/3/tv/71", "/3/tv/71/season/1"])
        #expect(requests.allSatisfy { !$0.url.absoluteString.contains("Private") })
        #expect(requests.allSatisfy { !$0.url.absoluteString.contains(files[0].uuidString) })
    }

    @Test func groupingUsesTheCompleteRequestAndKeepsFirstSeenOrder() throws {
        var batch = CatalogSearchBatch()
        let distinct = try [
            CatalogSearchRequest(provider: .tmdb, kind: .series, value: "71", language: "en"),
            CatalogSearchRequest(provider: .tmdb, kind: .movie, value: "71", language: "en"),
            CatalogSearchRequest(provider: .tmdb, kind: .series, value: "71", language: "en", year: "2022"),
            CatalogSearchRequest(provider: .tmdb, kind: .series, value: "71", language: "fr"),
            CatalogSearchRequest(provider: .tmdb, kind: .series, field: .recordID, value: "71", language: "en"),
            CatalogSearchRequest(provider: .tvdb, kind: .series, value: "71", language: "en"),
            CatalogSearchRequest(provider: .iTunes, kind: .music, value: "71", language: "en", artist: "North"),
            CatalogSearchRequest(provider: .iTunes, kind: .music, value: "71", language: "en", artist: "West")
        ]
        let first = UUID()
        try batch.append(distinct[0], for: first)
        for request in distinct.dropFirst() { try batch.append(request, for: UUID()) }
        let last = UUID()
        try batch.append(distinct[0], for: last)
        #expect(throws: ProviderError.invalidRequest) { try batch.append(distinct[1], for: first) }
        #expect(batch.groups.map(\.request) == distinct)
        #expect(batch.groups.first?.fileIDs == [first, last])
        #expect(batch.groups.dropFirst().allSatisfy { $0.fileIDs.count == 1 })
        #expect(ProviderError.rateLimited(retryAt: nil).pausesCatalogBatch)
        #expect(ProviderError.invalidCredential.pausesCatalogBatch)
        #expect(!ProviderError.noCandidate.pausesCatalogBatch)
        #expect(!ProviderError.malformedResponse.pausesCatalogBatch)
    }

    /// Pure scan snapshots and reviewed destination evidence exercise the real planner without a filesystem.
    private func checkReview(_ resolved: MetadataSelection, source: String, preset: NamingPreset, expectedPath: String) throws {
        func identity(_ inode: UInt64) -> FileIdentity {
            FileIdentity(volumeUUID: "synthetic-apfs-volume", device: 1, inode: inode,
                birthSeconds: 1, birthNanoseconds: 2, modificationSeconds: 3, modificationNanoseconds: 4, size: 512, linkCount: 1)
        }
        let root = RenameRoot(id: UUID(), identity: identity(1))
        let file = FileSnapshot(rootID: root.id, relativeComponents: [source], identity: identity(2), parentIdentity: root.identity)
        #expect(!resolved.confirmed)
        let blocked = RenamePlanner.plan(rootID: root.id, rootIdentity: root.identity, generation: UUID(), files: [file],
            selections: [file.id: resolved], selectedIDs: [file.id], policy: preset.policy)
        #expect(!blocked.canApply && blocked.entries.isEmpty)
        #expect(blocked.issues.map(\.code) == ["unconfirmed"])

        let reviewed = CatalogReview(confirmed: resolved, parsed: FilenameParser.parse(source), previous: nil).selection
        #expect(reviewed.confirmed && reviewed.provenance == resolved.provenance)
        let leaf = try NamingEngine.destinationLeaf(for: file, metadata: reviewed, policy: preset.policy)
        let organization = LibraryOrganization.plan(files: [file], selections: [file.id: reviewed], selectedIDs: [file.id],
            preset: preset, root: root, rootPathComponents: ["Media"], directories: [])
        try #require(organization.issues.isEmpty)
        let path = try #require(organization.requestedPaths[file.id])
        #expect((path + [leaf]).joined(separator: "/") == expectedPath)
        let target = RenameDestination(rootID: root.id, parentComponents: path, parentIdentity: nil)
        let directories = path.indices.map {
            PlannedDirectory(rootID: root.id, components: Array(path[...$0]), ancestorComponents: [], ancestorIdentity: root.identity)
        }
        let plan = RenamePlanner.plan(rootID: root.id, rootIdentity: root.identity, generation: UUID(), files: [file],
            selections: [file.id: reviewed], selectedIDs: [file.id], policy: preset.policy,
            destinations: [file.id: target], plannedDirectories: directories)
        let data = try JSONEncoder().encode(plan)
        let frozen = try JSONDecoder().decode(RenamePlan.self, from: data)
        #expect(frozen == plan && frozen.validateDigest() && frozen.canApply)
        #expect(frozen.entries.map(\.source) == [file])
        #expect(frozen.entries.map(\.destinationRelativePath) == [expectedPath])
        #expect(frozen.entries.first?.metadata == reviewed)
        #expect(frozen.plannedDirectories == directories)
        let json = String(decoding: data, as: UTF8.self)
        for transient in ["poster", "image.tmdb.org", "artworks.thetvdb.com", "api.themoviedb.org",
                          "api4.thetvdb.com", "dummy-", "Authorization", "fixtureA42", "fixture42"] {
            #expect(!json.contains(transient))
        }
    }
}
