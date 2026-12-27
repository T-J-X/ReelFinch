import Foundation

/// A file's immutable identity and content-stability evidence, preserving timestamp precision.
public struct FileIdentity: Sendable, Codable, Hashable {
    public let volumeUUID: String
    public let device: UInt64
    public let inode: UInt64
    public let birthSeconds: Int64
    public let birthNanoseconds: Int64
    public let modificationSeconds: Int64
    public let modificationNanoseconds: Int64
    public let size: UInt64
    public let linkCount: UInt64

    public init(volumeUUID: String, device: UInt64, inode: UInt64, birthSeconds: Int64,
                birthNanoseconds: Int64, modificationSeconds: Int64,
                modificationNanoseconds: Int64, size: UInt64, linkCount: UInt64) {
        self.volumeUUID = volumeUUID; self.device = device; self.inode = inode
        self.birthSeconds = birthSeconds; self.birthNanoseconds = birthNanoseconds
        self.modificationSeconds = modificationSeconds; self.modificationNanoseconds = modificationNanoseconds
        self.size = size; self.linkCount = linkCount
    }

    /// Recognizes a persisted object after a verified remount when requested.
    public func matchesObject(_ other: Self, allowDeviceChange: Bool = false) -> Bool {
        !volumeUUID.isEmpty && volumeUUID == other.volumeUUID && inode == other.inode &&
        birthSeconds == other.birthSeconds && birthNanoseconds == other.birthNanoseconds &&
        (allowDeviceChange || device == other.device)
    }

    /// Additionally verifies content-relevant size, modification time and link count.
    public func matchesContent(_ other: Self, allowDeviceChange: Bool = false) -> Bool {
        matchesObject(other, allowDeviceChange: allowDeviceChange) && size == other.size &&
        modificationSeconds == other.modificationSeconds && modificationNanoseconds == other.modificationNanoseconds &&
        linkCount == other.linkCount
    }
}

/// Supported scan classifications; classification is not validation of file payloads.
public enum FileKind: String, Sendable, Codable, CaseIterable { case video, audio, sidecar }

/// A regular file under one granted root. Original component spelling is retained verbatim.
public struct FileSnapshot: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public let rootID: UUID
    public let relativeComponents: [String]
    public let identity: FileIdentity
    public let parentIdentity: FileIdentity
    public let kind: FileKind

    public init(id: UUID = UUID(), rootID: UUID, relativeComponents: [String], identity: FileIdentity,
                parentIdentity: FileIdentity, kind: FileKind = .video) {
        self.id = id; self.rootID = rootID; self.relativeComponents = relativeComponents
        self.identity = identity; self.parentIdentity = parentIdentity; self.kind = kind
    }

    public var leafName: String { relativeComponents.last ?? "" }
    public var parentComponents: [String] { Array(relativeComponents.dropLast()) }
    public var relativePath: String { relativeComponents.joined(separator: "/") }
    public var pathExtension: String { (leafName as NSString).pathExtension }
    public var basename: String { (leafName as NSString).deletingPathExtension }
}

/// The media distinction is retained in catalog identities because IDs may overlap.
public enum MediaKind: String, Sendable, Codable, CaseIterable { case movie, episode, series, music, unknown }

/// Selectable metadata services; neither is an automatic fallback for the other.
public enum ProviderID: String, Sendable, Codable, CaseIterable, Identifiable {
    case tmdb, tvdb, musicBrainz, iTunes, jikan
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .tmdb: "TMDb"
        case .tvdb: "TheTVDB"
        case .musicBrainz: "MusicBrainz"
        case .iTunes: "iTunes"
        case .jikan: "Jikan (MyAnimeList)"
        }
    }
}

/// Semantic ordering, only offered when an adapter can retrieve its precise mapping.
public enum EpisodeOrder: String, Sendable, Codable, CaseIterable { case aired, dvd, absolute }

