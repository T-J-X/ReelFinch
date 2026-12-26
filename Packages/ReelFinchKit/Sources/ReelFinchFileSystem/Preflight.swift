import Foundation
import Darwin
import ReelFinchDomain

enum Preflight {
    static func check(access: OperationAccess, plan: RenamePlan, allowStaging: Bool = false) throws -> [PlanIssue] {
        var issues = plan.issues
        if !plan.validateDigest() { issues.append(PlanIssue(code: "digest", message: "The reviewed plan changed. Review a new preview.")) }
        for root in access.roots.values {
            if let message = root.eligibility { issues.append(PlanIssue(code: "volume", message: message)) }
            if root.volume != access.primary.volume || root.identity.device != access.primary.identity.device {
                issues.append(PlanIssue(code: "volume", message: "Source and destination must be on the same local writable APFS volume. Cross-volume moves are not supported."))
            }
        }
        var planned: [String: PlannedDirectory] = [:]
        do {
            for directory in try PlannedDirectories.check(access: access, plan: plan) { planned[directory.id] = directory }
        } catch {
            issues.append(PlanIssue(code: "plannedDirectory", message: error.localizedDescription))
        }
        var entryIDs: Set<UUID> = []
        var itemIDs: Set<UUID> = []
        var objects: Set<String> = []
        let changed = plan.entries.filter { !$0.isUnchanged }
        let sources = Dictionary(grouping: changed) { parentKey($0.source) }.mapValues { entries in
            Set(entries.map { Data($0.source.leafName.utf8) })
        }
        // Prepared Undo and recovery restore journaled identities and names, including
        // historical layouts that predate the current companion association rules.
        var companionParents: [String: RenameDestination] = [:]
        if !allowStaging {
            for entry in changed where entry.source.kind == .sidecar {
                if let identity = entry.destinationParentIdentity {
                    companionParents[directoryKey(identity)] = destinationDirectory(entry)
                }
            }
        }
        var companionOccupants: [DestinationOccupant] = []
        var destinations: Set<String> = []
        var parentLeaves: [String: [String: [String]]] = [:]
        func matchingLeaves(_ leaf: String, parentID: String, descriptor: Int32, caseSensitive: Bool) throws -> [String] {
            if parentLeaves[parentID] == nil {
                let listing = try directoryListing(descriptor)
                parentLeaves[parentID] = Dictionary(grouping: listing.leaves) {
                    equivalentLeaf($0, caseSensitive: caseSensitive)
                }
                if let destination = companionParents[parentID] {
                    for name in listing.leaves where SidecarAssociator.videoExtensions.contains((name as NSString).pathExtension.lowercased()) {
                        companionOccupants.append(DestinationOccupant(destination: destination, leafName: name,
                            isDirectory: listing.directories.contains(Data(name.utf8))))
                    }
                }
            }
            return parentLeaves[parentID]?[equivalentLeaf(leaf, caseSensitive: caseSensitive)] ?? []
        }
        for entry in plan.entries {
            let source = entry.source
            do {
                let sourceAccess = try access.access(for: source.rootID)
                let destinationAccess = try access.access(for: entry.destinationRootID)
                guard entryIDs.insert(entry.id).inserted, itemIDs.insert(source.id).inserted,
                      objects.insert("\(source.identity.volumeUUID):\(source.identity.inode)").inserted,
                      validLeaf(entry.destinationLeaf), validLeaf(source.leafName, allowStaging: allowStaging),
                      !source.relativeComponents.isEmpty else {
                    throw FileSystemError.failure("The plan contains a duplicate item or invalid name.")
                }
                let sourceParent = try sourceAccess.parent(source.parentComponents, expected: source.parentIdentity)
                try sourceAccess.verifyParent(source, descriptor: sourceParent.value)
                let destinationParent: Descriptor
                let parentID: String
                let destinationExists: Bool
                if let identity = entry.destinationParentIdentity {
                    destinationParent = try destinationAccess.parent(entry.destinationParentComponents, expected: identity)
                    try destinationAccess.verifyParent(entry.destinationParentComponents, expected: identity, descriptor: destinationParent.value)
                    parentID = directoryKey(identity)
                    destinationExists = true
                } else {
                    guard let directory = planned[directoryAddressKey(rootID: entry.destinationRootID, components: entry.destinationParentComponents)] else {
                        throw FileSystemError.failure("The destination folder creation was not completely reviewed.")
                    }
                    destinationParent = try destinationAccess.parent(directory.ancestorComponents, expected: directory.ancestorIdentity)
                    try destinationAccess.verifyParent(directory.ancestorComponents, expected: directory.ancestorIdentity, descriptor: destinationParent.value)
                    parentID = plannedDirectoryKey(directory, caseSensitive: destinationAccess.caseSensitive)
                    destinationExists = false
                }
                let maximum = fpathconf(destinationParent.value, _PC_NAME_MAX)
                guard entry.destinationLeaf.utf8.count <= (maximum > 0 ? maximum : 255) else {
                    throw FileSystemError.failure("The proposed filename is too long for its destination folder.")
                }
                if !allowStaging && !entry.isUnchanged {
                    try NamingEngine.validateLeaf(entry.destinationLeaf, maximumNameBytes: maximum > 0 ? maximum : 255)
                }
                try verifySource(source, leaf: source.leafName, parent: sourceParent.value, access: sourceAccess)
                let sourceNames = try matchingLeaves(source.leafName, parentID: parentKey(source),
                    descriptor: sourceParent.value, caseSensitive: sourceAccess.caseSensitive)
                guard sourceNames.contains(where: { $0.utf8.elementsEqual(source.leafName.utf8) }) else {
                    throw FileSystemError.failure("A source filename changed spelling. Rescan before renaming.")
                }
                if entry.isUnchanged { continue }
                let destinationKey = parentID + ":" + equivalentLeaf(entry.destinationLeaf, caseSensitive: destinationAccess.caseSensitive)
                guard destinations.insert(destinationKey).inserted else {
                    throw FileSystemError.failure("More than one selected file has the same proposed destination.")
                }
                if !destinationExists { continue }
                let occupants = try matchingLeaves(entry.destinationLeaf, parentID: parentID,
                    descriptor: destinationParent.value, caseSensitive: destinationAccess.caseSensitive)
                for leaf in occupants {
                    let participating = sources[parentID]?.contains(Data(leaf.utf8)) ?? false
                    guard participating else { throw FileSystemError.failure("The destination is occupied by another directory entry.") }
                }
            } catch {
                issues.append(PlanIssue(code: "preflight", message: error.localizedDescription, fileID: source.id))
            }
        }
        if issues.isEmpty, !companionParents.isEmpty {
            issues += RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: companionOccupants)
        }
        return issues
    }
}

