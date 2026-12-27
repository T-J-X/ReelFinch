import Foundation
import ReelFinchDomain

/// Search information contains normalized title facts only; never a file URL or file contents.
public struct MetadataQuery: Sendable, Hashable {
    public let title: String
    public let kind: MediaKind
    public let year: Int?
    public let language: String
    public let region: String?
    public let artist: String?
    public let album: String?
    public init(title: String, kind: MediaKind, year: Int? = nil, language: String = "en", region: String? = nil,
                artist: String? = nil, album: String? = nil) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.kind = kind; self.year = year; self.language = language; self.region = region
        self.artist = nonempty(artist); self.album = nonempty(album)
    }
    func validate() throws {
        guard !title.isEmpty, kind != .unknown,
              year.map({ (1...9999).contains($0) }) ?? true else { throw ProviderError.invalidRequest }
        try validateCatalogLanguage(language)
        if let region {
            guard region.utf8.count == 2, region.allSatisfy({ $0.isASCII && $0.isLetter }) else {
                throw ProviderError.invalidRequest
            }
        }
        for field in [title, artist, album].compactMap({ $0 }) {
            // A single displayed character can contain arbitrarily many combining marks.
            guard field.utf8.count <= 1_200 else { throw ProviderError.invalidRequest }
            let value = field.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= 300, !Self.containsPath(value),
                  !field.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
                throw ProviderError.invalidRequest
            }
        }
    }

    private static func containsPath(_ value: String) -> Bool {
        let unquoted = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’").union(.whitespacesAndNewlines))
        if unquoted.hasPrefix("/") || unquoted.lowercased().hasPrefix("file:") ||
            value.contains("\\") || value.contains(":/") || value.contains("/../") || value.contains("/./") {
            return true
        }
        // Check paths pasted after a title, including inside quotes or brackets.
        // A slash within a word (AC/DC) or between spaces (Film / Part 2) is ordinary text.
        var atBoundary = true
        for index in value.indices {
            let character = value[index]
            if atBoundary {
                let suffix = value[index...]
                if (character == "/" && suffix.dropFirst().first?.isWhitespace == false) ||
                    suffix.hasPrefix("~/") || suffix.hasPrefix("./") || suffix.hasPrefix("../") {
                    return true
                }
            }
            atBoundary = character.isWhitespace || (character.isPunctuation && character != "/" && character != ".") ||
                "<>=|".contains(character)
        }
        return false
    }
}

func tvdbLanguage(_ requested: String) throws -> String {
    try validateCatalogLanguage(requested)
    guard let language = Locale.Language(identifier: requested).languageCode?.identifier(.alpha3),
          language.count == 3, language.allSatisfy({ $0.isASCII && $0.isLetter }) else {
        throw ProviderError.invalidRequest
    }
    return language
}

/// Capabilities drive available UI choices instead of provider-name checks.
public struct ProviderCapabilities: Sendable {
    public let mediaKinds: [MediaKind]
    public let episodeOrders: [EpisodeOrder]
    public let supportsTranslations: Bool
    public let externalIDNamespaces: [ExternalIDNamespace]
    public init(mediaKinds: [MediaKind] = [.movie, .series, .episode], episodeOrders: [EpisodeOrder] = [.aired],
                supportsTranslations: Bool = true, externalIDNamespaces: [ExternalIDNamespace] = [.imdb]) {
        self.mediaKinds = mediaKinds; self.episodeOrders = episodeOrders
        self.supportsTranslations = supportsTranslations; self.externalIDNamespaces = externalIDNamespaces
    }
}

/// Explicit remote namespaces prevent accidental cross-catalog numeric-ID use.
public enum ExternalIDNamespace: String, Sendable { case imdb, tvdb }

/// Catalog boundary; every resolved selection remains unconfirmed until the user chooses it.
public protocol MetadataProvider: Sendable {
    var identity: ProviderID { get }
    var capabilities: ProviderCapabilities { get }
    func search(_ query: MetadataQuery) async throws -> [MetadataCandidate]
    /// An ID from the active catalog, scoped to a movie or a series.
    func lookupRecord(id: String, kind: MediaKind, language: String) async throws -> MetadataCandidate
    func resolve(_ candidate: MetadataCandidate, season: Int?, episodeNumbers: [Int], language: String,
                 order: EpisodeOrder) async throws -> MetadataSelection
    func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String) async throws -> [MetadataCandidate]
    func invalidate() async
    func clearCache() async
}

public extension MetadataProvider {
    func lookupRecord(id: String, kind: MediaKind, language: String) async throws -> MetadataCandidate {
        throw ProviderError.unsupportedLookup
    }
}

extension ProviderPayload {
    /// Reject ambiguous video records while this response can still be evicted.
    /// The request layer also protects callers using other provider adapters.
    func validatedCandidates(by client: ProviderClient,
                             _ read: @Sendable () throws -> [MetadataCandidate]) async throws -> [MetadataCandidate] {
        try await validated(by: client) {
            let records = try read()
            guard Set(records.lazy.map(\.identity)).count == records.count else { throw ProviderError.malformedResponse }
            return records
        }
    }
}

/// Numeric catalog IDs and externally assigned identifiers have distinct
/// formats. In particular, IMDb identifiers retain their leading zeroes.
func canonicalRecordID(_ value: String) throws -> String {
    guard value.utf8.count <= 19, let number = Int(value), number > 0, String(number) == value else {
        throw ProviderError.invalidRequest
    }
    return value
}

func validateCatalogLanguage(_ value: String) throws {
    guard value.utf8.count <= 20 else { throw ProviderError.invalidRequest }
    let parts = value.split(separator: "-", omittingEmptySubsequences: false)
    guard let language = parts.first, (2...3).contains(language.utf8.count),
          parts.last?.utf8.count != 1,
          language.allSatisfy({ $0.isASCII && $0.isLetter }),
          parts.dropFirst().allSatisfy({ part in
              (1...8).contains(part.utf8.count) && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
          }) else { throw ProviderError.invalidRequest }
}

/// Session tokens are persisted by the app's Keychain adapter, never by the network module.
public protocol ProviderTokenStore: Sendable {
    func loadToken() async throws -> String?
    func saveToken(_ token: String) async throws
    func removeToken() async throws
}

func catalogYear(_ date: String?) -> Int? {
    guard let prefix = date?.prefix(4), prefix.utf8.count == 4,
          prefix.utf8.allSatisfy({ (48...57).contains($0) }), let year = Int(prefix), year > 0 else { return nil }
    return year
}
func nonempty(_ string: String?) -> String? {
    guard let string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return string
}
func validateEpisodes(season: Int?, numbers: [Int], order: EpisodeOrder) throws -> Int {
    guard order == .aired else { throw ProviderError.unsupportedOrder }
    guard let season, (0...9999).contains(season), !numbers.isEmpty, numbers.count <= 100,
          numbers.allSatisfy({ (1...9999).contains($0) }), Set(numbers).count == numbers.count else {
        throw ProviderError.missingEpisode
    }
    return season
}