/// A provider-scoped record set with explicit series and episode ordering provenance.
public struct CatalogIdentity: Sendable, Codable, Hashable {
    public let provider: ProviderID
    public let kind: MediaKind
    public let recordID: String
    public let seriesID: String?
    public let episodeIDs: [String]
    public let order: EpisodeOrder?
    public let orderRawValue: String?
    public let releaseID: String?
    public let trackID: String?
    public init(provider: ProviderID, kind: MediaKind, recordID: String, seriesID: String? = nil,
                episodeIDs: [String] = [], order: EpisodeOrder? = nil, orderRawValue: String? = nil,
                releaseID: String? = nil, trackID: String? = nil) {
        self.provider = provider; self.kind = kind; self.recordID = recordID; self.seriesID = seriesID
        self.episodeIDs = episodeIDs; self.order = order; self.orderRawValue = orderRawValue
        self.releaseID = releaseID; self.trackID = trackID
    }
}

/// Optional track and release facts; absent catalog facts are never invented from numbering.
public struct MusicMetadata: Sendable, Codable, Hashable {
    public let artist: String?
    public let album: String?
    public let albumArtist: String?
    public let trackNumber: Int?
    public let discNumber: Int?
    public let discCount: Int?
    public let releaseID: String?
    public let storefront: String?
    public init(artist: String? = nil, album: String? = nil, albumArtist: String? = nil,
                trackNumber: Int? = nil, discNumber: Int? = nil, discCount: Int? = nil,
                releaseID: String? = nil, storefront: String? = nil) {
        self.artist = artist; self.album = album; self.albumArtist = albumArtist
        self.trackNumber = trackNumber; self.discNumber = discNumber; self.discCount = discCount
        self.releaseID = releaseID
        self.storefront = storefront
    }
}

/// Original MyAnimeList entry numbering, kept separately from an explicitly reviewed season mapping.
public struct AnimeMetadata: Sendable, Codable, Hashable {
    public let sourceEpisodeNumbers: [Int]
    public let seasonMappingConfirmed: Bool
    public let episodeFacts: [AnimeEpisodeFacts]?
    public init(sourceEpisodeNumbers: [Int], seasonMappingConfirmed: Bool, episodeFacts: [AnimeEpisodeFacts]? = nil) {
        self.sourceEpisodeNumbers = sourceEpisodeNumbers; self.seasonMappingConfirmed = seasonMappingConfirmed
        self.episodeFacts = episodeFacts
    }
}

/// Optional catalog flags for one episode; unknown flags remain absent.
public struct AnimeEpisodeFacts: Sendable, Codable, Hashable {
    public let number: Int
    public let isFiller: Bool?
    public let isRecap: Bool?
    public init(number: Int, isFiller: Bool? = nil, isRecap: Bool? = nil) {
        self.number = number; self.isFiller = isFiller; self.isRecap = isRecap
    }
}

/// Candidate metadata remains a suggestion until the user selects it.
public struct MetadataCandidate: Sendable, Codable, Hashable, Identifiable {
    // Preserve the existing wire format. Decoding cannot introduce an
    // arbitrary network resource into an offline session.
    private enum CodingKeys: String, CodingKey {
        case identity, title, originalTitle, year, overview, language, retrievedAt, actualTitleLanguage, catalogURL, music
    }
    public private(set) var poster: CatalogPoster?
    /// Keep the query and the exact response that mapped it together only
    /// for this live candidate. Neither enters metadata, plans or history.
    package struct IMDbLookup: Sendable, Hashable {
        package let id: String
        package let responseID: UUID
        package init(id: String, responseID: UUID) {
            self.id = id
            self.responseID = responseID
        }
    }
    package var imdbLookup: IMDbLookup?
    public let identity: CatalogIdentity
    public let title: String
    public let originalTitle: String?
    public let year: Int?
    public let overview: String?
    public let language: String
    public let retrievedAt: Date
    public let actualTitleLanguage: String?
    public let catalogURL: URL?
    public let music: MusicMetadata?
    public var id: CatalogIdentity { identity }
    public init(identity: CatalogIdentity, title: String, originalTitle: String? = nil, year: Int? = nil,
                overview: String? = nil, language: String = "en", retrievedAt: Date = Date(),
                actualTitleLanguage: String? = nil, catalogURL: URL? = nil, music: MusicMetadata? = nil,
                poster: CatalogPoster? = nil) {
        self.identity = identity; self.title = title; self.originalTitle = originalTitle; self.year = year
        self.overview = overview; self.language = language; self.retrievedAt = retrievedAt
        self.actualTitleLanguage = actualTitleLanguage; self.catalogURL = catalogURL
        self.music = music
        self.poster = poster?.belongs(to: identity) == true ? poster : nil
    }
}

