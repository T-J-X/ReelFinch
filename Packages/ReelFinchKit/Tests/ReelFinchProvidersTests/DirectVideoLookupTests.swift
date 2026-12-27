import Foundation
import Testing
import ReelFinchDomain
@testable import ReelFinchProviders

/// Synthetic TMDb v3 and TheTVDB v4 records. Unlisted paths simulate a missing record.
private actor DirectVideoTransport: ProviderHTTPTransport {
    private var records: [String: String]
    private(set) var requests: [ProviderHTTPRequest] = []
    var paths: [String] { requests.map { $0.url.path } }

    init(_ records: [String: String] = [:]) { self.records = records }

    func replace(_ path: String, with json: String) { records[path] = json }

    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) throws -> ProviderHTTPResponse {
        try Task.checkCancellation()
        requests.append(request)
        let path = request.url.path
        let json = path == "/v4/login" ? #"{"data":{"token":"dummy-session"}}"# : records[path]
        guard let json else { return ProviderHTTPResponse(status: 404, data: Data()) }
        let data = Data(json.utf8)
        guard data.count <= maximumBytes else { throw ProviderError.responseTooLarge }
        return ProviderHTTPResponse(status: 200, data: data)
    }
}

private func videoProviders(_ transport: DirectVideoTransport) -> [any MetadataProvider] {
    [TMDbProvider(token: "dummy-fixture-token", transport: transport),
     TVDBProvider(apiKey: "dummy-api-key", transport: transport)]
}

private let tvdbSeriesImage = "https://artworks.thetvdb.com/banners/series/42/posters/fixture42.jpg"
private let tvdbSeriesThumbnail = "https://artworks.thetvdb.com/banners/series/42/posters/thumbnail42.jpg"

@Suite("Exact video catalog records")
struct DirectVideoLookupTests {
    @Test func malformedDetailCanBeRetriedWithoutLosingOtherCachedRecords() async throws {
        let transport = DirectVideoTransport([
            "/3/movie/7": #"{"id":7,"title":"Previous Result"}"#,
            "/3/movie/42": #"{"id":43,"title":"Wrong Result"}"#
        ])
        let provider = TMDbProvider(token: "offline-fixture", transport: transport)
        let first = try await provider.lookupRecord(id: "7", kind: .movie)
        await #expect(throws: ProviderError.malformedResponse) {
            try await provider.lookupRecord(id: "42", kind: .movie)
        }
        await transport.replace("/3/movie/42", with: #"{"id":42,"title":"Correct Result"}"#)
        let corrected = try await provider.lookupRecord(id: "42", kind: .movie)
        let preserved = try await provider.lookupRecord(id: "7", kind: .movie)
        #expect(corrected.title == "Correct Result")
        #expect(first == preserved)
        #expect(await transport.paths == ["/3/movie/7", "/3/movie/42", "/3/movie/42"])
    }

