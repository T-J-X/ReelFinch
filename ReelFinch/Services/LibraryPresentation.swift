import Foundation
import ReelFinchDomain
import ReelFinchFileSystem

enum AppModelError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

enum LibraryFilter: String, CaseIterable, Identifiable, Sendable {
    case all, needsReview, ready, conflicts, skipped
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All Files"
        case .needsReview: "Needs Review"
        case .ready: "Ready"
        case .conflicts: "Conflicts"
        case .skipped: "Skipped"
        }
    }
}

enum RowStatus: Sendable { case needsReview, ready, conflict, skipped }

struct LibraryRow: Identifiable, Sendable {
    let snapshot: FileSnapshot
    let parsed: ParsedMediaName
    let metadata: MetadataSelection?
    let proposedName: String?
    let organizedParent: [String]?
    let included: Bool
    let status: String
    let statusKind: RowStatus
    let sidecarNames: [String]
    let providerURL: URL?
    var id: UUID { snapshot.id }
    var currentName: String { snapshot.leafName }
    var relativeFolder: String { snapshot.parentComponents.joined(separator: "/") }
    var isMusic: Bool { snapshot.kind == .audio || metadata?.kind == .music }
    var kindLabel: String { snapshot.kind == .sidecar ? "Sidecar" : (isMusic ? "Music" : ((metadata?.kind ?? parsed.kind) == .episode ? "TV Episode" : "Movie")) }
    private var displayedMusic: MusicMetadata? { metadata == nil ? parsed.music : metadata?.music }
    var artist: String { displayedMusic?.artist ?? "" }
    var album: String { displayedMusic?.album ?? "" }
    var albumArtist: String { displayedMusic?.albumArtist ?? "" }
    var track: String { displayedMusic?.trackNumber.map(String.init) ?? "" }
    var disc: String { displayedMusic?.discNumber.map(String.init) ?? "" }
    var discCount: String { displayedMusic?.discCount.map(String.init) ?? "" }
    var canResetToProvider: Bool {
        guard let metadata, !metadata.overrides.isEmpty else { return false }
        if case .catalog = metadata.provenance { return true }
        return false
    }
    var title: String { metadata?.title ?? parsed.title }
    var year: Int? { metadata == nil ? parsed.year : metadata?.year }
    var edition: String {
        guard (metadata?.kind ?? parsed.kind) == .movie else { return "" }
        return (metadata == nil ? parsed.edition : metadata?.edition) ?? ""
    }
    var part: String {
        guard (metadata?.kind ?? parsed.kind) == .movie else { return "" }
        return (metadata == nil ? parsed.part : metadata?.part).map(String.init) ?? ""
    }
    var season: Int? { metadata == nil ? parsed.season : metadata?.season }
    var episodeNumbers: String { (metadata?.episodes.map(\.number) ?? parsed.episodes).map(String.init).joined(separator: ", ") }
    var episodeTitle: String {
        guard let metadata else { return parsed.episodeTitleHint ?? "" }
        return metadata.episodes.compactMap(\.title).joined(separator: " + ")
    }
    var matchLabel: String { metadata?.provenance.displayName ?? "Not reviewed" }
    var provenanceLabel: String {
        guard let metadata else { return "Filename inference only" }
        switch metadata.provenance {
        case .manual: return "Manual · user confirmed"
        case .catalog(let identity, _):
            return identity.presentationDetails(storefront: metadata.music?.storefront)
                + (metadata.overrides.isEmpty ? "" : " · edited by you")
        }
    }
    var evidence: String {
        if let metadata {
            let language = metadata.actualTitleLanguage.map { "Requested language: \(metadata.language). Title language: \($0). " } ?? ""
            return "Explicitly reviewed metadata. " + language + parsed.warnings.joined(separator: " ")
        }
        return "Title and numbering inferred from the filename. Review before renaming. " + parsed.warnings.joined(separator: " ")
    }
}

struct CandidateRow: Identifiable, Sendable {
    let id: String
    let poster: CatalogPoster?
    let identity: CatalogIdentity
    let music: MusicMetadata?
    let title: String
    let subtitle: String
    let providerLabel: String
    let catalogURL: URL?
    let overview: String?
    let identityDetails: String

