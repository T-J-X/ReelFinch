import Foundation
import ReelFinchDomain

/// A preview grants no standing authority. It is valid only while the reviewed
/// lineage and every other operation on the same changed objects remain current.
struct RecoveryReview: Equatable, Sendable {
    let operationID: UUID
    let undo: Bool
    let familyIDs: Set<UUID>
    fileprivate let versions: [UUID: HistoryVersion]
}

private struct HistoryVersion: Equatable, Sendable {
    let digest: String
    let sequence: Int
    let validBytes: Int
    let storageIdentity: FileIdentity?
}

struct PreparedRecovery: Sendable {
    let review: RecoveryReview
    let digest: String
    let restorationOperationID: UUID?
    var operationID: UUID { review.operationID }
}

/// Read-only interpretation of durable history. A child may complete just
/// before a crash prevents its parent's trailing resolution marker.
struct OperationHistory: Sendable {
    private struct Family: Sendable {
        let members: [JournalContents]
        let changedObjects: Set<String>
        let outstandingObjects: Set<String>
        var latest: JournalContents { members[members.count - 1] }
    }

    let journals: [JournalContents]
    private var families: [Family] = []
    private var familyIndex: [UUID: Int] = [:]
    private var objectFamilies: [String: Set<Int>] = [:]
    private var resolved: Set<UUID> = []
    private var usedPlans: Set<UUID> = []

    init(_ journals: [JournalContents]) throws {
        self.journals = journals
        var successors: [UUID: JournalContents] = [:]
        var seen: Set<UUID> = []
        for journal in journals {
            guard seen.insert(journal.operationID).inserted, let plan = journal.header.plan,
                  plan.validateDigest(), let root = journal.header.rootIdentity,
                  plan.rootIdentity?.matchesObject(root, allowDeviceChange: true) != false else {
                throw FileSystemError.corruptJournal("A reviewed history plan or folder identity is invalid.")
            }
            usedPlans.insert(plan.id)
            if let parent = journal.header.relatedOperationID {
                guard successors.updateValue(journal, forKey: parent) == nil else {
                    throw FileSystemError.corruptJournal("History contains competing recovery branches. Inspect the recorded operations.")
                }
            }
            if journal.isComplete && !journal.entryResults.allSatisfy({ $0.outcome == .completed || $0.outcome == .unchanged }) {
                throw FileSystemError.corruptJournal("A completed history record lacks a verified final location.")
            }
        }
        for first in journals where first.header.relatedOperationID == nil {
            let index = families.count
            var members: [JournalContents] = []
            var changed: Set<String> = []
            var next: JournalContents? = first
            while let current = next {
                if let origin = current.header.restorationOperationID, familyIndex[origin] != index {
                    throw FileSystemError.corruptJournal("A recovery refers to an unavailable restoration origin.")
                }
                if let previous = members.last { try Self.validateLink(previous, current) }
                familyIndex[current.operationID] = index
                members.append(current)
                for entry in current.header.plan!.entries where !entry.isUnchanged {
                    changed.insert(directoryKey(entry.source.identity))
                }
                next = successors[current.operationID]
            }

            // An explicit marker may refer to a later grandchild, following another interruption.
            var completed: Set<UUID> = []
            for member in members.reversed() {
                for marker in member.records where marker.kind == "resolved" {
                    guard let related = marker.relatedOperationID, completed.contains(related) else {
                        throw FileSystemError.corruptJournal("A history resolution has no matching completed recovery.")
                    }
                }
                if !completed.isEmpty { resolved.insert(member.operationID) }
                if member.isComplete { completed.insert(member.operationID) }
            }
            let outstanding = try Self.outstandingObjects(first: first, latest: members[members.count - 1], changed: changed)
            families.append(Family(members: members, changedObjects: changed, outstandingObjects: outstanding))
            for key in changed { objectFamilies[key, default: []].insert(index) }
        }
        guard familyIndex.count == journals.count else {
            throw FileSystemError.corruptJournal("A recovery parent is missing or the recorded history contains a cycle.")
        }
    }

