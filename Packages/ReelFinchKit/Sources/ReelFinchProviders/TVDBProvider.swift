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
        let lang = try tvdbLanguage(query.language)
        var parameters = [URLQueryItem(name: "query", value: query.title), .init(name: "type", value: movie ? "movie" : "series"),
                          .init(name: "limit", value: "50"), .init(name: "offset", value: "0")]
        if let year = query.year { parameters.append(.init(name: "year", value: String(year))) }
        // The search `language` parameter filters original language; it is not a title-translation preference.
        let payload = try await session.get("/search", query: parameters, ttl: policy.searchTTL)
        return try await payload.validatedCandidates(by: session.client) {
            let result = try decodeProvider(Envelope<[SearchRecord]>.self, from: payload)
            return try result.data.map { record in
                guard record.type == (movie ? "movie" : "series"), let title = nonempty(record.translations?[lang]) ?? nonempty(record.name),
                      (try? canonicalRecordID(record.tvdb_id)) != nil else { throw ProviderError.malformedResponse }
                return MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: movie ? .movie : .series, recordID: record.tvdb_id),
                                         title: title, originalTitle: record.name, year: catalogYear(record.year), overview: record.overviews?[lang] ?? record.overview,
                                         language: query.language, retrievedAt: payload.fetchedAt,
                                         actualTitleLanguage: nonempty(record.translations?[lang]) == nil ? record.primary_language : lang,
                                         catalogURL: catalogURL(id: record.tvdb_id, movie: movie), poster: record.poster)
            }
        }
    }

    /// Fetch an exact movie or series candidate. Episode lookups take the parent series ID.
    public func lookupRecord(id: String, kind: MediaKind, language: String = "en") async throws -> MetadataCandidate {
        guard capabilities.mediaKinds.contains(kind) else { throw ProviderError.unsupportedLookup }
        return try await detail(id: id, movie: kind == .movie, language: language).candidate
    }

    private func detail(id: String, movie: Bool, language: String) async throws
        -> (candidate: MetadataCandidate, record: Record, translationLanguage: String, responseID: UUID) {
        let id = try canonicalRecordID(id)
        let lang = try tvdbLanguage(language)
        let entity = movie ? "movies" : "series"
        let payload = try await session.get("/\(entity)/\(id)/extended", ttl: policy.detailTTL)
        let (record, sourceTitle) = try await payload.validated(by: session.client) {
            let record = try decodeProvider(Envelope<Record>.self, from: payload).data
            guard String(record.id) == id, record.type == nil || record.type == (movie ? "movie" : "series"),
                  let sourceTitle = nonempty(record.name) else { throw ProviderError.malformedResponse }
            return (record, sourceTitle)
        }
        let translation = try await translated(entity: entity, id: id, language: lang)
        let translatedTitle = nonempty(translation?.name)
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: identity, kind: movie ? .movie : .series, recordID: id),
                                          title: translatedTitle ?? sourceTitle, originalTitle: sourceTitle, year: record.releaseYear(movie: movie),
                                          overview: nonempty(translation?.overview) ?? record.overview,
                                          language: language, retrievedAt: payload.fetchedAt,
                                          actualTitleLanguage: translatedTitle == nil ? record.originalLanguage : lang,
                                          catalogURL: catalogURL(id: id, movie: movie), poster: record.poster)
        return (candidate, record, lang, payload.responseID)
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
        let (resolved, record, lang, detailID) = try await detail(id: id, movie: kind == .movie, language: language)
        guard let season else {
            return MetadataSelection(kind: .movie, title: resolved.title, year: resolved.year, language: language,
                                     provenance: .catalog(identity: resolved.identity, retrievedAt: resolved.retrievedAt), confirmed: false,
                                     actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL)
        }
        let typePayload = try await session.get("/seasons/types", ttl: policy.detailTTL)
        let official = try await typePayload.validated(by: session.client) {
            let types = try decodeProvider(Envelope<[SeasonType]>.self, from: typePayload).data
            // The default order is not necessarily aired. Use the provider's
            // current type ID and reject contradictory names or aliases.
            let aired = types.filter { $0.type == "official" }
            guard let entry = aired.first else { throw ProviderError.unsupportedOrder }
            guard aired.count == 1, entry.id > 0, !types.contains(where: { $0.id == entry.id && $0.type != entry.type })
            else { throw ProviderError.malformedResponse }
            return entry
        }
        try Task.checkCancellation()
        if let seasons = record.seasons {
            let aired = seasons.filter { $0.number == season && ($0.type.id == official.id || $0.type.type == official.type) }
            guard let entry = aired.first else {
                await session.client.discard(responseIDs: [detailID])
                try Task.checkCancellation()
                throw ProviderError.missingEpisode
            }
            guard aired.count == 1, entry.type.id == official.id, entry.type.type == official.type else {
                await session.client.discard(responseIDs: [detailID, typePayload.responseID])
                throw ProviderError.malformedResponse
            }
        }
        let (records, fetchedAt, pageIDs) = try await seasonEpisodes(id: id, season: season)
        try Task.checkCancellation()
        let requested = episodeNumbers.sorted().compactMap { records[$0] }
        guard requested.count == episodeNumbers.count else {
            // The missing number could appear on any page. Retry with one fresh
            // season, including a previously empty final page, on the next request.
            await session.client.discard(responseIDs: pageIDs)
            try Task.checkCancellation()
            throw ProviderError.missingEpisode
        }
        var episodes: [EpisodeMetadata] = []
        for episode in requested {
            try Task.checkCancellation()
            let translation = try await translated(entity: "episodes", id: String(episode.id), language: lang)
            episodes.append(EpisodeMetadata(number: episode.number, title: nonempty(translation?.name) ?? nonempty(episode.name), id: String(episode.id),
                                            actualTitleLanguage: nonempty(translation?.name) == nil ? nil : lang))
        }
        let identity = CatalogIdentity(provider: .tvdb, kind: .episode, recordID: id, seriesID: id,
                                       episodeIDs: episodes.compactMap(\.id), order: .aired, orderRawValue: "official")
        return MetadataSelection(kind: .episode, title: resolved.title, year: resolved.year, season: season, episodes: episodes,
                                 language: language, order: .aired,
                                 provenance: .catalog(identity: identity, retrievedAt: fetchedAt), confirmed: false,
                                 actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL)
    }

    public func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String = "en") async throws -> [MetadataCandidate] {
        guard namespace == .imdb, kind == .movie || kind == .series || kind == .episode else { throw ProviderError.unsupportedLookup }
        _ = try tvdbLanguage(language)
        guard externalID.hasPrefix("tt"), externalID.dropFirst(2).count >= 5 else { throw ProviderError.invalidRequest }
        _ = try numericID(String(externalID.dropFirst(2)))
        let payload = try await session.get("/search/remoteid/\(externalID)", ttl: policy.detailTTL)
        return try await payload.validatedCandidates(by: session.client) {
            let results = try decodeProvider(Envelope<[RemoteResult]>.self, from: payload).data
            return try results.compactMap { value in
                guard let record = kind == .movie ? value.movie : value.series else { return nil }
                guard record.id > 0, record.type == nil || record.type == (kind == .movie ? "movie" : "series"),
                      let title = nonempty(record.name) else { throw ProviderError.malformedResponse }
                return MetadataCandidate(identity: CatalogIdentity(provider: .tvdb, kind: kind == .movie ? .movie : .series, recordID: String(record.id)),
                                         title: title, year: record.releaseYear(movie: kind == .movie), language: language,
                                         retrievedAt: payload.fetchedAt, actualTitleLanguage: record.originalLanguage,
                                         catalogURL: catalogURL(id: String(record.id), movie: kind == .movie), poster: record.poster)
            }
        }
    }

    public func invalidate() async { await session.invalidate() }
    public func clearCache() async { await session.clearCache() }

    private func seasonEpisodes(id: String, season: Int) async throws -> ([Int: Episode], Date, Set<UUID>) {
        var records: [Int: Episode] = [:]
        var pageByID: [Int: UUID] = [:]
        var pageIDs: Set<UUID> = []
        var fetchedAt = Date.distantPast
        let limit = max(1, policy.maximumEpisodePages)
        for page in 0..<limit {
            try Task.checkCancellation()
            let payload = try await session.get("/series/\(id)/episodes/official",
                                                query: [.init(name: "page", value: String(page)), .init(name: "season", value: String(season))],
                                                ttl: min(policy.detailTTL, 86_400))
            fetchedAt = max(fetchedAt, payload.fetchedAt)
            let result = try await payload.validated(by: session.client) {
                let result = try decodeProvider(Envelope<EpisodePage>.self, from: payload)
                guard result.data.series.id == Int(id) else { throw ProviderError.malformedResponse }
                if let next = result.links?.next {
                    // Never follow a response URL or forward authorization to it.
                    // Advance only our own endpoint after checking continuity.
                    guard !result.data.episodes.isEmpty,
                          let pages = URLComponents(string: next)?.queryItems?.filter({ $0.name == "page" }),
                          pages.count == 1, let raw = pages.first?.value,
                          Int(raw) == page + 1 else { throw ProviderError.malformedResponse }
                }
                return result
            }
            // An ID and a number can contradict different pages. Inspect every
            // row before failing so the next attempt replaces all implicated pages.
            var conflicts: Set<UUID> = []
            for episode in result.data.episodes {
                try Task.checkCancellation()
                guard episode.id > 0, episode.seriesId == result.data.series.id, episode.seasonNumber == season else {
                    conflicts.insert(payload.responseID)
                    continue
                }
                if let prior = pageByID[episode.id] { conflicts.insert(prior) }
                if let prior = records[episode.number], let source = pageByID[prior.id] {
                    conflicts.insert(source)
                }
                guard conflicts.isEmpty else { continue }
                pageByID[episode.id] = payload.responseID
                records[episode.number] = episode
            }
            if !conflicts.isEmpty {
                conflicts.insert(payload.responseID)
                await session.client.discard(responseIDs: conflicts)
                throw ProviderError.malformedResponse
            }
            pageIDs.insert(payload.responseID)
            if let links = result.links {
                if links.next == nil { return (records, fetchedAt, pageIDs) }
            } else if result.data.episodes.isEmpty {
                // Some v4 responses omit Links. Only an empty page without a continuation proves completion.
                return (records, fetchedAt, pageIDs)
            }
            if page + 1 == limit { await session.client.discard(payload) }
        }
        throw ProviderError.malformedResponse
    }

    private func translated(entity: String, id: String, language: String) async throws -> Translation? {
        do {
            let payload = try await session.get("/\(entity)/\(id)/translations/\(language)", ttl: policy.detailTTL)
            return try await payload.validated(by: session.client) {
                let translation = try decodeProvider(Envelope<Translation>.self, from: payload).data
                guard translation.language == language, translation.entityId == nil || translation.entityId == Int(id) else {
                    throw ProviderError.malformedResponse
                }
                return translation
            }
        } catch ProviderError.noCandidate { return nil }
    }

    private func catalogURL(id: String, movie: Bool) -> URL? {
        URL(string: "https://thetvdb.com/dereferrer/\(movie ? "movie" : "series")/\(id)")
    }

    private struct Envelope<T: Decodable & Sendable>: Decodable, Sendable { let data: T; let links: Links? }
    private struct Links: Decodable { let next: String? }
    private struct SearchRecord: Decodable {
        let tvdb_id: String; let type: String; let name: String?; let year: String?; let overview: String?
        let primary_language: String?; let translations: [String: String]?; let overviews: [String: String]?
        let image_url: ArtworkReference?; let image: ArtworkReference?; let thumbnail: ArtworkReference?
        var poster: CatalogPoster? {
            let full = CatalogPoster(tvdbImage: image_url?.value) == nil ? image?.value : image_url?.value
            return CatalogPoster(tvdbImage: full, tvdbThumbnail: thumbnail?.value)
        }
    }
    private struct Record: Decodable {
        let id: Int; let name: String?; let year: String?; let firstAired: String?; let originalLanguage: String?
        let type: String?; let overview: String?
        let seasons: [Season]?; let first_release: Release?
        let image: ArtworkReference?
        var poster: CatalogPoster? { CatalogPoster(tvdbImage: image?.value) }
        func releaseYear(movie: Bool) -> Int? {
            if movie { return catalogYear(year) ?? catalogYear(first_release?.date) }
            return catalogYear(firstAired) ?? catalogYear(year)
        }
    }
    // Search and detail artwork is optional, even if an individual field has the wrong JSON type.
    private struct ArtworkReference: Decodable {
        let value: String?
        init(from decoder: any Decoder) {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }
    private struct Release: Decodable { let date: String? }
    private struct SeasonType: Decodable { let id: Int; let type: String }
    private struct Season: Decodable { let number: Int; let type: SeasonType }
    private struct Translation: Decodable { let entityId: Int?; let name: String?; let language: String; let overview: String? }
    private struct EpisodePage: Decodable { let series: SeriesIdentity; let episodes: [Episode] }
    private struct SeriesIdentity: Decodable { let id: Int }
    private struct Episode: Decodable { let id: Int; let seriesId: Int; let seasonNumber: Int; let number: Int; let name: String? }
    private struct RemoteResult: Decodable { let movie: Record?; let series: Record? }
}

