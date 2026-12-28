import Foundation
import ReelFinchDomain

/// Retains Jikan v4 and MyAnimeList identity after the announced public cutoff.
/// Episode numbers belong to one MAL entry and never imply a server season mapping.
public struct JikanProvider: MetadataProvider {
    public let identity: ProviderID = .jikan
    public let capabilities = ProviderCapabilities(mediaKinds: [.movie, .series, .episode], episodeOrders: [.absolute],
                                                    supportsTranslations: false, externalIDNamespaces: [])
    private static let sharedLimiter = ProviderRequestLimiter(minimumInterval: 1.05)
    private let client: ProviderClient?
    private let policy: ProviderPolicy

    /// Keep the original catalog choice without creating a network session.
    public init() {
        client = nil
        policy = ProviderPolicy()
    }

    /// Synthetic response handling stays available to the package's offline tests.
    package init(transport: any ProviderHTTPTransport, clock: ProviderClock = ProviderClock(),
                 policy: ProviderPolicy = ProviderPolicy(), rateLimiter: ProviderRequestLimiter? = nil) {
        var boundedPolicy = policy
        boundedPolicy.maximumConcurrentRequests = 1
        self.policy = boundedPolicy
        client = ProviderClient(transport: PacedProviderTransport(transport: transport, limiter: rateLimiter ?? Self.sharedLimiter),
                                clock: clock, policy: boundedPolicy)
    }

    public func search(_ query: MetadataQuery) async throws -> [MetadataCandidate] {
        try query.validate()
        guard capabilities.mediaKinds.contains(query.kind) else { throw ProviderError.invalidRequest }
        var parameters = [URLQueryItem(name: "q", value: query.title), .init(name: "page", value: "1"),
                          .init(name: "limit", value: "25")]
        if query.kind == .movie { parameters.append(.init(name: "type", value: "movie")) }
        let payload = try await get("/anime", query: parameters, ttl: policy.searchTTL)
        let result = try decodeProvider(SearchResults.self, from: payload)
        var seen: Set<Int> = []
        var candidates: [MetadataCandidate] = []
        for record in result.data {
            guard let kind = mediaKind(record.type), (kind == .movie) == (query.kind == .movie) else { continue }
            guard seen.insert(record.mal_id).inserted else { throw ProviderError.malformedResponse }
            candidates.append(try candidate(record, kind: kind, language: query.language, fetchedAt: payload.fetchedAt))
        }
        return candidates
    }

    public func resolve(_ candidate: MetadataCandidate, season: Int? = nil, episodeNumbers: [Int] = [],
                        language: String = "en", order: EpisodeOrder = .absolute) async throws -> MetadataSelection {
        guard candidate.identity.provider == identity else { throw ProviderError.invalidRequest }
        let id = try numericID(candidate.identity.recordID)
        let movie = candidate.identity.kind == .movie
        guard movie || candidate.identity.kind == .series else { throw ProviderError.invalidRequest }
        if !movie {
            guard order == .absolute else { throw ProviderError.unsupportedOrder }
            // A season here would conflate imported filename numbering with MAL identity.
            guard season == nil, !episodeNumbers.isEmpty, episodeNumbers.count <= 100,
                  episodeNumbers.allSatisfy({ $0 > 0 && $0 < 100_000 }), Set(episodeNumbers).count == episodeNumbers.count else {
                throw ProviderError.missingEpisode
            }
        }
        let payload = try await get("/anime/\(id)", ttl: min(policy.detailTTL, 86_400))
        let record = try decodeProvider(AnimeResult.self, from: payload).data
        guard String(record.mal_id) == id, mediaKind(record.type) == candidate.identity.kind else {
            throw ProviderError.malformedResponse
        }
        let resolved = try self.candidate(record, kind: candidate.identity.kind, language: language, fetchedAt: payload.fetchedAt)
        if movie {
            return MetadataSelection(kind: .movie, title: resolved.title, year: resolved.year, language: language,
                                     provenance: .catalog(identity: resolved.identity, retrievedAt: payload.fetchedAt), confirmed: false,
                                     actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL)
        }

        let sourceNumbers = episodeNumbers.sorted()
        var episodes: [EpisodeMetadata] = []
        var episodeFacts: [AnimeEpisodeFacts] = []
        var retrievedAt = payload.fetchedAt
        for number in sourceNumbers {
            try Task.checkCancellation()
            let episodePayload: ProviderPayload
            do { episodePayload = try await get("/anime/\(id)/episodes/\(number)", ttl: min(policy.detailTTL, 86_400)) }
            catch ProviderError.noCandidate { throw ProviderError.missingEpisode }
            let episode = try decodeProvider(EpisodeResult.self, from: episodePayload).data
            guard episode.mal_id == number, validEpisodeURL(episode.url, animeID: id, number: number) else {
                throw ProviderError.malformedResponse
            }
            let title = episodeTitle(episode, language: language)
            episodes.append(EpisodeMetadata(number: number, title: title.value, id: "\(id):\(number)",
                                            actualTitleLanguage: title.language))
            episodeFacts.append(AnimeEpisodeFacts(number: number, isFiller: episode.filler, isRecap: episode.recap))
            retrievedAt = max(retrievedAt, episodePayload.fetchedAt)
        }
        let identity = CatalogIdentity(provider: .jikan, kind: .episode, recordID: id, seriesID: id,
                                       episodeIDs: episodes.compactMap(\.id), order: .absolute, orderRawValue: "myanimelist-entry")
        return MetadataSelection(kind: .episode, title: resolved.title, year: resolved.year, season: nil, episodes: episodes,
                                 language: language, order: .absolute,
                                 provenance: .catalog(identity: identity, retrievedAt: retrievedAt), confirmed: false,
                                 actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL,
                                 anime: AnimeMetadata(sourceEpisodeNumbers: sourceNumbers, seasonMappingConfirmed: false, episodeFacts: episodeFacts))
    }

