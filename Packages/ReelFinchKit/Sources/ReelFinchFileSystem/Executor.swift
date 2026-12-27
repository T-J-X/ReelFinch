import Foundation
import Darwin
import ReelFinchDomain

enum Executor {
    static func execute(roots: [UUID: URL], plan: RenamePlan, store: StoreLock, related: UUID?, restorationOperationID: UUID?,
                        cancellation: FileOperationCancellation, hooks: FileSystemHooks?) throws -> ExecutionReport {
        let access = try OperationAccess(roots: roots, plan: plan)
        let issues = try Preflight.check(access: access, plan: plan, allowStaging: related != nil)
        guard issues.isEmpty else { throw FileSystemError.blocked(issues) }
        if cancellation.isCancelled { throw FileSystemError.cancelled }
        let operationID = UUID()
        let journal = try Journal(store: store, operationID: operationID, hooks: hooks)
        try journal.append(kind: "header", plan: plan, rootIdentity: access.primary.identity, related: related,
                           restorationOperationID: restorationOperationID)
        var results = Dictionary(uniqueKeysWithValues: plan.entries.map {
            ($0.id, EntryResult(id: $0.id, outcome: $0.isUnchanged ? .unchanged : .notStarted, message: nil))
        })
        var step = 0
        var touched: Set<UUID> = []
        var failure: String?
        var completed = false
        do {
            try hooks?.onEvent("afterPreflight", 0)
            let directoryIdentities = try PlannedDirectories.create(access: access, plan: plan, journal: journal,
                cancellation: cancellation, hooks: hooks)
            let entries = try resolvedEntries(plan: plan, directoryIdentities: directoryIdentities)
            let companions = related == nil ? CompanionCheckpoints(entries: entries) : nil
            for component in executionComponents(entries, caseSensitive: access.primary.caseSensitive) {
                if cancellation.isCancelled { failure = "Stopped at a completed group. Remaining files were not renamed."; break }
                // Keep a single open directory per exact reviewed address
                // for this group. Each source file still has its own handle.
                var parents: [HeldDirectory.Address: HeldDirectory] = [:]
                func hold(_ location: RenameDestination, _ access: RootAccess) throws -> HeldDirectory {
                    let address = HeldDirectory.Address(location)
                    if let existing = parents[address] {
                        try existing.verify()
                        return existing
                    }
                    let parent = try HeldDirectory(location: location, access: access)
                    parents[address] = parent
                    return parent
                }
                let held = try component.enumerated().map { index, entry in
                    let sourceAccess = try access.access(for: entry.source.rootID)
                    let destinationAccess = try access.access(for: entry.destinationRootID)
                    let sourceParent = try hold(sourceDirectory(entry.source), sourceAccess)
                    let destinationParent = try hold(destinationDirectory(entry), destinationAccess)
                    try verifySource(entry.source, leaf: entry.source.leafName, parent: sourceParent.descriptor.value, access: sourceAccess)
                    let file = try Descriptor(openat(sourceParent.descriptor.value, entry.source.leafName, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC))
                    guard entry.source.identity.matchesContent(objectIdentity(try descriptorStat(file.value), volume: sourceAccess.volume), allowDeviceChange: true) else {
                        throw FileSystemError.failure("A source changed while preparing its rename group.")
                    }
                    try verifySpelling(entry.source.leafName, descriptor: file.value)
                    return HeldEntry(entry: entry, sourceParent: sourceParent, destinationParent: destinationParent, file: file,
                                     temporary: ".reelfinch-\(operationID.uuidString)-\(step + index).tmp")
                }
                // An occupant may have arrived while creating folders or processing an earlier group.
                // Check every destination before hiding even the first source under a staging name.
                // Preflight requires one volume and distinct inodes. Lookup still verifies the full identity.
                let participants = Dictionary(uniqueKeysWithValues: held.map { ($0.entry.source.identity.inode, $0.entry.source) })
                for item in held { try item.verifyDestination(participants: participants) }
                var folders: [String: HeldDirectory] = [:]
                if companions != nil {
                    for item in held where item.entry.source.kind == .video || item.entry.source.kind == .sidecar {
                        folders[directoryKey(item.sourceParent.identity)] = item.sourceParent
                        folders[directoryKey(item.destinationParent.identity)] = item.destinationParent
                    }
                }
                func checkCompanions() throws {
                    for folder in folders.values { try folder.check(companions) }
                }
                try checkCompanions()
                for (index, item) in held.enumerated() {
                    touched.insert(item.entry.id)
                    step += 1
                    try move(item: item, from: item.entry.source.leafName, to: item.temporary,
                             toParent: item.sourceParent, journal: journal, step: step, hooks: hooks, companions: companions) {
                        if index == 0 {
                            for member in held { try member.verifyDestination(participants: participants) }
                            try checkCompanions()
                        } else {
                            try item.verifyDestination(participants: participants)
                        }
                    }
                    companions?.staged(item.entry, in: component)
                }
                for item in held {
                    step += 1
                    try move(item: item, from: item.temporary, to: item.entry.destinationLeaf,
                             toParent: item.destinationParent, journal: journal, step: step, hooks: hooks, companions: companions)
                    companions?.published(item.entry)
                    results[item.entry.id] = EntryResult(id: item.entry.id, outcome: .completed, message: nil)
                }
                try journal.append(kind: "componentComplete")
                companions?.finish(component)
                try hooks?.onEvent("afterComponent", step)
            }
            if failure == nil {
                try hooks?.onEvent("beforeComplete", step)
                try journal.append(kind: "complete")
                completed = true
                try hooks?.onEvent("afterComplete", step)
            } else {
                try journal.append(kind: "stopped", message: failure)
            }
        } catch {
            failure = error.localizedDescription
            for id in touched where results[id]?.outcome != .completed {
                results[id] = EntryResult(id: id, outcome: .recoveryRequired, message: failure)
            }
            // Do not append after an uncertain write/flush: it could turn a torn tail into interior corruption.
            // The last verified record and actual namespace are sufficient for restart reconciliation.
        }
        return ExecutionReport(operationID: operationID, entries: plan.entries.compactMap { results[$0.id] },
                               lastDurableSequence: journal.sequence, isComplete: completed, message: failure)
    }

