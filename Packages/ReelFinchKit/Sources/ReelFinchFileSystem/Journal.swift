import Foundation
import CryptoKit
import Darwin
import ReelFinchDomain

final class StoreLock: Sendable {
    let descriptor: Int32
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        descriptor = open(directory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw posixFailure("Cannot open history lock") }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            throw FileSystemError.failure("Another ReelFinch instance owns this history store.")
        }
    }
    deinit { flock(descriptor, LOCK_UN); close(descriptor) }
}

struct DirectoryCreationRecord: Codable, Sendable {
    let id: UUID
    let parent: RenameDestination
    let leafName: String
    let createdIdentity: FileIdentity?
}

struct JournalRecord: Codable, Sendable {
    var schema = 1
    let operationID: UUID
    let sequence: Int
    let kind: String
    let timestamp: Date
    var plan: RenamePlan?
    var rootIdentity: FileIdentity?
    var entryID: UUID?
    var from: String?
    var to: String?
    var fromParent: RenameDestination?
    var toParent: RenameDestination?
    var expected: FileIdentity?
    var relatedOperationID: UUID?
    /// Recovery retains the operation whose pre-operation addresses Restore and Undo must use.
    var restorationOperationID: UUID?
    var directoryCreation: DirectoryCreationRecord?
    var message: String?
}

struct JournalContents: Sendable {
    let records: [JournalRecord]
    let validBytes: Int
    var header: JournalRecord { records[0] }
    var isComplete: Bool { records.contains { $0.kind == "complete" } }
    var isResolved: Bool { records.contains { $0.kind == "resolved" } }
    var operationID: UUID { header.operationID }
    var directoryIdentities: [String: FileIdentity] {
        var result: [String: FileIdentity] = [:]
        for record in records where record.kind == "directoryOutcome" {
            guard let creation = record.directoryCreation, let identity = creation.createdIdentity else { continue }
            result[directoryAddressKey(rootID: creation.parent.rootID, components: creation.parent.parentComponents + [creation.leafName])] = identity
        }
        return result
    }
    var pendingDirectoryCreations: [DirectoryCreationRecord] {
        let completed = Set(records.filter { $0.kind == "directoryOutcome" }.compactMap { $0.directoryCreation?.id })
        return records.filter { $0.kind == "directoryIntent" }.compactMap(\.directoryCreation).filter { !completed.contains($0.id) }
    }
}

final class Journal {
    let descriptor: Descriptor
    let directory: Descriptor
    let operationID: UUID
    var sequence: Int
    private(set) var schema: Int
    let hooks: FileSystemHooks?

