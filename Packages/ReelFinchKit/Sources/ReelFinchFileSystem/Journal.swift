import Foundation
import Darwin
import ReelFinchDomain

final class StoreLock: Sendable {
    private let descriptor: Int32
    private let url: URL
    private let identity: FileIdentity

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let folder = try Descriptor(open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        let anchor = objectIdentity(try descriptorStat(folder.value), volume: "history")
        let lock = openat(folder.value, ".lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard lock >= 0 else { throw posixFailure("Cannot open history lock") }
        do {
            let info = try descriptorStat(lock)
            guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
                throw FileSystemError.failure("The history lock must be an ordinary file without additional links.")
            }
            guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
                throw FileSystemError.failure("Another ReelFinch instance owns this history store.")
            }
        } catch {
            close(lock)
            throw error
        }
        descriptor = lock
        identity = anchor
        url = directory
    }

    /// A lock on a displaced inode cannot protect the store at the configured path.
    func openDirectory() throws -> Descriptor {
        let folder = try Descriptor(open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        try verify(folder.value)
        return folder
    }

    func verify(_ folder: Int32) throws {
        var configured = stat()
        let held = try descriptorStat(descriptor)
        guard lstat(url.path, &configured) == 0, configured.st_mode & S_IFMT == S_IFDIR,
              identity.matchesObject(objectIdentity(configured, volume: "history")),
              identity.matchesObject(objectIdentity(try descriptorStat(folder), volume: "history")),
              held.st_nlink == 1, let named = try leafStat(".lock", in: folder),
              named.st_mode & S_IFMT == S_IFREG, named.st_nlink == 1,
              objectIdentity(held, volume: "history").matchesObject(objectIdentity(named, volume: "history")) else {
            throw FileSystemError.failure("The History directory or its lock changed. Verify the original history store before continuing.")
        }
    }

    deinit { flock(descriptor, LOCK_UN); close(descriptor) }
}

final class Journal {
    private let store: StoreLock
    let descriptor: Descriptor
    let directory: Descriptor
    let operationID: UUID
    private(set) var sequence: Int
    private var byteCount: Int
    private var durableIdentity: FileIdentity
    private var finalName: String { operationID.uuidString + ".rflog" }
    private var pendingName: String { operationID.uuidString + ".pending" }
    private(set) var schema: Int
    let hooks: FileSystemHooks?

    init(store: StoreLock, operationID: UUID, existing: JournalContents? = nil, hooks: FileSystemHooks? = nil,
         schema: Int = 1) throws {
        self.operationID = operationID; self.hooks = hooks
        self.schema = existing?.header.schema ?? schema
        self.store = store
        directory = try store.openDirectory()
        // Never expose an empty or partially written header as an operation. A
        // failed unpublished attempt is retained privately and cannot authorize a move.
        let name = operationID.uuidString + (existing == nil ? ".pending" : ".rflog")
        let flags = O_WRONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | (existing == nil ? O_CREAT | O_EXCL : O_APPEND)
        descriptor = try Descriptor(openat(directory.value, name, flags, 0o600))
        sequence = existing?.records.last?.sequence ?? 0
        byteCount = existing?.validBytes ?? 0
        durableIdentity = try Self.historyIdentity(descriptorStat(descriptor.value))
        if let existing {
            let current = durableIdentity
            guard existing.operationID == operationID, current == existing.storageIdentity,
                  current.size >= UInt64(existing.validBytes) else {
                throw FileSystemError.corruptJournal("The operation history changed before it could be updated.")
            }
            if current.size > UInt64(existing.validBytes) {
                guard ftruncate(descriptor.value, off_t(existing.validBytes)) == 0 else {
                    throw posixFailure("Cannot remove incomplete journal tail")
                }
                durableIdentity = try Self.historyIdentity(descriptorStat(descriptor.value))
            }
        }
    }

