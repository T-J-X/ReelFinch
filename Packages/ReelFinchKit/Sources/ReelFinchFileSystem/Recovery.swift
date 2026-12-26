import Foundation
import Darwin
import ReelFinchDomain

enum Recovery {
    static func family(of operationID: UUID, journals: [JournalContents]) -> Set<UUID> {
        var result: Set<UUID> = [operationID]
        var changed = true
        while changed {
            let count = result.count
            for journal in journals {
                if let related = journal.header.relatedOperationID,
                   result.contains(related) || result.contains(journal.operationID) {
                    result.insert(related); result.insert(journal.operationID)
                }
            }
            changed = count != result.count
        }
        return result
    }

    static func plan(roots: [UUID: URL], directory: URL, operationID: UUID, direction: RecoveryDirection, undo: Bool) throws -> (RenamePlan, UUID, UUID?) {
        let journals = try Journal.all(directory: directory)
        guard let selected = journals.first(where: { $0.operationID == operationID }) else {
            throw FileSystemError.failure("The selected history record is unavailable.")
        }
        if undo && (!selected.isComplete || selected.isResolved) {
            throw FileSystemError.failure("Undo requires an unresolved completed operation.")
        }
        let familyIDs = family(of: operationID, journals: journals)
        let familyJournals = journals.filter { familyIDs.contains($0.operationID) }
        guard let originalPlan = selected.header.plan, originalPlan.validateDigest(), let expectedRoot = selected.header.rootIdentity else {
            throw FileSystemError.corruptJournal("The original reviewed plan is unavailable or invalid.")
        }
        let access = try OperationAccess(roots: roots, plan: originalPlan, expectedPrimaryIdentity: expectedRoot)
        let primary = try access.access(for: originalPlan.rootID)
        guard expectedRoot.matchesObject(primary.identity, allowDeviceChange: true) else {
            throw FileSystemError.failure("Reconnect the original volume and choose its original folder. Recovery will not guess by filename.")
        }
        for journal in familyJournals {
            guard let plan = journal.header.plan, plan.validateDigest(),
                  let recordedRoot = plan.rootIdentity ?? journal.header.rootIdentity,
                  recordedRoot.matchesObject(try access.access(for: plan.rootID).identity, allowDeviceChange: true) else {
                throw FileSystemError.corruptJournal("A related reviewed plan is unavailable or its folder identity changed.")
            }
            for root in plan.additionalRoots ?? [] {
                guard root.identity.matchesObject(try access.access(for: root.id).identity, allowDeviceChange: true) else {
                    throw FileSystemError.failure("Choose the recorded destination folder again before recovery.")
                }
            }
        }
        let restorationOrigin = try restorationOrigin(of: selected, journals: familyJournals)
        let restoringUntouchedSources = direction == .restoreOriginalNames &&
            !familyJournals.contains(where: { $0.records.contains(where: { $0.kind == "intent" }) })
        let directories = try recoverDirectories(plan: originalPlan, journals: familyJournals, access: access,
                                                 restoringUntouchedSources: restoringUntouchedSources)
        var entries: [RenameEntry] = []
        var issues: [PlanIssue] = []
        var inventories: [String: [UInt64: [(String, stat)]]] = [:]
        for entry in originalPlan.entries {
            do {
                var candidates = [RecordedFileLocation(parent: sourceDirectory(entry.source), leafName: entry.source.leafName)]
                if !restoringUntouchedSources, let destination = resolvedDirectory(destinationDirectory(entry), identities: directories.identities) {
                    candidates.append(RecordedFileLocation(parent: destination, leafName: entry.destinationLeaf))
                }
                for journal in familyJournals {
                    guard let relatedPlan = journal.header.plan else { continue }
                    for relatedEntry in relatedPlan.entries where relatedEntry.source.identity.matchesObject(entry.source.identity, allowDeviceChange: true) {
                        candidates.append(RecordedFileLocation(parent: sourceDirectory(relatedEntry.source), leafName: relatedEntry.source.leafName))
                        if !restoringUntouchedSources, let destination = resolvedDirectory(destinationDirectory(relatedEntry), identities: directories.identities) {
                            candidates.append(RecordedFileLocation(parent: destination, leafName: relatedEntry.destinationLeaf))
                        }
                        for record in journal.records where record.entryID == relatedEntry.id &&
                            record.expected?.matchesObject(entry.source.identity, allowDeviceChange: true) == true {
                            if let leaf = record.from {
                                candidates.append(RecordedFileLocation(parent: record.fromParent ?? sourceDirectory(relatedEntry.source), leafName: leaf))
                            }
                            if let leaf = record.to {
                                candidates.append(RecordedFileLocation(parent: record.toParent ?? sourceDirectory(relatedEntry.source), leafName: leaf))
                            }
                        }
                    }
                }
                var locations: [(RecordedFileLocation, FileIdentity)] = []
                var inspectedParents: Set<String> = []
                for candidate in candidates {
                    let folder = candidate.parent
                    guard let folderIdentity = folder.parentIdentity, let key = physicalParentKey(folder) else {
                        throw FileSystemError.corruptJournal("A recorded media location has no verified folder identity.")
                    }
                    let rootAccess = try access.access(for: folder.rootID)
                    try rootAccess.verifyRoot()
                    let parent = try rootAccess.parent(folder.parentComponents, expected: folderIdentity)
                    try rootAccess.verifyRoot()
                    // Verify every recorded grant/path, but enumerate overlapping scopes only once.
                    guard inspectedParents.insert(key).inserted else { continue }
                    let candidateBytes = Set(candidates.filter { physicalParentKey($0.parent) == key }.map { Data($0.leafName.utf8) })
                    if inventories[key] == nil {
                        var inventory: [UInt64: [(String, stat)]] = [:]
                        for leaf in try directoryLeaves(parent.value) {
                            guard let info = try leafStat(leaf, in: parent.value) else { continue }
                            inventory[UInt64(info.st_ino), default: []].append((leaf, info))
                        }
                        inventories[key] = inventory
                    }
                    for (leaf, info) in inventories[key]?[entry.source.identity.inode] ?? [] {
                        let identity = objectIdentity(info, volume: rootAccess.volume)
                        if entry.source.identity.matchesObject(identity, allowDeviceChange: true) {
                            guard candidateBytes.contains(Data(leaf.utf8)), info.st_mode & S_IFMT == S_IFREG,
                                  info.st_nlink == 1, info.st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0,
                                  entry.source.identity.matchesContent(identity, allowDeviceChange: true) else {
                                throw FileSystemError.failure("A recorded file changed or moved to an unrecorded location; automatic recovery is blocked.")
                            }
                            locations.append((RecordedFileLocation(parent: folder, leafName: leaf), identity))
                        }
                    }
                }
                guard locations.count == 1, let location = locations.first else {
                    throw FileSystemError.failure("A recorded identity is missing or ambiguous. No name-based replacement will be used.")
                }
                guard let locatedParentIdentity = location.0.parent.parentIdentity else {
                    throw FileSystemError.corruptJournal("The recovered file has no verified parent identity.")
                }
                let snapshot = FileSnapshot(id: entry.source.id, rootID: location.0.parent.rootID,
                                            relativeComponents: location.0.parent.parentComponents + [location.0.leafName],
                                            identity: location.1, parentIdentity: locatedParentIdentity, kind: entry.source.kind)
                guard let restorationEntry = restorationOrigin.header.plan?.entries.first(where: {
                    $0.source.identity.matchesObject(entry.source.identity, allowDeviceChange: true)
                }) else {
                    throw FileSystemError.corruptJournal("The original restoration address is missing from operation history.")
                }
                var restoration = RecordedFileLocation(parent: sourceDirectory(restorationEntry.source), leafName: restorationEntry.source.leafName)
                var ancestor = restorationOrigin
                // Older recovery headers lack an explicit restoration origin. Preserve their staging
                // ancestry fallback; new headers retain an origin for every file, including completed ones.
                var visited: Set<UUID> = []
                while restoration.leafName.hasPrefix(".reelfinch-"), visited.insert(ancestor.operationID).inserted,
                      let related = ancestor.header.relatedOperationID,
                      let prior = familyJournals.first(where: { $0.operationID == related }),
                      let priorEntry = prior.header.plan?.entries.first(where: {
                          $0.source.identity.matchesObject(entry.source.identity, allowDeviceChange: true)
                      }) {
                    restoration = RecordedFileLocation(parent: sourceDirectory(priorEntry.source), leafName: priorEntry.source.leafName)
                    ancestor = prior
                }
                guard !restoration.leafName.hasPrefix(".reelfinch-") else {
                    throw FileSystemError.corruptJournal("The original location of a staged file could not be established.")
                }
                let target = direction == .restoreOriginalNames ? restoration :
                    RecordedFileLocation(parent: resolvedDirectory(destinationDirectory(entry), identities: directories.identities) ??
                        destinationDirectory(entry), leafName: entry.destinationLeaf)
                let destination = sameRecordedDirectory(target.parent, sourceDirectory(snapshot)) ? nil : target.parent
                entries.append(RenameEntry(id: entry.id, source: snapshot, destinationLeaf: target.leafName,
                                           groupID: entry.groupID, metadata: entry.metadata, destination: destination))
            } catch {
                issues.append(PlanIssue(code: "recovery", message: error.localizedDescription, fileID: entry.source.id))
            }
        }
        let additionalRoots = try originalPlan.additionalRoots.map { roots in
            try roots.map { RenameRoot(id: $0.id, identity: try access.access(for: $0.id).identity) }
        }
        let plan = RenamePlan(rootID: originalPlan.rootID, rootIdentity: primary.identity, generation: UUID(), entries: entries, issues: issues,
                              policy: originalPlan.policy, additionalRoots: additionalRoots,
                              plannedDirectories: direction == .continueRenaming ? directories.pending : nil)
        return (plan, selected.operationID, undo ? nil : restorationOrigin.operationID)
    }

