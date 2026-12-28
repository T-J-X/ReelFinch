import Foundation
import Synchronization
import Testing
import ReelFinchDomain
@testable import ReelFinchProviders

// Synthetic Jikan v4-shaped records. No requests to a live anime catalog.
private let animeRecord = #"{"mal_id":420,"type":"TV","titles":[{"type":"Default","title":"Synthetic Moon"},{"type":"English","title":"Moon Test"}],"year":2020,"aired":{"from":"2020-04-01T00:00:00+00:00"},"synopsis":null}"#
private let animeCandidate = MetadataCandidate(identity: CatalogIdentity(provider: .jikan, kind: .series, recordID: "420"), title: "Moon Test")

private actor AnimeFixtureTransport: ProviderHTTPTransport {
    var requests: [ProviderHTTPRequest] = []
    let handler: @Sendable (ProviderHTTPRequest, Int) throws -> ProviderHTTPResponse
    init(_ handler: @escaping @Sendable (ProviderHTTPRequest, Int) throws -> ProviderHTTPResponse) { self.handler = handler }
    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        requests.append(request)
        return try handler(request, requests.count)
    }
}

private func animeResponse(_ json: String, status: Int = 200, headers: [String: String] = [:]) -> ProviderHTTPResponse {
    ProviderHTTPResponse(status: status, headers: headers, data: Data(json.utf8))
}

private func fixtureProvider(_ transport: AnimeFixtureTransport) -> JikanProvider {
    JikanProvider(transport: transport, rateLimiter: ProviderRequestLimiter(minimumInterval: 0))
}

