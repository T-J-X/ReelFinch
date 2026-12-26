import Foundation

/// A deterministic naming failure suitable for a blocked preview row.
public struct NamingError: Error, Sendable, Equatable, LocalizedError {
    public let code: String
    public let message: String
    public init(code: String, message: String) { self.code = code; self.message = message }
    public var errorDescription: String? { message }
}

/// A pure constrained-template renderer. It never creates directories or modifies files.
public enum NamingEngine {
    private enum Segment { case literal(String), token(String, padded: Bool) }

    /// Checks grammar and literal path safety before metadata is supplied.
    public static func validate(_ template: NamingTemplate) throws { _ = try segments(template) }

    /// Builds a safe filename while preserving the source extension's exact spelling.
    public static func destinationLeaf(for file: FileSnapshot, metadata: MetadataSelection,
                                       policy: NamingPolicy = NamingPolicy()) throws -> String {
        guard (file.kind == .audio && metadata.kind == .music) ||
              (file.kind == .video && [.movie, .episode].contains(metadata.kind)) else {
            throw NamingError(code: "kind", message: "Use Music metadata for audio files and Movie or Episode metadata for videos.")
        }
        let basename = try basename(metadata: metadata, policy: policy)
        let result = file.pathExtension.isEmpty ? basename : basename + "." + file.pathExtension
        try validateLeaf(result, maximumNameBytes: policy.maximumNameBytes)
        return result
    }

    /// Renders a primary basename for both the media and its associated sidecars.
    public static func basename(metadata: MetadataSelection, policy: NamingPolicy = NamingPolicy()) throws -> String {
        guard policy.version == 1 else { throw NamingError(code: "policy", message: "This naming policy version is unsupported.") }
        guard metadata.confirmed else { throw NamingError(code: "unconfirmed", message: "Confirm the selected metadata before previewing a rename.") }
        guard [.movie, .episode, .music].contains(metadata.kind) else {
            throw NamingError(code: "kind", message: "Choose Movie, Episode or Music before creating a filename.")
        }
        if metadata.kind == .episode {
            if case .catalog(let identity, _) = metadata.provenance, identity.provider == .jikan,
               !metadata.hasConfirmedAnimeSeasonMapping {
                throw NamingError(code: "animeMapping", message: "Map the MyAnimeList episode numbers to a reviewed season and episode range before creating filenames. The catalog's numbering is not aired order.")
            }
            guard let season = metadata.season, season >= 0, season <= 9999,
                  !metadata.episodes.isEmpty, metadata.episodes.allSatisfy({ (1...9999).contains($0.number) }),
                  metadata.episodes.map(\.number) == metadata.episodes.map(\.number).sorted(),
                  Set(metadata.episodes.map(\.number)).count == metadata.episodes.count else {
                throw NamingError(code: "episodes", message: "Supply a season from 0 to 9999 and distinct, ascending episode numbers from 1 to 9999.")
            }
            if policy.preset == .plex || policy.preset == .jellyfin {
                let numbers = metadata.episodes.map(\.number)
                guard zip(numbers, numbers.dropFirst()).allSatisfy({ pair in pair.1 == pair.0 + 1 }) else {
                    throw NamingError(code: "episodes", message: "Plex and Jellyfin multi-episode ranges require consecutive episode numbers.")
                }
            }
        }
        if metadata.kind == .music, let music = metadata.music {
            guard [music.trackNumber, music.discNumber, music.discCount].compactMap({ $0 }).allSatisfy({ (1...9999).contains($0) }) else {
                throw NamingError(code: "musicNumbering", message: "Track and disc numbers must be positive, and the disc cannot exceed the release's disc count.")
            }
            if let disc = music.discNumber, let count = music.discCount, disc > count {
                throw NamingError(code: "musicNumbering", message: "The disc number exceeds the release's disc count.")
            }
        }
        let template: NamingTemplate
        switch metadata.kind {
        case .movie: template = policy.movieTemplate
        case .music: template = policy.musicTemplate ?? .music
        default: template = policy.episodeTemplate
        }
        var output = ""
        for segment in try segments(template) {
            switch segment {
            case .literal(let value): output += value
            case .token(let name, let padded):
                output += try value(for: name, padded: padded, metadata: metadata, policy: policy)
            }
        }
        let result = sanitize(output, preset: policy.preset)
        try validateLeaf(result, maximumNameBytes: policy.maximumNameBytes)
        return result
    }