/// A resolved episode in the selection's single, explicit numbering order.
public struct EpisodeMetadata: Sendable, Codable, Hashable {
    public let number: Int
    public let title: String?
    public let id: String?
    public let actualTitleLanguage: String?
    public init(number: Int, title: String? = nil, id: String? = nil, actualTitleLanguage: String? = nil) {
        self.number = number; self.title = title; self.id = id; self.actualTitleLanguage = actualTitleLanguage
    }
}

/// Catalog and manual selections retain distinct sources without invented catalog IDs.
public enum MetadataProvenance: Sendable, Codable, Hashable {
    case manual(selectionID: UUID, revision: Int)
    case catalog(identity: CatalogIdentity, retrievedAt: Date)
    public var displayName: String {
        switch self { case .manual: "Manual"; case .catalog(let identity, _): identity.provider.displayName }
    }
}

/// Immutable user-reviewed metadata. Any later edits produce a new selection and plan.
public struct MetadataSelection: Sendable, Codable, Hashable {
    public let kind: MediaKind
    public let title: String
    public let year: Int?
    public let season: Int?
    public let episodes: [EpisodeMetadata]
    public let edition: String?
    public let part: Int?
    public let language: String
    public let order: EpisodeOrder
    public let provenance: MetadataProvenance
    public let confirmed: Bool
    public let overrides: [String: String]
    public let actualTitleLanguage: String?
    public let catalogURL: URL?
    public let music: MusicMetadata?
    public let anime: AnimeMetadata?
    public init(kind: MediaKind, title: String, year: Int? = nil, season: Int? = nil,
                episodes: [EpisodeMetadata] = [], edition: String? = nil, part: Int? = nil,
                language: String = "en", order: EpisodeOrder = .aired,
                provenance: MetadataProvenance = .manual(selectionID: UUID(), revision: 1),
                confirmed: Bool = true, overrides: [String: String] = [:],
                actualTitleLanguage: String? = nil, catalogURL: URL? = nil, music: MusicMetadata? = nil,
                anime: AnimeMetadata? = nil) {
        self.kind = kind; self.title = title; self.year = year; self.season = season; self.episodes = episodes
        self.edition = edition; self.part = part; self.language = language; self.order = order
        self.provenance = provenance; self.confirmed = confirmed; self.overrides = overrides
        self.actualTitleLanguage = actualTitleLanguage; self.catalogURL = catalogURL
        self.music = music
        self.anime = anime
    }
    /// Validates explicit season mapping without relabeling the catalog's original absolute order.
    public var hasConfirmedAnimeSeasonMapping: Bool {
        guard confirmed, kind == .episode, order == .absolute, let anime, anime.seasonMappingConfirmed,
              case .catalog(let identity, _) = provenance, identity.provider == .jikan, identity.kind == .episode,
              identity.order == .absolute, identity.orderRawValue == "myanimelist-entry",
              anime.sourceEpisodeNumbers.count == episodes.count, (1...100).contains(anime.sourceEpisodeNumbers.count),
              anime.sourceEpisodeNumbers.allSatisfy({ (1...99999).contains($0) }),
              Set(anime.sourceEpisodeNumbers).count == anime.sourceEpisodeNumbers.count,
              episodes.compactMap(\.id) == identity.episodeIDs, identity.episodeIDs.count == episodes.count,
              Set(identity.episodeIDs).count == episodes.count,
              let season, (0...999).contains(season) else { return false }
        let numbers = episodes.map(\.number)
        return !numbers.isEmpty && numbers.allSatisfy { (1...9999).contains($0) } &&
            numbers == numbers.sorted() && Set(numbers).count == numbers.count
    }
}

