import Foundation

/// An existing directory and its immediate names, captured by read-only filesystem discovery.
public struct LibraryDirectorySnapshot: Sendable {
    public let destination: RenameDestination
    public let occupantNames: [String]
    /// Exact UTF-8 names of immediate directories, or nil for a names-only inventory.
    public let directoryNames: Set<Data>?
    public init(destination: RenameDestination, occupantNames: [String], directoryNames: Set<Data>? = nil) {
        self.destination = destination; self.occupantNames = occupantNames
        self.directoryNames = directoryNames
    }
}

/// Requested hierarchy paths only. Filesystem resolution must supply identities and creation plans.
public struct LibraryOrganizationPlan: Sendable {
    public let requestedPaths: [UUID: [String]]
    public let issues: [PlanIssue]
}

/// Builds server-library paths exclusively from confirmed metadata, without accessing or creating directories.
public enum LibraryOrganization {
    private struct TitleFolder: Hashable {
        let provider: ProviderID
        let kind: MediaKind
        let components: [String]
    }

    /// Root path names recognize the chosen context; they never authorize traversal above the granted root.
    /// A workspace may also display excluded rows. Only included rows participate in shared identity checks.
    public static func plan(files: [FileSnapshot], selections: [UUID: MetadataSelection], selectedIDs: Set<UUID>,
                            preset: NamingPreset, root: RenameRoot, rootPathComponents: [String],
                            directories: [LibraryDirectorySnapshot],
                            categoryDirectories: [MediaKind: RenameDestination] = [:],
                            includedIDsForReview: Set<UUID>? = nil) -> LibraryOrganizationPlan {
        var paths: [UUID: [String]] = [:]
        var issues: [PlanIssue] = []
        var records: [TitleFolder: [String: [UUID]]] = [:]
        var contents: [[String]: DirectoryNames] = [:]
        for directory in directories where directory.destination.rootID == root.id {
            let path = directory.destination.parentComponents
            if contents[path] == nil { contents[path] = DirectoryNames(directory) }
        }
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
                let path = try requestedPath(metadata: metadata, root: root,
                    rootPathComponents: rootPathComponents, contents: contents,
                    explicitCategory: categoryDirectories[metadata.kind])
                paths[file.id] = path
                if includedIDsForReview?.contains(file.id) != false, let record = catalogRecord(for: metadata) {
                    // Compare the resolved show folder across seasons. A selected title or season
                    // root can leave no relative title components, which is still one folder.
                    let titlePath = path.dropLast(metadata.kind == .episode ? 1 : 0)
                    let folder = TitleFolder(provider: record.provider, kind: metadata.kind,
                        components: titlePath.map(lookupKey))
                    records[folder, default: [:]][record.id, default: []].append(file.id)
                }
            } catch let error as OrganizationError {
                issues.append(PlanIssue(code: "libraryOrganization", message: error.message, fileID: file.id))
            } catch {
                issues.append(PlanIssue(code: "libraryOrganization", message: error.localizedDescription, fileID: file.id))
            }
        }
        for identities in records.values where identities.count > 1 {
            for id in identities.values.joined() {
                paths.removeValue(forKey: id)
                issues.append(PlanIssue(code: "libraryOrganization", message:
                    "Different records from the same catalog would share a title folder. Check the matches or choose separate folders.",
                    fileID: id))
            }
        }
        return LibraryOrganizationPlan(requestedPaths: paths, issues: issues.sorted { $0.id < $1.id })
    }

    private struct OrganizationError: Error { let message: String; init(_ message: String) { self.message = message } }

    /// Local to one synchronous plan. Index only the lookups used at each parent, leaving
    /// unrelated directories and leaf inventories untouched. Keep every original spelling.
    private final class DirectoryNames {
        private let snapshot: LibraryDirectorySnapshot
        init(_ snapshot: LibraryDirectorySnapshot) { self.snapshot = snapshot }

        private lazy var names: [String] = {
            guard let directories = snapshot.directoryNames else { return snapshot.occupantNames }
            return snapshot.occupantNames.filter { directories.contains(Data($0.utf8)) }
        }()

        lazy var categories = grouped(by: LibraryOrganization.categoryKind)
        lazy var seasons = grouped(by: LibraryOrganization.seasonNumber)
        lazy var normalized = Dictionary(grouping: names, by: LibraryOrganization.lookupKey)

        private func grouped<Key: Hashable>(by key: (String) -> Key?) -> [Key: [String]] {
            var result: [Key: [String]] = [:]
            for name in names {
                if let value = key(name) { result[value, default: []].append(name) }
            }
            return result
        }

        /// Index the catalog label as well as the title. Unknown labels still prevent
        /// creating a second folder for the same title and year.
        lazy var annotations: [String: [String: [String]]] = {
            var result: [String: [String: [String]]] = [:]
            for name in names {
                // Every requested video title ends in its year. A title may itself
                // contain brackets. Stacked labels can have different delimiters,
                // so the last character cannot identify the first annotation.
                for range in name.ranges(of: ") ") {
                    let suffix = name[range.upperBound...]
                    guard let first = suffix.first, "{[(".contains(first) else { continue }
                    // A names-only inventory can include loose tagged videos and subtitles.
                    // A missing closer alone must still count as conflicting folder evidence.
                    if snapshot.directoryNames == nil, suffix.contains("."),
                       let last = suffix.last, !"}])".contains(last) { continue }
                    let title = String(name[...range.lowerBound]).precomposedStringWithCanonicalMapping
                    guard let label = LibraryOrganization.annotation(name, expected: title) else { continue }
                    result[LibraryOrganization.lookupKey(title), default: [:]][label, default: []].append(name)
                }
            }
            return result
        }()
    }

    private static func requestedPath(metadata: MetadataSelection, root: RenameRoot,
                                       rootPathComponents: [String], contents: [[String]: DirectoryNames],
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
        let parentCategory = context.dropLast().last.flatMap(categoryKind)
        let selectedName = context.last ?? ""
        let selectedCategory = categoryKind(selectedName)
        // A custom folder beneath Movies or TV need not be a title. Require title/year
        // or existing season evidence before treating it as a specific video library item.
        let isTitleFolder = (parentCategory == .movie || parentCategory == .episode) &&
            (selectedName.range(of: #"^.+ \([0-9]{4}\)(?: .+)?$"#, options: .regularExpression) != nil ||
             (parentCategory == .episode && contents[initial]?.seasons.isEmpty == false))
        let isTVSeason = seasonNumber(selectedName) != nil && context.dropLast(2).last.flatMap(categoryKind) == .episode
        let musicItem = !isTVSeason && (parentCategory == .music || context.dropLast(2).last.flatMap(categoryKind) == .music)
        if musicItem && metadata.kind != .music {
            throw OrganizationError("The selected artist or album is inside a music library. Choose a video library or shared root.")
        }
        if (isTitleFolder && parentCategory != metadata.kind) || (isTVSeason && metadata.kind != .episode) {
            throw OrganizationError("The selected title belongs to a different media library. Choose the matching library or a shared root.")
        }
        // A library name alone cannot stand in for a namesake show or artist.
        // Its parent or an existing season directory can prove the more specific context.
        let seriesItem = selectedCategory != nil && metadata.kind == .episode && equivalent(selectedName, title) &&
            (parentCategory == .episode || contents[initial]?.seasons.isEmpty == false)
        if selectedCategory == nil || musicItem || seriesItem,
           let suffix = try remainingHierarchy(hierarchy, metadata: metadata, title: title, context: context) {
            return try reuseExistingNames(from: initial, appending: suffix, metadata: metadata, hierarchy: hierarchy, contents: contents)
        }
        if musicItem {
            throw OrganizationError("The selected music folder does not match this album artist and release. Choose the correct folder or the music library.")
        }
        if isTitleFolder || seasonNumber(selectedName) != nil {
            throw OrganizationError("The selected title or season folder does not match this file. Choose the matching folder or a shared library root.")
        }
        var requested = hierarchy
        if let kind = selectedCategory {
            guard kind == metadata.kind else {
                throw OrganizationError("The selected destination is a different media library. Choose its parent or the correct library folder.")
            }
        } else if explicitCategory == nil {
            let matches = contents[[]]?.categories[metadata.kind] ?? []
            guard matches.count <= 1 else {
                throw OrganizationError("Several existing category folders match this media type. Select the intended category explicitly.")
            }
            requested.insert(matches.first ?? categoryName(metadata.kind), at: 0)
        }
        return try reuseExistingNames(from: initial, appending: requested, metadata: metadata, hierarchy: hierarchy, contents: contents)
    }

    private static func remainingHierarchy(_ hierarchy: [String], metadata: MetadataSelection, title: String,
                                            context: [String]) throws -> [String]? {
        guard let last = context.last else { return nil }
        if metadata.kind == .movie {
            if folderMatches(last, expected: hierarchy[0], metadata: metadata) { return [] }
            if annotation(last, expected: hierarchy[0]) != nil {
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
            if annotation(last, expected: hierarchy[0]) != nil {
                throw OrganizationError("The selected series folder has a provider identifier that does not match the confirmed catalog identity.")
            }
            if hasOtherYear(last, title: title, year: metadata.year) {
                throw OrganizationError("The selected series folder names a different premiere year. Choose the matching series or its library root.")
            }
        } else if metadata.kind == .music {
            // In Music/Music the parent is the category. In Music/Music/Record it is the artist.
            let parent = context.dropLast().last
            let albumLevel = context.dropLast(2).last.flatMap(categoryKind) == .music
            let parentIsArtist = (albumLevel || parent.flatMap(categoryKind) != .music) &&
                parent.map { equivalent($0, hierarchy[0]) } == true
            let isAlbum = equivalent(last, hierarchy[1])
            if isAlbum && parentIsArtist { return [] }
            if parentIsArtist {
                throw OrganizationError("The selected album folder does not match this release. Choose the matching album or artist folder.")
            }
            // Music/Artist still needs the self-titled album level. A matching album
            // name in Music/Other Artist/Artist cannot authorize a different artist.
            if equivalent(last, hierarchy[0]) && !albumLevel { return [hierarchy[1]] }
            if isAlbum && context.count >= 2 {
                throw OrganizationError("The selected album folder is under a different album artist. Choose the matching artist or music library root.")
            }
        }
        return nil
    }

    private static func reuseExistingNames(from selected: [String], appending requested: [String],
                                            metadata: MetadataSelection, hierarchy: [String],
                                            contents: [[String]: DirectoryNames]) throws -> [String] {
        // The chooser has already bound this exact category. Resolve only its descendants.
        var result = selected
        for component in requested {
            guard let names = contents[result] else { result.append(component); continue }
            var matches: [String]
            if metadata.kind == .episode, component == hierarchy.last, let season = metadata.season {
                matches = names.seasons[season] ?? []
            } else {
                let key = lookupKey(component)
                // Folding narrows candidates. Verify the original spelling and stop at ambiguity.
                let candidates = names.normalized[key] ?? []
                matches = Array(candidates.lazy.filter { equivalent($0, component) }.prefix(2))
                if metadata.kind != .music, component == hierarchy[0], let annotations = names.annotations[key] {
                    for label in catalogLabels(for: metadata) {
                        let tagged = annotations[label] ?? []
                        matches.append(contentsOf: tagged.lazy.filter { annotation($0, expected: component) == label }.prefix(2))
                    }
                    if matches.isEmpty {
                        throw OrganizationError("An existing title-and-year folder has a different catalog identifier. Confirm the intended identity before creating another folder.")
                    }
                }
            }
            guard matches.count <= 1 else {
                throw OrganizationError("Several existing folders match this destination. Select the exact intended folder before continuing.")
            }
            result.append(matches.first ?? component)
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
    private static func lookupKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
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
        let name = name.precomposedStringWithCanonicalMapping
        let pattern = "(?i)^" + NSRegularExpression.escapedPattern(for: title) + #" \(([0-9]{4})\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let range = Range(match.range(at: 1), in: name) else { return false }
        return Int(name[range]) != year
    }
    private static func annotation(_ name: String, expected: String) -> String? {
        let normalized = name.precomposedStringWithCanonicalMapping
        guard let prefix = normalized.range(of: expected + " ", options: [.anchored, .caseInsensitive],
                                            locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        let suffix = normalized[prefix.upperBound...]
        guard suffix.count > 2 else { return nil }
        let label = suffix.dropFirst().dropLast().lowercased()
        switch (suffix.first, suffix.last) {
        case ("{", "}"), ("[", "]"): return label
        default:
            guard suffix.range(of: #"(?i)^[{(\[](?:tmdb|tvdb|imdb)(?:id)?-"#, options: .regularExpression) != nil else { return nil }
            // Index malformed or stacked annotations as conflicts. Only a single
            // complete label can equal a confirmed record key.
            return suffix.first == "(" && suffix.last == ")" ? label : String(suffix)
        }
    }
    private static func folderMatches(_ name: String, expected: String, metadata: MetadataSelection,
                                       allowTitleOnly: String? = nil) -> Bool {
        if equivalent(name, expected) || allowTitleOnly.map({ equivalent(name, $0) }) == true { return true }
        guard let label = annotation(name, expected: expected) else { return false }
        return catalogLabels(for: metadata).contains(label)
    }
    private static func catalogLabels(for metadata: MetadataSelection) -> [String] {
        guard let record = catalogRecord(for: metadata) else { return [] }
        let provider = record.provider.rawValue
        return ["\(provider)-\(record.id)", "\(provider)id-\(record.id)"]
    }
    private static func catalogRecord(for metadata: MetadataSelection) -> (provider: ProviderID, id: String)? {
        guard case .catalog(let identity, _) = metadata.provenance,
              [.tmdb, .tvdb].contains(identity.provider) else { return nil }
        let record: String
        switch (metadata.kind, identity.kind) {
        case (.movie, .movie) where identity.seriesID == nil:
            record = identity.recordID
        case (.episode, .series) where identity.seriesID == nil || identity.seriesID == identity.recordID:
            record = identity.recordID
        case (.episode, .episode):
            guard let seriesID = identity.seriesID else { return nil }
            record = seriesID
        default: return nil
        }
        guard record.utf8.count <= 19, let number = Int(record), number > 0, String(number) == record else { return nil }
        return (identity.provider, record)
    }
}