    init(_ candidate: MetadataCandidate, id: String) {
        self.id = id
        poster = candidate.poster
        identity = candidate.identity
        music = candidate.music
        title = candidate.title
        providerLabel = candidate.identity.provider.displayName
        catalogURL = candidate.catalogURL
        overview = candidate.overview
        identityDetails = candidate.identity.presentationDetails(storefront: candidate.music?.storefront)
        if candidate.identity.kind == .music {
            let music = candidate.music
            let disc = music?.discNumber.map { number in
                music?.discCount.map { "Disc \(number) of \($0)" } ?? "Disc \(number)"
            }
            subtitle = [music?.artist ?? "Artist unknown", music?.album ?? "Release unknown",
                        candidate.year.map(String.init), disc,
                        music?.trackNumber.map { "Track \($0)" } ?? "Track unknown",
                        music?.storefront.map { "Storefront \($0)" }]
                .compactMap { $0 }.joined(separator: " · ")
        } else {
            let kind = candidate.identity.kind == .series || candidate.identity.kind == .episode ? "TV Series" : "Movie"
            subtitle = [kind, candidate.year.map(String.init) ?? "Year unknown"].joined(separator: " · ")
        }
    }
}

private extension CatalogIdentity {
    func presentationDetails(storefront: String?) -> String {
        let recordLabel: String
        switch kind {
        case .music: recordLabel = provider == .musicBrainz ? "recording" : "track"
        case .episode, .series: recordLabel = "series"
        default: recordLabel = "record"
        }
        var details = [provider.displayName, "\(recordLabel) \(recordID)"]
        if !episodeIDs.isEmpty { details.append("episodes \(episodeIDs.joined(separator: ", "))") }
        if let releaseID { details.append("release \(releaseID)") }
        if let trackID, trackID != recordID { details.append("release track \(trackID)") }
        if let storefront { details.append("storefront \(storefront)") }
        if provider == .jikan, orderRawValue == "myanimelist-entry" {
            details.append(String(localized: "MyAnimeList entry numbering"))
        } else if let order {
            details.append("\(order.rawValue) order")
        }
        return details.joined(separator: " · ")
    }
}

/// Display context for a frozen review blocker; never changes the plan or its digest.
struct ReviewIssueRow: Identifiable, Sendable {
    let issue: PlanIssue
    let workspaceID: UUID?
    let fileName: String?
    let currentPath: String?
    var id: String { issue.id }
    var message: String { issue.message }

    /// An invalid companion may have no rendered entry. Use the same scan
    /// associations as the workspace without changing the issue or its path.
    static func workspaceLinks(for issues: [PlanIssue], files: [FileSnapshot]) -> [UUID: UUID] {
        let ids = Set(issues.compactMap(\.fileID))
        guard !ids.isEmpty else { return [:] }
        var links: [UUID: UUID] = [:]
        var hasCompanion = false
        for file in files where ids.contains(file.id) {
            links[file.id] = file.id
            if file.kind == .sidecar { hasCompanion = true }
        }
        if hasCompanion {
            for group in SidecarAssociator.groups(in: files) {
                for item in group.sidecars where ids.contains(item.fileID) {
                    links[item.fileID] = group.primaryID
                }
            }
        }
        return links
    }

    init(_ issue: PlanIssue, file: FileSnapshot?, workspaceID: UUID?, rootURLs: [UUID: URL]) {
        self.issue = issue
        self.workspaceID = workspaceID
        fileName = file?.leafName
        if let file {
            currentPath = rootURLs[file.rootID].map { root in
                file.relativeComponents.reduce(root) { $0.appendingPathComponent($1) }.path
            } ?? file.relativePath
        } else { currentPath = nil }
    }
}

struct ReviewRow: Identifiable, Sendable {
    let id: UUID
    let metadata: MetadataSelection?
    let metadataOverrides: [ReviewedMetadataOverride]
    let originalName: String
    let proposedName: String
    let relativeFolder: String
    let currentPath: String
    let newPath: String
    let currentFolder: String
    let newFolder: String
    let changesDirectory: Bool
    let changesName: Bool
    let isSidecar: Bool
    let isMusic: Bool
    let recordedOutcome: EntryOutcome?
    let outcomeLabel: String
    let outcomeDetail: String
    let lastRecordedName: String
    let lastRecordedPath: String