    private static func restorationOrigin(of selected: JournalContents, journals: [JournalContents]) throws -> JournalContents {
        var origin = selected
        var visited: Set<UUID> = []
        while let originID = origin.header.restorationOperationID {
            guard visited.insert(origin.operationID).inserted,
                  let recorded = journals.first(where: { $0.operationID == originID }),
                  originID != origin.operationID else {
                throw FileSystemError.corruptJournal("The recovery restoration lineage is missing or inconsistent.")
            }
            // The origin must be an ancestor, not an unrelated recovery branch in the same family.
            var ancestor = origin
            var ancestry: Set<UUID> = []
            while ancestor.operationID != originID,
                  ancestry.insert(ancestor.operationID).inserted,
                  let related = ancestor.header.relatedOperationID,
                  let prior = journals.first(where: { $0.operationID == related }) {
                ancestor = prior
            }
            guard ancestor.operationID == originID else {
                throw FileSystemError.corruptJournal("The restoration origin is outside the recorded recovery ancestry.")
            }
            origin = recorded
        }
        return origin
    }
}

private func physicalParentKey(_ parent: RenameDestination) -> String? {
    guard let identity = parent.parentIdentity else { return nil }
    return "\(identity.volumeUUID):\(identity.inode):\(identity.birthSeconds):\(identity.birthNanoseconds)"
}