    private static func move(item: HeldEntry, from: String, to: String, toParent: HeldDirectory,
                             journal: Journal, step: Int, hooks: FileSystemHooks?, companions: CompanionCheckpoints?,
                             beforeStaging: () throws -> Void = {}) throws {
        let fromParent = item.sourceParent
        try item.verifyBeforeMoving(from: from)
        try hooks?.onEvent("beforeIntent", step)
        try journal.append(kind: "intent", entry: item.entry, from: from, to: to,
                           fromParent: fromParent.location, toParent: toParent.location)
        try hooks?.onEvent("afterIntent", step)
        // The durable intent can take time to flush. Recheck both reviewed parents and the
        // named and open source afterwards. RENAME_EXCL and postchecks still cover later races.
        try hooks?.onEvent("beforeRename", step)
        try beforeStaging()
        let sourceKey = directoryKey(fromParent.identity)
        let targetKey = directoryKey(toParent.identity)
        try fromParent.check(companions)
        if targetKey != sourceKey { try toParent.check(companions) }
        // A changed folder can require a fresh listing. Revalidate the
        // durable intent and exact source after every potentially long read.
        try journal.verifyDurablePrefix()
        try item.verifyBeforeMoving(from: from)
        // Test only the unavoidable interval between the final check and the syscall.
        try hooks?.onEvent("atRenameSyscall", step)
        guard renameatx_np(fromParent.descriptor.value, from, toParent.descriptor.value, to, UInt32(RENAME_EXCL)) == 0 else {
            throw posixFailure("Exclusive move stopped without replacing a destination")
        }
        companions?.didMove(in: sourceKey, revision: fromParent.revision)
        if targetKey != sourceKey { companions?.didMove(in: targetKey, revision: toParent.revision) }
        try hooks?.onEvent("afterRename", step)
        try verifySource(item.entry.source, leaf: to, parent: toParent.descriptor.value,
                         access: toParent.access, parentComponents: toParent.location.parentComponents)
        guard item.entry.source.identity.matchesContent(objectIdentity(try descriptorStat(item.file.value), volume: toParent.access.volume), allowDeviceChange: true) else {
            throw FileSystemError.failure("The renamed source identity changed. Recovery is required.")
        }
        try fromParent.verify()
        try toParent.verify()
        try verifySpelling(to, descriptor: item.file.value)
        try synchronize(fromParent.descriptor.value, description: "source media directory", full: false)
        if sourceKey != targetKey {
            try synchronize(toParent.descriptor.value, description: "destination media directory", full: false)
        }
        try journal.append(kind: "outcome", entry: item.entry, from: from, to: to,
                           fromParent: fromParent.location, toParent: toParent.location)
    }
}

