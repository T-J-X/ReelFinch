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
        guard !title.isEmpty, title.count <= 300, !title.hasPrefix("/"), !title.contains(":\\"),
              !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              kind != .unknown, !language.isEmpty, language.count <= 20 else { throw ProviderError.invalidRequest }
        for value in [artist, album].compactMap({ $0 }) {
            guard value.count <= 300, !value.hasPrefix("/"), !value.contains(":\\"),
                  !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw ProviderError.invalidRequest }
        }
    }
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
    func resolve(_ candidate: MetadataCandidate, season: Int?, episodeNumbers: [Int], language: String,
                 order: EpisodeOrder) async throws -> MetadataSelection
    func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String) async throws -> [MetadataCandidate]
    func invalidate() async
    func clearCache() async
}

/// Session tokens are persisted by the app's Keychain adapter, never by the network module.
public protocol ProviderTokenStore: Sendable {
    func loadToken() async throws -> String?
    func saveToken(_ token: String) async throws
    func removeToken() async throws
}

func catalogYear(_ date: String?) -> Int? { date.flatMap { Int($0.prefix(4)) } }
func nonempty(_ string: String?) -> String? {
    guard let string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return string
}
func validateEpisodes(season: Int?, numbers: [Int], order: EpisodeOrder) throws -> Int {
    guard order == .aired else { throw ProviderError.unsupportedOrder }
    guard let season, season >= 0, season <= 10_000, !numbers.isEmpty, numbers.count <= 100,
          numbers.allSatisfy({ $0 > 0 && $0 < 100_000 }), Set(numbers).count == numbers.count else {
        throw ProviderError.missingEpisode
    }
    return season
}
