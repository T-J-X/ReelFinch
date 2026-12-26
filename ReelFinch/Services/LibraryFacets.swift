import Foundation

enum LibraryMediaFilter: String, CaseIterable, Identifiable, Sendable {
    case all, movies, episodes, music

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .all: "All Media"
        case .movies: "Movies"
        case .episodes: "TV / Anime"
        case .music: "Music"
        }
    }
}

enum LibraryInclusionFilter: String, CaseIterable, Identifiable, Sendable {
    case all, included, excluded

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .all: "All Files"
        case .included: "Included"
        case .excluded: "Excluded"
        }
    }
}