    func isResolved(_ journal: JournalContents) -> Bool { resolved.contains(journal.operationID) }

    func actionBlock(for operationID: UUID) -> String? {
        guard let index = familyIndex[operationID] else { return "The selected history record is unavailable." }
        let family = families[index]
        guard family.latest.operationID == operationID else {
            return "A later related operation exists. Review its current state in History."
        }
        for key in family.changedObjects {
            for other in objectFamilies[key] ?? [] where other != index {
                let dependency = families[other]
                if dependency.outstandingObjects.contains(key),
                   dependency.latest.header.timestamp >= family.latest.header.timestamp {
                    return "A newer operation affects this file. Review the newer operation in History first."
                }
            }
        }
        return nil
    }

    func review(of operationID: UUID, undo: Bool) throws -> RecoveryReview {
        if let reason = actionBlock(for: operationID) { throw FileSystemError.failure(reason) }
        guard let index = familyIndex[operationID], families[index].latest.isComplete == undo else {
            throw FileSystemError.failure(undo ? "Undo requires an unresolved completed operation." :
                "Recovery requires a current interrupted operation.")
        }
        let selected = families[index]
        var dependencies: Set<Int> = [index]
        for key in selected.changedObjects { dependencies.formUnion(objectFamilies[key] ?? []) }
        var versions: [UUID: HistoryVersion] = [:]
        for dependency in dependencies {
            for member in families[dependency].members {
                versions[member.operationID] = HistoryVersion(digest: member.header.plan!.digest,
                    sequence: member.records.count, validBytes: member.validBytes, storageIdentity: member.storageIdentity)
            }
        }
        return RecoveryReview(operationID: operationID, undo: undo,
                              familyIDs: Set(selected.members.map(\.operationID)), versions: versions)
    }

    /// Called again just before execution under the store lock, even for a previously preflighted plan.
    func permittedOperations(for plan: RenamePlan, preparation: PreparedRecovery?) throws -> Set<UUID> {
        guard !usedPlans.contains(plan.id) else {
            throw FileSystemError.failure("This preview has already been used. Review the current operation in History.")
        }
        guard let preparation else { return [] }
        let current = try review(of: preparation.operationID, undo: preparation.review.undo)
        guard current == preparation.review, plan.digest == preparation.digest, plan.validateDigest() else {
            throw FileSystemError.failure("History or the reviewed recovery plan changed. Prepare a new preview.")
        }
        return current.familyIDs
    }

    func requiresRecovery(before plan: RenamePlan, permitting permitted: Set<UUID>) -> Bool {
        journals.contains {
            !$0.isComplete && !isResolved($0) && !permitted.contains($0.operationID) && operationOverlaps(plan, journal: $0)
        }
    }

    /// Identity membership is stable through recovery, even when grants overlap,
    /// a device is remounted, or a legacy header supplies the primary root.
    private static func validateLink(_ parent: JournalContents, _ child: JournalContents) throws {
        let before = parent.header.plan!, after = child.header.plan!
        let roots = rootIdentities(before, fallbackRootIdentity: parent.header.rootIdentity)
        let currentRoots = rootIdentities(after, fallbackRootIdentity: child.header.rootIdentity)
        guard before.rootID == after.rootID, requiredRoots(before) == requiredRoots(after),
              roots.allSatisfy({ id, previous in currentRoots[id]?.matchesObject(previous, allowDeviceChange: true) == true }),
              before.entries.count == after.entries.count else {
            throw FileSystemError.corruptJournal("Related operations have different grants or file membership.")
        }
        var files: [String: FileSnapshot] = [:]
        for entry in before.entries { files[directoryKey(entry.source.identity)] = entry.source }
        for entry in after.entries {
            guard let previous = files.removeValue(forKey: directoryKey(entry.source.identity)),
                  previous.kind == entry.source.kind,
                  previous.identity.matchesContent(entry.source.identity, allowDeviceChange: true) else {
                throw FileSystemError.corruptJournal("A related operation has inconsistent file identity evidence.")
            }
        }
    }