private func resolvedDirectory(_ directory: RenameDestination, identities: [String: FileIdentity]) -> RenameDestination? {
    if directory.parentIdentity != nil { return directory }
    guard let identity = identities[directoryAddressKey(rootID: directory.rootID, components: directory.parentComponents)] else { return nil }
    return RenameDestination(rootID: directory.rootID, parentComponents: directory.parentComponents, parentIdentity: identity)
}

private func recoverDirectories(plan: RenamePlan, journals: [JournalContents], access: OperationAccess,
                                restoringUntouchedSources: Bool) throws -> (identities: [String: FileIdentity], pending: [PlannedDirectory]?) {
    // Before any media intent, Restore needs only the original sources. Unknown directories remain
    // untouched and are never adopted; resolving that operation permits a fresh explicit review.
    if restoringUntouchedSources { return ([:], nil) }
    var identities: [String: FileIdentity] = [:]
    for journal in journals {
        for record in journal.records where record.kind == "directoryOutcome" {
            guard let creation = record.directoryCreation, let identity = creation.createdIdentity else { continue }
            let components = creation.parent.parentComponents + [creation.leafName]
            let key = directoryAddressKey(rootID: creation.parent.rootID, components: components)
            if let previous = identities[key], !previous.matchesObject(identity, allowDeviceChange: true) {
                throw FileSystemError.corruptJournal("Related history records disagree about a created folder's identity.")
            }
            let root = try access.access(for: creation.parent.rootID)
            try root.verifyRoot()
            let created = try root.parent(components, expected: identity)
            try root.verifyParent(components, expected: identity, descriptor: created.value)
            identities[key] = identity
        }
    }
    let planned = (plan.plannedDirectories ?? []).sorted {
        $0.components.count == $1.components.count ? $0.id < $1.id : $0.components.count < $1.components.count
    }
    var pending: [PlannedDirectory] = []
    var absent: Set<String> = []
    for directory in planned {
        let root = try access.access(for: directory.rootID)
        try root.verifyRoot()
        let ancestor = try root.parent(directory.ancestorComponents, expected: directory.ancestorIdentity)
        try root.verifyParent(directory.ancestorComponents, expected: directory.ancestorIdentity, descriptor: ancestor.value)
        let key = directoryAddressKey(rootID: directory.rootID, components: directory.components)
        if identities[key] != nil { continue }
        var ancestorComponents = directory.ancestorComponents
        var ancestorIdentity = directory.ancestorIdentity
        if directory.components.count > ancestorComponents.count + 1 {
            for count in (ancestorComponents.count + 1)..<directory.components.count {
                let prefix = Array(directory.components.prefix(count))
                if let known = identities[directoryAddressKey(rootID: directory.rootID, components: prefix)] {
                    ancestorComponents = prefix; ancestorIdentity = known
                }
            }
        }
        let parentComponents = Array(directory.components.dropLast())
        let parentKey = directoryAddressKey(rootID: directory.rootID, components: parentComponents)
        if !absent.contains(parentKey) {
            let expectedParent = identities[parentKey] ?? ancestorIdentity
            let parent = try root.parent(parentComponents, expected: expectedParent)
            try root.verifyParent(parentComponents, expected: expectedParent, descriptor: parent.value)
            guard let leaf = directory.components.last, try leafStat(leaf, in: parent.value) == nil else {
                throw FileSystemError.failure("A planned folder exists without a verified creation outcome. Restore the unchanged sources or inspect it before reviewing a new plan.")
            }
        }
        absent.insert(key)
        pending.append(PlannedDirectory(rootID: directory.rootID, components: directory.components,
            ancestorComponents: ancestorComponents, ancestorIdentity: ancestorIdentity))
    }
    return (identities, pending.isEmpty ? nil : pending)
}
