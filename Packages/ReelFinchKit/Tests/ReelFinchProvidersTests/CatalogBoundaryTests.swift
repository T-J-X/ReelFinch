import Foundation
import ReelFinchDomain
import ReelFinchProviders
import Testing

/// Only synthetic routes are available. Record URLs to check for any attempted login or lookup.
private actor BoundaryTransport: ProviderHTTPTransport {
    private let pages: [String]
    private(set) var urls: [URL] = []

    init(pages: [String] = []) { self.pages = pages }

    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) throws -> ProviderHTTPResponse {
        try Task.checkCancellation()
        urls.append(request.url)
        let json: String
        switch request.url.path {
        case "/3/search/movie": json = #"{"results":[]}"#
        case "/v4/login": json = #"{"data":{"token":"dummy-session"}}"#
        case "/v4/search": json = #"{"data":[]}"#
        case "/v4/series/42/extended": json = #"{"data":{"id":42,"name":"Moon"}}"#
        case "/v4/series/42/translations/eng", "/v4/episodes/701/translations/eng":
            return ProviderHTTPResponse(status: 404, data: Data())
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

private func videoCatalogs(_ transport: BoundaryTransport) -> [any MetadataProvider] {
    [TMDbProvider(token: "dummy-fixture-token", transport: transport),
     TVDBProvider(apiKey: "dummy-api-key", transport: transport)]
}

@Suite("Catalog privacy, aired numbering and pagination")
struct CatalogBoundaryTests {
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

    private func resolveLastAiredNumber(_ transport: BoundaryTransport) async throws -> MetadataSelection {
        let catalog = TVDBProvider(apiKey: "dummy-api-key", transport: transport)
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
}
