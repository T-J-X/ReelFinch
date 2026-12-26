import Foundation

/// Filename conventions for the selected server; existing folder structure remains unchanged.
public enum NamingPreset: String, Sendable, Codable, CaseIterable, Identifiable {
    case standard, plex, jellyfin
    public var id: String { rawValue }
    public var displayName: String {
        switch self { case .standard: "Standard"; case .plex: "Plex"; case .jellyfin: "Jellyfin" }
    }
    public var policy: NamingPolicy {
        switch self {
        case .standard: NamingPolicy()
        case .plex, .jellyfin:
            NamingPolicy(episodeTemplate: NamingTemplate(source: "{series} ({year}) - S{season:02}E{episode:02} - {episodeTitle}"),
                         musicTemplate: .musicTrack, preset: self)
        }
    }
}
