import Foundation
import ReelFinchDomain

/// TheTVDB v4 adapter. API key/PIN are used only by login; a shared actor refreshes bearer tokens.
public struct TVDBProvider: MetadataProvider {
    public let identity: ProviderID = .tvdb
    public let capabilities = ProviderCapabilities()
    private let session: TVDBSession
    private let policy: ProviderPolicy

    public init(apiKey: String, pin: String? = nil, tokenStore: (any ProviderTokenStore)? = nil,
                transport: any ProviderHTTPTransport = URLSessionProviderTransport(),
                clock: ProviderClock = ProviderClock(), policy: ProviderPolicy = ProviderPolicy()) {
        self.policy = policy
        session = TVDBSession(apiKey: apiKey, pin: pin, tokenStore: tokenStore,
                              client: ProviderClient(transport: transport, clock: clock, policy: policy))
    }

    public func search(_ query: MetadataQuery) async throws -> [MetadataCandidate] {
        try query.validate()
        guard capabilities.mediaKinds.contains(query.kind) else { throw ProviderError.invalidRequest }
        let movie = query.kind == .movie
        var parameters = [URLQueryItem(name: "query", value: query.title), .init(name: "type", value: movie ? "movie" : "series"),
                          .init(name: "limit", value: "50"), .init(name: "offset", value: "0")]
        if let year = query.year { parameters.append(.init(name: "year", value: String(year))) }
        // The search `language` parameter filters original language; it is not a title-translation preference.
        let payload = try await session.get("/search", query: parameters, ttl: policy.searchTTL)
        let result = try decodeProvider(Envelope<[SearchRecord]>.self, from: payload)
        let lang = try tvdbLanguage(query.language)
        return try result.data.map { record in
            guard record.type == (movie ? "movie" : "series"), let title = nonempty(record.translations?[lang]) ?? nonempty(record.name),
                  !record.tvdb_id.isEmpty else { throw ProviderError.malformedResponse }
            _ = try numericID(record.tvdb_id)
            return MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: movie ? .movie : .series, recordID: record.tvdb_id),
                                     title: title, originalTitle: record.name, year: catalogYear(record.year), overview: record.overviews?[lang] ?? record.overview,
                                     language: query.language, retrievedAt: payload.fetchedAt,
                                     actualTitleLanguage: nonempty(record.translations?[lang]) == nil ? record.primary_language : lang,
                                     catalogURL: catalogURL(id: record.tvdb_id, movie: movie))
        }
    }

    public func resolve(_ candidate: MetadataCandidate, season: Int? = nil, episodeNumbers: [Int] = [],
                        language: String = "en", order: EpisodeOrder = .aired) async throws -> MetadataSelection {
        guard candidate.identity.provider == identity else { throw ProviderError.invalidRequest }
        let id = try numericID(candidate.identity.recordID)
        let movie = candidate.identity.kind == .movie
        guard movie || candidate.identity.kind == .series else { throw ProviderError.invalidRequest }
        let payload = try await session.get("/\(movie ? "movies" : "series")/\(id)/extended", ttl: policy.detailTTL)
        let record = try decodeProvider(Envelope<Record>.self, from: payload).data
        guard String(record.id) == id, let sourceTitle = nonempty(record.name) else { throw ProviderError.malformedResponse }
        let lang = try tvdbLanguage(language)
        let translation = try await translated(entity: movie ? "movies" : "series", id: id, language: lang)
        let title = nonempty(translation?.name) ?? sourceTitle
        let year = catalogYear(movie ? record.year ?? record.first_release?.date : record.firstAired ?? record.year)
        if movie {
            let identity = CatalogIdentity(provider: .tvdb, kind: .movie, recordID: id)
            return MetadataSelection(kind: .movie, title: title, year: year, language: language,
                                     provenance: .catalog(identity: identity, retrievedAt: payload.fetchedAt), confirmed: false,
                                     actualTitleLanguage: nonempty(translation?.name) == nil ? record.originalLanguage : lang,
                                     catalogURL: catalogURL(id: id, movie: true))
        }
        let season = try validateEpisodes(season: season, numbers: episodeNumbers, order: order)
        let typePayload = try await session.get("/seasons/types", ttl: policy.detailTTL)
        let types = try decodeProvider(Envelope<[SeasonType]>.self, from: typePayload).data
        // `default` is deliberately never equated to aired order.
        guard types.contains(where: { $0.type == "official" }) else { throw ProviderError.unsupportedOrder }
        if let seasons = record.seasons, !seasons.contains(where: { $0.number == season && $0.type.type == "official" }) {
            throw ProviderError.missingEpisode
        }
        let (records, fetchedAt) = try await seasonEpisodes(id: id, season: season)
        var episodes: [EpisodeMetadata] = []
        for number in episodeNumbers.sorted() {
            try Task.checkCancellation()
            let matches = records.filter { $0.seasonNumber == season && $0.number == number }
            guard matches.count == 1, let episode = matches.first, episode.id > 0, episode.seriesId == record.id else {
                throw ProviderError.missingEpisode
            }
            let translation = try await translated(entity: "episodes", id: String(episode.id), language: lang)
            episodes.append(EpisodeMetadata(number: number, title: nonempty(translation?.name) ?? nonempty(episode.name), id: String(episode.id),
                                            actualTitleLanguage: nonempty(translation?.name) == nil ? nil : lang))
        }
        let identity = CatalogIdentity(provider: .tvdb, kind: .episode, recordID: id, seriesID: id,
                                       episodeIDs: episodes.compactMap(\.id), order: .aired, orderRawValue: "official")
        return MetadataSelection(kind: .episode, title: title, year: year, season: season, episodes: episodes,
                                 language: language, order: .aired,
                                 provenance: .catalog(identity: identity, retrievedAt: fetchedAt), confirmed: false,
                                 actualTitleLanguage: nonempty(translation?.name) == nil ? record.originalLanguage : lang,
                                 catalogURL: catalogURL(id: id, movie: false))
    }

    public func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String = "en") async throws -> [MetadataCandidate] {
        guard namespace == .imdb, kind == .movie || kind == .series || kind == .episode else { throw ProviderError.unsupportedLookup }
        guard externalID.hasPrefix("tt"), externalID.dropFirst(2).count >= 5 else { throw ProviderError.invalidRequest }
        _ = try numericID(String(externalID.dropFirst(2)))
        let payload = try await session.get("/search/remoteid/\(externalID)", ttl: policy.detailTTL)
        let results = try decodeProvider(Envelope<[RemoteResult]>.self, from: payload).data
        return try results.compactMap { value in
            guard let record = kind == .movie ? value.movie : value.series else { return nil }
            guard record.id > 0, let title = nonempty(record.name) else { throw ProviderError.malformedResponse }
            return MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: kind == .movie ? .movie : .series, recordID: String(record.id)),
                                     title: title, year: catalogYear(record.year ?? record.firstAired), language: language,
                                     retrievedAt: payload.fetchedAt, actualTitleLanguage: record.originalLanguage,
                                     catalogURL: catalogURL(id: String(record.id), movie: kind == .movie))
        }
    }

    public func invalidate() async { await session.invalidate() }
    public func clearCache() async { await session.clearCache() }

    private func seasonEpisodes(id: String, season: Int) async throws -> ([Episode], Date) {
        var records: [Episode] = []
        var identifiers: Set<Int> = []
        var fetchedAt = Date.distantPast
        for page in 0..<max(1, policy.maximumEpisodePages) {
            try Task.checkCancellation()
            let payload = try await session.get("/series/\(id)/episodes/official",
                                                query: [.init(name: "page", value: String(page)), .init(name: "season", value: String(season))],
                                                ttl: min(policy.detailTTL, 86_400))
            fetchedAt = max(fetchedAt, payload.fetchedAt)
            let result = try decodeProvider(Envelope<EpisodePage>.self, from: payload)
            guard result.data.series.id == Int(id) else { throw ProviderError.malformedResponse }
            for episode in result.data.episodes {
                guard identifiers.insert(episode.id).inserted else { throw ProviderError.malformedResponse }
                records.append(episode)
            }
            if result.data.episodes.isEmpty { return (records, fetchedAt) }
            if let links = result.links {
                guard let next = links.next else { return (records, fetchedAt) }
                // Never follow a response URL or forward authorization to it; advance the verified endpoint ourselves.
                guard let components = URLComponents(string: next),
                      let raw = components.queryItems?.first(where: { $0.name == "page" })?.value,
                      Int(raw) == page + 1 else { throw ProviderError.malformedResponse }
            }
            // Some v4 responses omit Links. An empty following page proves completion.
        }
        throw ProviderError.malformedResponse
    }

    private func translated(entity: String, id: String, language: String) async throws -> Translation? {
        do {
            let payload = try await session.get("/\(entity)/\(id)/translations/\(language)", ttl: policy.detailTTL)
            let translation = try decodeProvider(Envelope<Translation>.self, from: payload).data
            guard translation.language == language else { throw ProviderError.malformedResponse }
            return translation
        } catch ProviderError.noCandidate { return nil }
    }

    private func tvdbLanguage(_ requested: String) throws -> String {
        guard let language = Locale.Language(identifier: requested).languageCode?.identifier(.alpha3),
              language.count == 3, language.allSatisfy({ $0.isASCII && $0.isLetter }) else { throw ProviderError.invalidRequest }
        return language
    }
    private func catalogURL(id: String, movie: Bool) -> URL? {
        URL(string: "https://thetvdb.com/dereferrer/\(movie ? "movie" : "series")/\(id)")
    }

    private struct Envelope<T: Decodable>: Decodable { let data: T; let links: Links? }
    private struct Links: Decodable { let next: String? }
    private struct SearchRecord: Decodable {
        let tvdb_id: String; let type: String; let name: String?; let year: String?; let overview: String?
        let primary_language: String?; let translations: [String: String]?; let overviews: [String: String]?
    }
    private struct Record: Decodable {
        let id: Int; let name: String?; let year: String?; let firstAired: String?; let originalLanguage: String?
        let seasons: [Season]?; let first_release: Release?
    }
    private struct Release: Decodable { let date: String? }
    private struct SeasonType: Decodable { let id: Int; let type: String }
    private struct Season: Decodable { let number: Int; let type: SeasonType }
    private struct Translation: Decodable { let name: String?; let language: String }
    private struct EpisodePage: Decodable { let series: SeriesIdentity; let episodes: [Episode] }
    private struct SeriesIdentity: Decodable { let id: Int }
    private struct Episode: Decodable { let id: Int; let seriesId: Int; let seasonNumber: Int; let number: Int; let name: String? }
    private struct RemoteResult: Decodable { let movie: Record?; let series: Record? }
}