func parentKey(_ source: FileSnapshot) -> String { directoryKey(source.parentIdentity) }

func directoryKey(_ identity: FileIdentity) -> String {
    "\(identity.volumeUUID):\(identity.inode):\(identity.birthSeconds):\(identity.birthNanoseconds)"
}

func verifySource(_ source: FileSnapshot, leaf: String, parent: Int32, access: RootAccess,
                  allowDeviceChange: Bool = true, parentComponents: [String]? = nil) throws {
    guard let info = try leafStat(leaf, in: parent), info.st_mode & S_IFMT == S_IFREG,
          info.st_nlink == 1, info.st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0,
          source.identity.matchesContent(objectIdentity(info, volume: access.volume), allowDeviceChange: allowDeviceChange) else {
        throw FileSystemError.failure("A source file is missing, replaced, modified, linked, or unavailable. Rescan before renaming.")
    }
    let url = ((parentComponents ?? source.parentComponents) + [leaf]).reduce(access.url) { $0.appendingPathComponent($1) }
    let values = try url.resourceValues(forKeys: [.isAliasFileKey, .isPackageKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
    guard values.isAliasFile != true, values.isPackage != true,
          !(values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current && values.ubiquitousItemDownloadingStatus != .downloaded) else {
        throw FileSystemError.failure("Aliases, packages, and cloud placeholders cannot be renamed.")
    }
}

func executionComponents(_ entries: [RenameEntry], caseSensitive: Bool) -> [[RenameEntry]] {
    let changed = entries.filter { !$0.isUnchanged }
    var parents = Array(changed.indices)
    func find(_ value: Int) -> Int {
        var result = value
        while parents[result] != result { result = parents[result] }
        return result
    }
    func unite(_ lhs: Int, _ rhs: Int) { parents[find(rhs)] = find(lhs) }
    var groups: [String: Int] = [:]
    var sources: [String: Int] = [:]
    for (index, entry) in changed.enumerated() {
        let parent = parentKey(entry.source)
        let key = entry.groupID.uuidString
        if let other = groups[key] { unite(index, other) } else { groups[key] = index }
        sources[parent + ":" + equivalentLeaf(entry.source.leafName, caseSensitive: caseSensitive)] = index
    }
    for (index, entry) in changed.enumerated() {
        guard let identity = entry.destinationParentIdentity else { continue }
        let key = directoryKey(identity) + ":" + equivalentLeaf(entry.destinationLeaf, caseSensitive: caseSensitive)
        if let other = sources[key] { unite(index, other) }
    }
    var grouped: [Int: [RenameEntry]] = [:]
    for (index, entry) in changed.enumerated() { grouped[find(index), default: []].append(entry) }
    return grouped.values.sorted { $0[0].source.relativePath.utf8.lexicographicallyPrecedes($1[0].source.relativePath.utf8) }
}
