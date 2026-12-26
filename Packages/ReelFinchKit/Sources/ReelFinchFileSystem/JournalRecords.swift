import Foundation
import ReelFinchDomain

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
    /// In-memory evidence only. Never serialized into a history frame.
    var storageIdentity: FileIdentity?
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

extension JournalRecord {
    /// The writer flushes an intent immediately before the observed outcome.
    /// A crash may leave an intent as the last record, followed later by a
    /// recovery marker. A matching checksum alone does not prove this ordering.
    fileprivate func follows(_ previous: JournalRecord?) -> Bool {
        guard let previous else { return kind == "header" && plan != nil && rootIdentity != nil }
        guard plan == nil, rootIdentity == nil, restorationOperationID == nil,
              previous.kind != "resolved" else { return false }
        if kind == "resolved" { return relatedOperationID != nil && relatedOperationID != operationID }
        guard relatedOperationID == nil, previous.kind != "complete", previous.kind != "stopped" else { return false }
        if previous.kind == "intent" {
            guard kind == "outcome", entryID == previous.entryID, expected == previous.expected,
                  let from, let to, let oldFrom = previous.from, let oldTo = previous.to,
                  from.utf8.elementsEqual(oldFrom.utf8), to.utf8.elementsEqual(oldTo.utf8) else { return false }
            guard schema >= 2 else { return true }
            guard let fromParent, let toParent, let priorFrom = previous.fromParent,
                  let priorTo = previous.toParent else { return false }
            return sameRecordedDirectory(fromParent, priorFrom) && sameRecordedDirectory(toParent, priorTo)
        }
        switch kind {
        case "intent", "directoryIntent", "directoryOutcome", "componentComplete", "complete", "stopped":
            return true
        default:
            return false
        }
    }

    /// The legacy wire format is a big-endian length, a 32-byte checksum and sorted JSON.
    func encodedFrame() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(self)
        guard payload.count <= 64 * 1024 * 1024 else { throw FileSystemError.failure("History record exceeds its storage limit.") }
        var length = UInt32(payload.count).bigEndian
        var frame = withUnsafeBytes(of: &length) { Data($0) }
        guard let checksum = evidenceDigest(payload) else {
            throw FileSystemError.failure("The history checksum could not be computed.")
        }
        frame.append(contentsOf: checksum)
        frame.append(payload)
        return frame
    }
}

extension JournalContents {
    static func decode(_ bytes: Data, operationID: UUID) throws -> JournalContents {
        guard bytes.count <= 512 * 1024 * 1024 else {
            throw FileSystemError.corruptJournal("History size is unsupported.")
        }
        // Sliced Data can have a nonzero start index.
        let data = bytes.startIndex == 0 ? bytes : Data(bytes)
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
            guard let checksum = evidenceDigest(payload) else {
                throw FileSystemError.corruptJournal("The history checksum could not be verified.")
            }
            guard checksum.elementsEqual(expected) else {
                if end == data.count { break }
                throw FileSystemError.corruptJournal("Earlier operation history is corrupt; automatic recovery is blocked.")
            }
            let record: JournalRecord
            do { record = try JSONDecoder().decode(JournalRecord.self, from: payload) }
            catch { throw FileSystemError.corruptJournal("History record cannot be decoded; automatic recovery is blocked.") }
            guard (1...3).contains(record.schema), record.schema == (records.first?.schema ?? record.schema),
                  record.operationID == operationID, record.sequence == records.count + 1,
                  record.follows(records.last) else {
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
            if record.kind == "intent" || record.kind == "outcome" {
                guard plannedDirectories.count == directoryIdentities.count else {
                    throw FileSystemError.corruptJournal("Media changes were recorded before all destination folders were verified.")
                }
                mediaStarted = true
                guard let entryID = record.entryID, let entry = entriesByID[entryID],
                      let from = record.from, let to = record.to,
                      validLeaf(from, allowStaging: true), validLeaf(to, allowStaging: true),
                      record.expected?.matchesContent(entry.source.identity, allowDeviceChange: true) == true else {
                    throw FileSystemError.corruptJournal("A history step has incomplete or inconsistent file evidence.")
                }
                if record.schema >= 2 {
                    guard let fromParent = record.fromParent, let toParent = record.toParent,
                          [fromParent, toParent].allSatisfy({ parent in
                              sameRecordedDirectory(parent, sourceDirectory(entry.source)) ||
                              sameRecordedDirectory(parent, resolvedJournalDestination(entry, directoryIdentities: directoryIdentities))
                          }) else {
                        throw FileSystemError.corruptJournal("A destination history step has incomplete or inconsistent locations.")
                    }
                }
            }
            records.append(record); offset = end
            assert(offset > start)
        }
        guard !records.isEmpty else { throw FileSystemError.corruptJournal("History has no durable header. No media operation was authorized by this record.") }
        return JournalContents(records: records, validBytes: offset)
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

func validLeaf(_ leaf: String, allowStaging: Bool = false) -> Bool {
    !leaf.isEmpty && leaf != "." && leaf != ".." && !leaf.contains("/") && !leaf.contains("\0")
        && (allowStaging || !leaf.hasPrefix(".reelfinch-"))
}

func directoryAddressKey(rootID: UUID, components: [String]) -> String {
    rootID.uuidString + "/" + components.joined(separator: "/")
}
