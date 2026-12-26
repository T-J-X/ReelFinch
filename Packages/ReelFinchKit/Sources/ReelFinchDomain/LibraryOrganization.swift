import Foundation

/// An existing directory and its immediate names, captured by read-only filesystem discovery.
public struct LibraryDirectorySnapshot: Sendable {
    public let destination: RenameDestination
    public let occupantNames: [String]
    public init(destination: RenameDestination, occupantNames: [String]) {
        self.destination = destination; self.occupantNames = occupantNames
    }
}

/// Requested hierarchy paths only. Filesystem resolution must supply identities and creation plans.
public struct LibraryOrganizationPlan: Sendable {
    public let requestedPaths: [UUID: [String]]
    public let issues: [PlanIssue]
}

/// Builds server-library paths exclusively from confirmed metadata, without accessing or creating directories.
public enum LibraryOrganization {
    /// Root path names recognize the chosen context; they never authorize traversal above the granted root.
    public static func plan(files: [FileSnapshot], selections: [UUID: MetadataSelection], selectedIDs: Set<UUID>,
                            preset: NamingPreset, root: RenameRoot, rootPathComponents: [String],
                            directories: [LibraryDirectorySnapshot],
                            categoryDirectories: [MediaKind: RenameDestination] = [:]) -> LibraryOrganizationPlan {
        var paths: [UUID: [String]] = [:]
        var issues: [PlanIssue] = []
        for file in files where file.kind != .sidecar && selectedIDs.contains(file.id) {
            do {
                guard preset == .plex || preset == .jellyfin else {
                    throw OrganizationError("Choose Plex or Jellyfin before organizing a library hierarchy.")
                }
                guard let metadata = selections[file.id], metadata.confirmed else {
                    throw OrganizationError("Confirm metadata before creating library folders; filename hints cannot choose a hierarchy.")
                }
                guard (file.kind == .audio && metadata.kind == .music) ||
                    (file.kind == .video && [.movie, .episode].contains(metadata.kind)) else {
                    throw OrganizationError("The confirmed media kind does not match this file.")
                }
                paths[file.id] = try requestedPath(metadata: metadata, preset: preset, root: root,
                    rootPathComponents: rootPathComponents, directories: directories,
                    explicitCategory: categoryDirectories[metadata.kind])
            } catch let error as OrganizationError {
                issues.append(PlanIssue(code: "libraryOrganization", message: error.message, fileID: file.id))
            } catch {
                issues.append(PlanIssue(code: "libraryOrganization", message: error.localizedDescription, fileID: file.id))
            }
        }
        return LibraryOrganizationPlan(requestedPaths: paths, issues: issues.sorted { $0.id < $1.id })
    }

    private struct OrganizationError: Error { let message: String; init(_ message: String) { self.message = message } }

