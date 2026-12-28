import Foundation
import Synchronization
import Testing
import ReelFinchDomain
import ReelFinchProviders

/// Only synthetic responses. Hold a specific search open until the test starts a second request.
private actor ProbeTransport: ProviderHTTPTransport {
    private let holdFirst: Bool
    private let offlineAt: Int?
    private var gate: CheckedContinuation<Void, Never>?
    private(set) var calls = 0
    private(set) var searches: [URL] = []

    init(holdFirst: Bool = false, offlineAt: Int? = nil) {
        self.holdFirst = holdFirst
        self.offlineAt = offlineAt
    }

    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        calls += 1
        try Task.checkCancellation()
        if request.url.path == "/v4/login" {
            return ProviderHTTPResponse(status: 200, data: Data(#"{"data":{"token":"dummy-session"}}"#.utf8))
        }
        guard request.method == "GET" else { throw ProviderError.invalidRequest }
        searches.append(request.url)
        let number = searches.count
        if holdFirst, number == 1 { await withCheckedContinuation { gate = $0 } }
        try Task.checkCancellation()
        if number == offlineAt { throw ProviderError.offline }
        let json: String
        switch request.url.path {
        case "/3/search/movie": json = #"{"results":[{"id":\#(number),"title":"Synthetic Film"}]}"#
        case "/v4/search", "/v4/anime": json = #"{"data":[]}"#
        case "/search": json = #"{"resultCount":0,"results":[]}"#
        case "/ws/2/recording", "/ws/2/recording/": json = #"{"recordings":[]}"#
        default: throw ProviderError.invalidRequest
        }
        return ProviderHTTPResponse(status: 200, data: Data(json.utf8))
    }

    func waitForSearches(_ count: Int) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while searches.count < count {
            guard ContinuousClock.now < deadline, !Task.isCancelled else {
                releaseFirst()
                throw ProviderError.timedOut
            }
            await Task.yield()
        }
    }

    func releaseFirst() {
        gate?.resume()
        gate = nil
    }
}

private func probeProvider(_ id: ProviderID, transport: ProbeTransport) -> any MetadataProvider {
    let limiter = ProviderRequestLimiter(minimumInterval: 0)
    switch id {
    case .tmdb: return TMDbProvider(token: "dummy-fixture-token", transport: transport)
    case .tvdb: return TVDBProvider(apiKey: "dummy-api-key", transport: transport)
    case .iTunes: return ITunesProvider(transport: transport, rateLimiter: limiter)
    case .musicBrainz:
        return MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, rateLimiter: limiter)
    case .jikan: return JikanProvider(transport: transport, rateLimiter: limiter)
    }
}

private let sampleFilm = MetadataQuery(title: "Arrival", kind: .movie, year: 2016, language: "en-US")

@Suite("Connection probes and catalog input boundaries")
struct ConnectionProbeTests {
    @Test func defaultJikanProbeReportsRetirementAfterValidatingLanguage() async {
        let provider: any MetadataProvider = JikanProvider()
        await #expect(throws: ProviderError.invalidRequest) { try await provider.testConnection(language: "en--GB") }
        await #expect(throws: ProviderError.jikanRetired) { try await provider.testConnection(language: "en-GB") }
        await provider.invalidate()
        await #expect(throws: ProviderError.jikanRetired) { try await provider.testConnection(language: "en") }
    }

    @Test(arguments: ProviderID.allCases)
    func secondProbeDetectsOfflineDespiteIdenticalCachedSearch(id: ProviderID) async throws {
        let transport = ProbeTransport(offlineAt: 3)
        let provider = probeProvider(id, transport: transport)
        let sample: MetadataQuery
        switch id {
        case .tmdb, .tvdb: sample = sampleFilm
        case .iTunes, .musicBrainz:
            sample = MetadataQuery(title: "Clair de lune", kind: .music, language: "en-US", artist: "Claude Debussy")
        case .jikan: sample = MetadataQuery(title: "Spirited Away", kind: .movie, year: 2001, language: "en-US")
        }
        let before = try await provider.search(sample)
        try await provider.testConnection(language: sample.language)
        await #expect(throws: ProviderError.offline) { try await provider.testConnection(language: sample.language) }
        let after = try await provider.search(sample)
        let urls = await transport.searches
        #expect(urls.count == 3)
        #expect(Set(urls).count == 1)
        #expect(before.map(\.identity) == after.map(\.identity))
    }

