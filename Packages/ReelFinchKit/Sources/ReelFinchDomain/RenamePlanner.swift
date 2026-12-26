import Foundation

/// Conservative exact-stem association. Ambiguous owners and unpaired VobSub remain unattached.
public enum SidecarAssociator {
    /// Video extensions recognized by scanning and by name-only destination inventories.
    public static let videoExtensions: Set<String> = ["mkv", "mp4", "m4v", "mov", "avi", "webm", "mpg", "mpeg", "ts", "m2ts", "wmv"]

    private struct ParentKey: Hashable {
        let rootID: UUID
        let volumeUUID: String
        let device: UInt64
        let inode: UInt64
        let birthSeconds: Int64
        let birthNanoseconds: Int64
        init(_ file: FileSnapshot) {
            rootID = file.rootID; volumeUUID = file.parentIdentity.volumeUUID
            device = file.parentIdentity.device; inode = file.parentIdentity.inode
            birthSeconds = file.parentIdentity.birthSeconds; birthNanoseconds = file.parentIdentity.birthNanoseconds
        }
    }
    private struct StemKey: Hashable {
        let parent: ParentKey
        let bytes: Data
        init(_ file: FileSnapshot, stem: String? = nil) {
            parent = ParentKey(file); bytes = Data((stem ?? file.basename).utf8)
        }
    }
    public static func groups(in files: [FileSnapshot]) -> [MediaGroup] {
        let videos = files.filter { $0.kind == .video }
        let sidecars = files.filter { $0.kind == .sidecar }
        let primaryIndex = Dictionary(grouping: videos, by: { StemKey($0) })
        let sidecarIndex = Dictionary(grouping: sidecars, by: { StemKey($0) })
        var associations: [UUID: [SidecarAssociation]] = [:]
        for sidecar in sidecars {
            let ext = sidecar.pathExtension.lowercased()
            guard ["srt", "ass", "ssa", "vtt", "sub", "idx", "nfo"].contains(ext) else { continue }
            guard !sidecar.parentIdentity.volumeUUID.isEmpty else { continue }
            var owners: [(UUID, String)] = []
            for (stem, suffix) in ownerCandidates(for: sidecar.basename, isNFO: ext == "nfo") {
                let key = StemKey(sidecar, stem: stem)
                owners.append(contentsOf: (primaryIndex[key] ?? []).map { ($0.id, suffix) })
            }
            guard owners.count == 1, let owner = owners.first else { continue }
            if ext == "sub" || ext == "idx" {
                let pair = (sidecarIndex[StemKey(sidecar)] ?? []).filter {
                    ["sub", "idx"].contains($0.pathExtension.lowercased())
                }
                guard pair.count == 2, pair.contains(where: { $0.pathExtension.lowercased() != ext }) else { continue }
            }
            associations[owner.0, default: []].append(SidecarAssociation(fileID: sidecar.id, suffix: owner.1))
        }
        return videos.map { video in
            MediaGroup(id: video.id, primaryID: video.id,
                       sidecars: (associations[video.id] ?? []).sorted { $0.fileID.uuidString < $1.fileID.uuidString })
        }
    }

    /// Use identical stem and suffix rules at import and at the proposed final location.
    fileprivate static func ownerCandidates(for stem: String, isNFO: Bool) -> [(String, String)] {
        if isNFO && ["season", "tvshow"].contains(stem.lowercased()) { return [] }
        let boundaries = [stem.endIndex] + stem.indices.filter { stem[$0] == "." }
        return boundaries.compactMap { boundary in
            let suffix = String(stem[boundary...])
            guard validSuffix(suffix, isNFO: isNFO) else { return nil }
            return (String(stem[..<boundary]), suffix)
        }
    }