    private static func requestedPath(metadata: MetadataSelection, preset: NamingPreset, root: RenameRoot,
                                       rootPathComponents: [String], directories: [LibraryDirectorySnapshot],
                                       explicitCategory: RenameDestination?) throws -> [String] {
        let title = try component(metadata.title, field: metadata.kind == .episode ? "series title" : "title")
        let hierarchy: [String]
        switch metadata.kind {
        case .movie:
            hierarchy = [try titledFolder(title, year: metadata.year)]
        case .episode:
            let usesAnimeCatalog: Bool
            if case .catalog(let identity, _) = metadata.provenance { usesAnimeCatalog = identity.provider == .jikan }
            else { usesAnimeCatalog = false }
            guard usesAnimeCatalog ? metadata.hasConfirmedAnimeSeasonMapping : metadata.order == .aired else {
                throw OrganizationError("Confirm aired episode metadata or an explicit anime season mapping before organizing this series. Catalog numbering is never converted automatically.")
            }
            guard let season = metadata.season, (0...9999).contains(season), !metadata.episodes.isEmpty,
                  metadata.episodes.allSatisfy({ (1...9999).contains($0.number) }) else {
                throw OrganizationError("Supply the reviewed season and episode numbers before organizing a series.")
            }
            let seasonFolder = season > 999 ? "Season \(season)" : String(format: "Season %02d", season)
            hierarchy = [try titledFolder(title, year: metadata.year), seasonFolder]
        case .music:
            hierarchy = [try component(metadata.music?.albumArtist, field: "album artist"),
                         try component(metadata.music?.album, field: "album")]
        default: throw OrganizationError("Choose confirmed Movie, Episode or Music metadata before organizing folders.")
        }
        for folder in hierarchy { try NamingEngine.validateDirectoryLeaf(folder) }
        if let explicitCategory, explicitCategory.rootID != root.id || explicitCategory.parentIdentity == nil {
            throw OrganizationError("Choose an existing category directory beneath the selected destination root.")
        }
        let initial = explicitCategory?.parentComponents ?? []
        let context = rootPathComponents + initial
        if let suffix = try remainingHierarchy(hierarchy, metadata: metadata, title: title, context: context) {
            return try reuseExistingNames(initial + suffix, metadata: metadata, title: title, hierarchy: hierarchy,
                                           root: root, directories: directories)
        }
        let base: [String]
        if let explicitCategory { base = explicitCategory.parentComponents }
        else if let last = context.last, let kind = categoryKind(last) {
            guard kind == metadata.kind else {
                throw OrganizationError("The selected destination is a different media library. Choose its parent or the correct library folder.")
            }
            base = []
        } else {
            let rootDirectory = directories.first { $0.destination.rootID == root.id && $0.destination.parentComponents.isEmpty }
            let matches = (rootDirectory?.occupantNames ?? []).filter { categoryKind($0) == metadata.kind }
            guard matches.count <= 1 else {
                throw OrganizationError("Several existing category folders match this media type. Select the intended category explicitly.")
            }
            base = [matches.first ?? categoryName(metadata.kind)]
        }
        return try reuseExistingNames(base + hierarchy, metadata: metadata, title: title, hierarchy: hierarchy,
                                       root: root, directories: directories)
    }

    private static func remainingHierarchy(_ hierarchy: [String], metadata: MetadataSelection, title: String,
                                            context: [String]) throws -> [String]? {
        guard let last = context.last else { return nil }
        if metadata.kind == .movie {
            if folderMatches(last, expected: hierarchy[0], metadata: metadata) { return [] }
            if hasAnnotation(last, expected: hierarchy[0]) {
                throw OrganizationError("The selected movie folder has a provider identifier that does not match the confirmed catalog identity.")
            }
            if hasOtherYear(last, title: title, year: metadata.year) {
                throw OrganizationError("The selected movie folder names a different year. Choose the correct folder or its library root.")
            }
        } else if metadata.kind == .episode {
            if let season = seasonNumber(last) {
                guard season == metadata.season, context.count >= 2,
                      folderMatches(context[context.count - 2], expected: hierarchy[0], metadata: metadata, allowTitleOnly: title) else {
                    throw OrganizationError("The selected season folder does not match this confirmed series and season. Choose the matching folder or a higher library root.")
                }
                return []
            }
            if folderMatches(last, expected: hierarchy[0], metadata: metadata, allowTitleOnly: title) { return [hierarchy[1]] }
            if hasAnnotation(last, expected: hierarchy[0]) {
                throw OrganizationError("The selected series folder has a provider identifier that does not match the confirmed catalog identity.")
            }
            if hasOtherYear(last, title: title, year: metadata.year) {
                throw OrganizationError("The selected series folder names a different premiere year. Choose the matching series or its library root.")
            }
        } else if metadata.kind == .music {
            if equivalent(last, hierarchy[1]), context.count >= 2 {
                guard equivalent(context[context.count - 2], hierarchy[0]) else {
                    throw OrganizationError("The selected album folder is under a different album artist. Choose the matching artist or music library root.")
                }
                return []
            }
            if equivalent(last, hierarchy[0]) { return [hierarchy[1]] }
        }
        return nil
    }