private actor TVDBSession {
    private let apiKey: String
    private let pin: String?
    private let tokenStore: (any ProviderTokenStore)?
    private let client: ProviderClient
    private var token: String?
    private var loginTask: Task<Void, Never>?
    private var loginConsumers: [UUID: CheckedContinuation<String, any Error>] = [:]
    private var invalidated = false

    init(apiKey: String, pin: String?, tokenStore: (any ProviderTokenStore)?, client: ProviderClient) {
        self.apiKey = apiKey; self.pin = pin; self.tokenStore = tokenStore; self.client = client
    }

    func get(_ path: String, query: [URLQueryItem] = [], ttl: TimeInterval) async throws -> ProviderPayload {
        try Task.checkCancellation()
        let url = try providerURL(host: "api4.thetvdb.com", path: "/v4" + path, query: query)
        let bearer = try await bearerToken()
        try Task.checkCancellation()
        do { return try await request(url, token: bearer, ttl: ttl) }
        catch ProviderError.invalidCredential {
            guard !invalidated else { throw ProviderError.invalidated }
            // Only the first failed consumer clears this token. Others share the same refresh task.
            if token == bearer { token = nil }
            let refreshed = try await bearerToken(refresh: true)
            try Task.checkCancellation()
            return try await request(url, token: refreshed, ttl: ttl)
        }
    }

    func clearCache() async { await client.clearCache() }

    func invalidate() async {
        invalidated = true
        let pending = loginTask
        pending?.cancel()
        await client.invalidate()
        await pending?.value
        loginTask = nil; token = nil
        // Await login's persistence before deletion; an old in-flight login cannot restore a removed token.
        try? await tokenStore?.removeToken()
    }

    private func request(_ url: URL, token: String, ttl: TimeInterval) async throws -> ProviderPayload {
        guard !invalidated else { throw ProviderError.invalidated }
        return try await client.request(ProviderHTTPRequest(url: url, headers: ["Authorization": "Bearer \(token)", "Accept": "application/json"]), ttl: ttl)
    }

    private func bearerToken(refresh: Bool = false) async throws -> String {
        try Task.checkCancellation()
        guard !invalidated else { throw ProviderError.invalidated }
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ProviderError.missingCredential }
        if let token { return token }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                loginConsumers[id] = continuation
                if loginTask == nil {
                    loginTask = Task {
                        do { self.finishLogin(.success(try await self.login(refresh: refresh))) }
                        catch { self.finishLogin(.failure(error)) }
                    }
                }
            }
        } onCancel: { Task { await self.cancelLoginConsumer(id) } }
    }

    private func cancelLoginConsumer(_ id: UUID) {
        loginConsumers.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    private func finishLogin(_ result: Result<String, any Error>) {
        loginTask = nil
        let result: Result<String, any Error> = invalidated ? .failure(ProviderError.invalidated) : result
        if case .success(let value) = result { token = value }
        let consumers = loginConsumers.values
        loginConsumers.removeAll()
        for consumer in consumers { consumer.resume(with: result) }
    }

    private func login(refresh: Bool) async throws -> String {
        if !refresh, let stored = try await tokenStore?.loadToken(), !stored.isEmpty {
            guard !invalidated else { throw ProviderError.invalidated }
            return stored
        }
        try Task.checkCancellation()
        let body = try JSONEncoder().encode(LoginBody(apikey: apiKey, pin: nonempty(pin)))
        let url = try providerURL(host: "api4.thetvdb.com", path: "/v4/login")
        let payload = try await client.request(ProviderHTTPRequest(url: url, method: "POST", headers: ["Content-Type": "application/json", "Accept": "application/json"], body: body), ttl: 0)
        let value = try decodeProvider(LoginResult.self, from: payload).data.token
        guard !value.isEmpty else { throw ProviderError.malformedResponse }
        guard !invalidated else { throw ProviderError.invalidated }
        try Task.checkCancellation()
        try await tokenStore?.saveToken(value)
        guard !invalidated else { throw ProviderError.invalidated }
        return value
    }
    private struct LoginBody: Encodable { let apikey: String; let pin: String? }
    private struct LoginResult: Decodable { struct Token: Decodable { let token: String }; let data: Token }
}