@Suite("Jikan anime catalog fixtures")
struct JikanProviderTests {
    @Test func retiredDefaultRejectsSearchAndResolutionOfAnEarlierResult() async throws {
        let request = try CatalogSearchRequest(provider: .jikan, kind: .episode, value: "Moon Test", language: "en")
        let fixture = AnimeFixtureTransport { _, _ in animeResponse("{\"data\":[\(animeRecord)]}") }
        let earlier = try await request.search(using: fixtureProvider(fixture))
        let match = try #require(earlier.candidates.first)
        let provider = JikanProvider()
        #expect(provider.identity == .jikan)
        #expect(provider.capabilities.episodeOrders == [.absolute])
        await #expect(throws: ProviderError.jikanRetired) { try await request.search(using: provider) }
        await provider.clearCache()
        await #expect(throws: ProviderError.jikanRetired) {
            try await earlier.resolve(match, for: request, using: provider, season: nil, episodeNumbers: [12], order: .absolute)
        }
        #expect(earlier.matches(for: request).first?.identity == animeCandidate.identity)
        #expect(await fixture.requests.count == 1)
        #expect(ProviderError.jikanRetired.pausesCatalogBatch)
        #expect(!ProviderError.noCandidate.pausesCatalogBatch)
        #expect(!ProviderError.missingEpisode.pausesCatalogBatch)
    }

    @Test func retiredDefaultPreservesInputErrorsAndCancellation() async {
        let provider = JikanProvider()
        await #expect(throws: ProviderError.invalidRequest) {
            try await provider.search(MetadataQuery(title: "../private/clip.mkv", kind: .movie))
        }
        await #expect(throws: ProviderError.unsupportedLookup) {
            try await provider.lookupRecord(id: "420", kind: .series, language: "en")
        }
        await #expect(throws: ProviderError.unsupportedOrder) {
            try await provider.resolve(animeCandidate, episodeNumbers: [1], order: .aired)
        }
        await #expect(throws: ProviderError.missingEpisode) {
            try await provider.resolve(animeCandidate, episodeNumbers: [])
        }
        let cancelled = Task {
            withUnsafeCurrentTask { task -> Void in task?.cancel() }
            return try await provider.search(MetadataQuery(title: "Moon Test", kind: .movie))
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
    }

    @Test func retiredHostCannotReachTheBuiltInTransport() throws {
        let url = try providerURL(host: "api.jikan.moe", path: "/v4/anime")
        #expect(throws: ProviderError.jikanRetired) {
            try validateNetworkRequest(ProviderHTTPRequest(url: url), maximumBytes: 128)
        }
        let video = try providerURL(host: "api.themoviedb.org", path: "/3/search/movie")
        try validateNetworkRequest(ProviderHTTPRequest(url: video), maximumBytes: 128)
    }

    @Test func emptySearchAndMissingEntryRemainDistinctFromRetirement() async throws {
        let fixture = AnimeFixtureTransport { request, _ in
            request.url.path == "/v4/anime" ? animeResponse(#"{"data":[]}"#) : animeResponse("{}", status: 404)
        }
        let provider = fixtureProvider(fixture)
        let result = try await provider.search(MetadataQuery(title: "No such series", kind: .series))
        #expect(result.isEmpty)
        await #expect(throws: ProviderError.noCandidate) {
            try await provider.resolve(animeCandidate, episodeNumbers: [1])
        }
        #expect(await fixture.requests.count == 2)
    }

    @Test(arguments: [ProviderError.offline, .timedOut, .unavailable])
    func injectedTransportErrorsRemainDistinctFromRetirement(_ failure: ProviderError) async {
        var policy = ProviderPolicy()
        policy.maximumAttempts = 1
        let fixture = AnimeFixtureTransport { _, _ in throw failure }
        let provider = JikanProvider(transport: fixture, policy: policy, rateLimiter: ProviderRequestLimiter(minimumInterval: 0))
        await #expect(throws: failure) { try await provider.testConnection(language: "en") }
        #expect(await fixture.requests.count == 1)
    }

    @Test func explicitAnimeSearchUsesNoCredentialsAndCaches() async throws {
        let transport = AnimeFixtureTransport { _, _ in animeResponse("{\"data\":[\(animeRecord)]}") }
        let provider = fixtureProvider(transport)
        let query = MetadataQuery(title: "Moon & stars", kind: .series, language: "en")
        let candidates = try await provider.search(query)
        _ = try await provider.search(query)
        let candidate = try #require(candidates.first)
        #expect(candidate.identity.provider == .jikan)
        #expect(candidate.identity.recordID == "420")
        #expect(candidate.identity.kind == .series)
        #expect(candidate.title == "Moon Test")
        #expect(candidate.actualTitleLanguage == "en")
        #expect(candidate.catalogURL?.absoluteString == "https://myanimelist.net/anime/420")
        #expect(provider.capabilities.episodeOrders == [.absolute])
        let requests = await transport.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.url.host == "api.jikan.moe")
        #expect(request.url.path == "/v4/anime")
        #expect(request.headers["Authorization"] == nil)
        #expect(request.body == nil)
        let queryItems = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(queryItems?.first { $0.name == "q" }?.value == "Moon & stars")
        #expect(queryItems?.first { $0.name == "type" } == nil)
        #expect(queryItems?.first { $0.name == "sfw" } == nil)
    }

    @Test func sourceEpisodesStayUnmappedAndKeepUnknownTitlesAndFlags() async throws {
        let transport = AnimeFixtureTransport { request, _ in
            if request.url.path == "/v4/anime/420" { return animeResponse("{\"data\":\(animeRecord)}") }
            let number = request.url.lastPathComponent
            if number == "12" {
                return animeResponse(#"{"data":{"mal_id":12,"url":"https://myanimelist.net/anime/420/Synthetic_Moon/episode/12","title":null,"title_japanese":null,"filler":true,"recap":false}}"#)
            }
            return animeResponse(#"{"data":{"mal_id":13,"url":"https://myanimelist.net/anime/420/episode/13","title":"Second test","title_japanese":null,"filler":null,"recap":null}}"#)
        }
        let selection = try await fixtureProvider(transport).resolve(animeCandidate, episodeNumbers: [13, 12])
        #expect(!selection.confirmed)
        #expect(selection.season == nil)
        #expect(selection.order == .absolute)
        #expect(selection.episodes.map(\.number) == [12, 13])
        #expect(selection.episodes.map(\.id) == ["420:12", "420:13"])
        #expect(selection.episodes[0].title == nil)
        #expect(selection.episodes[1].actualTitleLanguage == nil)
        #expect(selection.anime?.sourceEpisodeNumbers == [12, 13])
        #expect(selection.anime?.seasonMappingConfirmed == false)
        #expect(selection.anime?.episodeFacts == [AnimeEpisodeFacts(number: 12, isFiller: true, isRecap: false),
                                                  AnimeEpisodeFacts(number: 13, isFiller: nil, isRecap: nil)])
        guard case .catalog(let identity, _) = selection.provenance else { Issue.record("Expected catalog provenance"); return }
        #expect(identity.seriesID == "420")
        #expect(identity.order == .absolute)
        #expect(identity.orderRawValue == "myanimelist-entry")
        #expect(identity.episodeIDs == ["420:12", "420:13"])
    }

    @Test func rejectsInventedSeasonWrongOrderAndDuplicateSourceNumbersBeforeRequests() async throws {
        let transport = AnimeFixtureTransport { _, _ in animeResponse("{}") }
        let provider = fixtureProvider(transport)
        await #expect(throws: ProviderError.unsupportedOrder) {
            try await provider.resolve(animeCandidate, episodeNumbers: [1], order: .aired)
        }
        await #expect(throws: ProviderError.missingEpisode) {
            try await provider.resolve(animeCandidate, season: 1, episodeNumbers: [1])
        }
        await #expect(throws: ProviderError.missingEpisode) {
            try await provider.resolve(animeCandidate, episodeNumbers: [1, 1])
        }
        await #expect(throws: ProviderError.missingEpisode) {
            try await provider.resolve(animeCandidate, episodeNumbers: [0])
        }
        let foreign = MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: .series, recordID: "420"), title: "Test")
        await #expect(throws: ProviderError.invalidRequest) { try await provider.resolve(foreign, episodeNumbers: [1]) }
        await #expect(throws: ProviderError.unsupportedLookup) {
            try await provider.lookup(externalID: "420", namespace: .tvdb, kind: .series)
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test(arguments: [
        #"{"mal_id":12,"url":"https://myanimelist.net/anime/999/Test/episode/12","title":"Wrong parent"}"#,
        #"{"mal_id":13,"url":"https://myanimelist.net/anime/420/Test/episode/13","title":"Wrong number"}"#,
        #"{"mal_id":12,"url":"https://untrusted.example/anime/420/episode/12","title":"Wrong host"}"#,
        #"{"mal_id":12,"url":null,"title":"No identity URL"}"#
    ])
    func episodeResponseMustIdentifyTheExactEntryAndNumber(episodeJSON: String) async throws {
        let transport = AnimeFixtureTransport { request, _ in
            animeResponse("{\"data\":\(request.url.path == "/v4/anime/420" ? animeRecord : episodeJSON)}")
        }
        await #expect(throws: ProviderError.malformedResponse) {
            try await fixtureProvider(transport).resolve(animeCandidate, episodeNumbers: [12])
        }
    }

    @Test func missingEpisodeDoesNotBecomeAnInventedRecord() async throws {
        let transport = AnimeFixtureTransport { request, _ in
            request.url.path == "/v4/anime/420" ? animeResponse("{\"data\":\(animeRecord)}") : animeResponse("{}", status: 404)
        }
        await #expect(throws: ProviderError.missingEpisode) {
            try await fixtureProvider(transport).resolve(animeCandidate, episodeNumbers: [12])
        }
    }

    @Test func animeMoviesKeepMovieIdentityAndUseActualReleaseYear() async throws {
        let movie = #"{"mal_id":421,"type":"Movie","titles":[{"type":"Default","title":"Synthetic Movie"}],"year":null,"aired":{"from":"2001-07-20T00:00:00+00:00"},"synopsis":null}"#
        let transport = AnimeFixtureTransport { request, _ in
            animeResponse(request.url.path == "/v4/anime" ? "{\"data\":[\(animeRecord),\(movie)]}" : "{\"data\":\(movie)}")
        }
        let provider = fixtureProvider(transport)
        let candidates = try await provider.search(MetadataQuery(title: "Synthetic Movie", kind: .movie, language: "fr"))
        #expect(candidates.count == 1)
        let movieCandidate = try #require(candidates.first)
        let selection = try await provider.resolve(movieCandidate)
        #expect(selection.kind == .movie)
        #expect(selection.year == 2001)
        #expect(selection.anime == nil)
        #expect(selection.actualTitleLanguage == nil)
        #expect(!selection.confirmed)
        let request = try #require(await transport.requests.first)
        #expect(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "type" }?.value == "movie")
    }

    @Test func changedDetailIdentityFailsClosed() async throws {
        let transport = AnimeFixtureTransport { _, _ in
            animeResponse("{\"data\":\(animeRecord.replacingOccurrences(of: "420", with: "421"))}")
        }
        await #expect(throws: ProviderError.malformedResponse) {
            try await fixtureProvider(transport).resolve(animeCandidate, episodeNumbers: [1])
        }
    }

    @Test func sharedLimiterPacesInstancesAndHonorsRetryAfter() async throws {
        let time = Mutex(Date(timeIntervalSince1970: 1_000))
        let delays = Mutex<[TimeInterval]>([])
        let clock = ProviderClock(now: { time.withLock { $0 } }, sleep: { delay in
            delays.withLock { $0.append(delay) }
            time.withLock { $0 = $0.addingTimeInterval(delay) }
        })
        let limiter = ProviderRequestLimiter(minimumInterval: 1.05, clock: clock)
        let transport = AnimeFixtureTransport { _, count in
            count == 2 ? animeResponse("{}", status: 429, headers: ["Retry-After": "2"]) : animeResponse("{\"data\":[\(animeRecord)]}")
        }
        let first = JikanProvider(transport: transport, clock: clock, rateLimiter: limiter)
        let second = JikanProvider(transport: transport, clock: clock, rateLimiter: limiter)
        _ = try await first.search(MetadataQuery(title: "One", kind: .series))
        _ = try await second.search(MetadataQuery(title: "Two", kind: .series))
        let recorded = delays.withLock { $0 }
        #expect(recorded.count == 2)
        #expect(abs(recorded[0] - 1.05) < 0.0001)
        #expect(recorded[1] == 2)
        #expect(await transport.requests.count == 3)
    }
}