/// Pure filename evidence; none of these inferred values establishes a catalog identity.
public struct ParsedMediaName: Sendable, Codable, Hashable {
    public let title: String
    public let year: Int?
    public let kind: MediaKind
    public let season: Int?
    public let episodes: [Int]
    public let edition: String?
    public let part: Int?
    public let warnings: [String]
    public let music: MusicMetadata?
    /// An unverified title for one explicitly numbered motorsport session.
    public let episodeTitleHint: String?
    /// A pre-year Part marker may belong to the title. Only a matching catalog title settles it.
    public let possibleSequelTitle: String?
    public init(title: String, year: Int? = nil, kind: MediaKind = .unknown, season: Int? = nil,
                episodes: [Int] = [], edition: String? = nil, part: Int? = nil, warnings: [String] = [],
                music: MusicMetadata? = nil, episodeTitleHint: String? = nil, possibleSequelTitle: String? = nil) {
        self.title = title; self.year = year; self.kind = kind; self.season = season; self.episodes = episodes
        self.edition = edition; self.part = part; self.warnings = warnings
        self.music = music; self.episodeTitleHint = episodeTitleHint
        self.possibleSequelTitle = possibleSequelTitle
    }
}

/// A constrained basename template; the source extension is appended by the naming engine.
public struct NamingTemplate: Sendable, Codable, Hashable {
    public let source: String
    public init(source: String) { self.source = source }
    public static let movie = Self(source: "{title} ({year}){edition}{part}")
    public static let episode = Self(source: "{series} - S{season:02}E{episode:02} - {episodeTitle}")
    public static let episodeWithoutTitle = Self(source: "{series} - S{season:02}E{episode:02}")
    public static let music = Self(source: "{artist} - {title}")
    public static let musicTrack = Self(source: "{discPrefix}{track:02} - {title}")
}

/// Versioned, locale-independent naming rules frozen in each plan.
public struct NamingPolicy: Sendable, Codable, Hashable {
    public let version: Int
    public let movieTemplate: NamingTemplate
    public let episodeTemplate: NamingTemplate
    public let maximumNameBytes: Int
    // Optional additions encode only when present, preserving pre-music journal digests.
    public let musicTemplate: NamingTemplate?
    public let preset: NamingPreset?
    public init(version: Int = 1, movieTemplate: NamingTemplate = .movie,
                episodeTemplate: NamingTemplate = .episode, maximumNameBytes: Int = 255,
                musicTemplate: NamingTemplate? = nil, preset: NamingPreset? = nil) {
        self.version = version; self.movieTemplate = movieTemplate; self.episodeTemplate = episodeTemplate
        self.maximumNameBytes = maximumNameBytes
        self.musicTemplate = musicTemplate; self.preset = preset
    }
}

/// An exact, visible association between one video and recognized sidecars.
public struct MediaGroup: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public let primaryID: UUID
    public let sidecars: [SidecarAssociation]
    public init(id: UUID, primaryID: UUID, sidecars: [SidecarAssociation] = []) {
        self.id = id; self.primaryID = primaryID; self.sidecars = sidecars
    }
}

/// A recognized suffix, such as `.en.forced`, preserved exactly on renaming.
public struct SidecarAssociation: Sendable, Codable, Hashable {
    public let fileID: UUID
    public let suffix: String
    public init(fileID: UUID, suffix: String) { self.fileID = fileID; self.suffix = suffix }
}

