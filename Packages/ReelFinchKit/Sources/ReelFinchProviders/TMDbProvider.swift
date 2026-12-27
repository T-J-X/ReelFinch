import Foundation
import ReelFinchDomain

/// TMDb v3 API adapter using a user-supplied Read Access Token in the Authorization header.
public struct TMDbProvider: MetadataProvider {
    public let identity: ProviderID = .tmdb
    public let capabilities = ProviderCapabilities(externalIDNamespaces: [.imdb, .tvdb])
    private let token: String
    private let client: ProviderClient
    private let policy: ProviderPolicy

    public init(token: String, transport: any ProviderHTTPTransport = URLSessionProviderTransport(),
                clock: ProviderClock = ProviderClock(), policy: ProviderPolicy = ProviderPolicy()) {
        self.token = token; self.policy = policy
        client = ProviderClient(transport: transport, clock: clock, policy: policy)
    }

    public func search(_ query: MetadataQuery) async throws -> [MetadataCandidate] {
        try query.validate()
        guard capabilities.mediaKinds.contains(query.kind) else { throw ProviderError.invalidRequest }
        let movie = query.kind == .movie
        var parameters = [URLQueryItem(name: "query", value: query.title), .init(name: "language", value: query.language),
                          .init(name: "include_adult", value: "false"), .init(name: "page", value: "1")]
        if let year = query.year { parameters.append(.init(name: movie ? "year" : "first_air_date_year", value: String(year))) }
        if movie, let region = query.region { parameters.append(.init(name: "region", value: region)) }
        let payload = try await get("/search/\(movie ? "movie" : "tv")", query: parameters, ttl: policy.searchTTL)
        return try await payload.validated(by: client) {
            let result = try decodeProvider(SearchResults.self, from: payload)
            return try result.results.map { try candidate($0, movie: movie, language: query.language, fetchedAt: payload.fetchedAt) }
        }
    }

    /// Fetch an exact movie or series candidate. Episode lookups take the parent series ID.
    public func lookupRecord(id: String, kind: MediaKind, language: String = "en") async throws -> MetadataCandidate {
        guard capabilities.mediaKinds.contains(kind) else { throw ProviderError.unsupportedLookup }
        let id = try canonicalRecordID(id)
        try validateCatalogLanguage(language)
        let movie = kind == .movie
        let payload = try await get("/\(movie ? "movie" : "tv")/\(id)", query: [.init(name: "language", value: language)], ttl: policy.detailTTL)
        return try await payload.validated(by: client) {
            let detail = try decodeProvider(Record.self, from: payload)
            guard String(detail.id) == id else { throw ProviderError.malformedResponse }
            return try candidate(detail, movie: movie, language: language, fetchedAt: payload.fetchedAt)
        }
    }

    public func resolve(_ candidate: MetadataCandidate, season: Int? = nil, episodeNumbers: [Int] = [],
                        language: String = "en", order: EpisodeOrder = .aired) async throws -> MetadataSelection {
        let kind = candidate.identity.kind
        let id = candidate.identity.recordID
        guard kind == .movie || kind == .series,
              candidate.identity == CatalogIdentity(provider: identity, kind: kind, recordID: id) else {
            throw ProviderError.invalidRequest
        }
        let season = kind == .movie ? nil : try validateEpisodes(season: season, numbers: episodeNumbers, order: order)
        let resolved = try await lookupRecord(id: id, kind: kind, language: language)
        guard let season else {
            return MetadataSelection(kind: .movie, title: resolved.title, year: resolved.year, language: language,
                                     provenance: .catalog(identity: resolved.identity, retrievedAt: resolved.retrievedAt), confirmed: false,
                                     actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL)
        }
        let seasonPayload = try await get("/tv/\(id)/season/\(season)", query: [.init(name: "language", value: language)], ttl: min(policy.detailTTL, 86_400))
        let episodes = try await seasonPayload.validated(by: client) {
            let seasonRecord = try decodeProvider(Season.self, from: seasonPayload)
            guard seasonRecord.season_number == season else { throw ProviderError.malformedResponse }
            var episodes: [EpisodeMetadata] = []
            var identifiers: Set<Int> = []
            for number in episodeNumbers.sorted() {
                try Task.checkCancellation()
                let matches = seasonRecord.episodes.filter { $0.episode_number == number && $0.season_number == season }
                guard matches.count == 1, let record = matches.first, record.id > 0 else { throw ProviderError.missingEpisode }
                guard record.show_id == nil || record.show_id == Int(id), identifiers.insert(record.id).inserted else {
                    throw ProviderError.malformedResponse
                }
                episodes.append(EpisodeMetadata(number: number, title: nonempty(record.name), id: String(record.id)))
            }
            return episodes
        }
        let identity = CatalogIdentity(provider: identity, kind: .episode, recordID: id, seriesID: id,
                                       episodeIDs: episodes.compactMap(\.id), order: .aired, orderRawValue: "aired")
        return MetadataSelection(kind: .episode, title: resolved.title, year: resolved.year, season: season, episodes: episodes,
                                 language: language, order: .aired,
                                 provenance: .catalog(identity: identity, retrievedAt: seasonPayload.fetchedAt), confirmed: false,
                                 actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL)
    }