    public func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String = "en") async throws -> [MetadataCandidate] {
        throw ProviderError.unsupportedLookup
    }

    public func invalidate() async { await client?.invalidate() }
    public func clearCache() async { await client?.clearCache() }

    private func get(_ path: String, query: [URLQueryItem] = [], ttl: TimeInterval) async throws -> ProviderPayload {
        try Task.checkCancellation()
        guard let client else { throw ProviderError.jikanRetired }
        let url = try providerURL(host: "api.jikan.moe", path: "/v4" + path, query: query)
        return try await client.request(ProviderHTTPRequest(url: url, headers: ["Accept": "application/json"]), ttl: ttl)
    }

    private func mediaKind(_ type: String?) -> MediaKind? {
        switch type {
        case "Movie": .movie
        case "TV", "OVA", "ONA", "Special", "TV Special": .series
        default: nil
        }
    }

    private func candidate(_ record: Anime, kind: MediaKind, language: String, fetchedAt: Date) throws -> MetadataCandidate {
        guard record.mal_id > 0 else { throw ProviderError.malformedResponse }
        let requested = language.lowercased().split(separator: "-").first.map(String.init)
        let preferredType = requested == "ja" ? "Japanese" : (requested == "en" ? "English" : "Default")
        let preferred = record.titles?.first(where: { $0.type == preferredType }).flatMap { nonempty($0.title) }
        let primary = record.titles?.first(where: { $0.type == "Default" }).flatMap { nonempty($0.title) } ?? nonempty(record.title)
        guard let title = preferred ?? primary else { throw ProviderError.malformedResponse }
        let actualLanguage = preferred != nil && preferredType != "Default" ? requested : nil
        let details = [record.type.map { "Catalog format: \($0)" }, nonempty(record.synopsis)].compactMap { $0 }.joined(separator: "\n\n")
        return MetadataCandidate(identity: CatalogIdentity(provider: .jikan, kind: kind, recordID: String(record.mal_id)),
                                 title: title, originalTitle: primary, year: catalogYear(record.aired?.from) ?? record.year,
                                 overview: nonempty(details), language: language, retrievedAt: fetchedAt, actualTitleLanguage: actualLanguage,
                                 catalogURL: URL(string: "https://myanimelist.net/anime/\(record.mal_id)"))
    }

    private func episodeTitle(_ episode: Episode, language: String) -> (value: String?, language: String?) {
        if language.lowercased().hasPrefix("ja"), let title = nonempty(episode.title_japanese) { return (title, "ja") }
        // The default field does not identify its actual language; do not label it as English.
        return (nonempty(episode.title), nil)
    }

    private func validEpisodeURL(_ raw: String?, animeID: String, number: Int) -> Bool {
        guard let raw, let url = URL(string: raw), url.scheme == "https", url.host == "myanimelist.net",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil else { return false }
        let components = url.pathComponents.filter { $0 != "/" }
        // MAL may include the entry's title slug between its ID and the episode path.
        guard components.count == 4 || components.count == 5,
              components[0] == "anime", components[1] == animeID,
              components[components.count - 2] == "episode", components.last == String(number) else { return false }
        return true
    }

    private struct SearchResults: Decodable { let data: [Anime] }
    private struct AnimeResult: Decodable { let data: Anime }
    private struct EpisodeResult: Decodable { let data: Episode }
    private struct Title: Decodable { let type: String; let title: String? }
    private struct Aired: Decodable { let from: String? }
    private struct Anime: Decodable {
        let mal_id: Int
        let type: String?
        let titles: [Title]?
        let title: String?
        let year: Int?
        let aired: Aired?
        let synopsis: String?
    }
    private struct Episode: Decodable {
        let mal_id: Int
        let url: String?
        let title: String?
        let title_japanese: String?
        let filler: Bool?
        let recap: Bool?
    }
}
