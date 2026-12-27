import Foundation
import ReelFinchDomain

/// A request belongs to one catalog, media type and lookup method. An ID
/// lookup never inherits search constraints or discloses the guessed title.
public struct CatalogSearchRequest: Sendable, Hashable {
    public enum Field: Sendable, Hashable { case title, recordID, imdbID, tvdbID }

    public let provider: ProviderID
    public let kind: MediaKind
    public let field: Field
    public let value: String
    public let language: String
    public let year: Int?
    public let artist: String?
    public let album: String?

    public static func acceptsLanguage(_ value: String, for provider: ProviderID) -> Bool {
        do {
            if provider == .tvdb { _ = try tvdbLanguage(value) }
            else { try validateCatalogLanguage(value) }
            return true
        } catch { return false }
    }

    public static func fields(for provider: ProviderID, kind: MediaKind) -> [Field] {
        switch (provider, kind) {
        case (.tmdb, .episode), (.tmdb, .series): [.title, .recordID, .imdbID, .tvdbID]
        case (.tmdb, .movie), (.tvdb, .movie), (.tvdb, .series), (.tvdb, .episode): [.title, .recordID, .imdbID]
        case (.jikan, .movie), (.jikan, .series), (.jikan, .episode), (.iTunes, .music), (.musicBrainz, .music): [.title]
        default: []
        }
    }

    /// Filling a draft neither submits the request nor confirms the filename.
    /// Numeric IDs only belong to the catalog named by the marker.
    public static func movieIDHint(forLeafName leaf: String, provider: ProviderID, language: String) -> Self? {
        guard provider == .tmdb || provider == .tvdb,
              let label = FilenameParser.movieLabel(in: leaf) else { return nil }
        let field: Field
        if label.namespace == provider.rawValue { field = .recordID }
        else if label.namespace == "imdb" { field = .imdbID }
        else { return nil }
        guard let hint = try? Self(provider: provider, kind: .movie, field: field, value: label.value, language: language),
              hint.value == label.value else { return nil }
        return hint
    }

    public init(provider: ProviderID, kind: MediaKind, field: Field = .title, value: String,
                language: String, year: String? = nil, artist: String? = nil, album: String? = nil) throws {
        guard Self.fields(for: provider, kind: kind).contains(field) else { throw ProviderError.unsupportedLookup }
        guard Self.acceptsLanguage(language, for: provider) else { throw ProviderError.invalidRequest }
        self.provider = provider
        self.kind = kind == .episode ? .series : kind
        self.field = field
        self.language = language
        self.value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let yearText = year?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if field == .title, !yearText.isEmpty {
            guard yearText.utf8.count <= 4, yearText.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(yearText), (1...9999).contains(number) else { throw ProviderError.invalidRequest }
            self.year = number
        } else { self.year = nil }
        self.artist = kind == .music ? nonempty(artist?.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
        self.album = kind == .music ? nonempty(album?.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
        switch field {
        case .title: try titleQuery.validate()
        case .recordID, .tvdbID: _ = try canonicalRecordID(self.value)
        case .imdbID:
            let digits = String(self.value.dropFirst(2))
            guard self.value.hasPrefix("tt"), digits.utf8.count >= 5 else { throw ProviderError.invalidRequest }
            _ = try numericID(digits)
        }
    }

    private var titleQuery: MetadataQuery {
        MetadataQuery(title: value, kind: kind, year: year, language: language, artist: artist, album: album)
    }

    public func search(using catalog: any MetadataProvider) async throws -> CatalogSearchResults {
        try Task.checkCancellation()
        guard catalog.identity == provider, catalog.capabilities.mediaKinds.contains(kind) else {
            throw ProviderError.unsupportedLookup
        }
        let matches: [MetadataCandidate]
        switch field {
        case .title:
            matches = try await catalog.search(titleQuery)
        case .recordID:
            matches = [try await catalog.lookupRecord(id: value, kind: kind, language: language)]
        case .imdbID, .tvdbID:
            let namespace: ExternalIDNamespace = field == .imdbID ? .imdb : .tvdb
            guard catalog.capabilities.externalIDNamespaces.contains(namespace) else { throw ProviderError.unsupportedLookup }
            matches = try await catalog.lookup(externalID: value, namespace: namespace, kind: kind, language: language)
        }
        try Task.checkCancellation()
        var seen: Set<CatalogIdentity> = []
        for match in matches {
            guard match.identity.provider == provider, match.identity.kind == kind,
                  field != .recordID || match.identity.recordID == value,
                  seen.insert(match.identity).inserted else { throw ProviderError.malformedResponse }
        }
        return CatalogSearchResults(request: self, candidates: matches)
    }
}

/// A result list is transient. A different query, kind, catalog or language
/// cannot silently resolve a candidate from an earlier list.
public struct CatalogSearchResults: Sendable {
    public let request: CatalogSearchRequest
    public let candidates: [MetadataCandidate]

    public func matches(for draft: CatalogSearchRequest?) -> [MetadataCandidate] {
        draft == request ? candidates : []
    }

    public func resolve(_ candidate: MetadataCandidate, for draft: CatalogSearchRequest,
                        using catalog: any MetadataProvider, season: Int?, episodeNumbers: [Int],
                        order: EpisodeOrder) async throws -> MetadataSelection {
        try Task.checkCancellation()
        guard draft == request, catalog.identity == request.provider, candidates.contains(candidate) else {
            throw ProviderError.invalidated
        }
        let isAiredSeries = request.kind == .series && request.provider != .jikan
        if isAiredSeries { _ = try validateEpisodes(season: season, numbers: episodeNumbers, order: order) }
        let resolved = try await catalog.resolve(candidate, season: isAiredSeries ? season : nil,
            episodeNumbers: request.kind == .series ? episodeNumbers : [],
            language: request.language, order: request.provider == .jikan ? .absolute : order)
        try Task.checkCancellation()
        guard !resolved.confirmed, case .catalog(let identity, _) = resolved.provenance,
              identity.provider == request.provider, identity.recordID == candidate.identity.recordID,
              identity.kind == resolved.kind, resolved.kind == (request.kind == .series ? .episode : request.kind)
        else { throw ProviderError.malformedResponse }
        if isAiredSeries {
            guard resolved.season == season, resolved.order == .aired, identity.order == .aired,
                  identity.seriesID == candidate.identity.recordID,
                  resolved.episodes.map(\.number) == episodeNumbers.sorted(),
                  identity.episodeIDs.count == episodeNumbers.count,
                  identity.episodeIDs == resolved.episodes.compactMap(\.id),
                  Set(identity.episodeIDs).count == episodeNumbers.count else { throw ProviderError.malformedResponse }
        }
        return resolved
    }
}

/// Editable TV numbers are separate from catalog search and never sent as
/// part of a title search. Season zero is valid for aired specials.
public struct AiredEpisodeSelection: Sendable, Hashable {
    public let season: Int
    public let numbers: [Int]

    public init?(season: String, episodes: String) {
        func number(_ text: Substring) -> Int? {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...5).contains(value.utf8.count), value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(value)
        }
        let fields = episodes.split(separator: ",", maxSplits: 100, omittingEmptySubsequences: false)
        let values = fields.compactMap(number)
        guard let season = number(season[...]), season <= 9999, fields.count == values.count,
              values.allSatisfy({ $0 <= 9999 }),
              (try? validateEpisodes(season: season, numbers: values, order: .aired)) != nil else { return nil }
        self.season = season
        self.numbers = values.sorted()
    }
}
