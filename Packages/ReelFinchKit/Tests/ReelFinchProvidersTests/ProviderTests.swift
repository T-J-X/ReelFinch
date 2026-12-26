import Foundation
import Synchronization
import Testing
import ReelFinchDomain
@testable import ReelFinchProviders

// Synthetic schema-v1 fixtures, not exports of licensed catalog records.
private let movieJSON = #"{"results":[{"id":42,"title":"Café & Moon","original_title":"Café & Moon","original_language":"fr","release_date":"2021-01-01","overview":"Synthetic fixture"}]}"#
private func response(_ json: String, status: Int = 200, headers: [String: String] = [:]) -> ProviderHTTPResponse {
    ProviderHTTPResponse(status: status, headers: headers, data: Data(json.utf8))
}

private actor FixtureTransport: ProviderHTTPTransport {
    let handler: @Sendable (ProviderHTTPRequest, Int) async throws -> ProviderHTTPResponse
    var requests: [ProviderHTTPRequest] = []
    var active = 0
    var peak = 0
    init(_ handler: @escaping @Sendable (ProviderHTTPRequest, Int) async throws -> ProviderHTTPResponse) { self.handler = handler }
    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        requests.append(request); active += 1; peak = max(peak, active)
        let index = requests.count
        defer { active -= 1 }
        return try await handler(request, index)
    }
    func count() -> Int { requests.count }
}

private actor MemoryTokenStore: ProviderTokenStore {
    var token: String?
    var saves = 0
    init(token: String? = nil) { self.token = token }
    func loadToken() -> String? { token }
    func saveToken(_ token: String) { self.token = token; saves += 1 }
    func removeToken() { token = nil }
}

private actor SuspendedTokenStore: ProviderTokenStore {
    var token: String?
    var saving = false
    private var pending: CheckedContinuation<Void, Never>?
    func loadToken() -> String? { nil }
    func saveToken(_ token: String) async {
        saving = true
        await withCheckedContinuation { pending = $0 }
        self.token = token
    }
    func finishSave() { pending?.resume(); pending = nil }
    func removeToken() { token = nil }
}

