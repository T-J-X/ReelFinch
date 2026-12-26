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
    public func resolveDestinations(root: URL, rootID: UUID, requestedPaths: [[String]],
                                    cancellation: FileOperationCancellation = FileOperationCancellation()) async throws -> DestinationInventory {
        try begin(); defer { busy = false }
        return try await withTaskCancellationHandler {
            try await worker.run {
                try DestinationDiscovery.resolve(root: root, rootID: rootID, requestedPaths: requestedPaths, cancellation: cancellation)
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
            let access = try OperationAccess(roots: roots, plan: plan)
            var issues = try Preflight.check(access: access, plan: plan, allowStaging: preparation?.digest == plan.digest)
            let journals = try Journal.all(directory: directory)
            let permitted = preparation.map { Recovery.family(of: $0.operationID, journals: journals) } ?? []
            if journals.contains(where: { journal in operationOverlaps(plan, journal: journal) && !journal.isComplete && !journal.isResolved && !permitted.contains(journal.operationID) }) {
                issues.append(PlanIssue(code: "recoveryRequired", message: "Resolve this folder's interrupted operation in History before applying another plan."))
            }
            return issues
        }
    }

    public func execute(root: URL, plan: RenamePlan, cancellation: FileOperationCancellation = FileOperationCancellation(),
                        additionalRoots: [UUID: URL] = [:]) async throws -> ExecutionReport {
        try begin(); defer { busy = false }
        try await acquireStore()
        let directory = directory
        let hooks = hooks
        let preparation = prepared[plan.id]
        if let preparation, preparation.digest != plan.digest { throw FileSystemError.failure("The reviewed recovery plan changed.") }
        let roots = additionalRoots.merging([plan.rootID: root]) { _, primary in primary }
        let result = try await withTaskCancellationHandler {
            try await worker.run {
                let journals = try Journal.all(directory: directory)
                let permitted = preparation.map { Recovery.family(of: $0.operationID, journals: journals) } ?? []
                guard !journals.contains(where: { journal in operationOverlaps(plan, journal: journal) && !journal.isComplete && !journal.isResolved && !permitted.contains(journal.operationID) }) else {
                    throw FileSystemError.failure("Resolve this folder's interrupted operation in History before applying another plan.")
                }
                let report = try Executor.execute(roots: roots, plan: plan, directory: directory, related: preparation?.operationID,
                                                  restorationOperationID: preparation?.restorationOperationID,
                                                  cancellation: cancellation, hooks: hooks)
                if report.isComplete, preparation != nil {
                    for id in permitted where id != preparation?.operationID {
                        let prior = try Journal.read(directory: directory, operationID: id)
                        if !prior.isResolved {
                            let journal = try Journal(directoryURL: directory, operationID: id, existing: prior)
                            try journal.append(kind: "resolved", related: report.operationID)
                        }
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
            return try files.filter { $0.pathExtension == "rflog" }.map { url in
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else {
                    throw FileSystemError.corruptJournal("An unrecognized history filename needs manual inspection.")
                }
                do {
                    let journal = try Journal.read(directory: directory, operationID: id)
                    return OperationSummary(id: journal.operationID, rootID: journal.header.plan!.rootID,
                                 requiredRootIDs: requiredRoots(journal.header.plan!),
                                 rootIdentities: rootIdentities(journal.header.plan!, fallbackRootIdentity: journal.header.rootIdentity),
                                 createdAt: journal.header.timestamp, entries: journal.header.plan!.entries, outcomes: journal.entryResults,
                                 isComplete: journal.isComplete, isResolved: journal.isResolved,
                                 message: journal.records.last(where: { $0.message != nil })?.message)
                } catch {
                    return OperationSummary(id: id, rootID: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)),
                                            requiredRootIDs: [], rootIdentities: [:], createdAt: (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast,
                                            entries: [], outcomes: [], isComplete: false, isResolved: false,
                                            message: "History needs manual inspection. \(error.localizedDescription) Evidence is retained; automatic Apply remains blocked.")
                }
            }.sorted { $0.createdAt > $1.createdAt }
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
            let selected = try Journal.read(directory: directory, operationID: operationID)
            guard let plan = selected.header.plan else { throw FileSystemError.corruptJournal("The recorded plan is missing.") }
            var roots = additionalRoots
            if let root { roots[plan.rootID] = root }
            return try Recovery.plan(roots: roots, directory: directory, operationID: operationID, direction: direction, undo: undo)
        }
        prepared[result.0.id] = PreparedRecovery(operationID: result.1, digest: result.0.digest, restorationOperationID: result.2)
        return result.0
    }

    private func begin() throws { guard !busy else { throw FileSystemError.busy }; busy = true }
    private func acquireStore() async throws {
        if storeLock == nil {
            let directory = directory
            storeLock = try await worker.run { try StoreLock(directory: directory) }
        }
    }
}

private struct PreparedRecovery: Sendable {
    let operationID: UUID
    let digest: String
    let restorationOperationID: UUID?
}

private func requiredRoots(_ plan: RenamePlan) -> [UUID] {
    [plan.rootID] + (plan.additionalRoots ?? []).map(\.id).sorted { $0.uuidString < $1.uuidString }
}

private func rootIdentities(_ plan: RenamePlan, fallbackRootIdentity: FileIdentity?) -> [UUID: FileIdentity] {
    var result: [UUID: FileIdentity] = [:]
    if let identity = plan.rootIdentity ?? fallbackRootIdentity { result[plan.rootID] = identity }
    for root in plan.additionalRoots ?? [] { result[root.id] = root.identity }
    return result
}

/// Includes physical parents so a new grant for a destination subfolder cannot evade recovery.
private func operationOverlaps(_ plan: RenamePlan, journal: JournalContents) -> Bool {
    guard let previous = journal.header.plan else { return true }
    if !Set(requiredRoots(plan)).isDisjoint(with: requiredRoots(previous)) { return true }
    func identities(_ value: RenamePlan, fallbackRootIdentity: FileIdentity? = nil) -> [FileIdentity] {
        [value.rootIdentity ?? fallbackRootIdentity].compactMap { $0 } + (value.additionalRoots ?? []).map(\.identity) +
            value.entries.flatMap { [$0.source.parentIdentity, $0.destinationParentIdentity].compactMap { $0 } } +
            (value.plannedDirectories ?? []).map(\.ancestorIdentity)
    }
    let previousIdentities = Set((identities(previous, fallbackRootIdentity: journal.header.rootIdentity) +
        Array(journal.directoryIdentities.values)).map(directoryKey))
    return identities(plan).contains { previousIdentities.contains(directoryKey($0)) }
}