    @Test func probeDoesNotJoinAnIdenticalInFlightSearch() async throws {
        let transport = ProbeTransport(holdFirst: true, offlineAt: 2)
        let provider = probeProvider(.tmdb, transport: transport)
        let search = Task { try await provider.search(sampleFilm) }
        try await transport.waitForSearches(1)
        let probe = Task { try await provider.testConnection(language: sampleFilm.language) }
        try await transport.waitForSearches(2)
        await transport.releaseFirst()
        await #expect(throws: ProviderError.offline) { try await probe.value }
        let result = try await search.value
        #expect(result.first?.identity.recordID == "1")
        let urls = await transport.searches
        #expect(urls.count == 2 && Set(urls).count == 1)
    }

    @Test func clearSeparatesIdenticalSearchesAndLateResultsCannotEvictFreshData() async throws {
        let transport = ProbeTransport(holdFirst: true)
        // A late response cached under even an unreachable old key would evict the fresh entry.
        var policy = ProviderPolicy()
        policy.maximumCacheEntries = 1
        let time = Mutex(Date(timeIntervalSince1970: 1_000))
        let clock = ProviderClock(now: { time.withLock { $0 } })
        let provider = TMDbProvider(token: "dummy-fixture-token", transport: transport, clock: clock, policy: policy)
        let original = Task { try await provider.search(sampleFilm) }
        try await transport.waitForSearches(1)
        await provider.clearCache()
        let replacement = Task { try await provider.search(sampleFilm) }
        try await transport.waitForSearches(2)
        let fresh = try await replacement.value
        time.withLock { $0.addTimeInterval(1) }
        await transport.releaseFirst()
        let late = try await original.value
        let cached = try await provider.search(sampleFilm)
        #expect(late.first?.identity.recordID == "1")
        #expect(fresh.first?.identity.recordID == "2")
        #expect(cached.first?.identity == fresh.first?.identity)
        #expect(await transport.searches.count == 2)
    }

    @Test(arguments: ["/Users/Example/Movie.mkv", "   /Volumes/Movies/Name.mkv ", "~/Movies/Name.mkv",
                      "file:///Users/Example/Movie.mkv", "FILE:/Volumes/Movies/Name.mkv", "../private/name",
                      "./private/name", "Movies/../private/name", #"C:\Users\Example\Movie.mkv"#,
                      #"\\server\share\Movie.mkv"#, "C:/Users/Example/Movie.mkv", #""/Users/Example/Movie.mkv""#,
                      "‘~/Movies/Name.mkv’", "'C:/Users/Example/Movie.mkv'"])
    func pastedPathsAreRejectedBeforeSearchOrAuthentication(value: String) async {
        let transport = ProbeTransport()
        let video = probeProvider(.tvdb, transport: transport)
        let music = probeProvider(.iTunes, transport: transport)
        await #expect(throws: ProviderError.invalidRequest) {
            try await video.search(MetadataQuery(title: value, kind: .movie))
        }
        for query in [MetadataQuery(title: "Track", kind: .music, artist: value),
                      MetadataQuery(title: "Track", kind: .music, album: value)] {
            await #expect(throws: ProviderError.invalidRequest) { try await music.search(query) }
        }
        #expect(await transport.calls == 0)
    }

    @Test(arguments: ["", "en--GB", "/Users/Example", "en/US", "en-US&query=name", "fr FR", "en-x", "en-US-u"])
    func invalidLanguageBlocksSearchAndConnectionProbe(language: String) async {
        let transport = ProbeTransport()
        for id in ProviderID.allCases {
            let provider = probeProvider(id, transport: transport)
            let kind: MediaKind = id == .iTunes || id == .musicBrainz ? .music : .movie
            await #expect(throws: ProviderError.invalidRequest) {
                try await provider.search(MetadataQuery(title: "Film", kind: kind, language: language))
            }
            await #expect(throws: ProviderError.invalidRequest) { try await provider.testConnection(language: language) }
        }
        #expect(await transport.calls == 0)
    }

    @Test func legitimateSlashAndLocaleSurviveRequestEncoding() async throws {
        let transport = ProbeTransport()
        _ = try await probeProvider(.tmdb, transport: transport).search(
            MetadataQuery(title: "AC/DC", kind: .movie, language: "en-US"))
        _ = try await probeProvider(.iTunes, transport: transport).search(
            MetadataQuery(title: "Track", kind: .music, language: "en-US", artist: "AC/DC"))
        let urls = await transport.searches
        try #require(urls.count == 2)
        let movie = try #require(URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?.queryItems)
        let song = try #require(URLComponents(url: urls[1], resolvingAgainstBaseURL: false)?.queryItems)
        #expect(movie.contains(URLQueryItem(name: "query", value: "AC/DC")))
        #expect(movie.contains(URLQueryItem(name: "language", value: "en-US")))
        #expect(song.contains(URLQueryItem(name: "term", value: "AC/DC Track")))
    }
}