    public func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String = "en") async throws -> [MetadataCandidate] {
        guard kind == .movie || kind == .series || kind == .episode,
              namespace != .tvdb || kind != .movie else { throw ProviderError.unsupportedLookup }
        try validateCatalogLanguage(language)
        let id: String
        switch namespace {
        case .imdb:
            guard externalID.hasPrefix("tt"), externalID.dropFirst(2).count >= 5 else { throw ProviderError.invalidRequest }
            _ = try numericID(String(externalID.dropFirst(2))); id = externalID
        case .tvdb: id = try canonicalRecordID(externalID)
        }
        let payload = try await get("/find/\(id)", query: [.init(name: "external_source", value: namespace == .imdb ? "imdb_id" : "tvdb_id"),
                                                         .init(name: "language", value: language)], ttl: policy.detailTTL)
        return try await payload.validated(by: client) {
            let result = try decodeProvider(FindResults.self, from: payload)
            return try (kind == .movie ? result.movie_results : result.tv_results).map {
                try candidate($0, movie: kind == .movie, language: language, fetchedAt: payload.fetchedAt)
            }
        }
    }

    public func invalidate() async { await client.invalidate() }
    public func clearCache() async { await client.clearCache() }

    private func get(_ path: String, query: [URLQueryItem], ttl: TimeInterval) async throws -> ProviderPayload {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ProviderError.missingCredential }
        let url = try providerURL(host: "api.themoviedb.org", path: "/3" + path, query: query)
        return try await client.request(ProviderHTTPRequest(url: url, headers: ["Authorization": "Bearer \(token)", "Accept": "application/json"]), ttl: ttl)
    }

    private func candidate(_ record: Record, movie: Bool, language: String, fetchedAt: Date) throws -> MetadataCandidate {
        guard record.id > 0, record.media_type == nil || record.media_type == (movie ? "movie" : "tv"),
              let title = nonempty(movie ? record.title : record.name) else { throw ProviderError.malformedResponse }
        let original = movie ? record.original_title : record.original_name
        // TMDb does not identify the actual language of fallback titles in these responses.
        let actualLanguage = title == original ? record.original_language : nil
        return MetadataCandidate(identity: CatalogIdentity(provider: .tmdb, kind: movie ? .movie : .series, recordID: String(record.id)),
                                 title: title, originalTitle: original, year: catalogYear(movie ? record.release_date : record.first_air_date),
                                 overview: record.overview, language: language, retrievedAt: fetchedAt, actualTitleLanguage: actualLanguage,
                                 catalogURL: URL(string: "https://www.themoviedb.org/\(movie ? "movie" : "tv")/\(record.id)"),
                                 poster: record.poster_path?.value)
    }

    private struct SearchResults: Decodable { let results: [Record] }
    private struct FindResults: Decodable { let movie_results: [Record]; let tv_results: [Record] }
    private struct Record: Decodable {
        let id: Int
        let media_type: String?
        let poster_path: Poster?
        let title: String?; let name: String?; let original_title: String?; let original_name: String?
        let release_date: String?; let first_air_date: String?; let overview: String?; let original_language: String?
    }
    // Optional artwork must not invalidate an otherwise usable catalog record.
    private struct Poster: Decodable {
        let value: CatalogPoster?
        init(from decoder: any Decoder) {
            value = CatalogPoster(tmdbPath: try? decoder.singleValueContainer().decode(String.self))
        }
    }
    private struct Season: Decodable { let season_number: Int; let episodes: [Episode] }
    private struct Episode: Decodable { let id: Int; let show_id: Int?; let episode_number: Int; let season_number: Int; let name: String? }
}
