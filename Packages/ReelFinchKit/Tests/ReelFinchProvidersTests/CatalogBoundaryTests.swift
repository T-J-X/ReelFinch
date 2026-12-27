import Foundation
import ReelFinchDomain
import ReelFinchProviders
import Testing

/// Only synthetic routes are available. Record URLs to check for any attempted login or lookup.
private actor BoundaryTransport: ProviderHTTPTransport {
    private var pages: [String]
    private(set) var urls: [URL] = []

    init(pages: [String] = []) { self.pages = pages }
    func replaceFirstPage(_ page: String) { pages[0] = page }
    func replacePages(_ pages: [String]) { self.pages = pages }

    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) throws -> ProviderHTTPResponse {
        try Task.checkCancellation()
        urls.append(request.url)
        let json: String
        switch request.url.path {
        case "/3/search/movie": json = #"{"results":[]}"#
        case "/v4/login": json = #"{"data":{"token":"dummy-session"}}"#
        case "/v4/search": json = #"{"data":[]}"#
        case "/v4/series/42/extended": json = #"{"data":{"id":42,"name":"Moon"}}"#
        case "/v4/series/42/translations/eng", "/v4/episodes/701/translations/eng", "/v4/episodes/702/translations/eng",
             "/v4/episodes/711/translations/eng", "/v4/episodes/712/translations/eng", "/v4/episodes/713/translations/eng":
            return ProviderHTTPResponse(status: 404, data: Data())
        case "/v4/episodes/799/translations/eng":
            return ProviderHTTPResponse(status: 429, headers: ["Retry-After": "3600"], data: Data())
        case "/v4/seasons/types": json = #"{"data":[{"id":1,"type":"official"}]}"#
        case "/v4/series/42/episodes/official":
            guard let page = pages.indices.first(where: { request.url.query == "page=\($0)&season=9999" }) else {
                Issue.record("Unexpected episode page or season")
                throw ProviderError.invalidRequest
            }
            json = pages[page]
        default:
            Issue.record("Unexpected fixture route")
            throw ProviderError.invalidRequest
        }
        let data = Data(json.utf8)
        guard data.count <= maximumBytes else { throw ProviderError.responseTooLarge }
        return ProviderHTTPResponse(status: 200, data: data)
    }
}

/// The cancelled read has no token. A fresh search can use a subsequently available token.
private actor SuspendedCatalogTokenStore: ProviderTokenStore {
    private var pending: CheckedContinuation<Void, Never>?
    private(set) var reads = 0
    private(set) var saves = 0

    var reading: Bool { pending != nil }
    func loadToken() async -> String? {
        reads += 1
        guard reads == 1 else { return "dummy-session" }
        // Release the suspended store even if a broken login implementation
        // starts waiting for storage before completing its cancelled waiter.
        let watchdog = Task {
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard pending != nil else { return }
            Issue.record("A cancelled login waited for the suspended token read.")
            resumeRead()
        }
        await withCheckedContinuation { pending = $0 }
        watchdog.cancel()
        return nil
    }
    func resumeRead() {
        pending?.resume()
        pending = nil
    }
    func saveToken(_ token: String) { saves += 1 }
    func removeToken() {}
}

private func videoCatalogs(_ transport: BoundaryTransport) -> [any MetadataProvider] {
    [TMDbProvider(token: "dummy-fixture-token", transport: transport),
     TVDBProvider(apiKey: "dummy-api-key", transport: transport)]
}