    init(_ entry: RenameEntry, rootURLs: [UUID: URL] = [:], outcome: EntryResult? = nil, isResolved: Bool = false) {
        id = entry.id
        metadata = entry.metadata
        metadataOverrides = (entry.metadata?.overrides ?? [:]).sorted { $0.key < $1.key }
            .map { ReviewedMetadataOverride(field: $0.key, value: $0.value) }
        originalName = entry.source.leafName
        proposedName = entry.destinationLeaf
        relativeFolder = entry.source.parentComponents.joined(separator: "/")
        currentPath = Self.displayPath(rootID: entry.source.rootID, components: entry.source.relativeComponents, rootURLs: rootURLs)
        newPath = Self.displayPath(rootID: entry.destinationRootID, components: entry.destinationRelativeComponents, rootURLs: rootURLs)
        currentFolder = Self.displayPath(rootID: entry.source.rootID, components: entry.source.parentComponents, rootURLs: rootURLs)
        newFolder = Self.displayPath(rootID: entry.destinationRootID, components: entry.destinationParentComponents, rootURLs: rootURLs)
        if let destination = entry.destination {
            changesDirectory = destination.parentIdentity.map { !entry.source.parentIdentity.matchesObject($0) } ?? true
        } else {
            changesDirectory = false
        }
        changesName = !originalName.utf8.elementsEqual(proposedName.utf8)
        isSidecar = entry.source.kind == .sidecar
        isMusic = entry.source.kind == .audio
        recordedOutcome = outcome?.outcome
        lastRecordedName = outcome?.lastRecordedLocation?.leafName ?? outcome?.lastRecordedLeaf ?? "Not recorded"
        if let location = outcome?.lastRecordedLocation {
            lastRecordedPath = Self.displayPath(rootID: location.parent.rootID,
                components: location.parent.parentComponents + [location.leafName], rootURLs: rootURLs)
        } else if let leaf = outcome?.lastRecordedLeaf {
            lastRecordedPath = Self.displayPath(rootID: entry.source.rootID,
                components: entry.source.parentComponents + [leaf], rootURLs: rootURLs)
        } else {
            lastRecordedPath = "Not recorded"
        }
        switch outcome?.outcome {
        case .completed:
            outcomeLabel = "Completed"
            outcomeDetail = outcome?.message ?? "The final location and file identity were verified and recorded."
        case .unchanged:
            outcomeLabel = "Unchanged"
            outcomeDetail = outcome?.message ?? "This entry did not require a name or folder change."
        case .notStarted:
            outcomeLabel = "Not Started"
            outcomeDetail = outcome?.message ?? "No rename intent was recorded for this entry."
        case .failed:
            outcomeLabel = "Failed"
            outcomeDetail = outcome?.message ?? "This entry did not complete successfully."
        case .recoveryRequired:
            outcomeLabel = isResolved ? "Interrupted" : "Needs Recovery"
            let detail = outcome?.message ?? "A recorded step requires filesystem identity reconciliation."
            outcomeDetail = isResolved ? "A later recovery operation resolved this interrupted record. " + detail : detail
        case nil:
            outcomeLabel = "Unverified"
            outcomeDetail = "No durable entry outcome is available."
        }
    }

    private static func displayPath(rootID: UUID, components: [String], rootURLs: [UUID: URL]) -> String {
        guard let rootURL = rootURLs[rootID] else {
            return (["Root \(rootID.uuidString)"] + components).joined(separator: "/")
        }
        return components.reduce(rootURL) { $0.appendingPathComponent($1) }.path
    }
}

/// Display-only edits retained by one immutable entry, including explicitly cleared values.
struct ReviewedMetadataOverride: Identifiable, Sendable {
    let field: String
    let value: String
    var id: String { field }

    var label: LocalizedStringResource {
        switch field {
        case "title": "Title"
        case "year": "Year"
        case "season": "Season"
        case "episodes": "Episode Numbers"
        case "edition": "Edition"
        case "part": "Part"
        case "artist": "Artist"
        case "album": "Album"
        case "albumArtist": "Album Artist"
        case "track": "Track Number"
        case "disc": "Disc Number"
        case "discCount": "Total Discs"
        case "animeSeasonMapping": "Anime Season Mapping"
        default:
            if field.hasPrefix("episodeTitle.") {
                "Episode \(String(field.dropFirst("episodeTitle.".count))) Title"
            } else {
                "Retained Field: \(field)"
            }
        }
    }
}