/// An actionable blocking issue. A blocked selected row is never silently discarded.
public struct PlanIssue: Sendable, Codable, Hashable, Identifiable {
    public let code: String
    public let message: String
    public let fileID: UUID?
    public var id: String { "\(fileID?.uuidString ?? "plan"):\(code):\(message)" }
    public init(code: String, message: String, fileID: UUID? = nil) {
        self.code = code; self.message = message; self.fileID = fileID
    }
}

/// A separately granted root whose identity is frozen with a reviewed plan.
public struct RenameRoot: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public let identity: FileIdentity
    public init(id: UUID, identity: FileIdentity) { self.id = id; self.identity = identity }
}

/// A destination beneath a declared root; an absent identity requires a matching planned directory.
public struct RenameDestination: Sendable, Codable, Hashable {
    public let rootID: UUID
    public let parentComponents: [String]
    public let parentIdentity: FileIdentity?
    public init(rootID: UUID, parentComponents: [String], parentIdentity: FileIdentity?) {
        self.rootID = rootID; self.parentComponents = parentComponents; self.parentIdentity = parentIdentity
    }
}

/// One approved missing directory, anchored to an existing identity-verified ancestor.
public struct PlannedDirectory: Sendable, Codable, Hashable, Identifiable {
    public let rootID: UUID
    public let components: [String]
    public let ancestorComponents: [String]
    public let ancestorIdentity: FileIdentity
    public var id: String { rootID.uuidString + "/" + components.joined(separator: "/") }
    public var missingComponents: [String] { Array(components.dropFirst(ancestorComponents.count)) }
    public init(rootID: UUID, components: [String], ancestorComponents: [String], ancestorIdentity: FileIdentity) {
        self.rootID = rootID; self.components = components
        self.ancestorComponents = ancestorComponents; self.ancestorIdentity = ancestorIdentity
    }
}

/// An immediate destination-directory entry, including unsupported files and directories.
public struct DestinationOccupant: Sendable, Hashable {
    public let destination: RenameDestination
    public let leafName: String
    /// Known directories still occupy their filenames, even when they have a video extension.
    public let isDirectory: Bool
    public init(destination: RenameDestination, leafName: String, isDirectory: Bool = false) {
        self.destination = destination; self.leafName = leafName; self.isDirectory = isDirectory
    }
}

/// A single exact rename or same-volume transfer, preserving source and destination evidence.
public struct RenameEntry: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public let source: FileSnapshot
    public let destinationLeaf: String
    public let groupID: UUID
    public let metadata: MetadataSelection?
    /// Absent in historical plans; nil retains the original same-parent behavior and encoding.
    public let destination: RenameDestination?
    public init(id: UUID = UUID(), source: FileSnapshot, destinationLeaf: String,
                groupID: UUID, metadata: MetadataSelection? = nil, destination: RenameDestination? = nil) {
        self.id = id; self.source = source; self.destinationLeaf = destinationLeaf
        self.groupID = groupID; self.metadata = metadata; self.destination = destination
    }
    public var destinationRootID: UUID { destination?.rootID ?? source.rootID }
    public var destinationParentComponents: [String] { destination?.parentComponents ?? source.parentComponents }
    public var destinationParentIdentity: FileIdentity? {
        if let destination { return destination.parentIdentity }
        return source.parentIdentity
    }
    public var destinationRelativeComponents: [String] { destinationParentComponents + [destinationLeaf] }
    public var destinationRelativePath: String { destinationRelativeComponents.joined(separator: "/") }
    /// Byte spelling distinguishes an intentional Unicode-normalization rename from a no-op.
    public var isUnchanged: Bool {
        let sameParent: Bool
        if let destination { sameParent = destination.parentIdentity.map { source.parentIdentity.matchesObject($0) } ?? false }
        else { sameParent = true }
        return sameParent && source.leafName.utf8.elementsEqual(destinationLeaf.utf8)
    }
}