    /// A completed independent Undo back to the exact original addresses permits
    /// a *new* earlier review. It still invalidates previews made before that trip.
    private static func outstandingObjects(first: JournalContents, latest: JournalContents,
                                           changed: Set<String>) throws -> Set<String> {
        guard latest.isComplete, first.operationID != latest.operationID else { return changed }
        var original: [String: FileSnapshot] = [:]
        for entry in first.header.plan!.entries { original[directoryKey(entry.source.identity)] = entry.source }
        var outstanding = changed
        let created = latest.directoryIdentities
        for entry in latest.header.plan!.entries {
            let key = directoryKey(entry.source.identity)
            guard let start = original[key], let parent = entry.destinationParentIdentity ??
                created[directoryAddressKey(rootID: entry.destinationRootID, components: entry.destinationParentComponents)] else {
                throw FileSystemError.corruptJournal("A completed recovery lacks its recorded parent directory.")
            }
            if start.parentIdentity.matchesObject(parent, allowDeviceChange: true),
               start.leafName.utf8.elementsEqual(entry.destinationLeaf.utf8) {
                outstanding.remove(key)
            }
        }
        return outstanding
    }
}

func requiredRoots(_ plan: RenamePlan) -> [UUID] {
    [plan.rootID] + (plan.additionalRoots ?? []).map(\.id).sorted { $0.uuidString < $1.uuidString }
}

func rootIdentities(_ plan: RenamePlan, fallbackRootIdentity: FileIdentity?) -> [UUID: FileIdentity] {
    var result: [UUID: FileIdentity] = [:]
    if let identity = plan.rootIdentity ?? fallbackRootIdentity { result[plan.rootID] = identity }
    for root in plan.additionalRoots ?? [] { result[root.id] = root.identity }
    return result
}

/// Bind unresolved work to the grants, physical parents and individual media objects.
/// Moving a reviewed source to another grant cannot evade a pending recovery.
private func operationOverlaps(_ plan: RenamePlan, journal: JournalContents) -> Bool {
    guard let previous = journal.header.plan else { return true }
    if !Set(requiredRoots(plan)).isDisjoint(with: requiredRoots(previous)) { return true }
    func identities(_ value: RenamePlan, fallbackRootIdentity: FileIdentity? = nil) -> [FileIdentity] {
        var identities = [value.rootIdentity ?? fallbackRootIdentity].compactMap { $0 }
        identities.append(contentsOf: (value.additionalRoots ?? []).map(\.identity))
        identities.append(contentsOf: (value.plannedDirectories ?? []).map(\.ancestorIdentity))
        for entry in value.entries {
            identities.append(entry.source.identity)
            identities.append(entry.source.parentIdentity)
            if let destination = entry.destinationParentIdentity { identities.append(destination) }
        }
        return identities
    }
    let previousIdentities = Set((identities(previous, fallbackRootIdentity: journal.header.rootIdentity) +
        Array(journal.directoryIdentities.values)).map(directoryKey))
    return identities(plan).contains { previousIdentities.contains(directoryKey($0)) }
}

/// Interrupted operations can be reconciled at any recorded step. An Undo
/// must start exactly where its completed forward operation placed each file.
func isRecordedDestination(_ location: RecordedFileLocation, for entry: RenameEntry,
                           created: [String: FileIdentity]) -> Bool {
    guard let actual = location.parent.parentIdentity, let expected = entry.destinationParentIdentity ??
        created[directoryAddressKey(rootID: entry.destinationRootID, components: entry.destinationParentComponents)] else {
        return false
    }
    return actual.matchesObject(expected, allowDeviceChange: true) && location.leafName.utf8.elementsEqual(entry.destinationLeaf.utf8)
}