    private static func reuseExistingNames(_ requested: [String], metadata: MetadataSelection, title: String,
                                            hierarchy: [String], root: RenameRoot,
                                            directories: [LibraryDirectorySnapshot]) throws -> [String] {
        var result: [String] = []
        for component in requested {
            let parent = directories.first { $0.destination.rootID == root.id && $0.destination.parentComponents == result }
            let isTitleFolder = metadata.kind != .music && component == hierarchy[0]
            let matches = (parent?.occupantNames ?? []).filter { name in
                if isTitleFolder { return folderMatches(name, expected: component, metadata: metadata) }
                if metadata.kind == .episode, component == hierarchy.last, let season = seasonNumber(name) { return season == metadata.season }
                return equivalent(name, component)
            }
            guard matches.count <= 1 else {
                throw OrganizationError("Several existing folders match this destination. Select the exact intended folder before continuing.")
            }
            let resolved = matches.first ?? component
            if matches.isEmpty, isTitleFolder,
               (parent?.occupantNames ?? []).contains(where: { hasAnnotation($0, expected: component) }) {
                throw OrganizationError("An existing title-and-year folder has a different catalog identifier. Confirm the intended identity before creating another folder.")
            }
            result.append(resolved)
        }
        return result
    }

    private static func component(_ value: String?, field: String) throws -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw OrganizationError("Library organization requires \(field). Supply the actual metadata before continuing.")
        }
        let compatible = value.map { "<>\"|?*".contains($0) ? "-" : String($0) }.joined()
        let sanitized = NamingEngine.sanitize(compatible)
        try NamingEngine.validateLeaf(sanitized)
        return sanitized
    }

    private static func titledFolder(_ title: String, year: Int?) throws -> String {
        guard let year, (1...9999).contains(year) else {
            throw OrganizationError("Library organization requires the movie release year or series premiere year. Do not use an episode's air year.")
        }
        let result = "\(title) (\(year))"
        try NamingEngine.validateLeaf(result)
        return result
    }

    private static func categoryName(_ kind: MediaKind) -> String {
        switch kind { case .movie: "Movies"; case .episode: "TV Shows"; default: "Music" }
    }
    private static func categoryKind(_ name: String) -> MediaKind? {
        let normalized = name.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        switch normalized {
        case "movies", "movie", "films", "film": return .movie
        case "tv", "television", "tvshows", "tvseries", "series", "shows": return .episode
        case "music": return .music
        default: return nil
        }
    }
    private static func equivalent(_ left: String, _ right: String) -> Bool {
        left.precomposedStringWithCanonicalMapping.compare(right.precomposedStringWithCanonicalMapping,
            options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX")) == .orderedSame
    }
    private static func seasonNumber(_ name: String) -> Int? {
        guard let match = name.range(of: #"(?i)^season[ ._-]+[0-9]{1,4}$"#, options: .regularExpression) else { return nil }
        return Int(name[match].filter(\.isNumber))
    }
    private static func hasOtherYear(_ name: String, title: String, year: Int?) -> Bool {
        let pattern = "(?i)^" + NSRegularExpression.escapedPattern(for: title) + #" \(([0-9]{4})\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let range = Range(match.range(at: 1), in: name) else { return false }
        return Int(name[range]) != year
    }
    private static func hasAnnotation(_ name: String, expected: String) -> Bool {
        let pattern = "(?i)^" + NSRegularExpression.escapedPattern(for: expected) + #" [\[{].+[\]}]$"#
        return name.range(of: pattern, options: .regularExpression) != nil
    }
    private static func folderMatches(_ name: String, expected: String, metadata: MetadataSelection,
                                       allowTitleOnly: String? = nil) -> Bool {
        if equivalent(name, expected) || allowTitleOnly.map({ equivalent(name, $0) }) == true { return true }
        guard case .catalog(let identity, _) = metadata.provenance,
              (metadata.kind == .movie && identity.kind == .movie) ||
                (metadata.kind == .episode && [.episode, .series].contains(identity.kind)),
              [.tmdb, .tvdb].contains(identity.provider) else { return false }
        let record = metadata.kind == .episode ? (identity.seriesID ?? identity.recordID) : identity.recordID
        guard !record.isEmpty, record.allSatisfy(\.isNumber) else { return false }
        let provider = identity.provider == .tmdb ? "tmdb" : "tvdb"
        let prefix = NSRegularExpression.escapedPattern(for: expected)
        let identifier = NSRegularExpression.escapedPattern(for: record)
        let pattern = "(?i)^" + prefix + " (?:\\{" + provider + "(?:id)?-" + identifier + "\\}|\\[" + provider + "(?:id)?-" + identifier + "\\])$"
        return name.range(of: pattern, options: .regularExpression) != nil
    }
}