    init(directoryURL: URL, operationID: UUID, existing: JournalContents? = nil, hooks: FileSystemHooks? = nil,
         schema: Int = 1) throws {
        self.operationID = operationID; self.hooks = hooks
        self.schema = existing?.header.schema ?? schema
        directory = try Descriptor(open(directoryURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        let name = operationID.uuidString + ".rflog"
        descriptor = try Descriptor(openat(directory.value, name, O_WRONLY | O_NOFOLLOW | O_CLOEXEC | (existing == nil ? O_CREAT | O_EXCL : O_APPEND), 0o600))
        sequence = existing?.records.last?.sequence ?? 0
        if let existing {
            guard ftruncate(descriptor.value, off_t(existing.validBytes)) == 0 else { throw posixFailure("Cannot remove incomplete journal tail") }
        }
    }

    func append(kind: String, plan: RenamePlan? = nil, rootIdentity: FileIdentity? = nil, entry: RenameEntry? = nil,
                from: String? = nil, to: String? = nil, fromParent: RenameDestination? = nil,
                toParent: RenameDestination? = nil, related: UUID? = nil, restorationOperationID: UUID? = nil,
                directoryCreation: DirectoryCreationRecord? = nil, message: String? = nil) throws {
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
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(record)
        guard payload.count <= 64 * 1024 * 1024 else { throw FileSystemError.failure("History record exceeds its storage limit.") }
        var length = UInt32(payload.count).bigEndian
        var frame = withUnsafeBytes(of: &length) { Data($0) }
        frame.append(contentsOf: SHA256.hash(data: payload)); frame.append(payload)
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
        if kind == "header" { try synchronize(directory.value, description: "history directory", full: false) }
        sequence += 1
        if kind == "header" { try hooks?.onEvent("afterHeaderFlush", sequence) }
        if kind == "outcome" { try hooks?.onEvent("afterOutcomeFlush", sequence) }
        if kind == "directoryOutcome" { try hooks?.onEvent("afterDirectoryOutcomeFlush", sequence) }
    }

    static func read(directory: URL, operationID: UUID) throws -> JournalContents {
        let url = directory.appendingPathComponent(operationID.uuidString + ".rflog")
        let descriptor = try Descriptor(open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC))
        let info = try descriptorStat(descriptor.value)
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
        var records: [JournalRecord] = []
        var entriesByID: [UUID: RenameEntry] = [:]
        var plannedDirectories: [String: PlannedDirectory] = [:]
        var directoryIdentities: [String: FileIdentity] = [:]
        var directoryIntents: [UUID: DirectoryCreationRecord] = [:]
        var mediaStarted = false
        var offset = 0
        while offset < data.count {
            let start = offset
            guard data.count - offset >= 36 else { break }
            let length = data[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            guard length <= 64 * 1024 * 1024 else { throw FileSystemError.corruptJournal("History frame length is invalid; evidence has been retained.") }
            let end = offset + 36 + Int(length)
            guard end <= data.count else { break }
            let expected = data[(offset + 4)..<(offset + 36)]
            let payload = data[(offset + 36)..<end]
            guard Data(SHA256.hash(data: payload)) == expected else {
                if end == data.count { break }
                throw FileSystemError.corruptJournal("Earlier operation history is corrupt; automatic recovery is blocked.")
            }
            let record: JournalRecord
            do { record = try JSONDecoder().decode(JournalRecord.self, from: payload) }
            catch { throw FileSystemError.corruptJournal("History record cannot be decoded; automatic recovery is blocked.") }
            guard (1...3).contains(record.schema), record.schema == (records.first?.schema ?? record.schema),
                  record.operationID == operationID, record.sequence == records.count + 1,
                  (records.isEmpty ? record.kind == "header" && record.plan != nil && record.rootIdentity != nil : record.kind != "header") else {
                throw FileSystemError.corruptJournal("Unsupported or inconsistent history record; evidence has been retained.")
            }
            if record.schema == 1, record.fromParent != nil || record.toParent != nil ||
                record.restorationOperationID != nil || record.plan?.additionalRoots != nil ||
                record.plan?.entries.contains(where: { $0.destination != nil }) == true {
                throw FileSystemError.corruptJournal("A legacy history record contains unsupported destination locations.")
            }
            if record.schema < 3, record.directoryCreation != nil || record.plan?.plannedDirectories != nil ||
                record.kind == "directoryIntent" || record.kind == "directoryOutcome" {
                throw FileSystemError.corruptJournal("This history schema cannot authorize folder creation.")
            }
            if record.directoryCreation != nil, record.kind != "directoryIntent" && record.kind != "directoryOutcome" {
                throw FileSystemError.corruptJournal("Folder creation evidence appears on an unrelated history record.")
            }
            if let plan = record.plan, records.isEmpty {
                for entry in plan.entries {
                    guard entriesByID.updateValue(entry, forKey: entry.id) == nil else {
                        throw FileSystemError.corruptJournal("The reviewed history repeats a file operation identity.")
                    }
                }
                for directory in plan.plannedDirectories ?? [] {
                    let key = directoryAddressKey(rootID: directory.rootID, components: directory.components)
                    guard plannedDirectories.updateValue(directory, forKey: key) == nil else {
                        throw FileSystemError.corruptJournal("The reviewed history repeats a planned folder.")
                    }
                }
            }
            if record.kind == "directoryIntent" || record.kind == "directoryOutcome" {
                guard !mediaStarted, let creation = record.directoryCreation,
                      validLeaf(creation.leafName), let parentIdentity = creation.parent.parentIdentity else {
                    throw FileSystemError.corruptJournal("Folder creation history has incomplete evidence or occurs after media changes.")
                }
                let components = creation.parent.parentComponents + [creation.leafName]
                let key = directoryAddressKey(rootID: creation.parent.rootID, components: components)
                let parentKey = directoryAddressKey(rootID: creation.parent.rootID, components: creation.parent.parentComponents)
                guard let planned = plannedDirectories[key], planned.components.map({ Data($0.utf8) }) == components.map({ Data($0.utf8) }),
                      let expectedParent = directoryIdentities[parentKey] ??
                        (planned.ancestorComponents == creation.parent.parentComponents ? planned.ancestorIdentity : nil),
                      expectedParent.matchesObject(parentIdentity, allowDeviceChange: true) else {
                    throw FileSystemError.corruptJournal("A folder creation is outside the reviewed paths or has an unverified parent.")
                }
                if record.kind == "directoryIntent" {
                    guard creation.createdIdentity == nil, directoryIdentities[key] == nil,
                          !directoryIntents.values.contains(where: {
                              directoryAddressKey(rootID: $0.parent.rootID, components: $0.parent.parentComponents + [$0.leafName]) == key
                          }),
                          directoryIntents.updateValue(creation, forKey: creation.id) == nil else {
                        throw FileSystemError.corruptJournal("A folder creation intent is repeated or inconsistent.")
                    }
                } else {
                    guard let intent = directoryIntents.removeValue(forKey: creation.id),
                          sameRecordedDirectory(intent.parent, creation.parent),
                          intent.leafName.utf8.elementsEqual(creation.leafName.utf8),
                          let identity = creation.createdIdentity, identity.volumeUUID == parentIdentity.volumeUUID,
                          !identity.matchesObject(parentIdentity, allowDeviceChange: true),
                          directoryIdentities.updateValue(identity, forKey: key) == nil else {
                        throw FileSystemError.corruptJournal("A folder creation outcome has no matching durable intent.")
                    }
                }
            }
            if record.kind == "complete", plannedDirectories.count != directoryIdentities.count {
                throw FileSystemError.corruptJournal("History claims completion before its planned folders were verified.")
            }
            if record.schema >= 2, record.kind == "intent" || record.kind == "outcome" {
                guard plannedDirectories.count == directoryIdentities.count else {
                    throw FileSystemError.corruptJournal("Media changes were recorded before all destination folders were verified.")
                }
                mediaStarted = true
                guard let entryID = record.entryID, let entry = entriesByID[entryID],
                      let from = record.from, let to = record.to,
                      validLeaf(from, allowStaging: true), validLeaf(to, allowStaging: true),
                      record.expected?.matchesObject(entry.source.identity, allowDeviceChange: true) == true,
                      let fromParent = record.fromParent, let toParent = record.toParent,
                      [fromParent, toParent].allSatisfy({ parent in
                          sameRecordedDirectory(parent, sourceDirectory(entry.source)) ||
                          sameRecordedDirectory(parent, resolvedJournalDestination(entry, directoryIdentities: directoryIdentities))
                      }) else {
                    throw FileSystemError.corruptJournal("A destination history step has incomplete or inconsistent locations.")
                }
            }
            records.append(record); offset = end
            assert(offset > start)
        }
        guard !records.isEmpty else { throw FileSystemError.corruptJournal("History has no durable header. No media operation was authorized by this record.") }
        return JournalContents(records: records, validBytes: offset)
    }

    static func all(directory: URL) throws -> [JournalContents] {
        let names = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return try names.filter { $0.pathExtension == "rflog" }.map {
            guard let id = UUID(uuidString: $0.deletingPathExtension().lastPathComponent) else { throw FileSystemError.corruptJournal("Unrecognized history filename.") }
            return try read(directory: directory, operationID: id)
        }
    }
}

private func resolvedJournalDestination(_ entry: RenameEntry, directoryIdentities: [String: FileIdentity]) -> RenameDestination {
    let destination = destinationDirectory(entry)
    guard destination.parentIdentity == nil else { return destination }
    return RenameDestination(rootID: destination.rootID, parentComponents: destination.parentComponents,
        parentIdentity: directoryIdentities[directoryAddressKey(rootID: destination.rootID, components: destination.parentComponents)])
}

func sourceDirectory(_ source: FileSnapshot) -> RenameDestination {
    RenameDestination(rootID: source.rootID, parentComponents: source.parentComponents, parentIdentity: source.parentIdentity)
}

func destinationDirectory(_ entry: RenameEntry) -> RenameDestination {
    entry.destination ?? sourceDirectory(entry.source)
}

/// Location evidence retains the grant and path spelling as well as the physical parent identity.
func sameRecordedDirectory(_ lhs: RenameDestination, _ rhs: RenameDestination) -> Bool {
    guard let leftIdentity = lhs.parentIdentity, let rightIdentity = rhs.parentIdentity else { return false }
    return lhs.rootID == rhs.rootID && lhs.parentComponents.map { Data($0.utf8) } == rhs.parentComponents.map { Data($0.utf8) } &&
        leftIdentity.matchesObject(rightIdentity, allowDeviceChange: true)
}

func synchronize(_ descriptor: Int32, description: String, full: Bool = true) throws {
    guard fsync(descriptor) == 0 else { throw posixFailure("Cannot synchronize \(description)") }
    // F_FULLFSYNC is required for regular journal records. Directory metadata uses fsync.
    if full, fcntl(descriptor, F_FULLFSYNC) != 0 { throw posixFailure("Cannot fully synchronize \(description)") }
}
