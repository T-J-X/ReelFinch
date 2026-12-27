import Foundation
import Synchronization
import ReelFinchDomain

/// Explicit cancellation shared with the dedicated filesystem worker.
public final class FileOperationCancellation: Sendable {
    private let state = Mutex(false)
    public init() {}
    public func cancel() { state.withLock { $0 = true } }
    public var isCancelled: Bool { state.withLock { $0 } }
}

public struct ScanRequest: Sendable {
    public let rootID: UUID
    public let recursive: Bool
    public let extensions: Set<String>
    public init(rootID: UUID, recursive: Bool = true, extensions: Set<String> = Self.supportedExtensions) {
        self.rootID = rootID; self.recursive = recursive; self.extensions = extensions
    }
    public static let videoExtensions = SidecarAssociator.videoExtensions
    /// Eligible audio filename extensions; scanning does not decode or modify embedded audio metadata.
    public static let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "alac", "aiff", "aif", "wav", "ogg", "opus"]
    public static let sidecarExtensions = SidecarAssociator.sidecarExtensions
    public static let supportedExtensions = videoExtensions.union(audioExtensions).union(sidecarExtensions)
}

public struct ScanProgress: Sendable {
    public let files: [FileSnapshot]
    public let inspectedCount: Int
}

public struct ScanResult: Sendable {
    public let rootIdentity: FileIdentity
    public let rootID: UUID
    public let generation: UUID
    public let files: [FileSnapshot]
    public let skippedCount: Int
    public let issues: [String]
    public let isComplete: Bool
    public let applyEligibility: String?
    public let caseSensitive: Bool
}

/// A reviewed destination directory and every name occupying it at discovery time.
public struct DestinationDirectory: Sendable, Identifiable {
    public let destination: RenameDestination
    public let occupantNames: [String]
    /// Exact UTF-8 leaf names of directories among the occupants. Never infer
    /// folder status from the absence or spelling of a filename extension.
    public let directoryNames: Set<Data>

    init(destination: RenameDestination, listing: (leaves: [String], directories: Set<Data>)) {
        self.destination = destination
        occupantNames = listing.leaves
        directoryNames = listing.directories
    }

    public var occupants: [DestinationOccupant] {
        occupantNames.map { DestinationOccupant(destination: destination, leafName: $0,
                                                 isDirectory: directoryNames.contains(Data($0.utf8))) }
    }

    public var id: String { destination.rootID.uuidString + "/" + destination.parentComponents.joined(separator: "/") }
}

/// Read-only destination evidence, including explicitly requested missing directory paths.
public struct DestinationInventory: Sendable {
    public let rootID: UUID
    public let rootIdentity: FileIdentity
    public let directories: [DestinationDirectory]
    public let plannedDirectories: [PlannedDirectory]
    public let applyEligibility: String?
    public let caseSensitive: Bool
}

/// Categories chosen by the user are existing objects, even when the title
/// below one still needs to be created. Check each traversed prefix because
/// the final inventory only returns the requested endpoints.
struct RequiredDestinationDirectories: Sendable {
    private var byPath: [[String]: RenameDestination] = [:]
    private static let changed = FileSystemError.failure("A selected category folder changed. Choose the destination again.")

    init(rootID: UUID, expected: [RenameDestination]) throws {
        for directory in expected {
            guard directory.rootID == rootID, let identity = directory.parentIdentity,
                  !identity.volumeUUID.isEmpty else { throw Self.changed }
            // Two media kinds may intentionally share one category.
            try verify(directory.parentComponents, identity: identity)
            byPath[directory.parentComponents] = directory
        }
    }

    func verify(_ components: [String], identity: FileIdentity?) throws {
        guard !byPath.isEmpty, let selected = byPath[components] else { return }
        guard let identity, let expected = selected.parentIdentity,
              expected.matchesObject(identity, allowDeviceChange: true),
              selected.parentComponents.elementsEqual(components, by: { $0.utf8.elementsEqual($1.utf8) })
        else { throw Self.changed }
    }
}

/// A journaled location relative to a separately granted and identity-verified root.
public struct RecordedFileLocation: Codable, Sendable, Hashable {
    public let parent: RenameDestination
    public let leafName: String
    public init(parent: RenameDestination, leafName: String) {
        self.parent = parent; self.leafName = leafName
    }
}

public enum EntryOutcome: String, Codable, Sendable { case unchanged, completed, notStarted, failed, recoveryRequired }
public struct EntryResult: Codable, Sendable, Identifiable {
    public let id: UUID
    public let outcome: EntryOutcome
    public let message: String?
    /// The last recorded verified leaf, which is historical evidence rather than a current-location guarantee.
    public let lastRecordedLeaf: String?
    /// Full location for destination-aware journals; absent from legacy leaf-only observations.
    public let lastRecordedLocation: RecordedFileLocation?

    public init(id: UUID, outcome: EntryOutcome, message: String? = nil, lastRecordedLeaf: String? = nil,
                lastRecordedLocation: RecordedFileLocation? = nil) {
        self.id = id; self.outcome = outcome; self.message = message; self.lastRecordedLeaf = lastRecordedLeaf
        self.lastRecordedLocation = lastRecordedLocation
    }
}
public struct ExecutionReport: Codable, Sendable {
    public let operationID: UUID
    public let entries: [EntryResult]
    public let lastDurableSequence: Int
    public let isComplete: Bool
    public let message: String?
}
public enum RecoveryDirection: String, Sendable { case continueRenaming, restoreOriginalNames }
public struct OperationSummary: Identifiable, Sendable {
    public let id: UUID
    public let rootID: UUID
    /// Every grant needed to reconcile the operation, including its original destination.
    public let requiredRootIDs: [UUID]
    /// Frozen root evidence used to validate reauthorization before replacing a saved grant.
    public let rootIdentities: [UUID: FileIdentity]
    public let createdAt: Date
    public let entries: [RenameEntry]
    /// Per-entry observations projected from verified journal frames in the original plan's row order.
    public let outcomes: [EntryResult]
    public let isComplete: Bool
    public let isResolved: Bool
    /// False for superseded, corrupt or dependent operations. Revalidated at Apply.
    public let canReview: Bool
    public let message: String?
}

/// Fault events run on the serial worker and exist to qualify crash boundaries with disposable fixtures.
public struct FileSystemHooks: Sendable {
    public let onEvent: @Sendable (String, Int) throws -> Void
    public init(onEvent: @escaping @Sendable (String, Int) throws -> Void) { self.onEvent = onEvent }
}

public enum FileSystemError: Error, LocalizedError, Sendable {
    case busy, cancelled, failure(String), blocked([PlanIssue]), corruptJournal(String)
    public var errorDescription: String? {
        switch self {
        case .busy: "Another filesystem operation is running."
        case .cancelled: "The operation was cancelled."
        case .failure(let value), .corruptJournal(let value): value
        case .blocked(let issues): issues.map(\.message).joined(separator: "\n")
        }
    }
}

struct FileSystemWorker: Sendable {
    private let queue = DispatchQueue(label: "app.reelfinch.filesystem", qos: .userInitiated)
    func run<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try operation() }) }
        }
    }
}
