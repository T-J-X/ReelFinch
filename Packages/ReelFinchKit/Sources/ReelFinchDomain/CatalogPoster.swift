import Foundation

/// Display-only references from a movie or TV record. Never part of a
/// MetadataSelection, a filename, a plan digest, or a history journal.
public struct CatalogPoster: Sendable, Hashable {
    public enum Size: Sendable, Hashable { case thumbnail, preview }

    public let provider: ProviderID
    private let thumbnail: URL
    private let preview: URL

    public func url(for size: Size) -> URL {
        size == .thumbnail ? thumbnail : preview
    }

    /// TMDb returns one poster_path. Only vary the documented rendition size.
    public init?(tmdbPath: String?) {
        guard let path = tmdbPath, path.utf8.count <= 134, path.first == "/", Self.validFilename(path.dropFirst()),
              let small = URL(string: "https://image.tmdb.org/t/p/w185" + path),
              let large = URL(string: "https://image.tmdb.org/t/p/w500" + path) else { return nil }
        provider = .tmdb
        thumbnail = small
        preview = large
    }

    /// TheTVDB supplies complete URLs. Never guess a resized filename.
    public init?(tvdbImage: String?, tvdbThumbnail: String? = nil) {
        let image = Self.tvdbURL(tvdbImage)
        let small = Self.tvdbURL(tvdbThumbnail)
        guard let best = image ?? small else { return nil }
        provider = .tvdb
        thumbnail = small ?? best
        preview = best
    }

    /// Both renditions must belong to the selected title. An episode can
    /// use its series poster, but another item's artwork is never a fallback.
    public func belongs(to identity: CatalogIdentity) -> Bool {
        guard provider == identity.provider else { return false }
        let recordID: String
        switch identity.kind {
        case .movie, .series:
            guard identity.seriesID == nil || (identity.kind == .series && identity.seriesID == identity.recordID) else { return false }
            recordID = identity.recordID
        case .episode:
            guard let series = identity.seriesID, !series.isEmpty else { return false }
            recordID = series
        default: return false
        }
        guard provider == .tvdb else { return true }
        return [preview, thumbnail].allSatisfy {
            Self.matchesTVDBTitle($0, series: identity.kind != .movie, recordID: recordID)
        }
    }

    private static func matchesTVDBTitle(_ url: URL, series: Bool, recordID: String) -> Bool {
        let path = url.path.lowercased().split(separator: "/").dropLast()
        var foundTitle = false
        for index in path.indices {
            switch path[index] {
            case "v4":
                // Versioned routes explicitly identify their subject. Only
                // older paths such as /banners/posters/ can omit that scope.
                guard path.indices.contains(index + 3),
                      ["series", "movie", "movies"].contains(path[index + 1]),
                      ["poster", "posters"].contains(path[index + 3]) else { return false }
            case "series", "movie", "movies":
                guard !foundTitle, path.indices.contains(index + 1),
                      (path[index] == "series") == series, path[index + 1] == recordID else { return false }
                foundTitle = true
            case "season", "seasons", "episode", "episodes", "person", "people", "persons",
                 "actor", "actors", "character", "characters", "collection", "collections",
                 "company", "companies", "network", "networks", "list", "lists":
                return false
            default: continue
            }
        }
        return true
    }

    private static func tvdbURL(_ value: String?) -> URL? {
        let base = "https://artworks.thetvdb.com/banners/"
        guard let value, value.utf8.count <= 512, value.hasPrefix(base) else { return nil }
        let components = value.dropFirst(base.count).split(separator: "/", omittingEmptySubsequences: false)
        guard (2...10).contains(components.count), let leaf = components.last, validFilename(leaf),
              components.dropLast().allSatisfy(validSegment),
              components.dropLast().contains(where: { $0 == "posters" || $0 == "poster" }),
              let url = URL(string: value), url.absoluteString == value else { return nil }
        return url
    }

    private static func validFilename(_ name: Substring) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 2 && validSegment(parts[0]) && ["jpg", "jpeg", "png", "webp"].contains(parts[1].lowercased())
    }

    private static func validSegment(_ part: Substring) -> Bool {
        (1...128).contains(part.utf8.count) && part.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }
}