    private static func validSuffix(_ suffix: String, isNFO: Bool) -> Bool {
        if suffix.isEmpty { return true }
        guard !isNFO else { return false }
        return suffix.range(of: #"^\.(?:[A-Za-z]{2,3}(?:-[A-Za-z]{2})?|forced|sdh|cc)(?:\.(?:forced|sdh|cc))*$"#,
                            options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// Creates immutable review plans from metadata and scanned snapshots without filesystem effects.
public enum RenamePlanner {
    /// Checks a rendered Jellyfin movie-version basename against its actual destination parent.
    /// Custom templates that omit the optional edition token do not request a version filename.
    /// Comparison preserves exact UTF-8 spelling; case and Unicode-composition differences block.
    public nonisolated static func jellyfinMovieVersionIssue(destinationBasename: String,
        metadata: MetadataSelection, policy: NamingPolicy, parentDirectoryName: String?,
        fileID: UUID) -> PlanIssue? {
        guard policy.preset == .jellyfin, metadata.kind == .movie,
              !(metadata.edition?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
              policy.movieTemplate.source.contains("{edition}") else { return nil }
        guard let parentDirectoryName, !parentDirectoryName.isEmpty else {
            return PlanIssue(code: "jellyfinVersionParent", message:
                "The exact destination folder name is unavailable for this Jellyfin movie version. Choose or rescan the destination before reviewing changes.",
                fileID: fileID)
        }
        let prefix = parentDirectoryName + " - "
        guard destinationBasename.utf8.starts(with: prefix.utf8),
              destinationBasename.utf8.count > prefix.utf8.count else {
            return PlanIssue(code: "jellyfinVersionParent", message:
                "Jellyfin movie versions must begin with the exact destination folder name \"\(parentDirectoryName)\", followed by \" - \" and a version label. Choose the matching folder or edit the movie template; case and Unicode spelling must match. Existing folders are not renamed.",
                fileID: fileID)
        }
        return nil
    }

    /// Root directory names supply read-only context when the relative parent path is empty.
    /// They are used for validation only and do not change the persisted plan schema or digest.
    public static func plan(rootID: UUID, rootIdentity: FileIdentity? = nil, generation: UUID,
                            files: [FileSnapshot], selections: [UUID: MetadataSelection],
                            selectedIDs: Set<UUID>, policy: NamingPolicy = NamingPolicy(),
                            destinations: [UUID: RenameDestination] = [:], additionalRoots: [RenameRoot] = [],
                            destinationOccupants: [DestinationOccupant] = [],
                            plannedDirectories: [PlannedDirectory] = [],
                            rootDirectoryNames: [UUID: String] = [:]) -> RenamePlan {
        var entries: [RenameEntry] = []
        var issues: [PlanIssue] = []
        var declaredRootIDs: Set<UUID> = [rootID]
        var rootIdentities: [UUID: FileIdentity] = [:]
        rootIdentities[rootID] = rootIdentity
        for root in additionalRoots {
            guard declaredRootIDs.insert(root.id).inserted else {
                issues.append(PlanIssue(code: "duplicateRoot", message: "A folder grant is declared more than once. Choose the destination again."))
                continue
            }
            rootIdentities[root.id] = root.identity
        }
        let plannedByPath = Dictionary(grouping: plannedDirectories, by: { PathKey(rootID: $0.rootID, components: $0.components) })
        func plannedParent(_ destination: RenameDestination) -> PlannedDirectory? {
            let matches = plannedByPath[PathKey(rootID: destination.rootID, components: destination.parentComponents)] ?? []
            return matches.count == 1 ? matches.first : nil
        }
        func parentKey(_ entry: RenameEntry) -> ParentKey {
            if let identity = entry.destinationParentIdentity { return .existing(DirectoryKey(identity)) }
            if let destination = entry.destination, let planned = plannedParent(destination) {
                return .planned(DirectoryKey(planned.ancestorIdentity), planned.missingComponents.map(folded))
            }
            return .unresolved(entry.destinationRootID, entry.destinationParentComponents.map(folded))
        }
        // Construct safely even when callers accidentally supply duplicate IDs.
        var byID: [UUID: FileSnapshot] = [:]
        for file in files {
            if byID.updateValue(file, forKey: file.id) != nil {
                issues.append(PlanIssue(code: "duplicateID", message: "The scan contains duplicate row identities. Rescan the folder.", fileID: file.id))
            }
        }
        let groups = SidecarAssociator.groups(in: files) + files.filter { $0.kind == .audio }.map { MediaGroup(id: $0.id, primaryID: $0.id) }
        var included: Set<UUID> = []
        for group in groups where selectedIDs.contains(group.primaryID) {
            guard let primary = byID[group.primaryID] else { continue }
            included.insert(primary.id)
            included.formUnion(group.sidecars.map(\.fileID))
            guard let metadata = selections[primary.id] else {
                issues.append(PlanIssue(code: "missingSelection", message: "Choose catalog metadata or confirm manual values for this file.", fileID: primary.id))
                continue
            }
            do {
                let primaryDestination = try NamingEngine.destinationLeaf(for: primary, metadata: metadata, policy: policy)
                let newBasename = primary.pathExtension.isEmpty ? primaryDestination : String(primaryDestination.dropLast(primary.pathExtension.count + 1))
                let parentDirectoryName: String?
                if let destination = destinations[primary.id] {
                    parentDirectoryName = destination.parentComponents.last ?? rootDirectoryNames[destination.rootID]
                } else {
                    parentDirectoryName = primary.parentComponents.last ?? rootDirectoryNames[primary.rootID]
                }
                if let issue = jellyfinMovieVersionIssue(destinationBasename: newBasename, metadata: metadata,
                    policy: policy, parentDirectoryName: parentDirectoryName, fileID: primary.id) {
                    issues.append(issue)
                }
                entries.append(RenameEntry(id: primary.id, source: primary, destinationLeaf: primaryDestination,
                                           groupID: group.id, metadata: metadata, destination: destinations[primary.id]))
                for association in group.sidecars {
                    guard let sidecar = byID[association.fileID] else { continue }
                    let leaf = newBasename + association.suffix + "." + sidecar.pathExtension
                    try NamingEngine.validateLeaf(leaf, maximumNameBytes: policy.maximumNameBytes)
                    entries.append(RenameEntry(id: sidecar.id, source: sidecar, destinationLeaf: leaf,
                                               groupID: group.id, metadata: metadata, destination: destinations[primary.id]))
                }
            } catch let error as NamingError {
                issues.append(PlanIssue(code: error.code, message: error.message, fileID: primary.id))
            } catch {
                issues.append(PlanIssue(code: "naming", message: "The filename could not be generated.", fileID: primary.id))
            }
        }
        for id in selectedIDs.subtracting(included).sorted(by: { $0.uuidString < $1.uuidString }) {
            issues.append(PlanIssue(code: "unassociated", message: byID[id] == nil ?
                "A selected file is no longer in this scan. Rescan the folder." :
                "This sidecar has no unambiguous selected primary. Deselect it or select its associated video.", fileID: id))
        }
        for entry in entries {
            let file = entry.source
            if !declaredRootIDs.contains(file.rootID) || file.relativeComponents.isEmpty || !validComponents(file.relativeComponents) {
                issues.append(PlanIssue(code: "sourcePath", message: "The source is not a valid relative file beneath this folder.", fileID: file.id))
            }
            if let destination = entry.destination {
                if !declaredRootIDs.contains(destination.rootID) || rootIdentities[destination.rootID] == nil {
                    issues.append(PlanIssue(code: "destinationRoot", message: "The destination folder needs a frozen access grant. Choose it again.", fileID: file.id))
                }
                if !validComponents(destination.parentComponents) {
                    issues.append(PlanIssue(code: "destinationPath", message: "The destination must be an existing directory beneath its granted root.", fileID: file.id))
                }
                let planned = plannedParent(destination)
                if destination.parentIdentity == nil && planned == nil {
                    issues.append(PlanIssue(code: "unplannedDirectory", message: "The missing destination directory is not included in this review.", fileID: file.id))
                }
                let parentEvidence = destination.parentIdentity ?? planned?.ancestorIdentity
                if let parentEvidence, parentEvidence.volumeUUID.isEmpty ||
                    parentEvidence.volumeUUID != file.identity.volumeUUID || parentEvidence.device != file.identity.device {
                    issues.append(PlanIssue(code: "destinationVolume", message: "Source and destination must be on the same qualified local APFS volume.", fileID: file.id))
                }
                if let targetRoot = rootIdentities[destination.rootID], let parentEvidence,
                   targetRoot.volumeUUID != parentEvidence.volumeUUID || targetRoot.device != parentEvidence.device ||
                    (destination.parentComponents.isEmpty && !targetRoot.matchesObject(parentEvidence)) {
                    issues.append(PlanIssue(code: "destinationIdentity", message: "The destination directory does not belong to the frozen destination volume.", fileID: file.id))
                }
            }
            if file.identity.linkCount != 1 {
                issues.append(PlanIssue(code: "hardLink", message: "Files with multiple hard links are excluded from renaming.", fileID: file.id))
            }
        }
        var referencedDirectories: Set<PathKey> = []
        for entry in entries {
            guard let destination = entry.destination, destination.parentIdentity == nil else { continue }
            for index in destination.parentComponents.indices {
                referencedDirectories.insert(PathKey(rootID: destination.rootID,
                    components: Array(destination.parentComponents[...index])))
            }
        }
        for directory in plannedDirectories {
            let key = PathKey(rootID: directory.rootID, components: directory.components)
            let validPath = validComponents(directory.components) && validComponents(directory.ancestorComponents) &&
                directory.components.count > directory.ancestorComponents.count &&
                directory.components.starts(with: directory.ancestorComponents) && directory.missingComponents.allSatisfy {
                    (try? NamingEngine.validateDirectoryLeaf($0)) != nil
                }
            let root = rootIdentities[directory.rootID]
            let validAncestor = root.map {
                !$0.volumeUUID.isEmpty && $0.volumeUUID == directory.ancestorIdentity.volumeUUID &&
                $0.device == directory.ancestorIdentity.device &&
                (!directory.ancestorComponents.isEmpty || $0.matchesObject(directory.ancestorIdentity))
            } ?? false
            let ancestorIsPlanned = plannedByPath[PathKey(rootID: directory.rootID, components: directory.ancestorComponents)] != nil
            if !validPath || !validAncestor || ancestorIsPlanned || plannedByPath[key]?.count != 1 {
                issues.append(PlanIssue(code: "plannedDirectory", message: "A planned directory has invalid or duplicated path and ancestor evidence."))
                continue
            }
            if !referencedDirectories.contains(key) {
                issues.append(PlanIssue(code: "unusedDirectory", message: "A planned directory does not belong to an included file destination."))
            }
            for length in (directory.ancestorComponents.count + 1)..<directory.components.count {
                let prefix = Array(directory.components.prefix(length))
                let matches = plannedByPath[PathKey(rootID: directory.rootID, components: prefix)] ?? []
                if matches.count != 1 || matches.first?.ancestorComponents != directory.ancestorComponents ||
                    matches.first?.ancestorIdentity.matchesObject(directory.ancestorIdentity) != true {
                    issues.append(PlanIssue(code: "missingDirectoryPrefix", message: "Every missing destination directory must be included in the reviewed creation sequence."))
                }
            }
        }
        let directoryPaths = Dictionary(grouping: plannedDirectories, by: {
            ParentKey.planned(DirectoryKey($0.ancestorIdentity), $0.missingComponents.map(folded))
        })
        if directoryPaths.values.contains(where: { $0.count > 1 }) {
            issues.append(PlanIssue(code: "directoryCollision", message: "Planned directories resolve to equivalent physical paths. Choose one destination route."))
        }
        let duplicateDestinations = Dictionary(grouping: entries, by: {
            DestinationKey(parent: parentKey($0), leaf: $0.destinationLeaf)
        })
        for duplicates in duplicateDestinations.values where duplicates.count > 1 {
            for entry in duplicates {
                issues.append(PlanIssue(code: "collision", message: "Multiple selected files would have equivalent destination names. Edit the metadata or naming template.", fileID: entry.source.id))
            }
        }
        let entryIDs = Set(entries.map { $0.source.id })
        let occupants = Dictionary(grouping: files, by: { DestinationKey(parent: $0.parentIdentity, leaf: $0.leafName) })
        var destinationInventory: [DestinationKey: [DestinationOccupant]] = [:]
        for occupant in destinationOccupants {
            guard let identity = occupant.destination.parentIdentity else {
                issues.append(PlanIssue(code: "destinationInventory", message: "Destination occupancy requires verified existing directory identities."))
                continue
            }
            destinationInventory[DestinationKey(parent: identity, leaf: occupant.leafName), default: []].append(occupant)
        }
        let sourceLocations = Self.sourceLocations(of: entries)
        issues += companionIssues(entries: entries, files: files, destinationOccupants: destinationOccupants,
                                  sourceLocations: sourceLocations) { parentKey($0) }
        for entry in entries {
            let key = DestinationKey(parent: parentKey(entry), leaf: entry.destinationLeaf)
            let occupied = occupants[key] ?? []
            let existingDestinations = destinationInventory[key] ?? []
            let hasOtherOccupant = existingDestinations.contains {
                guard let parent = $0.destination.parentIdentity else { return true }
                return !sourceLocations.contains(ExactLocation(parent: parent, leaf: $0.leafName))
            }
            if hasOtherOccupant || occupied.contains(where: { !entryIDs.contains($0.id) }) {
                issues.append(PlanIssue(code: "occupied", message: "An existing file or directory already occupies an equivalent destination name.", fileID: entry.source.id))
            }
        }
        for directory in plannedDirectories {
            guard let leaf = directory.missingComponents.last else { continue }
            let suffix = Array(directory.missingComponents.dropLast())
            let parent: ParentKey = suffix.isEmpty ? .existing(DirectoryKey(directory.ancestorIdentity)) :
                .planned(DirectoryKey(directory.ancestorIdentity), suffix.map(folded))
            let key = DestinationKey(parent: parent, leaf: leaf)
            if !(destinationInventory[key] ?? []).isEmpty || !(occupants[key] ?? []).isEmpty {
                issues.append(PlanIssue(code: "directoryOccupied", message: "A file or directory already occupies a planned new folder name. Refresh the destination review."))
            }
            for entry in duplicateDestinations[key] ?? [] {
                issues.append(PlanIssue(code: "directoryFileCollision", message: "A proposed filename conflicts with a planned directory name.", fileID: entry.source.id))
            }
        }
        entries.sort {
            if $0.source.relativePath.utf8.elementsEqual($1.source.relativePath.utf8) { return $0.id.uuidString < $1.id.uuidString }
            return $0.source.relativePath.utf8.lexicographicallyPrecedes($1.source.relativePath.utf8)
        }
        issues.sort { $0.id < $1.id }
        return RenamePlan(rootID: rootID, rootIdentity: rootIdentity, generation: generation, entries: entries,
                          issues: issues, policy: policy, additionalRoots: additionalRoots, plannedDirectories: plannedDirectories)
    }

    private struct VideoStem: Hashable {
        let parent: ParentKey
        let bytes: Data

        init(parent: ParentKey, stem: String) {
            self.parent = parent
            bytes = Data(stem.utf8)
        }
    }

    private enum VideoOwner: Equatable {
        case included(UUID)
        case otherOrAmbiguous
    }

    /// Recheck changed companions against a fresh inventory of each existing destination.
    /// Missing directories have no live occupants. Planning checks their projected owners.
    /// Sources leaving for those directories still vacate their exact original locations.
    public static func liveCompanionIssues(for plan: RenamePlan, destinationOccupants: [DestinationOccupant]) -> [PlanIssue] {
        companionIssues(entries: plan.entries, files: [], destinationOccupants: destinationOccupants,
                        sourceLocations: sourceLocations(of: plan.entries)) { entry in
            if entry.source.kind == .sidecar && entry.isUnchanged { return nil }
            return entry.destinationParentIdentity.map { .existing(DirectoryKey($0)) }
        }
    }

    private static func sourceLocations(of entries: [RenameEntry]) -> Set<ExactLocation> {
        Set(entries.map { ExactLocation(parent: $0.source.parentIdentity, leaf: $0.source.leafName) })
    }

    /// A free subtitle filename can still match two videos with different extensions.
    /// Remove outgoing sources before adding the reviewed destinations so swaps remain valid.
    private static func companionIssues(entries: [RenameEntry], files: [FileSnapshot],
                                        destinationOccupants: [DestinationOccupant], sourceLocations: Set<ExactLocation>,
                                        parentKey: (RenameEntry) -> ParentKey?) -> [PlanIssue] {
        let companions = entries.filter { $0.source.kind == .sidecar }
        guard !companions.isEmpty else { return [] }
        var owners: [VideoStem: VideoOwner] = [:]
        for video in files where video.kind == .video {
            guard !sourceLocations.contains(ExactLocation(parent: video.parentIdentity, leaf: video.leafName)) else { continue }
            owners[VideoStem(parent: .existing(DirectoryKey(video.parentIdentity)), stem: video.basename)] = .otherOrAmbiguous
        }
        for occupant in destinationOccupants where !occupant.isDirectory {
            let name = occupant.leafName as NSString
            guard let parent = occupant.destination.parentIdentity,
                  SidecarAssociator.videoExtensions.contains(name.pathExtension.lowercased()),
                  !sourceLocations.contains(ExactLocation(parent: parent, leaf: occupant.leafName)) else { continue }
            owners[VideoStem(parent: .existing(DirectoryKey(parent)), stem: name.deletingPathExtension)] = .otherOrAmbiguous
        }
        for entry in entries where entry.source.kind == .video {
            guard let parent = parentKey(entry) else { continue }
            let key = VideoStem(parent: parent, stem: (entry.destinationLeaf as NSString).deletingPathExtension)
            owners[key] = owners[key] == nil ? .included(entry.groupID) : .otherOrAmbiguous
        }
        var issues: [PlanIssue] = []
        for entry in companions {
            guard let parent = parentKey(entry) else { continue }
            let name = entry.destinationLeaf as NSString
            let candidates = SidecarAssociator.ownerCandidates(for: name.deletingPathExtension, isNFO: name.pathExtension.lowercased() == "nfo")
            let matches = candidates.compactMap { owners[VideoStem(parent: parent, stem: $0.0)] }
            if matches != [.included(entry.groupID)] {
                issues.append(PlanIssue(code: "companionOwner", message:
                    "The proposed companion \"\(entry.destinationLeaf)\" would no longer identify just this video. Choose distinct video names or destinations.",
                    fileID: entry.groupID))
            }
        }
        return issues
    }

    private static func validComponents(_ components: [String]) -> Bool {
        components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") && !$0.contains("\0") }
    }

    private struct DirectoryKey: Hashable {
        let volume: String
        let device: UInt64
        let inode: UInt64
        let birthSeconds: Int64
        let birthNanoseconds: Int64
        init(_ identity: FileIdentity) {
            volume = identity.volumeUUID; device = identity.device; inode = identity.inode
            birthSeconds = identity.birthSeconds; birthNanoseconds = identity.birthNanoseconds
        }
    }

    private struct DestinationKey: Hashable {
        let parent: ParentKey
        let name: String
        init(parent: FileIdentity, leaf: String) {
            self.init(parent: .existing(DirectoryKey(parent)), leaf: leaf)
        }
        init(parent: ParentKey, leaf: String) {
            self.parent = parent
            // Deliberately overblock uncertain case equivalents; preflight checks actual entries.
            name = folded(leaf)
        }
    }

    private enum ParentKey: Hashable {
        case existing(DirectoryKey)
        case planned(DirectoryKey, [String])
        case unresolved(UUID, [String])
    }

    private struct PathKey: Hashable {
        let rootID: UUID
        let components: [String]
    }

    private static func folded(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private struct ExactLocation: Hashable {
        let parent: DirectoryKey
        let leafBytes: Data
        init(parent: FileIdentity, leaf: String) {
            self.parent = DirectoryKey(parent); leafBytes = Data(leaf.utf8)
        }
    }
}