@Suite("Catalog privacy, aired numbering and pagination")
struct CatalogBoundaryTests {
    @Test func cancellingTheOnlyLoginWaiterPreventsAnAbandonedLoginAndAllowsRetry() async throws {
        let store = SuspendedCatalogTokenStore()
        let transport = BoundaryTransport()
        let catalog = TVDBProvider(apiKey: "dummy-api-key", tokenStore: store, transport: transport)
        let draft = try CatalogSearchRequest(provider: .tvdb, kind: .movie, value: "Moon", language: "en")
        let first = Task { try await draft.search(using: catalog) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while await !store.reading, ContinuousClock.now < deadline {
            try Task.checkCancellation()
            await Task.yield()
        }
        try #require(await store.reading)
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        await store.resumeRead()
        _ = try await draft.search(using: catalog)
        #expect(await store.reads == 2)
        #expect(await store.saves == 0)
        #expect(await transport.urls.map(\.path) == ["/v4/search"])
    }

    @Test(arguments: [
        "Film (/Users/Example/Private.mkv)", #"Film "/Volumes/Media Folder/Private.mkv""#,
        "Film ‘~/Movies/Private.mkv’", "Film«/Users/Example/Private.mkv»", "Film /_Private/sample.mkv",
        "映画「/Volumes/例/作品.mkv」", "Film [../Private/name]", "Film=./Private/name",
        "Film file:/Volumes/Media/Private.mkv", "Film, C:/Users/Example/Private.mkv",
        #"Film 'C:\Users\Example\Private.mkv'"#, "Film https://example.invalid/private",
        String(repeating: "x", count: 301), "a" + String(repeating: "\u{0301}", count: 600)
    ])
    func unsafeFieldsNeverReachAuthenticationOrSearch(value: String) async {
        let transport = BoundaryTransport()
        let limiter = ProviderRequestLimiter(minimumInterval: 0)
        let video = videoCatalogs(transport) + [JikanProvider(transport: transport, rateLimiter: limiter)]
        for catalog in video {
            #expect(throws: ProviderError.invalidRequest) {
                try CatalogSearchRequest(provider: catalog.identity, kind: .movie, value: value, language: "en")
            }
            await #expect(throws: ProviderError.invalidRequest) {
                try await catalog.search(MetadataQuery(title: value, kind: .movie))
            }
        }
        let music: [any MetadataProvider] = [
            ITunesProvider(transport: transport, rateLimiter: limiter),
            MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, rateLimiter: limiter)
        ]
        for catalog in music {
            for query in [MetadataQuery(title: "Track", kind: .music, artist: value),
                          MetadataQuery(title: "Track", kind: .music, album: value)] {
                await #expect(throws: ProviderError.invalidRequest) { try await catalog.search(query) }
            }
        }
        #expect(await transport.urls.isEmpty)
    }

    @Test(arguments: [
        "AC/DC", "Fate/stay night", "Film / Part 2", "L’été, Café & Moon (Part II)",
        "「月」／ 映画", "فيلم: الجزء الثاني", "“Lights!” — Part #2?", String(repeating: "🍊", count: 300)
    ])
    func punctuationAndUpTo1200UTF8BytesReachBothVideoCatalogsUnchanged(title: String) async throws {
        let transport = BoundaryTransport()
        for catalog in videoCatalogs(transport) {
            let request = try CatalogSearchRequest(provider: catalog.identity, kind: .movie, value: title, language: "en-US")
            _ = try await request.search(using: catalog)
        }
        let urls = await transport.urls
        #expect(urls.map(\.path) == ["/3/search/movie", "/v4/login", "/v4/search"])
        for url in urls where url.path != "/v4/login" {
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(items.first(where: { $0.name == "query" })?.value == title)
        }
    }

    @Test func outOfRangeAiredNumbersStopBeforeDirectLookup() async {
        let transport = BoundaryTransport()
        for catalog in videoCatalogs(transport) {
            let candidate = MetadataCandidate(identity: .init(provider: catalog.identity, kind: .series, recordID: "42"), title: "Moon")
            for (season, numbers) in [(10_000, [1]), (0, [1, 10_000])] {
                await #expect(throws: ProviderError.missingEpisode) {
                    try await catalog.resolve(candidate, season: season, episodeNumbers: numbers, language: "en", order: .aired)
                }
            }
        }
        #expect(await transport.urls.isEmpty)
    }

    private func resolveLastAiredNumber(_ transport: BoundaryTransport, using existing: TVDBProvider? = nil) async throws -> MetadataSelection {
        let catalog = existing ?? TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tvdb, kind: .episode, field: .recordID, value: "42", language: "en")
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.candidates.first)
        return try await results.resolve(candidate, for: draft, using: catalog, season: 9999, episodeNumbers: [9999], order: .aired)
    }

    private func firstPage(next: String) -> String {
        #"""
        {"data":{"series":{"id":42},"episodes":[
            {"id":701,"seriesId":42,"seasonNumber":9999,"number":9999,"name":"First"}
        ]},"links":{"next":"\#(next)"}}
        """#
    }

    @Test func emptyFinalPageWithoutLinksCompletesAiredLookupAt9999() async throws {
        let transport = BoundaryTransport(pages: [
            firstPage(next: "?page=1"), #"{"data":{"series":{"id":42},"episodes":[]}}"#
        ])
        let resolved = try await resolveLastAiredNumber(transport)
        #expect(resolved.season == 9999)
        #expect(resolved.episodes.map(\.number) == [9999])
        #expect(resolved.episodes.first?.id == "701")
        #expect(!resolved.confirmed)
        let urls = await transport.urls
        #expect(urls.compactMap(\.query) == ["page=0&season=9999", "page=1&season=9999"])
        #expect(urls.allSatisfy { $0.host == "api4.thetvdb.com" })
    }

    @Test func emptyPageWithContinuationCannotConfirmAnEarlierMatch() async {
        let transport = BoundaryTransport(pages: [
            firstPage(next: "?page=1"), #"{"data":{"series":{"id":42},"episodes":[]},"links":{"next":"?page=2"}}"#
        ])
        await #expect(throws: ProviderError.malformedResponse) { try await resolveLastAiredNumber(transport) }
        let urls = await transport.urls
        #expect(urls.compactMap(\.query) == ["page=0&season=9999", "page=1&season=9999"])
        #expect(urls.last?.path == "/v4/series/42/episodes/official")
    }

    @Test func conflictingNextPageNumbersStopBeforeAnotherRequest() async {
        let transport = BoundaryTransport(pages: [firstPage(next: "?page=1&page=2")])
        await #expect(throws: ProviderError.malformedResponse) { try await resolveLastAiredNumber(transport) }
        #expect(await transport.urls.compactMap(\.query) == ["page=0&season=9999"])
    }

    @Test(arguments: [true, false])
    func correctedEarlierPagesReplaceContradictorySeasonEvidence(sameID: Bool) async throws {
        let good = firstPage(next: "?page=1")
        let stale = sameID ? good.replacingOccurrences(of: "701", with: "702")
            : good.replacingOccurrences(of: #""number":9999"#, with: #""number":9998"#)
        let transport = BoundaryTransport(pages: [stale, #"""
            {"data":{"series":{"id":42},"episodes":[
                {"id":702,"seriesId":42,"seasonNumber":9999,"number":9998}
            ]},"links":{"next":null}}
            """#])
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        await #expect(throws: ProviderError.malformedResponse) {
            try await resolveLastAiredNumber(transport, using: catalog)
        }
        await transport.replaceFirstPage(good)
        let corrected = try await resolveLastAiredNumber(transport, using: catalog)
        #expect(corrected.episodes.first?.id == "701")
        let urls = await transport.urls
        #expect(urls.compactMap(\.query) == ["page=0&season=9999", "page=1&season=9999",
                                            "page=0&season=9999", "page=1&season=9999"])
        #expect(urls.filter { $0.path == "/v4/login" }.count == 1)
    }

    @Test func missingAiredEpisodeStopsBeforeAnyEpisodeTranslation() async throws {
        let transport = BoundaryTransport(pages: [#"""
            {"data":{"series":{"id":42},"episodes":[
                {"id":799,"seriesId":42,"seasonNumber":9999,"number":1}
            ]},"links":{"next":null}}
            """#])
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tvdb, kind: .episode, field: .recordID, value: "42", language: "en")
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.candidates.first)
        await #expect(throws: ProviderError.missingEpisode) {
            try await results.resolve(candidate, for: draft, using: catalog, season: 9999, episodeNumbers: [1, 2], order: .aired)
        }
        #expect(await transport.urls.last?.path == "/v4/series/42/episodes/official")
    }

    @Test(arguments: [true, false])
    func retryReplacesEveryPageImplicatedByEpisodeIDAndNumber(sameRow: Bool) async throws {
        func page(_ rows: [(id: Int, number: Int)], next: Int? = nil) -> String {
            let episodes = rows.map {
                #"{"id":\#($0.id),"seriesId":42,"seasonNumber":9999,"number":\#($0.number)}"#
            }.joined(separator: ",")
            let link = next.map { #""?page=\#($0)""# } ?? "null"
            return #"{"data":{"series":{"id":42},"episodes":[\#(episodes)]},"links":{"next":\#(link)}}"#
        }
        // Page 2 contradicts the ID on page 0 and the number on page 1.
        let transport = BoundaryTransport(pages: [
            page([(701, 9997)], next: 1), page([(702, 9998)], next: 2),
            sameRow ? page([(701, 9998)]) : page([(703, 9998), (701, 9999)])
        ])
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        let draft = try CatalogSearchRequest(provider: .tvdb, kind: .episode, field: .recordID, value: "42", language: "en")
        let results = try await draft.search(using: catalog)
        let candidate = try #require(results.candidates.first)
        let numbers = [9997, 9998, 9999]
        await #expect(throws: ProviderError.malformedResponse) {
            try await results.resolve(candidate, for: draft, using: catalog, season: 9999, episodeNumbers: numbers, order: .aired)
        }
        await transport.replacePages([
            page([(711, 9997)], next: 1), page([(712, 9998)], next: 2), page([(713, 9999)])
        ])
        let corrected = try await results.resolve(candidate, for: draft, using: catalog, season: 9999,
                                                  episodeNumbers: numbers, order: .aired)
        #expect(corrected.episodes.compactMap(\.id) == ["711", "712", "713"])
        let urls = await transport.urls
        let queries = (0...2).map { "page=\($0)&season=9999" }
        #expect(urls.compactMap(\.query) == queries + queries)
        for path in ["/v4/login", "/v4/series/42/extended", "/v4/seasons/types"] {
            #expect(urls.filter { $0.path == path }.count == 1)
        }
    }

    @Test func retryCanReplaceAnUnfinishedFinalPage() async throws {
        let page = firstPage(next: "?page=1")
        let transport = BoundaryTransport(pages: [page])
        var policy = ProviderPolicy()
        policy.maximumEpisodePages = 1
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport, policy: policy)
        await #expect(throws: ProviderError.malformedResponse) {
            try await resolveLastAiredNumber(transport, using: catalog)
        }
        await transport.replaceFirstPage(page.replacingOccurrences(of: #""?page=1""#, with: "null"))
        let corrected = try await resolveLastAiredNumber(transport, using: catalog)
        #expect(corrected.episodes.first?.id == "701")
        #expect(await transport.urls.compactMap(\.query) == ["page=0&season=9999", "page=0&season=9999"])
    }
}

extension CatalogBoundaryTests {
    @Test func missingTVDBEpisodeCanRefreshAnEarlierPageAndTheFinalPageTogether() async throws {
        func page(id: Int, number: Int, last: Bool) -> String {
            let link = last ? "null" : #""?page=1""#
            return #"""
            {"data":{"series":{"id":42},"episodes":[
                {"id":\#(id),"seriesId":42,"seasonNumber":9999,"number":\#(number)}
            ]},"links":{"next":\#(link)}}
            """#
        }
        let transport = BoundaryTransport(pages: [
            page(id: 701, number: 9997, last: false), page(id: 702, number: 9999, last: true)
        ])
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
        let request = try CatalogSearchRequest(provider: .tvdb, kind: .episode, field: .recordID, value: "42", language: "en")
        let results = try await request.search(using: catalog)
        let candidate = try #require(results.candidates.first)
        await #expect(throws: ProviderError.missingEpisode) {
            try await results.resolve(candidate, for: request, using: catalog,
                season: 9999, episodeNumbers: [9998, 9999], order: .aired)
        }
        #expect(await transport.urls.last?.path == "/v4/series/42/episodes/official")
        // The missing number is on page zero. Reusing the old final page would mix snapshots.
        await transport.replacePages([
            page(id: 711, number: 9998, last: false), page(id: 712, number: 9999, last: true)
        ])
        let corrected = try await results.resolve(candidate, for: request, using: catalog,
            season: 9999, episodeNumbers: [9998, 9999], order: .aired)
        #expect(corrected.episodes.compactMap(\.id) == ["711", "712"])
        #expect(corrected.episodes.map(\.number) == [9998, 9999])
        let urls = await transport.urls
        let queries = ["page=0&season=9999", "page=1&season=9999"]
        #expect(urls.compactMap(\.query) == queries + queries)
        #expect(urls.filter { $0.path == "/v4/series/42/extended" }.count == 1)
        #expect(urls.filter { $0.path == "/v4/login" }.count == 1)
    }
}