/// Compute the sheet's display data once on the existing bounded worker.
/// The immutable plan stays attached to its own rows and eligibility, even
/// for history entries that reuse a path or a generation.
struct ReviewPresentation: Sendable {
    enum Mode: Sendable { case changes, undo, recovery }

    let plan: RenamePlan
    let mode: Mode
    let changes: ReviewedFileChanges
    let rows: [ReviewRow]
    let plannedPaths: [String]
    let rootPaths: [UUID: String]
    let issues: [String]
    let details: [ReviewIssueRow]
    let workspaceErrors: [UUID: String]
    let canApply: Bool
    private let offsets: [UUID: Int]

    init(plan: RenamePlan, mode: Mode, additionalIssues: [PlanIssue], files: [FileSnapshot],
         rootURLs: [UUID: URL], checkCancellation: () throws -> Void) throws {
        try checkCancellation()
        self.plan = plan
        self.mode = mode
        rootPaths = rootURLs.mapValues(\.path)
        var blockers = Array(Set(plan.issues + additionalIssues)).sorted { $0.id < $1.id }
        if blockers.isEmpty && !plan.validateDigest() {
            blockers.append(PlanIssue(code: "digest", message: "The reviewed plan changed. Review a new preview."))
        }
        try checkCancellation()
        issues = blockers.map(\.message)
        let changes = ReviewedFileChanges(plan)
        self.changes = changes

        var offsets: [UUID: Int] = [:]
        var rows: [ReviewRow] = []
        rows.reserveCapacity(plan.entries.count)
        for entry in plan.entries {
            try checkCancellation()
            guard offsets.updateValue(rows.count, forKey: entry.id) == nil else {
                throw FileSystemError.failure("The reviewed plan changed. Review a new preview.")
            }
            rows.append(ReviewRow(entry, rootURLs: rootURLs))
        }
        self.rows = rows
        self.offsets = offsets
        plannedPaths = try (plan.plannedDirectories ?? []).map { directory in
            try checkCancellation()
            guard let root = rootURLs[directory.rootID] else {
                return ([directory.rootID.uuidString] + directory.components).joined(separator: "/")
            }
            return directory.components.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }.path
        }

        var details: [ReviewIssueRow] = []
        var errors: [UUID: String] = [:]
        if !blockers.isEmpty {
            let links = mode == .changes ? ReviewIssueRow.workspaceLinks(for: blockers, files: files) : [:]
            let wanted = Set(blockers.compactMap(\.fileID))
            var sources: [UUID: FileSnapshot] = [:]
            // A hidden companion can lack an entry. A historical operation
            // must use its own snapshots, even with another folder open.
            if mode == .changes {
                for file in files where wanted.contains(file.id) && sources[file.id] == nil {
                    sources[file.id] = file
                }
            }
            for entry in plan.entries where wanted.contains(entry.source.id) && sources[entry.source.id] == nil {
                sources[entry.source.id] = entry.source
            }
            for issue in blockers {
                try checkCancellation()
                let file = issue.fileID.flatMap { sources[$0] }
                let target = issue.fileID.flatMap { links[$0] }
                details.append(ReviewIssueRow(issue, file: file, workspaceID: target, rootURLs: rootURLs))
                if let target, errors[target] == nil { errors[target] = issue.message }
            }
        }
        self.details = details
        workspaceErrors = errors
        try checkCancellation()
        let actionable = changes.changed > 0 || (mode == .recovery && !rows.isEmpty)
        canApply = blockers.isEmpty && actionable
        try checkCancellation()
    }

    func row(for id: UUID?) -> ReviewRow? {
        guard let id, let offset = offsets[id] else { return nil }
        return rows[offset]
    }
}

struct HistoryItem: Identifiable, Sendable {
    let id: UUID
    let rootID: UUID
    let requiredRootIDs: [UUID]
    let rootIdentities: [UUID: FileIdentity]
    let title: String
    let status: String
    let createdAt: Date
    let detail: String
    let canUndo: Bool
    let needsRecovery: Bool
    let isComplete: Bool
    let isResolved: Bool
    let rows: [ReviewRow]
    let recordedProgress: HistoryRecordedProgress
    var requiresAttention: Bool { !isComplete && !isResolved }

