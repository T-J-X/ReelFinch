import Foundation

/// Conservative exact-stem association. Ambiguous owners and unpaired VobSub remain unattached.
public enum SidecarAssociator {
    /// Video extensions recognized by scanning and by name-only destination inventories.
    public static let videoExtensions: Set<String> = ["mkv", "mp4", "m4v", "mov", "avi", "webm", "mpg", "mpeg", "ts", "m2ts", "wmv"]

    public static let sidecarExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "sub", "idx", "nfo"]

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
        groups(in: files, checkCancellation: {})
    }

    static func groups(in files: [FileSnapshot], checkCancellation: () throws -> Void) rethrows -> [MediaGroup] {
        try checkCancellation()
        let videos = files.filter { $0.kind == .video }
        let sidecars = files.filter { $0.kind == .sidecar }
        let primaryIndex = Dictionary(grouping: videos, by: { StemKey($0) })
        let sidecarIndex = Dictionary(grouping: sidecars, by: { StemKey($0) })
        var associations: [UUID: [SidecarAssociation]] = [:]
        for sidecar in sidecars {
            try checkCancellation()
            let ext = sidecar.pathExtension.lowercased()
            guard sidecarExtensions.contains(ext) else { continue }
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
    package static func ownerCandidates(for stem: String, isNFO: Bool) -> [(String, String)] {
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
        plan(rootID: rootID, rootIdentity: rootIdentity, generation: generation, files: files, selections: selections,
            selectedIDs: selectedIDs, policy: policy, destinations: destinations, additionalRoots: additionalRoots,
            destinationOccupants: destinationOccupants, plannedDirectories: plannedDirectories,
            rootDirectoryNames: rootDirectoryNames, checkCancellation: {})
    }

    /// The calling worker can stop an obsolete review before freezing or returning its plan.
    public static func plan(rootID: UUID, rootIdentity: FileIdentity? = nil, generation: UUID,
                            files: [FileSnapshot], selections: [UUID: MetadataSelection],
                            selectedIDs: Set<UUID>, policy: NamingPolicy = NamingPolicy(),
                            destinations: [UUID: RenameDestination] = [:], additionalRoots: [RenameRoot] = [],
                            destinationOccupants: [DestinationOccupant] = [],
                            plannedDirectories: [PlannedDirectory] = [],
                            rootDirectoryNames: [UUID: String] = [:],
                            checkCancellation: () throws -> Void) rethrows -> RenamePlan {
        let result = try evaluate(rootID: rootID, rootIdentity: rootIdentity, files: files, selections: selections,
            selectedIDs: selectedIDs, policy: policy, destinations: destinations, additionalRoots: additionalRoots,
            destinationOccupants: destinationOccupants, plannedDirectories: plannedDirectories,
            rootDirectoryNames: rootDirectoryNames, checkCancellation: checkCancellation)
        try checkCancellation()
        let plan = RenamePlan(rootID: rootID, rootIdentity: rootIdentity, generation: generation, entries: result.entries,
                              issues: result.issues, policy: policy, additionalRoots: additionalRoots,
                              plannedDirectories: plannedDirectories)
        try checkCancellation()
        return plan
    }

    /// One set of naming and collision rules for Review Changes and Preview Names.
    /// Only plan() binds the generation and builds a digest-backed review. The
    /// display path can reuse association evidence and stop work when superseded.
    static func evaluate(rootID: UUID, rootIdentity: FileIdentity?, files: [FileSnapshot],
                         selections: [UUID: MetadataSelection], selectedIDs: Set<UUID>, policy: NamingPolicy,
                         destinations: [UUID: RenameDestination], additionalRoots: [RenameRoot],
                         destinationOccupants: [DestinationOccupant], plannedDirectories: [PlannedDirectory],
                         rootDirectoryNames: [UUID: String], checkCancellation: () throws -> Void
    ) rethrows -> (entries: [RenameEntry], issues: [PlanIssue], groups: [MediaGroup]) {
        try checkCancellation()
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
        let groups = try SidecarAssociator.groups(in: files, checkCancellation: checkCancellation) +
            files.filter { $0.kind == .audio }.map { MediaGroup(id: $0.id, primaryID: $0.id) }
        var included: Set<UUID> = []
        var invalidCompanions: Set<ExactLocation> = []
        for group in groups where selectedIDs.contains(group.primaryID) {
            try checkCancellation()
            guard let primary = byID[group.primaryID] else { continue }
            included.insert(primary.id)
            included.formUnion(group.sidecars.map(\.fileID))
            guard let metadata = selections[primary.id] else {
                issues.append(PlanIssue(code: "missingSelection", message: "Choose catalog metadata or confirm manual values for this file.", fileID: primary.id))
                continue
            }
            let newBasename: String
            do {
                let primaryDestination = try NamingEngine.destinationLeaf(for: primary, metadata: metadata, policy: policy)
                newBasename = primary.pathExtension.isEmpty ? primaryDestination : String(primaryDestination.dropLast(primary.pathExtension.count + 1))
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
            } catch let error as NamingError {
                issues.append(PlanIssue(code: error.code, message: error.message, fileID: primary.id))
                continue
            } catch {
                issues.append(PlanIssue(code: "naming", message: "The filename could not be generated.", fileID: primary.id))
                continue
            }
            for association in group.sidecars {
                try checkCancellation()
                guard let sidecar = byID[association.fileID] else { continue }
                let leaf = newBasename + association.suffix + "." + sidecar.pathExtension
                do {
                    try NamingEngine.validateLeaf(leaf, maximumNameBytes: policy.maximumNameBytes)
                } catch {
                    let naming = error as? NamingError
                    let reason = naming?.message ?? "The companion filename could not be generated."
                    issues.append(PlanIssue(code: naming?.code ?? "naming", message: "\(sidecar.leafName) — \(reason)", fileID: sidecar.id))
                    invalidCompanions.insert(ExactLocation(parent: sidecar.parentIdentity, leaf: sidecar.leafName))
                    continue
                }
                entries.append(RenameEntry(id: sidecar.id, source: sidecar, destinationLeaf: leaf,
                                           groupID: group.id, metadata: metadata, destination: destinations[primary.id]))
            }
        }
        for id in selectedIDs.subtracting(included).sorted(by: { $0.uuidString < $1.uuidString }) {
            issues.append(PlanIssue(code: "unassociated", message: byID[id] == nil ?
                "A selected file is no longer in this scan. Rescan the folder." :
                "This sidecar has no unambiguous selected primary. Deselect it or select its associated video.", fileID: id))
        }
        for entry in entries {
            try checkCancellation()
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
            try checkCancellation()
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
        try checkCancellation()
        let duplicateDestinations = Dictionary(grouping: entries, by: {
            DestinationKey(parent: parentKey($0), leaf: $0.destinationLeaf)
        })
        for duplicates in duplicateDestinations.values where duplicates.count > 1 {
            for entry in duplicates {
                issues.append(PlanIssue(code: "collision", message: "Multiple selected files would have equivalent destination names. Edit the metadata or naming template.", fileID: entry.source.id))
            }
        }
        let entryIDs = Set(entries.map { $0.source.id })
        try checkCancellation()
        let occupants = Dictionary(grouping: files, by: { DestinationKey(parent: $0.parentIdentity, leaf: $0.leafName) })
        var destinationInventory: [DestinationKey: [DestinationOccupant]] = [:]
        for occupant in destinationOccupants {
            try checkCancellation()
            guard let identity = occupant.destination.parentIdentity else {
                issues.append(PlanIssue(code: "destinationInventory", message: "Destination occupancy requires verified existing directory identities."))
                continue
            }
            destinationInventory[DestinationKey(parent: identity, leaf: occupant.leafName), default: []].append(occupant)
        }
        try checkCancellation()
        let sourceLocations = Self.sourceLocations(of: entries)
        issues += try companionIssues(entries: entries, files: files, destinationOccupants: destinationOccupants,
                                      sourceLocations: sourceLocations.union(invalidCompanions),
                                      checkCancellation: checkCancellation) { parentKey($0) }
        for entry in entries {
            try checkCancellation()
            let key = DestinationKey(parent: parentKey(entry), leaf: entry.destinationLeaf)
            let occupied = occupants[key] ?? []
            let existingDestinations = destinationInventory[key] ?? []
            let hasOtherOccupant = existingDestinations.contains {
                // Only a reviewed file can vacate its old name. A newly
                // observed directory at that same spelling always blocks.
                guard !$0.isDirectory, let parent = $0.destination.parentIdentity else { return true }
                return !sourceLocations.contains(ExactLocation(parent: parent, leaf: $0.leafName))
            }
            if hasOtherOccupant || occupied.contains(where: { !entryIDs.contains($0.id) }) {
                issues.append(PlanIssue(code: "occupied", message: "An existing file or directory already occupies an equivalent destination name.", fileID: entry.source.id))
            }
        }
        for directory in plannedDirectories {
            try checkCancellation()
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
        try checkCancellation()
        entries.sort {
            if $0.source.relativePath.utf8.elementsEqual($1.source.relativePath.utf8) { return $0.id.uuidString < $1.id.uuidString }
            return $0.source.relativePath.utf8.lexicographicallyPrecedes($1.source.relativePath.utf8)
        }
        issues.sort { $0.id < $1.id }
        return (entries, issues, groups)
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
        case retained(Data)
        case ambiguous
    }

    /// Recheck changed files and untouched companions in each existing destination.
    /// Missing directories have no live occupants. Planning checks their projected owners.
    /// Sources leaving for those directories still vacate their exact original locations.
    public static func liveCompanionIssues(for plan: RenamePlan, destinationOccupants: [DestinationOccupant]) -> [PlanIssue] {
        liveCompanionIssues(for: plan.entries, destinationOccupants: destinationOccupants)
    }

    /// A group-boundary check uses resolved, still-pending entries without
    /// creating a new plan or changing the digest of the reviewed one.
    package static func liveCompanionIssues(for entries: [RenameEntry], destinationOccupants: [DestinationOccupant]) -> [PlanIssue] {
        companionIssues(entries: entries, files: [], destinationOccupants: destinationOccupants,
                        sourceLocations: sourceLocations(of: entries), checkCancellation: {}) { entry in
            if entry.source.kind == .sidecar && entry.isUnchanged { return nil }
            return entry.destinationParentIdentity.map { .existing(DirectoryKey($0)) }
        }
    }

    private static func sourceLocations(of entries: [RenameEntry]) -> Set<ExactLocation> {
        Set(entries.map { ExactLocation(parent: $0.source.parentIdentity, leaf: $0.source.leafName) })
    }

    /// Both halves can independently match the same movie even when their
    /// projected language suffixes differ. Check the reviewed tracks themselves
    /// before removing their original names from the live inventory.
    private static func reviewedPairIssue(in companions: [RenameEntry],
                                          checkCancellation: () throws -> Void,
                                          parentKey: (RenameEntry) -> ParentKey?) rethrows -> PlanIssue? {
        var sources: [VideoStem: (group: UUID, target: VideoStem, extensions: Set<String>)] = [:]
        var targets: [VideoStem: VideoStem] = [:]
        for entry in companions {
            try checkCancellation()
            let ext = entry.source.pathExtension.lowercased()
            guard ext == "idx" || ext == "sub" else { continue }
            let source = VideoStem(parent: .existing(DirectoryKey(entry.source.parentIdentity)), stem: entry.source.basename)
            let name = entry.destinationLeaf as NSString
            let parent = entry.destinationParentIdentity.map { ParentKey.existing(DirectoryKey($0)) }
                ?? parentKey(entry) ?? .unresolved(entry.destinationRootID, entry.destinationParentComponents)
            let target = VideoStem(parent: parent, stem: name.deletingPathExtension)
            var pair = sources[source] ?? (entry.groupID, target, Set<String>())
            guard pair.group == entry.groupID, pair.target == target, pair.extensions.insert(ext).inserted,
                  ext == name.pathExtension.lowercased(), targets[target] == nil || targets[target] == source else {
                return PlanIssue(code: "companionPair", message:
                    "Keep the IDX and SUB files for \"\(entry.source.basename)\" together under one subtitle name.",
                    fileID: entry.groupID)
            }
            sources[source] = pair
            targets[target] = source
        }
        return nil
    }

    /// A free subtitle filename can still match two videos with different extensions.
    /// Remove outgoing sources before adding the reviewed destinations so swaps remain valid.
    private static func companionIssues(entries: [RenameEntry], files: [FileSnapshot],
                                        destinationOccupants: [DestinationOccupant], sourceLocations: Set<ExactLocation>,
                                        checkCancellation: () throws -> Void,
                                        parentKey: (RenameEntry) -> ParentKey?) rethrows -> [PlanIssue] {
        let companions = entries.filter { $0.source.kind == .sidecar }
        let changedVideos = entries.filter { $0.source.kind == .video && !$0.isUnchanged }
        guard !companions.isEmpty || !changedVideos.isEmpty else { return [] }
        if let issue = try reviewedPairIssue(in: companions, checkCancellation: checkCancellation, parentKey: parentKey) {
            return [issue]
        }
        var affected = Set(changedVideos.map { DirectoryKey($0.source.parentIdentity) })
        for entry in changedVideos {
            try checkCancellation()
            if let parent = entry.destinationParentIdentity { affected.insert(DirectoryKey(parent)) }
        }
        // A subtitle correction can rename both halves while its owner stays put.
        for entry in companions where !entry.isUnchanged {
            try checkCancellation()
            affected.insert(DirectoryKey(entry.source.parentIdentity))
            if let parent = entry.destinationParentIdentity { affected.insert(DirectoryKey(parent)) }
        }
        var owners: [VideoStem: VideoOwner] = [:]
        var retained: [ExactLocation: String] = [:]
        func inventory(parent: FileIdentity, leaf: String, isVideo: Bool) {
            let location = ExactLocation(parent: parent, leaf: leaf)
            guard !sourceLocations.contains(location) else { return }
            let name = leaf as NSString
            if isVideo {
                let key = VideoStem(parent: .existing(location.parent), stem: name.deletingPathExtension)
                // The same physical directory may be present in both inventories.
                let owner = VideoOwner.retained(location.leafBytes)
                owners[key] = owners[key] == nil || owners[key] == owner ? owner : .ambiguous
            } else if affected.contains(location.parent), SidecarAssociator.sidecarExtensions.contains(name.pathExtension.lowercased()) {
                retained[location] = leaf
            }
        }
        for file in files where file.kind == .video || file.kind == .sidecar {
            try checkCancellation()
            inventory(parent: file.parentIdentity, leaf: file.leafName, isVideo: file.kind == .video)
        }
        for occupant in destinationOccupants where !occupant.isDirectory {
            try checkCancellation()
            guard let parent = occupant.destination.parentIdentity else { continue }
            let ext = (occupant.leafName as NSString).pathExtension.lowercased()
            inventory(parent: parent, leaf: occupant.leafName, isVideo: SidecarAssociator.videoExtensions.contains(ext))
        }
        // At this point only videos outside the reviewed moves remain.
        // A new owner can invalidate the original association even when
        // every proposed name and every destination folder is still free.
        let otherVideos = companions.isEmpty ? [:] : owners
        var original = retained.isEmpty ? [:] : owners
        for entry in entries where entry.source.kind == .video {
            try checkCancellation()
            if !retained.isEmpty {
                let source = VideoStem(parent: .existing(DirectoryKey(entry.source.parentIdentity)), stem: entry.source.basename)
                original[source] = original[source] == nil ? .included(entry.groupID) : .ambiguous
            }
            guard let parent = parentKey(entry) else { continue }
            let key = VideoStem(parent: parent, stem: (entry.destinationLeaf as NSString).deletingPathExtension)
            owners[key] = owners[key] == nil ? .included(entry.groupID) : .ambiguous
        }
        // A case-sensitive directory can acquire a third VobSub half after
        // review without an exact leaf collision. These are remaining occupants
        // only, so a reviewed pair moving out does not block another moving in.
        var pairs: [VideoStem: [String]] = [:]
        for (location, leaf) in retained {
            try checkCancellation()
            let name = leaf as NSString
            let ext = name.pathExtension.lowercased()
            if ext == "sub" || ext == "idx" {
                let key = VideoStem(parent: .existing(location.parent), stem: name.deletingPathExtension)
                pairs[key, default: []].append(ext)
            }
        }
        var issues = try retainedCompanionIssues(retained, pairs: pairs, original: original, projected: owners,
            changed: changedVideos, checkCancellation: checkCancellation, parentKey: parentKey)
        var reportedPairs: Set<VideoStem> = []
        // At a swap boundary the same stem is both a source and a target.
        // Route the correction to the arriving title regardless of entry order.
        if !pairs.isEmpty {
            for entry in companions {
                try checkCancellation()
                let name = entry.destinationLeaf as NSString
                let ext = name.pathExtension.lowercased()
                guard ext == "idx" || ext == "sub", let parent = parentKey(entry) else { continue }
                let key = VideoStem(parent: parent, stem: name.deletingPathExtension)
                if pairs[key] != nil, reportedPairs.insert(key).inserted {
                    issues.append(PlanIssue(code: "companionPair", message:
                        "Another IDX or SUB file would make the subtitle pair for \"\(name.deletingPathExtension)\" ambiguous. Rescan before renaming.",
                        fileID: entry.groupID))
                }
            }
        }
        for entry in companions {
            try checkCancellation()
            if !entry.isUnchanged {
                let source = ParentKey.existing(DirectoryKey(entry.source.parentIdentity))
                let ext = entry.source.pathExtension.lowercased()
                let stem = entry.source.basename
                if ext == "idx" || ext == "sub" {
                    let key = VideoStem(parent: source, stem: stem)
                    if pairs[key] != nil {
                        if reportedPairs.insert(key).inserted {
                            issues.append(PlanIssue(code: "companionPair", message:
                                "Another IDX or SUB file now shares the source name \"\(stem)\". Rescan before renaming.",
                                fileID: entry.groupID))
                        }
                        continue
                    }
                }
                if !otherVideos.isEmpty,
                   SidecarAssociator.ownerCandidates(for: stem, isNFO: ext == "nfo").contains(where: {
                       otherVideos[VideoStem(parent: source, stem: $0.0)] != nil
                   }) {
                    issues.append(PlanIssue(code: "companionOwner", message:
                        "Another video now matches the source companion \"\(entry.source.leafName)\". Rescan before renaming.",
                        fileID: entry.groupID))
                    continue
                }
            }
            guard let parent = parentKey(entry) else { continue }
            let name = entry.destinationLeaf as NSString
            let ext = name.pathExtension.lowercased()
            let candidates = SidecarAssociator.ownerCandidates(for: name.deletingPathExtension, isNFO: ext == "nfo")
            let matches = candidates.compactMap { owners[VideoStem(parent: parent, stem: $0.0)] }
            if matches != [.included(entry.groupID)] {
                issues.append(PlanIssue(code: "companionOwner", message:
                    "The proposed companion \"\(entry.destinationLeaf)\" would no longer identify just this video. Choose distinct video names or destinations.",
                    fileID: entry.groupID))
            }
        }
        return issues
    }

    /// Compare complete ownership before and after a change. A late subtitle
    /// must not switch owners during a swap, become ambiguous or be left behind.
    private static func retainedCompanionIssues(_ retained: [ExactLocation: String],
                                                pairs: [VideoStem: [String]],
                                                original: [VideoStem: VideoOwner], projected: [VideoStem: VideoOwner],
                                                changed: [RenameEntry],
                                                checkCancellation: () throws -> Void,
                                                parentKey: (RenameEntry) -> ParentKey?) rethrows -> [PlanIssue] {
        guard !retained.isEmpty, !changed.isEmpty else { return [] }
        // Keep one stable example per stem instead of multiplying all incoming
        // videos by all affected subtitles on a shared destination.
        var conflicts: [VideoStem: String] = [:]
        var abandoned: [UUID: String] = [:]
        func first(_ old: String?, _ leaf: String) -> String {
            guard let old, old.utf8.lexicographicallyPrecedes(leaf.utf8) else { return leaf }
            return old
        }
        for (location, leaf) in retained {
            try checkCancellation()
            let parent = ParentKey.existing(location.parent)
            let name = leaf as NSString
            let ext = name.pathExtension.lowercased()
            let stem = name.deletingPathExtension
            if ext == "sub" || ext == "idx" {
                guard let pair = pairs[VideoStem(parent: parent, stem: stem)], pair.count == 2,
                      pair.contains(where: { $0 != ext }) else { continue }
            }
            let candidates = SidecarAssociator.ownerCandidates(for: stem, isNFO: ext == "nfo")
                .map { VideoStem(parent: parent, stem: $0.0) }
            let before = candidates.compactMap { original[$0] }
            guard before.count == 1, before[0] != .ambiguous else { continue }
            let after = candidates.compactMap { projected[$0] }
            guard before != after else { continue }
            if after.isEmpty, case .included(let group) = before[0] {
                abandoned[group] = first(abandoned[group], leaf)
            } else {
                for key in candidates { conflicts[key] = first(conflicts[key], leaf) }
            }
        }
        return try changed.compactMap { entry -> PlanIssue? in
            try checkCancellation()
            let conflict = parentKey(entry).flatMap { parent in
                conflicts[VideoStem(parent: parent, stem: (entry.destinationLeaf as NSString).deletingPathExtension)]
            }
            guard let leaf = conflict ?? abandoned[entry.groupID] else { return nil }
            return PlanIssue(code: "companionOwner", message:
                "The existing companion \"\(leaf)\" would lose its unique video match. Rescan or choose a different name or destination.",
                fileID: entry.source.id)
        }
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