/// The precise reviewed operation. Digest covers all meaningful immutable inputs.
public struct RenamePlan: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public let rootID: UUID
    public let rootIdentity: FileIdentity?
    /// Additional grant roots used by entry sources or destinations; nil preserves old digests.
    public let additionalRoots: [RenameRoot]?
    /// Missing directory creations explicitly included in the frozen review; nil preserves old digests.
    public let plannedDirectories: [PlannedDirectory]?
    public let generation: UUID
    public let entries: [RenameEntry]
    public let issues: [PlanIssue]
    public let policy: NamingPolicy
    public let createdAt: Date
    public let digest: String
    public init(id: UUID = UUID(), rootID: UUID, rootIdentity: FileIdentity? = nil, generation: UUID, entries: [RenameEntry],
                issues: [PlanIssue] = [], policy: NamingPolicy = NamingPolicy(), createdAt: Date = Date(),
                additionalRoots: [RenameRoot]? = nil, plannedDirectories: [PlannedDirectory]? = nil) {
        self.id = id; self.rootID = rootID; self.rootIdentity = rootIdentity; self.generation = generation; self.entries = entries
        self.issues = issues; self.policy = policy; self.createdAt = createdAt
        self.additionalRoots = additionalRoots.flatMap { roots in
            roots.isEmpty ? nil : roots.sorted { $0.id.uuidString < $1.id.uuidString }
        }
        self.plannedDirectories = plannedDirectories.flatMap { directories in
            directories.isEmpty ? nil : directories.sorted {
                if $0.components.count != $1.components.count { return $0.components.count < $1.components.count }
                return $0.id < $1.id
            }
        }
        self.digest = Self.makeDigest(id: id, rootID: rootID, rootIdentity: rootIdentity, generation: generation,
                                     entries: entries, issues: issues, policy: policy, createdAt: createdAt,
                                     additionalRoots: self.additionalRoots, plannedDirectories: self.plannedDirectories) ?? ""
    }
    /// Resolves one frozen root identity; duplicate declarations fail closed.
    public func identityForRoot(_ id: UUID) -> FileIdentity? {
        let additional = (additionalRoots ?? []).filter { $0.id == id }
        if id == rootID { return additional.isEmpty ? rootIdentity : nil }
        return additional.count == 1 ? additional.first?.identity : nil
    }
    public var canApply: Bool { issues.isEmpty && entries.contains { !$0.isUnchanged } && validateDigest() }
    public var changedEntries: [RenameEntry] { entries.filter { !$0.isUnchanged } }
    public func validateDigest() -> Bool {
        guard !digest.isEmpty else { return false }
        return digest == Self.makeDigest(id: id, rootID: rootID, rootIdentity: rootIdentity, generation: generation,
                                         entries: entries, issues: issues, policy: policy, createdAt: createdAt,
                                         additionalRoots: additionalRoots, plannedDirectories: plannedDirectories)
    }
    private struct Payload: Encodable {
        let schemaVersion = 1
        let id: UUID; let rootID: UUID; let rootIdentity: FileIdentity?; let generation: UUID; let entries: [RenameEntry]
        let issues: [PlanIssue]; let policy: NamingPolicy; let createdAt: Date
        let additionalRoots: [RenameRoot]?
        let plannedDirectories: [PlannedDirectory]?
    }
    private static func makeDigest(id: UUID, rootID: UUID, rootIdentity: FileIdentity?, generation: UUID, entries: [RenameEntry],
                                   issues: [PlanIssue], policy: NamingPolicy, createdAt: Date,
                                   additionalRoots: [RenameRoot]?, plannedDirectories: [PlannedDirectory]?) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(Payload(id: id, rootID: rootID, rootIdentity: rootIdentity, generation: generation,
            entries: entries, issues: issues, policy: policy, createdAt: createdAt,
            additionalRoots: additionalRoots, plannedDirectories: plannedDirectories)) else { return nil }
        guard let digest = evidenceDigest(data) else { return nil }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