    init(id: UUID, rootID: UUID, requiredRootIDs: [UUID], rootIdentities: [UUID: FileIdentity],
         title: String, status: String, createdAt: Date, detail: String, canUndo: Bool,
         needsRecovery: Bool, isComplete: Bool, isResolved: Bool, rows: [ReviewRow]) {
        self.id = id
        self.rootID = rootID
        self.requiredRootIDs = requiredRootIDs
        self.rootIdentities = rootIdentities
        self.title = title
        self.status = status
        self.createdAt = createdAt
        self.detail = detail
        self.canUndo = canUndo
        self.needsRecovery = needsRecovery
        self.isComplete = isComplete
        self.isResolved = isResolved
        self.rows = rows
        recordedProgress = HistoryRecordedProgress(rows: rows, isComplete: isComplete, isResolved: isResolved)
    }
}

/// Counts journal observations, not current filesystem locations or recovery authority.
struct HistoryRecordedProgress: Sendable {
    let completed: Int
    let unchanged: Int
    let notStarted: Int
    let needsVerification: Int
    let isComplete: Bool
    let isResolved: Bool
    let hasEntries: Bool

    init(rows: [ReviewRow], isComplete: Bool, isResolved: Bool) {
        var completed = 0
        var unchanged = 0
        var notStarted = 0
        var needsVerification = 0
        for row in rows {
            switch row.recordedOutcome {
            case .completed: completed += 1
            case .unchanged: unchanged += 1
            case .notStarted: notStarted += 1
            case .failed, .recoveryRequired, nil: needsVerification += 1
            }
        }
        self.completed = completed
        self.unchanged = unchanged
        self.notStarted = notStarted
        self.needsVerification = needsVerification
        self.isComplete = isComplete
        self.isResolved = isResolved
        hasEntries = !rows.isEmpty
    }

    var title: LocalizedStringResource {
        if isResolved { return "Resolved by a Later Operation" }
        if isComplete { return "Completed" }
        if !hasEntries { return "History Needs Inspection" }
        if completed > 0, notStarted == 0, needsVerification == 0 { return "Completion Needs Reconciliation" }
        if completed > 0 { return "Partially Completed · Recovery Required" }
        return "Incomplete · Recovery Required"
    }
}

/// Describes only the file changes in the exact frozen plan.
struct ReviewedFileChanges: Sendable {
    let renameOnly: Int
    let moveOnly: Int
    let renameAndMove: Int
    let unchanged: Int

    init(_ plan: RenamePlan) {
        var renameOnly = 0
        var moveOnly = 0
        var renameAndMove = 0
        var unchanged = 0
        for entry in plan.entries {
            let changesName = !entry.source.leafName.utf8.elementsEqual(entry.destinationLeaf.utf8)
            let changesDirectory = entry.destination.map { destination in
                destination.parentIdentity.map { !entry.source.parentIdentity.matchesObject($0) } ?? true
            } ?? false
            switch (changesName, changesDirectory) {
            case (true, true): renameAndMove += 1
            case (true, false): renameOnly += 1
            case (false, true): moveOnly += 1
            case (false, false): unchanged += 1
            }
        }
        self.renameOnly = renameOnly
        self.moveOnly = moveOnly
        self.renameAndMove = renameAndMove
        self.unchanged = unchanged
    }

    var changed: Int { renameOnly + moveOnly + renameAndMove }
    var hasRenames: Bool { renameOnly + renameAndMove > 0 }
    var hasMoves: Bool { moveOnly + renameAndMove > 0 }

    func actionTitle(isUndo: Bool) -> LocalizedStringResource {
        if isUndo {
            if changed == 1 {
                if hasMoves && hasRenames { return "Restore File Name and Location" }
                if hasMoves { return "Restore File Location" }
                return "Restore File Name"
            }
            if hasMoves && hasRenames { return "Restore Names and Locations for \(changed) Files" }
            if hasMoves { return "Restore Locations for \(changed) Files" }
            return "Restore Names for \(changed) Files"
        }
        if changed == 1 {
            if hasMoves && hasRenames { return "Rename and Move 1 File" }
            if hasMoves { return "Move 1 File" }
            return "Rename 1 File"
        }
        if hasMoves && hasRenames { return "Rename and Move \(changed) Files" }
        if hasMoves { return "Move \(changed) Files" }
        return "Rename \(changed) Files"
    }
}
