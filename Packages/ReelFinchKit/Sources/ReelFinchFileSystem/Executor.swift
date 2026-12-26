import Foundation
import Darwin
import ReelFinchDomain

enum Executor {
    static func execute(roots: [UUID: URL], plan: RenamePlan, directory: URL, related: UUID?, restorationOperationID: UUID?,
                        cancellation: FileOperationCancellation, hooks: FileSystemHooks?) throws -> ExecutionReport {
        let access = try OperationAccess(roots: roots, plan: plan)
        let issues = try Preflight.check(access: access, plan: plan, allowStaging: related != nil)
        guard issues.isEmpty else { throw FileSystemError.blocked(issues) }
        if cancellation.isCancelled { throw FileSystemError.cancelled }
        let operationID = UUID()
        let journal = try Journal(directoryURL: directory, operationID: operationID, hooks: hooks)
        try journal.append(kind: "header", plan: plan, rootIdentity: access.primary.identity, related: related,
                           restorationOperationID: restorationOperationID)
        var results = Dictionary(uniqueKeysWithValues: plan.entries.map {
            ($0.id, EntryResult(id: $0.id, outcome: $0.isUnchanged ? .unchanged : .notStarted, message: nil))
        })
        var step = 0
        var touched: Set<UUID> = []
        var failure: String?
        do {
            try hooks?.onEvent("afterPreflight", 0)
            let directoryIdentities = try PlannedDirectories.create(access: access, plan: plan, journal: journal,
                cancellation: cancellation, hooks: hooks)
            let entries = try resolvedEntries(plan: plan, directoryIdentities: directoryIdentities)
            for component in executionComponents(entries, caseSensitive: access.primary.caseSensitive) {
                if cancellation.isCancelled { failure = "Stopped at a completed group. Remaining files were not renamed."; break }
                let held = try component.enumerated().map { index, entry in
                    let sourceAccess = try access.access(for: entry.source.rootID)
                    let destinationAccess = try access.access(for: entry.destinationRootID)
                    let sourceParent = try HeldDirectory(location: sourceDirectory(entry.source), access: sourceAccess)
                    let destinationParent = try HeldDirectory(location: destinationDirectory(entry), access: destinationAccess)
                    try verifySource(entry.source, leaf: entry.source.leafName, parent: sourceParent.descriptor.value, access: sourceAccess)
                    let file = try Descriptor(openat(sourceParent.descriptor.value, entry.source.leafName, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC))
                    guard entry.source.identity.matchesContent(objectIdentity(try descriptorStat(file.value), volume: sourceAccess.volume), allowDeviceChange: true) else {
                        throw FileSystemError.failure("A source changed while preparing its rename group.")
                    }
                    return HeldEntry(entry: entry, sourceParent: sourceParent, destinationParent: destinationParent, file: file,
                                     temporary: ".reelfinch-\(operationID.uuidString)-\(step + index).tmp")
                }
                for item in held {
                    touched.insert(item.entry.id)
                    step += 1
                    try move(item: item, from: item.entry.source.leafName, fromParent: item.sourceParent,
                             to: item.temporary, toParent: item.sourceParent, journal: journal, step: step, hooks: hooks)
                }
                for item in held {
                    step += 1
                    try move(item: item, from: item.temporary, fromParent: item.sourceParent,
                             to: item.entry.destinationLeaf, toParent: item.destinationParent, journal: journal, step: step, hooks: hooks)
                    results[item.entry.id] = EntryResult(id: item.entry.id, outcome: .completed, message: nil)
                }
                try journal.append(kind: "componentComplete")
                try hooks?.onEvent("afterComponent", step)
            }
            if failure == nil {
                try hooks?.onEvent("beforeComplete", step)
                try journal.append(kind: "complete")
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
        let isComplete = failure == nil
        if isComplete, let related {
            let previous = try Journal.read(directory: directory, operationID: related)
            let previousJournal = try Journal(directoryURL: directory, operationID: related, existing: previous)
            try previousJournal.append(kind: "resolved", related: operationID)
        }
        return ExecutionReport(operationID: operationID, entries: plan.entries.compactMap { results[$0.id] },
                               lastDurableSequence: journal.sequence, isComplete: isComplete, message: failure)
    }

    private static func move(item: HeldEntry, from: String, fromParent: HeldDirectory,
                             to: String, toParent: HeldDirectory, journal: Journal, step: Int,
                             hooks: FileSystemHooks?) throws {
        try fromParent.verify()
        try toParent.verify()
        try verifySource(item.entry.source, leaf: from, parent: fromParent.descriptor.value,
                         access: fromParent.access, parentComponents: fromParent.location.parentComponents)
        guard item.entry.source.identity.matchesContent(objectIdentity(try descriptorStat(item.file.value), volume: fromParent.access.volume), allowDeviceChange: true) else {
            throw FileSystemError.failure("The open source changed during the operation.")
        }
        try hooks?.onEvent("beforeIntent", step)
        try journal.append(kind: "intent", entry: item.entry, from: from, to: to,
                           fromParent: fromParent.location, toParent: toParent.location)
        try hooks?.onEvent("afterIntent", step)
        try hooks?.onEvent("beforeRename", step)
        guard renameatx_np(fromParent.descriptor.value, from, toParent.descriptor.value, to, UInt32(RENAME_EXCL)) == 0 else {
            throw posixFailure("Exclusive move stopped without replacing a destination")
        }
        try hooks?.onEvent("afterRename", step)
        try verifySource(item.entry.source, leaf: to, parent: toParent.descriptor.value,
                         access: toParent.access, parentComponents: toParent.location.parentComponents)
        guard item.entry.source.identity.matchesContent(objectIdentity(try descriptorStat(item.file.value), volume: toParent.access.volume), allowDeviceChange: true) else {
            throw FileSystemError.failure("The renamed source identity changed. Recovery is required.")
        }
        try fromParent.verify()
        try toParent.verify()
        guard Array(try descriptorLeaf(item.file.value).utf8) == Array(to.utf8) else {
            throw FileSystemError.failure("The final filename spelling could not be verified.")
        }
        try synchronize(fromParent.descriptor.value, description: "source media directory", full: false)
        if directoryKey(fromParent.identity) != directoryKey(toParent.identity) {
            try synchronize(toParent.descriptor.value, description: "destination media directory", full: false)
        }
        try journal.append(kind: "outcome", entry: item.entry, from: from, to: to,
                           fromParent: fromParent.location, toParent: toParent.location)
    }
}

private struct HeldDirectory {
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
}

private struct HeldEntry {
    let entry: RenameEntry
    let sourceParent: HeldDirectory
    let destinationParent: HeldDirectory
    let file: Descriptor
    let temporary: String
}
