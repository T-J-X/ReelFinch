import Foundation
import ReelFinchDomain

/// Owns one history store and rejects reentrant operations while its dedicated worker is busy.
public actor RenameCoordinator {
    private let directory: URL
    private let hooks: FileSystemHooks?
    private let worker = FileSystemWorker()
    private var storeLock: StoreLock?
    private var busy = false
    private var prepared: [UUID: PreparedRecovery] = [:]

    public init(journalDirectory: URL, hooks: FileSystemHooks? = nil) {
        directory = journalDirectory; self.hooks = hooks
    }

    public func scan(root: URL, request: ScanRequest, cancellation: FileOperationCancellation = FileOperationCancellation(),
                     progress: (@Sendable (ScanProgress) -> Void)? = nil) async throws -> ScanResult {
        try begin(); defer { busy = false }
        return try await withTaskCancellationHandler {
            try await worker.run { try Scanner.scan(root: root, request: request, cancellation: cancellation, progress: progress) }
        } onCancel: { cancellation.cancel() }
    }

    /// Refresh only included source folders for Preview Names. Review and Apply
    /// still perform their own preflight. This operation never opens a journal.
    public func previewOccupants(root: URL, rootID: UUID, expectedRoot: FileIdentity,
                                 files: [FileSnapshot], includedIDs: Set<UUID>, destinationOccupants: [DestinationOccupant],
                                 cancellation: FileOperationCancellation = FileOperationCancellation()) async throws -> [DestinationOccupant] {
        try begin(); defer { busy = false }
        return try await withTaskCancellationHandler {
            try await worker.run {
                if cancellation.isCancelled { throw FileSystemError.cancelled }
                let access = try RootAccess(url: root)
                return try PreviewSourceOccupancy.merge(rootID: rootID, expectedRoot: expectedRoot, actualRoot: access.identity,
                    files: files, includedIDs: includedIDs, destinationOccupants: destinationOccupants,
                    cancellation: cancellation) { parent in
                        guard let identity = parent.parentIdentity else { throw FileSystemError.failure("Rescan the source folder.") }
                        let directory = try access.parent(parent.parentComponents, expected: identity)
                        let names = try directoryListing(directory.value, cancellation: cancellation)
                        try access.verifyParent(parent.parentComponents, expected: identity, descriptor: directory.value)
                        return names
                    }
            }
        } onCancel: { cancellation.cancel() }
    }

    /// Inspects the selected destination and existing immediate child folders without creating anything.
    public func destinationInventory(root: URL, rootID: UUID,
                                     cancellation: FileOperationCancellation = FileOperationCancellation()) async throws -> DestinationInventory {
        try begin(); defer { busy = false }
        return try await withTaskCancellationHandler {
            try await worker.run { try DestinationDiscovery.inventory(root: root, rootID: rootID, cancellation: cancellation) }
        } onCancel: { cancellation.cancel() }
    }

    public func preflight(roots: [UUID: URL], plan: RenamePlan) async throws -> [PlanIssue] {
        guard let root = roots[plan.rootID] else { throw FileSystemError.failure("Grant access to the original source folder.") }
        return try await preflight(root: root, plan: plan, additionalRoots: roots)
    }

    /// Freezes exact existing ancestors and missing directory components without mutating media or folders.
    /// A selected category must still be the same directory each time a path traverses it.
    public func resolveDestinations(root: URL, rootID: UUID, requestedPaths: [[String]],
                                    requiredDirectories: [RenameDestination] = [],
                                    cancellation: FileOperationCancellation = FileOperationCancellation()) async throws -> DestinationInventory {
        try begin(); defer { busy = false }
        return try await withTaskCancellationHandler {
            try await worker.run {
                try DestinationDiscovery.resolve(root: root, rootID: rootID, requestedPaths: requestedPaths,
                    requiredDirectories: requiredDirectories, cancellation: cancellation)
            }
        } onCancel: { cancellation.cancel() }
    }

    public func preflight(root: URL, plan: RenamePlan, additionalRoots: [UUID: URL] = [:]) async throws -> [PlanIssue] {
        try begin(); defer { busy = false }
        try await acquireStore()
        let directory = directory
        let preparation = prepared[plan.id]
        let roots = additionalRoots.merging([plan.rootID: root]) { _, primary in primary }
        return try await worker.run {
            let history = try OperationHistory(Journal.all(directory: directory))
            let permitted: Set<UUID>
            do { permitted = try history.permittedOperations(for: plan, preparation: preparation) }
            catch { return [PlanIssue(code: "staleReview", message: error.localizedDescription)] }
            let access = try OperationAccess(roots: roots, plan: plan)
            var issues = try Preflight.check(access: access, plan: plan, allowStaging: preparation != nil)
            if history.requiresRecovery(before: plan, permitting: permitted) {
                issues.append(PlanIssue(code: "recoveryRequired", message: "Resolve this folder's interrupted operation in History before applying another plan."))
            }
            return issues
        }
    }

    public func execute(root: URL, plan: RenamePlan, cancellation: FileOperationCancellation = FileOperationCancellation(),
                        additionalRoots: [UUID: URL] = [:]) async throws -> ExecutionReport {
        try begin(); defer { busy = false }
        let store = try await acquireStore()
        let directory = directory
        let hooks = hooks
        let preparation = prepared[plan.id]
        if let preparation, preparation.digest != plan.digest { throw FileSystemError.failure("The reviewed recovery plan changed.") }
        let roots = additionalRoots.merging([plan.rootID: root]) { _, primary in primary }
        let result = try await withTaskCancellationHandler {
            try await worker.run {
                let history = try OperationHistory(Journal.all(directory: directory))
                let permitted = try history.permittedOperations(for: plan, preparation: preparation)
                guard !history.requiresRecovery(before: plan, permitting: permitted) else {
                    throw FileSystemError.failure("Resolve this folder's interrupted operation in History before applying another plan.")
                }
                let report = try Executor.execute(roots: roots, plan: plan, store: store, related: preparation?.operationID,
                                                  restorationOperationID: preparation?.restorationOperationID,
                                                  cancellation: cancellation, hooks: hooks)
                if report.isComplete, report.message == nil, let preparation {
                    // A durable child already resolves its ancestors. A failed
                    // compatibility marker must not erase a completed result or
                    // prevent the app from refreshing its inventory and History.
                    let prior = history.journals.filter { permitted.contains($0.operationID) && !$0.isResolved }
                    let ordered = prior.sorted { lhs, rhs in
                        if lhs.operationID == preparation.operationID { return rhs.operationID != preparation.operationID }
                        if rhs.operationID == preparation.operationID { return false }
                        return lhs.header.timestamp > rhs.header.timestamp
                    }
                    do {
                        for record in ordered {
                            let journal = try Journal(store: store, operationID: record.operationID, existing: record)
                            try journal.append(kind: "resolved", related: report.operationID)
                        }
                    } catch {
                        return ExecutionReport(operationID: report.operationID, entries: report.entries,
                            lastDurableSequence: report.lastDurableSequence, isComplete: true,
                            message: "The file changes completed. An earlier History entry could not be updated. \(error.localizedDescription)")
                    }
                }
                return report
            }
        } onCancel: { cancellation.cancel() }
        prepared.removeValue(forKey: plan.id)
        return result
    }

    public func execute(roots: [UUID: URL], plan: RenamePlan,
                        cancellation: FileOperationCancellation = FileOperationCancellation()) async throws -> ExecutionReport {
        guard let root = roots[plan.rootID] else { throw FileSystemError.failure("Grant access to the original source folder.") }
        return try await execute(root: root, plan: plan, cancellation: cancellation, additionalRoots: roots)
    }

    public func history() async throws -> [OperationSummary] {
        try begin(); defer { busy = false }
        try await acquireStore()
        let directory = directory
        return try await worker.run {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
            var readable: [JournalContents] = []
            var summaries: [OperationSummary] = []
            for url in files where url.pathExtension == "rflog" {
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else {
                    throw FileSystemError.corruptJournal("An unrecognized history filename needs manual inspection.")
                }
                do { readable.append(try Journal.read(directory: directory, operationID: id)) }
                catch {
                    summaries.append(OperationSummary(id: id, rootID: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)),
                        requiredRootIDs: [], rootIdentities: [:],
                        createdAt: (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast,
                        entries: [], outcomes: [], isComplete: false, isResolved: false, canReview: false,
                        message: "History needs manual inspection. \(error.localizedDescription) Evidence is retained. Automatic Apply remains blocked."))
                }
            }
            let history: OperationHistory?
            var blocked: String? = summaries.isEmpty ? nil : "Inspect the unreadable operation history before continuing."
            do { history = try OperationHistory(readable) }
            catch { history = nil; blocked = error.localizedDescription }
            for journal in readable {
                guard let plan = journal.header.plan else { continue }
                let resolved = history?.isResolved(journal) ?? journal.isResolved
                let reason = blocked ?? (resolved ? nil : history?.actionBlock(for: journal.operationID))
                summaries.append(OperationSummary(id: journal.operationID, rootID: plan.rootID,
                    requiredRootIDs: requiredRoots(plan),
                    rootIdentities: rootIdentities(plan, fallbackRootIdentity: journal.header.rootIdentity),
                    createdAt: journal.header.timestamp, entries: plan.entries, outcomes: journal.entryResults,
                    isComplete: journal.isComplete, isResolved: resolved, canReview: !resolved && reason == nil,
                    message: reason ?? journal.records.last(where: { $0.message != nil })?.message))
            }
            return summaries.sorted { $0.createdAt > $1.createdAt }
        }
    }

    public func recoveryPlan(root: URL, operationID: UUID, direction: RecoveryDirection,
                             additionalRoots: [UUID: URL] = [:]) async throws -> RenamePlan {
        try await prepare(root: root, operationID: operationID, direction: direction, undo: false, additionalRoots: additionalRoots)
    }

    public func undoPlan(root: URL, operationID: UUID, additionalRoots: [UUID: URL] = [:]) async throws -> RenamePlan {
        try await prepare(root: root, operationID: operationID, direction: .restoreOriginalNames, undo: true, additionalRoots: additionalRoots)
    }

    public func recoveryPlan(roots: [UUID: URL], operationID: UUID, direction: RecoveryDirection) async throws -> RenamePlan {
        try await prepare(root: nil, operationID: operationID, direction: direction, undo: false, additionalRoots: roots)
    }

    public func undoPlan(roots: [UUID: URL], operationID: UUID) async throws -> RenamePlan {
        try await prepare(root: nil, operationID: operationID, direction: .restoreOriginalNames, undo: true, additionalRoots: roots)
    }

    private func prepare(root: URL?, operationID: UUID, direction: RecoveryDirection, undo: Bool,
                         additionalRoots: [UUID: URL]) async throws -> RenamePlan {
        try begin(); defer { busy = false }
        try await acquireStore()
        let directory = directory
        let result = try await worker.run {
            let history = try OperationHistory(Journal.all(directory: directory))
            guard let plan = history.journals.first(where: { $0.operationID == operationID })?.header.plan else {
                throw FileSystemError.corruptJournal("The recorded plan is missing.")
            }
            var roots = additionalRoots
            if let root { roots[plan.rootID] = root }
            return try Recovery.plan(roots: roots, history: history, operationID: operationID, direction: direction, undo: undo)
        }
        prepared[result.0.id] = result.1
        return result.0
    }

    private func begin() throws { guard !busy else { throw FileSystemError.busy }; busy = true }
    @discardableResult
    private func acquireStore() async throws -> StoreLock {
        let directory = directory
        let current = storeLock
        let verified = try await worker.run {
            let lock = try current ?? StoreLock(directory: directory)
            _ = try lock.openDirectory()
            return lock
        }
        storeLock = verified
        return verified
    }
}