private struct HeldDirectory {
    /// A grant alias or byte-distinct component needs its own path checks
    /// even if the underlying directory identity matches.
    struct Address: Hashable {
        let root: UUID
        let path: [Data]
        let identity: FileIdentity?

        init(_ folder: RenameDestination) {
            root = folder.rootID
            path = folder.parentComponents.map { Data($0.utf8) }
            identity = folder.parentIdentity
        }
    }

    let location: RenameDestination
    let access: RootAccess
    let descriptor: Descriptor
    let identity: FileIdentity

    init(location: RenameDestination, access: RootAccess) throws {
        self.location = location; self.access = access
        guard let identity = location.parentIdentity else { throw FileSystemError.failure("The destination folder has no durable identity.") }
        self.identity = identity
        descriptor = try access.parent(location.parentComponents, expected: identity)
        try verify()
    }

    func verify() throws {
        try access.verifyParent(location.parentComponents, expected: identity, descriptor: descriptor.value)
    }

    func check(_ companions: CompanionCheckpoints?) throws {
        try companions?.check(location, revision: revision, listing: { try directoryListing(descriptor.value) })
    }

    func revision() throws -> CompanionRevision {
        let info = try descriptorStat(descriptor.value)
        return CompanionRevision(identity: objectIdentity(info, volume: access.volume),
                                 changeSeconds: Int64(info.st_ctimespec.tv_sec),
                                 changeNanoseconds: Int64(info.st_ctimespec.tv_nsec))
    }
}

private struct HeldEntry {
    let entry: RenameEntry
    let sourceParent: HeldDirectory
    let destinationParent: HeldDirectory
    let file: Descriptor
    let temporary: String

    func verifyBeforeMoving(from leaf: String) throws {
        try sourceParent.verify()
        try destinationParent.verify()
        try verifySource(entry.source, leaf: leaf, parent: sourceParent.descriptor.value, access: sourceParent.access)
        try verifySpelling(leaf, descriptor: file.value)
        let openIdentity = objectIdentity(try descriptorStat(file.value), volume: sourceParent.access.volume)
        guard entry.source.identity.matchesContent(openIdentity, allowDeviceChange: true) else {
            throw FileSystemError.failure("The open source changed during the operation.")
        }
    }

    /// A swap or spelling-only change can occupy a target with a verified member of this group.
    func verifyDestination(participants: [UInt64: FileSnapshot]) throws {
        try destinationParent.verify()
        guard let info = try leafStat(entry.destinationLeaf, in: destinationParent.descriptor.value) else { return }
        let occupant = objectIdentity(info, volume: destinationParent.access.volume)
        let caseSensitive = destinationParent.access.caseSensitive
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0,
              let source = participants[occupant.inode],
              source.identity.matchesContent(occupant, allowDeviceChange: true),
              source.parentIdentity.matchesObject(destinationParent.identity, allowDeviceChange: true),
              equivalentLeaf(source.leafName, caseSensitive: caseSensitive) ==
                  equivalentLeaf(entry.destinationLeaf, caseSensitive: caseSensitive) else {
            throw FileSystemError.failure("A destination became occupied. Check the group in History before continuing.")
        }
    }
}