@Suite("Provider fixtures")
struct ProviderTests {
    @Test func tmdbEncodingIdentityAndCache() async throws {
        let transport = FixtureTransport { _, _ in response(movieJSON) }
        let provider = TMDbProvider(token: "dummy-fixture-token", transport: transport)
        let query = MetadataQuery(title: "Café & Moon", kind: .movie, year: 2021, language: "fr-FR", region: "FR")
        let candidates = try await provider.search(query)
        _ = try await provider.search(query)
        #expect(candidates.first?.identity == CatalogIdentity(provider: .tmdb, kind: .movie, recordID: "42"))
        #expect(candidates.first?.actualTitleLanguage == "fr")
        let request = try #require(await transport.requests.first)
        let components = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems?.first(where: { $0.name == "query" })?.value == "Café & Moon")
        #expect(components.queryItems?.first(where: { $0.name == "region" })?.value == "FR")
        #expect(!request.url.absoluteString.contains("dummy-fixture-token"))
        #expect(request.headers["Authorization"] == "Bearer dummy-fixture-token")
        #expect(await transport.count() == 1)
    }

    @Test func cacheSeparatesLanguageAndExpires() async throws {
        let time = Mutex(Date(timeIntervalSince1970: 1_000))
        let clock = ProviderClock(now: { time.withLock { $0 } })
        let transport = FixtureTransport { _, _ in response(movieJSON) }
        var policy = ProviderPolicy(); policy.searchTTL = 10
        let provider = TMDbProvider(token: "dummy", transport: transport, clock: clock, policy: policy)
        let query = MetadataQuery(title: "Moon", kind: .movie)
        let initial = try await provider.search(query)
        _ = try await provider.search(MetadataQuery(title: "Moon", kind: .movie, language: "fr"))
        time.withLock { $0 = $0.addingTimeInterval(11) }
        let fresh = try await provider.search(query)
        #expect(await transport.count() == 3)
        #expect(fresh[0].retrievedAt > initial[0].retrievedAt)
    }

    @Test func malformedAndOversizeResponsesFailClosed() async throws {
        let missingIdentity = FixtureTransport { _, _ in response(#"{"results":[{"title":"Missing ID"}]}"#) }
        let provider = TMDbProvider(token: "dummy", transport: missingIdentity)
        await #expect(throws: ProviderError.malformedResponse) { try await provider.search(MetadataQuery(title: "Moon", kind: .movie)) }
        let large = FixtureTransport { _, _ in response(String(repeating: "x", count: 100)) }
        var policy = ProviderPolicy(); policy.maximumResponseBytes = 32
        let bounded = TMDbProvider(token: "dummy", transport: large, policy: policy)
        await #expect(throws: ProviderError.responseTooLarge) { try await bounded.search(MetadataQuery(title: "Moon", kind: .movie)) }
    }

    @Test func rateLimitUsesRetryAfterAndAuthDoesNotRetry() async throws {
        let delays = Mutex<[TimeInterval]>([])
        let transport = FixtureTransport { _, attempt in
            attempt == 1 ? response("{}", status: 429, headers: ["Retry-After": "2"]) : response(movieJSON)
        }
        let clock = ProviderClock(now: { Date(timeIntervalSince1970: 10_000) }, sleep: { delay in delays.withLock { $0.append(delay) } })
        _ = try await TMDbProvider(token: "dummy", transport: transport, clock: clock).search(MetadataQuery(title: "Moon", kind: .movie))
        #expect(delays.withLock { $0 } == [2])
        let unauthorized = FixtureTransport { _, _ in response("{}", status: 401) }
        let provider = TMDbProvider(token: "dummy", transport: unauthorized)
        await #expect(throws: ProviderError.invalidCredential) { try await provider.search(MetadataQuery(title: "Moon", kind: .movie)) }
        #expect(await unauthorized.count() == 1)
    }

    @Test func cancellationPreservesOtherCoalescedConsumer() async throws {
        let transport = FixtureTransport { _, _ in
            try await Task.sleep(for: .milliseconds(80))
            return response(movieJSON)
        }
        let provider = TMDbProvider(token: "dummy", transport: transport)
        let query = MetadataQuery(title: "Moon", kind: .movie)
        let first = Task { try await provider.search(query) }
        let second = Task { try await provider.search(query) }
        try await Task.sleep(for: .milliseconds(20))
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(try await second.value.count == 1)
        #expect(await transport.count() == 1)
    }

    @Test func concurrencyIsBounded() async throws {
        let transport = FixtureTransport { _, _ in
            try await Task.sleep(for: .milliseconds(10))
            return response(movieJSON)
        }
        let provider = TMDbProvider(token: "dummy", transport: transport)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<10 { group.addTask { _ = try await provider.search(MetadataQuery(title: "Moon \(index)", kind: .movie)) } }
            try await group.waitForAll()
        }
        #expect(await transport.peak == 2)
    }

    @Test func tmdbResolvesMultiEpisodeSpecialsAndRejectsWrongOrder() async throws {
        let transport = FixtureTransport { request, _ in
            request.url.path.contains("/season/")
            ? response(#"{"season_number":0,"episodes":[{"id":701,"episode_number":1,"season_number":0,"name":"First special"},{"id":702,"episode_number":2,"season_number":0,"name":null}]}"#)
            : response(#"{"id":42,"name":"Moon Show","first_air_date":"2020-01-01"}"#)
        }
        let provider = TMDbProvider(token: "dummy", transport: transport)
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .tmdb, kind: .series, recordID: "42"), title: "Moon Show")
        let selection = try await provider.resolve(candidate, season: 0, episodeNumbers: [1, 2])
        #expect(selection.season == 0)
        #expect(selection.episodes.map(\.id) == ["701", "702"])
        #expect(selection.episodes[1].title == nil)
        #expect(!selection.confirmed)
        await #expect(throws: ProviderError.unsupportedOrder) { try await provider.resolve(candidate, season: 0, episodeNumbers: [1], order: .dvd) }
        await #expect(throws: ProviderError.missingEpisode) { try await provider.resolve(candidate, season: 0, episodeNumbers: [3]) }
    }

    @Test func tvdbLoginTranslationPaginationAndOfficialOrder() async throws {
        let transport = FixtureTransport { request, _ in
            switch request.url.path {
            case "/v4/login": return response(#"{"data":{"token":"dummy-session"}}"#)
            case "/v4/series/42/extended": return response(#"{"data":{"id":42,"name":"Moon Show","firstAired":"2020-01-01","seasons":[{"number":1,"type":{"id":1,"type":"official"}}]}}"#)
            case "/v4/series/42/translations/fra": return response(#"{"data":{"name":"La Lune","language":"fra"}}"#)
            case "/v4/seasons/types": return response(#"{"data":[{"id":1,"type":"official"},{"id":2,"type":"dvd"}]}"#)
            case "/v4/series/42/episodes/official":
                let page = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "page" })?.value
                if page == "0" {
                    return response(#"{"data":{"series":{"id":42},"episodes":[{"id":701,"seriesId":42,"seasonNumber":1,"number":1,"name":"First"}]},"links":{"next":"https://api4.thetvdb.com/v4/series/42/episodes/official?page=1"}}"#)
                }
                return response(#"{"data":{"series":{"id":42},"episodes":[{"id":702,"seriesId":42,"seasonNumber":1,"number":2,"name":"Second"}]},"links":{"next":null}}"#)
            case "/v4/episodes/701/translations/fra": return response(#"{"data":{"name":"Premier","language":"fra"}}"#)
            case "/v4/episodes/702/translations/fra": return response("{}", status: 404)
            default: throw ProviderError.invalidRequest
            }
        }
        let store = MemoryTokenStore()
        let provider = TVDBProvider(apiKey: "dummy-api-key", pin: nil, tokenStore: store, transport: transport)
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42"), title: "Moon")
        let selection = try await provider.resolve(candidate, season: 1, episodeNumbers: [1, 2], language: "fr-FR")
        #expect(selection.title == "La Lune")
        #expect(selection.episodes.map(\.title) == ["Premier", "Second"])
        guard case .catalog(let identity, _) = selection.provenance else { Issue.record("Catalog provenance missing"); return }
        #expect(identity.orderRawValue == "official")
        #expect(await store.saves == 1)
        let requests = await transport.requests
        let login = try #require(requests.first)
        #expect(login.url.query == nil)
        #expect(login.headers["Authorization"] == nil)
        let loginBody = try #require(login.body)
        #expect(!String(decoding: loginBody, as: UTF8.self).contains("pin"))
        #expect(requests.allSatisfy { !$0.url.absoluteString.contains("dummy") })
    }

    @Test func tvdbRefreshIsSharedAndInvalidationRemovesSession() async throws {
        let store = MemoryTokenStore(token: "dummy-expired")
        let transport = FixtureTransport { request, _ in
            if request.url.path == "/v4/login" {
                try await Task.sleep(for: .milliseconds(30))
                return response(#"{"data":{"token":"dummy-fresh"}}"#)
            }
            if request.headers["Authorization"] == "Bearer dummy-expired" { return response("{}", status: 401) }
            return response(#"{"data":[{"tvdb_id":"42","type":"movie","name":"Moon","year":"2020","primary_language":"eng"}]}"#)
        }
        let provider = TVDBProvider(apiKey: "dummy", tokenStore: store, transport: transport)
        async let first = provider.search(MetadataQuery(title: "Moon", kind: .movie))
        async let second = provider.search(MetadataQuery(title: "Moon Two", kind: .movie))
        _ = try await (first, second)
        #expect(await transport.requests.filter { $0.url.path == "/v4/login" }.count == 1)
        await provider.invalidate()
        #expect(await store.token == nil)
        await #expect(throws: ProviderError.invalidated) { try await provider.search(MetadataQuery(title: "Later", kind: .movie)) }
    }

    @Test func missingCredentialsAndPathInputsDoNotSendRequests() async {
        let transport = FixtureTransport { _, _ in throw ProviderError.unavailable }
        let provider = TMDbProvider(token: "", transport: transport)
        await #expect(throws: ProviderError.missingCredential) { try await provider.search(MetadataQuery(title: "Moon", kind: .movie)) }
        await #expect(throws: ProviderError.invalidRequest) { try await provider.search(MetadataQuery(title: "/Users/example/Movies/Moon.mkv", kind: .movie)) }
        #expect(await transport.count() == 0)
        #expect(throws: ProviderError.invalidRequest) { try validateProviderURL(URL(string: "https://other.invalid/3/search/movie")!) }
        #expect(throws: ProviderError.invalidRequest) { try validateProviderURL(URL(string: "http://api.themoviedb.org/3/search/movie")!) }
    }

    @Test func tvdbSearchUsesReturnedTranslationWithoutFilteringOriginalLanguage() async throws {
        let transport = FixtureTransport { request, _ in
            if request.url.path == "/v4/login" { return response(#"{"data":{"token":"dummy"}}"#) }
            return response(#"{"data":[{"tvdb_id":"42","type":"series","name":"Moon","year":"2021","primary_language":"eng","translations":{"fra":"Lune"}}]}"#)
        }
        let provider = TVDBProvider(apiKey: "dummy", transport: transport)
        let candidates = try await provider.search(MetadataQuery(title: "Moon", kind: .episode, language: "fr-FR"))
        #expect(candidates[0].title == "Lune")
        #expect(candidates[0].identity.kind == .series)
        #expect(candidates[0].actualTitleLanguage == "fra")
        let query = try #require(await transport.requests.last).url.query ?? ""
        #expect(query.contains("type=series"))
        #expect(!query.contains("language="))
    }

    @Test func tvdbMovieDetailAndRemoteLookup() async throws {
        let transport = FixtureTransport { request, _ in
            switch request.url.path {
            case "/v4/login": return response(#"{"data":{"token":"dummy"}}"#)
            case "/v4/search/remoteid/tt1234567": return response(#"{"data":[{"movie":{"id":42,"name":"Moon","year":"2021","originalLanguage":"eng"}},{"series":{"id":21,"name":"Different kind"}}]}"#)
            case "/v4/movies/42/extended": return response(#"{"data":{"id":42,"name":"Moon","year":"2021","originalLanguage":"eng"}}"#)
            case "/v4/movies/42/translations/eng": return response("{}", status: 404)
            default: throw ProviderError.invalidRequest
            }
        }
        let provider = TVDBProvider(apiKey: "dummy", transport: transport)
        let candidates = try await provider.lookup(externalID: "tt1234567", namespace: .imdb, kind: .movie)
        #expect(candidates.count == 1)
        let selection = try await provider.resolve(candidates[0])
        #expect(selection.year == 2021)
        #expect(selection.actualTitleLanguage == "eng")
        #expect(selection.catalogURL?.absoluteString == "https://thetvdb.com/dereferrer/movie/42")
        #expect(!selection.confirmed)
    }

    @Test func tmdbExternalLookupDoesNotMixKinds() async throws {
        let transport = FixtureTransport { _, _ in response(#"{"movie_results":[{"id":42,"title":"Moon","release_date":"2021-01-01"}],"tv_results":[{"id":42,"name":"Another Moon"}]}"#) }
        let provider = TMDbProvider(token: "dummy", transport: transport)
        let results = try await provider.lookup(externalID: "tt1234567", namespace: .imdb, kind: .movie)
        #expect(results.count == 1)
        #expect(results[0].title == "Moon")
        #expect(results[0].identity.kind == .movie)
        await #expect(throws: ProviderError.unsupportedLookup) { try await provider.lookup(externalID: "42", namespace: .tvdb, kind: .movie) }
    }

    @Test func tvdbPaginationBoundDoesNotPretendEpisodeMissing() async throws {
        let transport = FixtureTransport { request, _ in
            switch request.url.path {
            case "/v4/login": return response(#"{"data":{"token":"dummy"}}"#)
            case "/v4/series/42/extended": return response(#"{"data":{"id":42,"name":"Moon"}}"#)
            case "/v4/series/42/translations/eng": return response("{}", status: 404)
            case "/v4/seasons/types": return response(#"{"data":[{"id":1,"type":"official"}]}"#)
            default: return response(#"{"data":{"series":{"id":42},"episodes":[{"id":701,"seriesId":42,"seasonNumber":1,"number":1,"name":"First"}]},"links":{"next":"?page=1"}}"#)
            }
        }
        var policy = ProviderPolicy(); policy.maximumEpisodePages = 1
        let provider = TVDBProvider(apiKey: "dummy", transport: transport, policy: policy)
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42"), title: "Moon")
        await #expect(throws: ProviderError.malformedResponse) { try await provider.resolve(candidate, season: 1, episodeNumbers: [9]) }
    }

    @Test func cancellationWhileAuthenticatingReturnsPromptly() async throws {
        let transport = FixtureTransport { request, _ in
            if request.url.path == "/v4/login" {
                try await Task.sleep(for: .seconds(10))
                return response(#"{"data":{"token":"dummy"}}"#)
            }
            return response(#"{"data":[]}"#)
        }
        let provider = TVDBProvider(apiKey: "dummy", transport: transport)
        let task = Task { try await provider.search(MetadataQuery(title: "Moon", kind: .movie)) }
        while await transport.count() == 0 { await Task.yield() }
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(start.duration(to: .now) < .milliseconds(250))
        await provider.invalidate()
    }

    @Test func longRetryAfterIsReportedWithoutSleeping() async throws {
        let transport = FixtureTransport { _, _ in response("{}", status: 429, headers: ["Retry-After": "3600"]) }
        let instant = Date(timeIntervalSince1970: 10_000)
        let provider = TMDbProvider(token: "dummy", transport: transport, clock: ProviderClock(now: { instant }, sleep: { _ in Issue.record("Unexpected long sleep") }))
        await #expect(throws: ProviderError.rateLimited(retryAt: instant.addingTimeInterval(3600))) {
            try await provider.search(MetadataQuery(title: "Moon", kind: .movie))
        }
        #expect(await transport.count() == 1)
    }

    @Test func transientTimeoutRetriesButCancellationDoesNot() async throws {
        let delays = Mutex<[TimeInterval]>([])
        let clock = ProviderClock(sleep: { delay in delays.withLock { $0.append(delay) } })
        let transport = FixtureTransport { _, attempt in
            if attempt == 1 { throw ProviderError.timedOut }
            return response(movieJSON)
        }
        _ = try await TMDbProvider(token: "dummy", transport: transport, clock: clock).search(MetadataQuery(title: "Moon", kind: .movie))
        #expect(await transport.count() == 2)
        #expect(delays.withLock { $0.count } == 1)
        let cancelled = FixtureTransport { _, _ in throw CancellationError() }
        let provider = TMDbProvider(token: "dummy", transport: cancelled, clock: clock)
        await #expect(throws: CancellationError.self) { try await provider.search(MetadataQuery(title: "Moon", kind: .movie)) }
        #expect(await cancelled.count() == 1)
    }

    @Test func credentialRemovalWaitsForAlreadyStartedTokenPersistence() async throws {
        let store = SuspendedTokenStore()
        let transport = FixtureTransport { request, _ in
            request.url.path == "/v4/login" ? response(#"{"data":{"token":"dummy-inflight"}}"#) : response(#"{"data":[]}"#)
        }
        let provider = TVDBProvider(apiKey: "dummy", tokenStore: store, transport: transport)
        let search = Task { try await provider.search(MetadataQuery(title: "Moon", kind: .movie)) }
        while await !store.saving { await Task.yield() }
        let completed = Mutex(false)
        let invalidation = Task { await provider.invalidate(); completed.withLock { $0 = true } }
        try await Task.sleep(for: .milliseconds(10))
        #expect(!completed.withLock { $0 })
        await store.finishSave()
        await invalidation.value
        #expect(await store.token == nil)
        await #expect(throws: ProviderError.invalidated) { try await search.value }
    }
}