    func append(kind: String, plan: RenamePlan? = nil, rootIdentity: FileIdentity? = nil, entry: RenameEntry? = nil,
                from: String? = nil, to: String? = nil, fromParent: RenameDestination? = nil,
                toParent: RenameDestination? = nil, related: UUID? = nil, restorationOperationID: UUID? = nil,
                directoryCreation: DirectoryCreationRecord? = nil, message: String? = nil) throws {
        guard (sequence == 0) == (kind == "header") else {
            throw FileSystemError.failure("Operation history requires exactly one initial header.")
        }
        if kind == "header", let plan,
           restorationOperationID != nil || plan.additionalRoots != nil || plan.entries.contains(where: { $0.destination != nil }) {
            schema = 2
        }
        if kind == "header", plan?.plannedDirectories != nil { schema = 3 }
        if kind == "intent" || kind == "outcome" {
            guard let entry, let from, let to, validLeaf(from, allowStaging: true), validLeaf(to, allowStaging: true),
                  schema == 1 || (fromParent?.parentIdentity != nil && toParent?.parentIdentity != nil) else {
                throw FileSystemError.failure("A namespace change needs complete durable location evidence.")
            }
            if schema == 1 {
                let sourceParent = sourceDirectory(entry.source)
                guard fromParent.map({ sameRecordedDirectory($0, sourceParent) }) ?? true,
                      toParent.map({ sameRecordedDirectory($0, sourceParent) }) ?? true else {
                    throw FileSystemError.failure("A legacy journal cannot record a move between folders.")
                }
            }
        }
        if kind == "directoryIntent" || kind == "directoryOutcome" {
            guard schema == 3, let creation = directoryCreation, creation.parent.parentIdentity != nil,
                  validLeaf(creation.leafName), (kind == "directoryIntent") == (creation.createdIdentity == nil) else {
                throw FileSystemError.failure("Folder creation needs complete durable identity evidence.")
            }
        }
        let record = JournalRecord(schema: schema, operationID: operationID, sequence: sequence + 1, kind: kind, timestamp: Date(),
                                   plan: plan, rootIdentity: rootIdentity, entryID: entry?.id, from: from, to: to,
                                   fromParent: schema >= 2 ? fromParent : nil, toParent: schema >= 2 ? toParent : nil,
                                   expected: entry?.source.identity, relatedOperationID: related,
                                   restorationOperationID: restorationOperationID, directoryCreation: directoryCreation, message: message)
        let frame = try record.encodedFrame()
        guard frame.count <= 512 * 1024 * 1024 - byteCount else {
            throw FileSystemError.failure("The operation reached its history size limit. Review the recorded steps in History.")
        }
        try verifyDurablePrefix()
        try frame.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let written = write(descriptor.value, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if written < 0 && errno == EINTR { continue }
                guard written > 0 else { throw posixFailure("Cannot write operation history") }
                offset += written
            }
        }
        if kind == "header" { try hooks?.onEvent("beforeHeaderFlush", sequence + 1) }
        if kind == "outcome" { try hooks?.onEvent("afterOutcomeWrite", sequence + 1) }
        if kind == "directoryOutcome" { try hooks?.onEvent("afterDirectoryOutcomeWrite", sequence + 1) }
        try synchronize(descriptor.value, description: "operation history")
        if kind == "header" {
            _ = try verifiedIdentity(at: pendingName, expectedSize: byteCount + frame.count)
            guard renameatx_np(directory.value, pendingName, directory.value, finalName, UInt32(RENAME_EXCL)) == 0 else {
                throw posixFailure("Cannot publish operation history without replacing another record")
            }
            try synchronize(directory.value, description: "history directory", full: false)
        }
        durableIdentity = try verifiedIdentity(at: finalName, expectedSize: byteCount + frame.count)
        byteCount += frame.count
        sequence += 1
        if kind == "header" { try hooks?.onEvent("afterHeaderFlush", sequence) }
        if kind == "outcome" { try hooks?.onEvent("afterOutcomeFlush", sequence) }
        if kind == "directoryOutcome" { try hooks?.onEvent("afterDirectoryOutcomeFlush", sequence) }
    }

    private static func historyIdentity(_ info: stat) throws -> FileIdentity {
        guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw FileSystemError.corruptJournal("History must be an ordinary file without additional links.")
        }
        // The device is compared exactly for a given read and append. No remount is accepted here.
        return objectIdentity(info, volume: "history")
    }

    /// Comparing two current stats is insufficient if the open journal was
    /// truncated in place. Bind each append and dependent mutation to the last flush.
    func verifyDurablePrefix() throws {
        let name = sequence == 0 ? pendingName : finalName
        guard try verifiedIdentity(at: name, expectedSize: byteCount) == durableIdentity else {
            throw FileSystemError.corruptJournal("Operation history was modified after its last verified write.")
        }
    }

    private func verifiedIdentity(at name: String, expectedSize: Int) throws -> FileIdentity {
        try store.verify(directory.value)
        let held = try Self.historyIdentity(descriptorStat(descriptor.value))
        guard held.size == UInt64(expectedSize), let info = try leafStat(name, in: directory.value),
              try Self.historyIdentity(info) == held else {
            throw FileSystemError.corruptJournal("An operation history file moved or changed. Its evidence has been retained.")
        }
        return held
    }

    static func read(directory: URL, operationID: UUID) throws -> JournalContents {
        let url = directory.appendingPathComponent(operationID.uuidString + ".rflog")
        let descriptor = try Descriptor(open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK))
        let info = try descriptorStat(descriptor.value)
        let identity = try historyIdentity(info)
        guard info.st_size >= 0, info.st_size <= 512 * 1024 * 1024 else { throw FileSystemError.corruptJournal("History size is unsupported.") }
        var data = Data(count: Int(info.st_size))
        try data.withUnsafeMutableBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.read(descriptor.value, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { throw posixFailure("Cannot read operation history") }
                offset += count
            }
        }
        guard try historyIdentity(descriptorStat(descriptor.value)) == identity else {
            throw FileSystemError.corruptJournal("Operation history changed while it was being read.")
        }
        var contents = try JournalContents.decode(data, operationID: operationID)
        contents.storageIdentity = identity
        return contents
    }

    static func all(directory: URL) throws -> [JournalContents] {
        let names = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return try names.filter { $0.pathExtension == "rflog" }.map {
            guard let id = UUID(uuidString: $0.deletingPathExtension().lastPathComponent) else { throw FileSystemError.corruptJournal("Unrecognized history filename.") }
            return try read(directory: directory, operationID: id)
        }
    }
}

func synchronize(_ descriptor: Int32, description: String, full: Bool = true) throws {
    guard fsync(descriptor) == 0 else { throw posixFailure("Cannot synchronize \(description)") }
    // F_FULLFSYNC is required for regular journal records. Directory metadata uses fsync.
    if full, fcntl(descriptor, F_FULLFSYNC) != 0 { throw posixFailure("Cannot fully synchronize \(description)") }
}