    /// Validates a single path component; callers must separately validate containment.
    public static func validateLeaf(_ leaf: String, maximumNameBytes: Int = 255) throws {
        guard !leaf.isEmpty, leaf != ".", leaf != "..", !leaf.hasPrefix("."),
              !leaf.lowercased().hasPrefix(".reelfinch-"),
              !leaf.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || "/\\:".unicodeScalars.contains($0) }),
              !leaf.hasSuffix("."), !leaf.hasSuffix(" ") else {
            throw NamingError(code: "invalidName", message: "The proposed name is empty, hidden, reserved, or contains an unsafe path character.")
        }
        guard maximumNameBytes > 0, leaf.utf8.count <= maximumNameBytes else {
            throw NamingError(code: "nameTooLong", message: "The proposed filename exceeds the directory's \(maximumNameBytes)-byte limit. Supply a shorter title.")
        }
    }

    /// Validates a new ordinary directory component, excluding names that macOS treats as packages.
    public static func validateDirectoryLeaf(_ leaf: String, maximumNameBytes: Int = 255) throws {
        try validateLeaf(leaf, maximumNameBytes: maximumNameBytes)
        let packageExtensions: Set<String> = ["app", "bundle", "framework", "plugin", "appex", "xpc", "pkg"]
        guard !packageExtensions.contains((leaf as NSString).pathExtension.lowercased()) else {
            throw NamingError(code: "packageDirectory", message: "A library folder cannot use a macOS package extension. Choose a folder-safe label or keep the current directory.")
        }
    }

    /// NFC-normalizes generated text, replaces unsafe characters and collapses whitespace.
    public static func sanitize(_ text: String) -> String {
        var result = ""
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) || "/\\:".unicodeScalars.contains(scalar) { result += " - " }
            else { result.unicodeScalars.append(scalar) }
        }
        return result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    }

    private static func sanitize(_ text: String, preset: NamingPreset?) -> String {
        guard preset == .plex || preset == .jellyfin else { return sanitize(text) }
        let compatible = text.map { "<>\"|?*".contains($0) ? "-" : String($0) }.joined()
        return sanitize(compatible)
    }

    private static func segments(_ template: NamingTemplate) throws -> [Segment] {
        guard !template.source.isEmpty else { throw NamingError(code: "template", message: "A naming template cannot be empty.") }
        let allowed: Set<String> = ["title", "year", "series", "season", "episode", "episodeTitle", "edition", "part", "providerID",
                                    "artist", "album", "albumArtist", "track", "disc", "discPrefix"]
        var segments: [Segment] = []
        var cursor = template.source.startIndex
        while cursor < template.source.endIndex {
            if template.source[cursor] == "{" {
                guard let close = template.source[cursor...].firstIndex(of: "}") else {
                    throw NamingError(code: "template", message: "A template token is missing its closing brace.")
                }
                let token = String(template.source[template.source.index(after: cursor)..<close])
                let components = token.split(separator: ":", omittingEmptySubsequences: false)
                let name = components.first.map(String.init) ?? ""
                let padded = components.count == 2 && components[1] == "02" && ["season", "episode", "track", "disc"].contains(name)
                guard allowed.contains(name), components.count == 1 || padded else {
                    throw NamingError(code: "template", message: "Unknown template token {\(token)}. Extensions are preserved automatically.")
                }
                segments.append(.token(name, padded: padded))
                cursor = template.source.index(after: close)
            } else {
                let end = template.source[cursor...].firstIndex(of: "{") ?? template.source.endIndex
                let literal = String(template.source[cursor..<end])
                guard !literal.contains("}"), !literal.unicodeScalars.contains(where: {
                    CharacterSet.controlCharacters.contains($0) || "/\\:".unicodeScalars.contains($0)
                }) else { throw NamingError(code: "template", message: "Templates cannot contain path separators, control characters, or unmatched braces.") }
                segments.append(.literal(literal)); cursor = end
            }
        }
        return segments
    }

    private static func value(for token: String, padded: Bool, metadata: MetadataSelection, policy: NamingPolicy) throws -> String {
        func required(_ value: String?, field: String) throws -> String {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NamingError(code: "missingMetadata", message: "The template requires \(field). Supply it or choose a template without that token.")
            }
            let cleaned = sanitize(value, preset: policy.preset)
            guard !cleaned.isEmpty else {
                throw NamingError(code: "missingMetadata", message: "The template requires a usable \(field) after filename sanitization.")
            }
            return cleaned
        }
        func number(_ number: Int) -> String { padded ? String(format: "%02d", number) : String(number) }
        switch token {
        case "title", "series": return try required(metadata.title, field: token)
        case "year":
            guard let year = metadata.year, (1...9999).contains(year) else { return try required(nil, field: "year") }
            return String(year)
        case "season":
            guard let season = metadata.season else { return try required(nil, field: "season") }
            return number(season)
        case "episode":
            guard !metadata.episodes.isEmpty else { return try required(nil, field: "episode numbers") }
            let episodeNumbers = metadata.episodes.map(\.number)
            let contiguous = zip(episodeNumbers, episodeNumbers.dropFirst()).allSatisfy { pair in pair.1 == pair.0 + 1 }
            if contiguous, metadata.episodes.count > 1,
               let first = metadata.episodes.first, let last = metadata.episodes.last {
                return number(first.number) + "-E" + number(last.number)
            }
            return metadata.episodes.map { number($0.number) }.joined(separator: "E")
        case "episodeTitle":
            guard !metadata.episodes.isEmpty else { return try required(nil, field: "episode title") }
            return try metadata.episodes.map { try required($0.title, field: "every episode title") }.joined(separator: " + ")
        case "edition":
            guard let edition = metadata.edition, !edition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            let cleaned = sanitize(edition, preset: policy.preset)
            guard !cleaned.isEmpty else {
                throw NamingError(code: "edition", message: "Supply a usable edition label or clear the edition before renaming.")
            }
            if policy.preset == .plex {
                guard cleaned.count <= 32, !cleaned.contains("{"), !cleaned.contains("}") else {
                    throw NamingError(code: "edition", message: "Plex edition labels must contain at most 32 characters and no braces.")
                }
                return " {edition-\(cleaned)}"
            }
            if policy.preset == .jellyfin { return " - \(cleaned)" }
            return " [\(cleaned)]"
        case "part":
            guard let part = metadata.part else { return "" }
            guard part > 0 else { throw NamingError(code: "part", message: "Part number must be greater than zero.") }
            return policy.preset == .plex || policy.preset == .jellyfin ? " - pt\(part)" : " - Part \(part)"
        case "artist": return try required(metadata.music?.artist, field: "artist")
        case "album": return try required(metadata.music?.album, field: "album")
        case "albumArtist": return try required(metadata.music?.albumArtist, field: "album artist")
        case "track":
            guard let track = metadata.music?.trackNumber else { return try required(nil, field: "track number") }
            return number(track)
        case "disc":
            guard let disc = metadata.music?.discNumber else { return try required(nil, field: "disc number") }
            return number(disc)
        case "discPrefix":
            guard let music = metadata.music, (music.discCount ?? 1) > 1 || (music.discNumber ?? 1) > 1 else { return "" }
            guard let disc = music.discNumber else { return try required(nil, field: "disc number for this multi-disc release") }
            return String(disc)
        case "providerID":
            guard case .catalog(let identity, _) = metadata.provenance else {
                throw NamingError(code: "missingMetadata", message: "Manual metadata has no provider ID. Remove {providerID} from the template.")
            }
            return try required(identity.recordID, field: "provider ID")
        default: throw NamingError(code: "template", message: "Unknown template token.")
        }
    }
}
