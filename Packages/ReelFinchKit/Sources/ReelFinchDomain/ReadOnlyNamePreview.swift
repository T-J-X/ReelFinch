import Foundation

/// A display-only comparison. It carries no executable plan or metadata confirmation.
public struct ReadOnlyNamePreviewRow: Identifiable, Sendable {
    public let file: FileSnapshot
    public var id: UUID { file.id }
    public let proposedName: String?
    public let usesFilenameHints: Bool
    public let issues: [String]
    /// Display context only; a proposed path remains blocked while issues are present.
    public let destinationRootID: UUID?
    public let destinationRelativePath: String?
    /// Compares the physical parent and exact leaf bytes; nil means no name could be rendered.
    public let isUnchanged: Bool?
}

/// Compares names using immutable scan snapshots without changing selections or accessing files.
public enum ReadOnlyNamePreview {
    /// Includes selected files and their unambiguous video companions, retaining blocked rows.
    /// Explicit destinations require captured root identities; none are inferred from filename hints.
    public static func make(files: [FileSnapshot], selections: [UUID: MetadataSelection],
                            selectedIDs: Set<UUID>, policy: NamingPolicy, rootIdentity: FileIdentity? = nil,
                            destinations: [UUID: RenameDestination] = [:], additionalRoots: [RenameRoot] = [],
                            destinationOccupants: [DestinationOccupant] = [],
                            plannedDirectories: [PlannedDirectory] = [],
                            rootDirectoryNames: [UUID: String] = [:]) -> [ReadOnlyNamePreviewRow] {
        guard let rootID = files.first?.rootID else { return [] }
        var byID: [UUID: FileSnapshot] = [:]
        for file in files { byID[file.id] = file }

        var includedIDs = selectedIDs
        var parentIDs: [UUID: UUID] = [:]
        for group in SidecarAssociator.groups(in: files) where selectedIDs.contains(group.primaryID) {
            for companion in group.sidecars {
                includedIDs.insert(companion.fileID)
                parentIDs[companion.fileID] = group.primaryID
            }
        }

        var renderSelections = selections
        var hintIDs: Set<UUID> = []
        for file in byID.values where selectedIDs.contains(file.id) && file.kind != .sidecar {
            guard selections[file.id] == nil else { continue }
            let parsed = FilenameParser.parse(file.leafName)
            // This private rendering input never leaves this method. Actual selections remain
            // unchanged; the real review planner still requires explicit confirmation.
            let titleHint = parsed.kind == .episode && parsed.episodes.count == 1 ? parsed.episodeTitleHint : nil
            let episodeList = parsed.episodes.map { EpisodeMetadata(number: $0, title: titleHint) }
            renderSelections[file.id] = MetadataSelection(
                kind: parsed.kind, title: parsed.title, year: parsed.year, season: parsed.season,
                episodes: episodeList, edition: parsed.kind == .episode ? nil : parsed.edition,
                part: parsed.part, confirmed: true, music: parsed.music)
            hintIDs.insert(file.id)
        }

        // Keep the full inventory so excluded occupants and ambiguous companions remain visible
        // to the same collision and association rules used by the real review.
        let comparison = RenamePlanner.plan(rootID: rootID, rootIdentity: rootIdentity, generation: UUID(), files: files,
                                            selections: renderSelections, selectedIDs: selectedIDs, policy: policy,
                                            destinations: destinations, additionalRoots: additionalRoots,
                                            destinationOccupants: destinationOccupants, plannedDirectories: plannedDirectories,
                                            rootDirectoryNames: rootDirectoryNames)
        var proposedEntries: [UUID: RenameEntry] = [:]
        for entry in comparison.entries { proposedEntries[entry.source.id] = entry }
        var fileIssues: [UUID: [String]] = [:]
        var sharedIssues: [String] = []
        for issue in comparison.issues {
            if let id = issue.fileID { fileIssues[id, default: []].append(issue.message) }
            else { sharedIssues.append(issue.message) }
        }

        let included = byID.values.filter { includedIDs.contains($0.id) }.sorted {
            if $0.relativePath.utf8.elementsEqual($1.relativePath.utf8) { return $0.id.uuidString < $1.id.uuidString }
            return $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8)
        }
        return included.map { file in
            let parentID = parentIDs[file.id] ?? file.id
            var issues = sharedIssues + (fileIssues[file.id] ?? [])
            if parentID != file.id { issues += fileIssues[parentID] ?? [] }
            var seen: Set<String> = []
            issues = issues.filter { seen.insert($0).inserted }
            let proposed = proposedEntries[file.id]
            return ReadOnlyNamePreviewRow(file: file, proposedName: proposed?.destinationLeaf,
                                          usesFilenameHints: hintIDs.contains(parentID), issues: issues,
                                          destinationRootID: proposed?.destinationRootID,
                                          destinationRelativePath: proposed?.destinationRelativePath,
                                          isUnchanged: proposed?.isUnchanged)
        }
    }
}