private actor TVDBSession {
    private let apiKey: String
    private let pin: String?
    private let tokenStore: (any ProviderTokenStore)?
    nonisolated let client: ProviderClient
    private var token: String?
    private var loginTask: (id: UUID, task: Task<Void, Never>)?
    private var savingToken = false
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
        let pending = loginTask?.task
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
                    let task = Task {
                        do { self.finishLogin(.success(try await self.login(refresh: refresh)), id: id) }
                        catch { self.finishLogin(.failure(error), id: id) }
                    }
                    loginTask = (id, task)
                }
            }
        } onCancel: { Task { await self.cancelLoginConsumer(id) } }
    }

    private func cancelLoginConsumer(_ id: UUID) {
        guard let consumer = loginConsumers.removeValue(forKey: id) else { return }
        // Keep an already-started store write tracked through invalidation.
        if loginConsumers.isEmpty, !savingToken {
            loginTask?.task.cancel()
            loginTask = nil
        }
        consumer.resume(throwing: CancellationError())
    }

    private func finishLogin(_ result: Result<String, any Error>, id: UUID) {
        // A cancelled store read can finish after a replacement login starts.
        guard loginTask?.id == id else { return }
        loginTask = nil
        let result: Result<String, any Error> = invalidated ? .failure(ProviderError.invalidated) : result
        if case .success(let value) = result { token = value }
        let consumers = loginConsumers.values
        loginConsumers.removeAll()
        for consumer in consumers { consumer.resume(with: result) }
    }

    private func login(refresh: Bool) async throws -> String {
        try Task.checkCancellation()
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
        savingToken = true
        defer { savingToken = false }
        try await tokenStore?.saveToken(value)
        guard !invalidated else { throw ProviderError.invalidated }
        return value
    }
    private struct LoginBody: Encodable { let apikey: String; let pin: String? }
    private struct LoginResult: Decodable { struct Token: Decodable { let token: String }; let data: Token }
}