    @Test func malformedTVDBSearchRefetchesOnlyTheSearch() async throws {
        let transport = DirectVideoTransport(["/v4/search": #"{"data":"bad shape"}"#])
        let provider = TVDBProvider(apiKey: "offline-fixture", transport: transport)
        let query = MetadataQuery(title: "Field Guide", kind: .series)
        await #expect(throws: ProviderError.malformedResponse) { try await provider.search(query) }
        await transport.replace("/v4/search", with: #"{"data":[{"tvdb_id":"9","type":"series","name":"Field Guide"}]}"#)
        let matches = try await provider.search(query)
        #expect(matches.map(\.title) == ["Field Guide"])
        #expect(await transport.paths == ["/v4/login", "/v4/search", "/v4/search"])
    }

    @Test(arguments: [ProviderID.tmdb, .tvdb], [CatalogSearchRequest.Field.title, .imdbID])
    func duplicateVideoIdentitiesRefetchTheSameLookup(providerID: ProviderID, field: CatalogSearchRequest.Field) async throws {
        let external = field == .imdbID
        let request = try CatalogSearchRequest(provider: providerID, kind: external ? .movie : .series, field: field,
                                               value: external ? "tt0000042" : "Moon", language: "en")
        let path: String
        let record: String
        if providerID == .tmdb {
            path = external ? "/3/find/tt0000042" : "/3/search/tv"
            record = external ? #"{"id":42,"title":"Moon"}"# : #"{"id":42,"name":"Moon"}"#
        } else {
            path = external ? "/v4/search/remoteid/tt0000042" : "/v4/search"
            record = external ? #"{"movie":{"id":42,"name":"Moon"}}"# : #"{"type":"series","tvdb_id":"42","name":"Moon"}"#
        }
        func response(_ records: String) -> String {
            if providerID == .tvdb { return #"{"data":[\#(records)]}"# }
            return external ? #"{"movie_results":[\#(records)],"tv_results":[]}"# : #"{"results":[\#(records)]}"#
        }
        let conflict = record.replacingOccurrences(of: "Moon", with: "Sun")
        let transport = DirectVideoTransport([path: response(record + "," + conflict)])
        let selected = videoProviders(transport).first { $0.identity == providerID }
        let provider = try #require(selected)
        await #expect(throws: ProviderError.malformedResponse) { try await request.search(using: provider) }
        await transport.replace(path, with: response(record))
        let corrected = try await request.search(using: provider)
        #expect(corrected.candidates.map(\.identity) == [CatalogIdentity(provider: providerID, kind: request.kind, recordID: "42")])
        let expected = providerID == .tvdb ? ["/v4/login", path, path] : [path, path]
        #expect(await transport.paths == expected)
    }

    @Test(arguments: [1, 2])
    func tmdbSingleSpecialRejectsAnIDSharedWithAnotherEpisodeAndRetries(number: Int) async throws {
        let path = "/3/tv/42/season/0"
        func season(secondID: Int) -> String {
            #"""
            {"season_number":0,"episodes":[
                {"id":701,"show_id":42,"episode_number":1,"season_number":0},
                {"id":\#(secondID),"show_id":42,"episode_number":2,"season_number":0}
            ]}
            """#
        }
        let transport = DirectVideoTransport(["/3/tv/42": #"{"id":42,"name":"Moon"}"#, path: season(secondID: 701)])
        let provider = TMDbProvider(token: "offline-fixture", transport: transport)
        let series = try await provider.lookupRecord(id: "42", kind: .series)
        await #expect(throws: ProviderError.malformedResponse) {
            try await provider.resolve(series, season: 0, episodeNumbers: [number])
        }
        await transport.replace(path, with: season(secondID: 702))
        let corrected = try await provider.resolve(series, season: 0, episodeNumbers: [number])
        #expect(corrected.episodes.compactMap(\.id) == [String(700 + number)])
        #expect(await transport.paths == ["/3/tv/42", path, path])
    }

    @Test func tvdbForeignEpisodeRefetchesOnlyTheContradictoryPage() async throws {
        let path = "/v4/series/42/episodes/official"
        func page(seriesID: Int) -> String {
            #"""
            {"data":{"series":{"id":42},"episodes":[
                {"id":701,"seriesId":\#(seriesID),"seasonNumber":0,"number":1}
            ]},"links":{"next":null}}
            """#
        }
        let transport = DirectVideoTransport([
            "/v4/series/42/extended": #"{"data":{"id":42,"name":"Moon"}}"#,
            "/v4/series/42/translations/eng": #"{"data":{"language":"eng","entityId":42,"name":"Moon"}}"#,
            "/v4/seasons/types": #"{"data":[{"id":1,"type":"official"}]}"#,
            path: page(seriesID: 99),
            "/v4/episodes/701/translations/eng": #"{"data":{"language":"eng","entityId":701,"name":"First special"}}"#
        ])
        let provider = TVDBProvider(apiKey: "offline-fixture", transport: transport)
        let series = try await provider.lookupRecord(id: "42", kind: .series)
        await #expect(throws: ProviderError.malformedResponse) {
            try await provider.resolve(series, season: 0, episodeNumbers: [1])
        }
        await transport.replace(path, with: page(seriesID: 42))
        let corrected = try await provider.resolve(series, season: 0, episodeNumbers: [1])
        #expect(corrected.episodes.compactMap(\.id) == ["701"])
        #expect(await transport.paths == ["/v4/login", "/v4/series/42/extended", "/v4/series/42/translations/eng",
                                          "/v4/seasons/types", path, path, "/v4/episodes/701/translations/eng"])
    }

    @Test func aSeasonCannotUseTheDVDTypeIDAsAired() async throws {
        let detail = "/v4/series/42/extended"
        let page = "/v4/series/42/episodes/official"
        func series(_ type: Int) -> String {
            #"{"data":{"id":42,"name":"Moon","seasons":[{"number":1,"type":{"id":\#(type),"type":"official"}}]}}"#
        }
        let transport = DirectVideoTransport([
            detail: series(2),
            "/v4/seasons/types": #"{"data":[{"id":1,"type":"official"},{"id":2,"type":"dvd"}]}"#,
            page: #"{"data":{"series":{"id":42},"episodes":[{"id":701,"seriesId":42,"seasonNumber":1,"number":1}]},"links":{"next":null}}"#
        ])
        let catalog = TVDBProvider(apiKey: "offline-fixture", transport: transport)
        let candidate = try await catalog.lookupRecord(id: "42", kind: .series)
        await #expect(throws: ProviderError.malformedResponse) {
            try await catalog.resolve(candidate, season: 1, episodeNumbers: [1])
        }
        #expect(await !transport.paths.contains(page))
        await transport.replace(detail, with: series(1))
        let corrected = try await catalog.resolve(candidate, season: 1, episodeNumbers: [1])
        #expect(corrected.episodes.first?.id == "701" && corrected.order == .aired)
        #expect(await transport.paths.filter { $0 == detail }.count == 2)
    }

    @Test func lateValidationFailureCannotEvictReplacementEvenWithSameBytesAndTime() async throws {
        let route = "/3/movie/6"
        let transport = DirectVideoTransport([route: #"{"id":6,"title":"Salt Air"}"#])
        let fixed = Date(timeIntervalSince1970: 42)
        let client = ProviderClient(transport: transport, clock: ProviderClock(now: { fixed }), policy: ProviderPolicy())
        let url = try #require(URL(string: "https://api.themoviedb.org/3/movie/6"))
        let request = ProviderHTTPRequest(url: url)
        let original = try await client.request(request, ttl: 300)
        await client.clearCache()
        let replacement = try await client.request(request, ttl: 300)
        #expect(original.data == replacement.data)
        #expect(original.fetchedAt == replacement.fetchedAt)
        await client.discard(original)
        _ = try await client.request(request, ttl: 300)
        #expect(await transport.paths == [route, route])
    }

    @Test(arguments: [ProviderID.tmdb, .tvdb, .jikan, .musicBrainz, .iTunes])
    func settingsReadinessAndDraftUseTheSameLanguageCheck(provider: ProviderID) {
        let kind: MediaKind = provider == .musicBrainz || provider == .iTunes ? .music : .movie
        for language in ["en", "en-GB", "fr", "zh-Hant", "en--GB", "en/42", "en-US-x", ""] {
            let ready = CatalogSearchRequest.acceptsLanguage(language, for: provider)
            let draft = try? CatalogSearchRequest(provider: provider, kind: kind, value: "Field Guide", language: language)
            #expect(ready == (draft != nil))
            #expect(ready == ["en", "en-GB", "fr", "zh-Hant"].contains(language))
        }
    }

    @Test(arguments: ["", "0", "0042", "+42", "-42", " 42", "42\n", "４２", "4.2", "42/season", "42?query=title",
                      String(UInt64(Int.max) + 1)])
    func invalidIDsNeverStartAuthenticationOrLookup(id: String) async {
        let transport = DirectVideoTransport()
        for provider in videoProviders(transport) {
            await #expect(throws: ProviderError.invalidRequest) {
                try await provider.lookupRecord(id: id, kind: .episode, language: "en")
            }
        }
        #expect(await transport.paths.isEmpty)
    }

    @Test(arguments: [MediaKind.unknown, .music])
    func unsupportedKindsNeverReachAnEndpoint(kind: MediaKind) async {
        let transport = DirectVideoTransport()
        for provider in videoProviders(transport) {
            await #expect(throws: ProviderError.unsupportedLookup) {
                try await provider.lookupRecord(id: "42", kind: kind, language: "en")
            }
        }
        #expect(await transport.paths.isEmpty)
    }

    @Test(arguments: ["", "en--GB", "en/42", "en&query=title", "fr FR"])
    func malformedLanguageNeverLeavesTheAdapter(language: String) async {
        let transport = DirectVideoTransport()
        for provider in videoProviders(transport) {
            let candidate = MetadataCandidate(identity: .init(provider: provider.identity, kind: .movie, recordID: "42"), title: "Moon")
            await #expect(throws: ProviderError.invalidRequest) {
                try await provider.lookupRecord(id: "42", kind: .movie, language: language)
            }
            await #expect(throws: ProviderError.invalidRequest) {
                try await provider.resolve(candidate, season: nil, episodeNumbers: [], language: language, order: .aired)
            }
            await #expect(throws: ProviderError.invalidRequest) {
                try await provider.lookup(externalID: "tt0000042", namespace: .imdb, kind: .movie, language: language)
            }
        }
        #expect(await transport.paths.isEmpty)
    }

    @Test func missingRecordsNeverFallBackToTitleSearch() async {
        let transport = DirectVideoTransport()
        for provider in videoProviders(transport) {
            await #expect(throws: ProviderError.noCandidate) {
                try await provider.lookupRecord(id: "42", kind: .movie, language: "en")
            }
        }
        #expect(await transport.paths == ["/3/movie/42", "/v4/login", "/v4/movies/42/extended"])
    }

    @Test func foreignAndConflictingIdentitiesCannotBeResolvedAsLocalSeries() async {
        let transport = DirectVideoTransport()
        for provider in videoProviders(transport) {
            let foreign: ProviderID = provider.identity == .tmdb ? .tvdb : .tmdb
            let identities = [
                CatalogIdentity(provider: foreign, kind: .series, recordID: "42"),
                CatalogIdentity(provider: provider.identity, kind: .episode, recordID: "42"),
                CatalogIdentity(provider: provider.identity, kind: .series, recordID: "42", seriesID: "43"),
                CatalogIdentity(provider: provider.identity, kind: .series, recordID: "42", order: .dvd)
            ]
            for identity in identities {
                let candidate = MetadataCandidate(identity: identity, title: "Moon")
                await #expect(throws: ProviderError.invalidRequest) {
                    try await provider.resolve(candidate, season: 1, episodeNumbers: [1], language: "en", order: .aired)
                }
            }
        }
        #expect(await transport.paths.isEmpty)
    }

    @Test func tmdbKeepsOverlappingMovieAndSeriesIDsSeparateThroughResolution() async throws {
        let transport = DirectVideoTransport([
            "/3/movie/42": #"{"id":42,"title":"La Lune","original_title":"Moon","original_language":"en","release_date":"2021-05-06","overview":"Un film","poster_path":"/fixtureA42.jpg"}"#,
            "/3/tv/42": #"{"id":42,"name":"Lune","original_name":"Lune","original_language":"fr","first_air_date":"2023-01-01"}"#,
            "/3/tv/42/season/0": #"{"season_number":0,"episodes":[{"id":701,"show_id":42,"episode_number":1,"season_number":0,"name":"Départ"}]}"#
        ])
        let provider = TMDbProvider(token: "dummy-fixture-token", transport: transport)
        let movie = try await provider.lookupRecord(id: "42", kind: .movie, language: "fr-FR")
        let series = try await provider.lookupRecord(id: "42", kind: .episode, language: "fr-FR")
        let repeated = try await provider.lookupRecord(id: "42", kind: .series, language: "fr-FR")
        #expect(movie.identity == CatalogIdentity(provider: .tmdb, kind: .movie, recordID: "42"))
        #expect(movie.title == "La Lune" && movie.originalTitle == "Moon" && movie.year == 2021)
        #expect(movie.language == "fr-FR" && movie.actualTitleLanguage == nil && movie.overview == "Un film")
        #expect(movie.catalogURL?.absoluteString == "https://www.themoviedb.org/movie/42")
        let expectedPoster = try #require(CatalogPoster(tmdbPath: "/fixtureA42.jpg"))
        #expect(movie.poster == expectedPoster && series.poster == nil)
        #expect(series.identity == CatalogIdentity(provider: .tmdb, kind: .series, recordID: "42"))
        #expect(series.title == "Lune" && series.year == 2023 && series.actualTitleLanguage == "fr")
        #expect(series == repeated)
        #expect(await transport.paths == ["/3/movie/42", "/3/tv/42"])

        let selection = try await provider.resolve(series, season: 0, episodeNumbers: [1], language: "fr-FR")
        #expect(!selection.confirmed && selection.episodes.first?.title == "Départ")
        guard case .catalog(let identity, _) = selection.provenance else {
            Issue.record("Missing TMDb episode provenance")
            return
        }
        #expect(identity == CatalogIdentity(provider: .tmdb, kind: .episode, recordID: "42", seriesID: "42",
                                           episodeIDs: ["701"], order: .aired, orderRawValue: "aired"))
        let requests = await transport.requests
        #expect(requests.map { $0.url.path } == ["/3/movie/42", "/3/tv/42", "/3/tv/42/season/0"])
        #expect(requests.allSatisfy { $0.url.host == "api.themoviedb.org" && $0.url.query == "language=fr-FR" && $0.body == nil })
    }

    @Test func tvdbUsesTheRequestedTranslationAndHonestSourceFallback() async throws {
        let transport = DirectVideoTransport([
            "/v4/movies/42/extended": #"{"data":{"id":42,"name":"Moon","originalLanguage":"eng","first_release":{"date":"2021-05-06"},"overview":"A film"}}"#,
            "/v4/movies/42/translations/fra": #"{"data":{"entityId":42,"name":"La Lune","language":"fra","overview":"Un film"}}"#,
            "/v4/series/42/extended": #"{"data":{"id":42,"name":"Moon Show","originalLanguage":"eng","firstAired":"2023-02-01","overview":"A series","image":"\#(tvdbSeriesImage)"}}"#
        ])
        let provider = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        let movie = try await provider.lookupRecord(id: "42", kind: .movie, language: "fr-FR")
        let series = try await provider.lookupRecord(id: "42", kind: .episode, language: "fr-FR")
        #expect(movie.identity == CatalogIdentity(provider: .tvdb, kind: .movie, recordID: "42"))
        #expect(movie.title == "La Lune" && movie.originalTitle == "Moon" && movie.year == 2021)
        #expect(movie.language == "fr-FR" && movie.actualTitleLanguage == "fra" && movie.overview == "Un film")
        #expect(series.identity == CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42"))
        #expect(series.title == "Moon Show" && series.year == 2023 && series.overview == "A series")
        #expect(series.language == "fr-FR" && series.actualTitleLanguage == "eng")
        #expect(series.catalogURL?.absoluteString == "https://thetvdb.com/dereferrer/series/42")
        let expectedPoster = try #require(CatalogPoster(tvdbImage: tvdbSeriesImage))
        #expect(series.poster == expectedPoster && movie.poster == nil)
        let selection = try await provider.resolve(movie, language: "fr-FR")
        #expect(!selection.confirmed && selection.title == movie.title && selection.actualTitleLanguage == "fra")
        #expect(selection.provenance == .catalog(identity: movie.identity, retrievedAt: movie.retrievedAt))
        await #expect(throws: ProviderError.unsupportedOrder) {
            try await provider.resolve(series, season: 1, episodeNumbers: [1], language: "fr-FR", order: .dvd)
        }
        #expect(await transport.paths == ["/v4/login", "/v4/movies/42/extended", "/v4/movies/42/translations/fra",
                                          "/v4/series/42/extended", "/v4/series/42/translations/fra"])
        let requests = await transport.requests
        #expect(requests.dropFirst().allSatisfy { $0.url.host == "api4.thetvdb.com" && $0.url.query == nil && $0.body == nil })
    }

    @Test func tmdbSearchAndPaddedIMDbLookupKeepOnlyValidPosterPaths() async throws {
        let transport = DirectVideoTransport([
            "/3/search/movie": #"""
            {"results":[
                {"id":42,"title":"Moon","poster_path":"/fixtureA42.jpg"},
                {"id":43,"title":"Cloud","poster_path":{"unexpected":true}},
                {"id":44,"title":"Rain","poster_path":"https://example.invalid/foreign.jpg"},
                {"id":45,"title":"Sky","poster_path":null}
            ]}
            """#,
            "/3/find/tt0000042": #"{"movie_results":[{"id":42,"title":"Moon","poster_path":"/fixtureA42.jpg"}],"tv_results":[]}"#
        ])
        let provider = TMDbProvider(token: "dummy", transport: transport)
        let expected = try #require(CatalogPoster(tmdbPath: "/fixtureA42.jpg"))
        let results = try await provider.search(MetadataQuery(title: "Moon", kind: .movie))
        #expect(results.map(\.title) == ["Moon", "Cloud", "Rain", "Sky"])
        #expect(results.map(\.poster) == [expected, nil, nil, nil])
        let external = try await provider.lookup(externalID: "tt0000042", namespace: .imdb, kind: .movie)
        #expect(external.map(\.poster) == [expected])
        #expect(await transport.paths == ["/3/search/movie", "/3/find/tt0000042"])
    }

    @Test func tvdbKeepsSuppliedArtworkAndIgnoresMalformedFieldsWithoutFetchingImages() async throws {
        let transport = DirectVideoTransport([
            "/v4/search": #"""
            {"data":[
                {"tvdb_id":"42","type":"series","name":"Moon","image_url":"\#(tvdbSeriesImage)","thumbnail":"\#(tvdbSeriesThumbnail)"},
                {"tvdb_id":"43","type":"series","name":"Cloud","image_url":false,"image":[],"thumbnail":42},
                {"tvdb_id":"44","type":"series","name":"Rain","image_url":"https://example.invalid/foreign.jpg"},
                {"tvdb_id":"45","type":"series","name":"Sky","image_url":"invalid","image":"https://artworks.thetvdb.com/banners/series/45/posters/sky.jpg","thumbnail":"https://artworks.thetvdb.com/banners/series/45/posters/small.jpg"},
                {"tvdb_id":"46","type":"series","name":"Sun","image_url":"\#(tvdbSeriesImage)"}
            ]}
            """#,
            "/v4/search/remoteid/tt0000042": #"{"data":[{"series":{"id":42,"name":"Moon","image":"\#(tvdbSeriesImage)"}}]}"#,
            "/v4/series/43/extended": #"{"data":{"id":43,"name":"Cloud","image":{"unexpected":true}}}"#
        ])
        let provider = TVDBProvider(apiKey: "dummy", transport: transport)
        let both = try #require(CatalogPoster(tvdbImage: tvdbSeriesImage, tvdbThumbnail: tvdbSeriesThumbnail))
        let full = try #require(CatalogPoster(tvdbImage: tvdbSeriesImage))
        let sky = try #require(CatalogPoster(tvdbImage: "https://artworks.thetvdb.com/banners/series/45/posters/sky.jpg",
                                             tvdbThumbnail: "https://artworks.thetvdb.com/banners/series/45/posters/small.jpg"))
        let results = try await provider.search(MetadataQuery(title: "Moon", kind: .episode))
        #expect(results.map(\.title) == ["Moon", "Cloud", "Rain", "Sky", "Sun"])
        #expect(results.map(\.poster) == [both, nil, nil, sky, nil])
        let external = try await provider.lookup(externalID: "tt0000042", namespace: .imdb, kind: .series)
        #expect(external.map(\.poster) == [full])
        let detail = try await provider.lookupRecord(id: "43", kind: .series)
        #expect(detail.title == "Cloud" && detail.poster == nil)
        #expect(await transport.paths == ["/v4/login", "/v4/search", "/v4/search/remoteid/tt0000042",
                                          "/v4/series/43/extended", "/v4/series/43/translations/eng"])
    }

    @Test(arguments: [#"{"id":41,"name":"Wrong record"}"#, #"{"id":42,"title":"Movie only"}"#,
                      #"{"id":42,"media_type":"movie","name":"Wrong type"}"#])
    func tmdbRejectsContradictorySeriesDetails(record: String) async {
        let transport = DirectVideoTransport(["/3/tv/42": record])
        let provider = TMDbProvider(token: "dummy", transport: transport)
        await #expect(throws: ProviderError.malformedResponse) { try await provider.lookupRecord(id: "42", kind: .series) }
        #expect(await transport.paths == ["/3/tv/42"])
    }

    @Test(arguments: [#"{"data":{"id":41,"name":"Wrong record"}}"#, #"{"data":{"id":42,"type":"series","name":"Wrong type"}}"#])
    func tvdbRejectsContradictoryMovieDetailsBeforeTranslation(record: String) async {
        let transport = DirectVideoTransport(["/v4/movies/42/extended": record])
        let provider = TVDBProvider(apiKey: "dummy", transport: transport)
        await #expect(throws: ProviderError.malformedResponse) { try await provider.lookupRecord(id: "42", kind: .movie) }
        #expect(await transport.paths == ["/v4/login", "/v4/movies/42/extended"])
    }

    @Test(arguments: [#"{"data":{"entityId":41,"name":"Other","language":"eng"}}"#,
                      #"{"data":{"entityId":42,"name":"Autre","language":"fra"}}"#])
    func tvdbRejectsMismatchedTranslations(translation: String) async {
        let transport = DirectVideoTransport([
            "/v4/series/42/extended": #"{"data":{"id":42,"name":"Moon"}}"#,
            "/v4/series/42/translations/eng": translation
        ])
        let provider = TVDBProvider(apiKey: "dummy", transport: transport)
        await #expect(throws: ProviderError.malformedResponse) { try await provider.lookupRecord(id: "42", kind: .series) }
    }

    @Test(arguments: [#"{"id":701,"show_id":42,"episode_number":2,"season_number":1}"#,
                      #"{"id":702,"show_id":43,"episode_number":2,"season_number":1}"#])
    func tmdbRejectsRepeatedOrForeignEpisodeIDs(secondEpisode: String) async throws {
        let transport = DirectVideoTransport([
            "/3/tv/42": #"{"id":42,"name":"Moon"}"#,
            "/3/tv/42/season/1": #"{"season_number":1,"episodes":[{"id":701,"show_id":42,"episode_number":1,"season_number":1},\#(secondEpisode)]}"#
        ])
        let provider = TMDbProvider(token: "dummy", transport: transport)
        let series = try await provider.lookupRecord(id: "42", kind: .series)
        await #expect(throws: ProviderError.malformedResponse) {
            try await provider.resolve(series, season: 1, episodeNumbers: [1, 2])
        }
    }
}

extension DirectVideoLookupTests {
    @Test func aContradictionCanBeCorrectedAtTheExternalMappingItself() async throws {
        let find = "/3/find/tt0000042"
        let transport = DirectVideoTransport([
            find: #"{"movie_results":[{"id":42,"title":"Moon"}],"tv_results":[]}"#,
            "/3/movie/42": #"{"id":42,"title":"Wrong movie","imdb_id":"tt0000084"}"#,
            "/3/movie/84": #"{"id":84,"title":"Moon","imdb_id":"tt0000042"}"#
        ])
        let catalog = TMDbProvider(token: "offline-fixture", transport: transport)
        let request = try CatalogSearchRequest(provider: .tmdb, kind: .movie, field: .imdbID, value: "tt0000042", language: "en")
        let first = try await request.search(using: catalog)
        let wrong = try #require(first.candidates.first)
        await #expect(throws: ProviderError.malformedResponse) {
            try await first.resolve(wrong, for: request, using: catalog, season: nil, episodeNumbers: [], order: .aired)
        }
        await transport.replace(find, with: #"{"movie_results":[{"id":84,"title":"Moon"}],"tv_results":[]}"#)
        let second = try await request.search(using: catalog)
        let corrected = try #require(second.candidates.first)
        try #require(corrected.identity.recordID == "84")
        let review = try await second.resolve(corrected, for: request, using: catalog, season: nil, episodeNumbers: [], order: .aired)
        #expect(review.title == "Moon")
        #expect(await transport.paths == [find, "/3/movie/42", find, "/3/movie/84"])
    }

    @Test(arguments: [MediaKind.movie, .series])
    func zeroDatesCannotHideTheOtherTVDBYear(_ kind: MediaKind) async throws {
        let facts = kind == .movie ? #""year":"0000","first_release":{"date":"2021-05-06"}"# :
                                    #""year":"2021","firstAired":"0000-00-00""#
        let path = kind == .movie ? "/v4/movies/42/extended" : "/v4/series/42/extended"
        let transport = DirectVideoTransport([path: #"{"data":{"id":42,"name":"Moon",\#(facts)}}"#])
        let catalog = TVDBProvider(apiKey: "offline-fixture", transport: transport)
        let result = try await catalog.lookupRecord(id: "42", kind: kind)
        #expect(result.year == 2021)
    }

    @Test(arguments: [MediaKind.movie, .series])
    func tmdbExternalLookupRejectsExplicitContradictionsAndKeepsTheQueryTransient(_ kind: MediaKind) async throws {
        let find = "/3/find/tt0000042"
        let record = #"{"id":42,"title":"Moon","name":"Moon","imdb_id":"tt000042"}"#
        let transport = DirectVideoTransport([
            find: #"{"movie_results":[\#(record)],"tv_results":[\#(record)]}"#
        ])
        let catalog = TMDbProvider(token: "offline-fixture", transport: transport)
        let request = try CatalogSearchRequest(provider: .tmdb, kind: kind, field: .imdbID,
                                               value: "tt0000042", language: "en")
        await #expect(throws: ProviderError.malformedResponse) { try await request.search(using: catalog) }
        // Ordinary find replies often omit the external ID entirely.
        await transport.replace(find, with: #"{"movie_results":[{"id":42,"title":"Moon"}],"tv_results":[{"id":42,"name":"Moon"}]}"#)
        let list = try await request.search(using: catalog)
        let candidate = try #require(list.candidates.first)
        #expect(candidate.identity.kind == kind)
        let payload = try JSONEncoder().encode(candidate)
        #expect(!String(decoding: payload, as: UTF8.self).contains("tt0000042"))
        #expect(await transport.paths == [find, find])
    }

    @Test func missingExternalDetailFieldStillAcceptsTheExactTMDbMovie() async throws {
        let transport = DirectVideoTransport([
            "/3/find/tt0000042": #"{"movie_results":[{"id":42,"title":"Moon"}],"tv_results":[]}"#,
            "/3/movie/42": #"{"id":42,"title":"Moon","imdb_id":null}"#
        ])
        let catalog = TMDbProvider(token: "offline-fixture", transport: transport)
        let request = try CatalogSearchRequest(provider: .tmdb, kind: .movie, field: .imdbID, value: "tt0000042", language: "en")
        let list = try await request.search(using: catalog)
        let candidate = try #require(list.candidates.first)
        let review = try await list.resolve(candidate, for: request, using: catalog, season: nil, episodeNumbers: [], order: .aired)
        #expect(review.title == "Moon" && !review.confirmed)
        #expect(await transport.paths == ["/3/find/tt0000042", "/3/movie/42"])
    }

    @Test func imdbMovieDetailMustAgreeWithTheRequestedIDAndAllowRetry() async throws {
        let find = "/3/find/tt0000042"
        let detail = "/3/movie/42"
        let transport = DirectVideoTransport([
            "/3/movie/7": #"{"id":7,"title":"Other record"}"#,
            find: #"{"movie_results":[{"id":42,"title":"Moon"}],"tv_results":[]}"#,
            detail: #"{"id":42,"title":"Wrong record","imdb_id":"tt0000084"}"#
        ])
        let catalog = TMDbProvider(token: "offline-fixture", transport: transport)
        let other = try await catalog.lookupRecord(id: "7", kind: .movie)
        let request = try CatalogSearchRequest(provider: .tmdb, kind: .movie, field: .imdbID, value: "tt0000042", language: "en")
        let results = try await request.search(using: catalog)
        let candidate = try #require(results.matches(for: request).first)
        await #expect(throws: ProviderError.malformedResponse) {
            try await results.resolve(candidate, for: request, using: catalog, season: nil, episodeNumbers: [], order: .aired)
        }
        await transport.replace(detail, with: #"{"id":42,"title":"Moon","imdb_id":"tt0000042"}"#)
        let corrected = try await results.resolve(candidate, for: request, using: catalog,
            season: nil, episodeNumbers: [], order: .aired)
        let preserved = try await catalog.lookupRecord(id: "7", kind: .movie)
        #expect(corrected.title == "Moon" && corrected.kind == .movie && !corrected.confirmed)
        #expect(preserved == other)
        #expect(await transport.paths == ["/3/movie/7", find, detail, detail])
    }

    @Test func missingTMDbEpisodeRefetchesOnlyTheIncompleteSeason() async throws {
        let season = "/3/tv/42/season/1"
        let first = #"{"id":701,"show_id":42,"season_number":1,"episode_number":1}"#
        let second = #"{"id":702,"show_id":42,"season_number":1,"episode_number":2}"#
        let transport = DirectVideoTransport([
            "/3/tv/42": #"{"id":42,"name":"Moon"}"#,
            season: #"{"season_number":1,"episodes":[\#(first)]}"#
        ])
        let catalog = TMDbProvider(token: "offline-fixture", transport: transport)
        let series = try await catalog.lookupRecord(id: "42", kind: .series)
        await #expect(throws: ProviderError.missingEpisode) {
            try await catalog.resolve(series, season: 1, episodeNumbers: [1, 2])
        }
        await transport.replace(season, with: #"{"season_number":1,"episodes":[\#(first),\#(second)]}"#)
        let corrected = try await catalog.resolve(series, season: 1, episodeNumbers: [1, 2])
        #expect(corrected.episodes.map(\.number) == [1, 2])
        #expect(corrected.episodes.compactMap(\.id) == ["701", "702"])
        #expect(await transport.paths == ["/3/tv/42", season, season])
    }

    @Test func missingTVDBSeasonAllowsCorrectedSeriesDetailsOnRetry() async throws {
        let detail = "/v4/series/42/extended"
        let episodes = "/v4/series/42/episodes/official"
        func series(_ number: Int) -> String {
            #"{"data":{"id":42,"name":"Moon","seasons":[{"number":\#(number),"type":{"id":1,"type":"official"}}]}}"#
        }
        let transport = DirectVideoTransport([
            detail: series(0),
            "/v4/series/42/translations/eng": #"{"data":{"entityId":42,"language":"eng","name":"Moon"}}"#,
            "/v4/seasons/types": #"{"data":[{"id":1,"type":"official"}]}"#,
            episodes: #"{"data":{"series":{"id":42},"episodes":[{"id":701,"seriesId":42,"seasonNumber":1,"number":1}]},"links":{"next":null}}"#
        ])
        let catalog = TVDBProvider(apiKey: "offline-fixture", transport: transport)
        let candidate = try await catalog.lookupRecord(id: "42", kind: .series)
        await #expect(throws: ProviderError.missingEpisode) {
            try await catalog.resolve(candidate, season: 1, episodeNumbers: [1])
        }
        #expect(await !transport.paths.contains(episodes))
        await transport.replace(detail, with: series(1))
        let corrected = try await catalog.resolve(candidate, season: 1, episodeNumbers: [1])
        #expect(corrected.season == 1 && corrected.order == .aired && corrected.episodes.first?.id == "701")
        let paths = await transport.paths
        #expect(paths.filter { $0 == detail }.count == 2)
        #expect(paths.filter { $0 == episodes }.count == 1)
        #expect(paths.filter { $0 == "/v4/login" }.count == 1)
    }

    @Test(arguments: [MediaKind.movie, .series], [false, true])
    func tvdbDetailAndRemoteLookupUseTheAvailableYear(kind: MediaKind, blankYear: Bool) async throws {
        let year = blankYear ? "" : "2021"
        let date = blankYear ? "2021-05-06" : ""
        let dateField = kind == .movie ? #""first_release":{"date":"\#(date)"}"# : #""firstAired":"\#(date)""#
        let record = #"{"id":42,"type":"\#(kind.rawValue)","name":"Moon","year":"\#(year)",\#(dateField)}"#
        let entity = kind == .movie ? "movies" : "series"
        let transport = DirectVideoTransport([
            "/v4/\(entity)/42/extended": #"{"data":\#(record)}"#,
            "/v4/search/remoteid/tt0000042": #"{"data":[{"\#(kind.rawValue)":\#(record)}]}"#
        ])
        let catalog = TVDBProvider(apiKey: "offline-fixture", transport: transport)
        let detail = try await catalog.lookupRecord(id: "42", kind: kind)
        let remote = try await catalog.lookup(externalID: "tt0000042", namespace: .imdb, kind: kind)
        #expect(detail.year == 2021)
        #expect(remote.map(\.identity) == [detail.identity])
        #expect(remote.first?.year == 2021)
    }
}
