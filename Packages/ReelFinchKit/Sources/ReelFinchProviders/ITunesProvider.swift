import Foundation
import ReelFinchDomain

/// Apple's unauthenticated iTunes Search API, restricted to song metadata and exact track lookup.
public struct ITunesProvider: MetadataProvider {
    public let identity: ProviderID = .iTunes
    public let capabilities = ProviderCapabilities(mediaKinds: [.music], episodeOrders: [], supportsTranslations: false, externalIDNamespaces: [])
    private let client: ProviderClient
    private let policy: ProviderPolicy

    public init(transport: any ProviderHTTPTransport = URLSessionProviderTransport(), clock: ProviderClock = ProviderClock(),
                policy: ProviderPolicy = ProviderPolicy(), rateLimiter: ProviderRequestLimiter? = nil) {
        var boundedPolicy = policy
        boundedPolicy.maximumConcurrentRequests = 1
        self.policy = boundedPolicy
        client = ProviderClient(transport: PacedProviderTransport(transport: transport, limiter: rateLimiter ?? .iTunes), clock: clock, policy: boundedPolicy)
    }

    public func search(_ query: MetadataQuery) async throws -> [MetadataCandidate] {
        try query.validate()
        guard query.kind == .music else { throw ProviderError.invalidRequest }
        let country = try storefront(query.region ?? "US")
        let term = [query.artist, query.album, query.title].compactMap { $0 }.joined(separator: " ")
        let payload = try await get("/search", query: [.init(name: "term", value: term), .init(name: "country", value: country),
                                                     .init(name: "media", value: "music"), .init(name: "entity", value: "song"),
                                                     .init(name: "limit", value: "50"), .init(name: "lang", value: appleLanguage(query.language))], ttl: policy.searchTTL)
        let result = try decodeProvider(Results.self, from: payload)
        return try result.results.filter { $0.wrapperType == "track" && $0.kind == "song" }.map {
            try candidate($0, language: query.language, country: country, fetchedAt: payload.fetchedAt)
        }
    }

    public func resolve(_ candidate: MetadataCandidate, season: Int? = nil, episodeNumbers: [Int] = [],
                        language: String = "en", order: EpisodeOrder = .aired) async throws -> MetadataSelection {
        guard candidate.identity.provider == identity, candidate.identity.kind == .music else { throw ProviderError.invalidRequest }
        let trackID = try numericID(candidate.identity.recordID)
        guard candidate.identity.trackID == nil || candidate.identity.trackID == trackID,
              let selectedStorefront = candidate.music?.storefront else { throw ProviderError.invalidRequest }
        let country = try storefront(selectedStorefront)
        let payload = try await get("/lookup", query: [.init(name: "id", value: trackID), .init(name: "country", value: country),
                                                     .init(name: "entity", value: "song"), .init(name: "lang", value: appleLanguage(language))], ttl: policy.detailTTL)
        let result = try decodeProvider(Results.self, from: payload)
        let matching = result.results.filter { $0.wrapperType == "track" && $0.kind == "song" && $0.trackId.map(String.init) == trackID }
        guard matching.count == 1, let record = matching.first else { throw ProviderError.noCandidate }
        let resolved = try self.candidate(record, language: language, country: country, fetchedAt: payload.fetchedAt)
        if let originalRelease = candidate.identity.releaseID, resolved.identity.releaseID != originalRelease { throw ProviderError.malformedResponse }
        return MetadataSelection(kind: .music, title: resolved.title, year: resolved.year, language: language,
                                 provenance: .catalog(identity: resolved.identity, retrievedAt: payload.fetchedAt), confirmed: false,
                                 actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL, music: resolved.music)
    }

    public func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String) async throws -> [MetadataCandidate] {
        throw ProviderError.unsupportedLookup
    }
    public func invalidate() async { await client.invalidate() }
    public func clearCache() async { await client.clearCache() }

    private func get(_ path: String, query: [URLQueryItem], ttl: TimeInterval) async throws -> ProviderPayload {
        let url = try providerURL(host: "itunes.apple.com", path: path, query: query)
        return try await client.request(ProviderHTTPRequest(url: url, headers: ["Accept": "application/json", "User-Agent": "ReelFinch/0.1"]), ttl: ttl)
    }
    private func candidate(_ record: Track, language: String, country: String, fetchedAt: Date) throws -> MetadataCandidate {
        guard let trackID = record.trackId, trackID > 0, let title = nonempty(record.trackName) else { throw ProviderError.malformedResponse }
        let collectionID = record.collectionId.flatMap { $0 > 0 ? String($0) : nil }
        let identity = CatalogIdentity(provider: .iTunes, kind: .music, recordID: String(trackID), releaseID: collectionID, trackID: String(trackID))
        let music = MusicMetadata(artist: nonempty(record.artistName), album: nonempty(record.collectionName), albumArtist: nonempty(record.collectionArtistName),
                                  trackNumber: positive(record.trackNumber), discNumber: positive(record.discNumber), discCount: positive(record.discCount),
                                  releaseID: collectionID, storefront: country)
        return MetadataCandidate(identity: identity, title: title, year: catalogYear(record.releaseDate), language: language,
                                 retrievedAt: fetchedAt, catalogURL: catalogURL(record.trackViewUrl), music: music)
    }
    private func storefront(_ country: String) throws -> String {
        guard country.count == 2, country.allSatisfy({ $0.isASCII && $0.isLetter }) else { throw ProviderError.invalidRequest }
        return country.uppercased()
    }
    private func appleLanguage(_ requested: String) -> String { requested.lowercased().hasPrefix("ja") ? "ja_jp" : "en_us" }
    private func positive(_ value: Int?) -> Int? { value.flatMap { $0 > 0 ? $0 : nil } }
    private func catalogURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme == "https", ["music.apple.com", "itunes.apple.com"].contains(url.host),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return nil }
        return url
    }
    private struct Results: Decodable { let resultCount: Int; let results: [Track] }
    private struct Track: Decodable {
        let wrapperType: String; let kind: String?; let trackId: Int?; let collectionId: Int?
        let trackName: String?; let artistName: String?; let collectionName: String?; let collectionArtistName: String?
        let trackNumber: Int?; let discNumber: Int?; let discCount: Int?; let releaseDate: String?; let trackViewUrl: String?
    }
}
