import Foundation
import ReelFinchDomain
@testable import ReelFinchFileSystem

/// Synthetic evidence only. These tests never touch a filesystem or a media file.
struct HistoryFixture {
    let rootID = UUID()
    let rowID = UUID()
    let entryID = UUID()
    let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    func identity(_ inode: UInt64, device: UInt64 = 1, mtime: Int64 = 0) -> FileIdentity {
        FileIdentity(volumeUUID: "synthetic-volume", device: device, inode: inode, birthSeconds: 100,
            birthNanoseconds: 111, modificationSeconds: 200, modificationNanoseconds: mtime, size: 50, linkCount: 1)
    }

    var root: FileIdentity { identity(2) }

    func plan(_ from: String = "A.mkv", _ to: String = "B.mkv", inode: UInt64 = 42, device: UInt64 = 1,
              mtime: Int64 = 0, legacy: Bool = false, grant: UUID? = nil, directory: RenameDestination? = nil,
              planned: [PlannedDirectory]? = nil) -> RenamePlan {
        let grant = grant ?? rootID
        let file = FileSnapshot(id: rowID, rootID: grant, relativeComponents: [from],
                                identity: identity(inode, device: device, mtime: mtime), parentIdentity: root)
        let entry = RenameEntry(id: entryID, source: file, destinationLeaf: to, groupID: file.id, destination: directory)
        return RenamePlan(rootID: grant, rootIdentity: legacy ? nil : root, generation: UUID(),
                          entries: [entry], createdAt: epoch, plannedDirectories: planned)
    }

    func header(_ plan: RenamePlan, schema: Int = 1, id: UUID = UUID(), time: TimeInterval = 0,
                parent: UUID? = nil, restoration: UUID? = nil) -> JournalRecord {
        JournalRecord(schema: schema, operationID: id, sequence: 1, kind: "header",
                      timestamp: epoch.addingTimeInterval(time), plan: plan, rootIdentity: root,
                      relatedOperationID: parent, restorationOperationID: restoration)
    }

    func record(_ header: JournalRecord, _ kind: String, _ sequence: Int, related: UUID? = nil) -> JournalRecord {
        JournalRecord(schema: header.schema, operationID: header.operationID, sequence: sequence,
                      kind: kind, timestamp: header.timestamp, relatedOperationID: related)
    }

    func move(_ header: JournalRecord, _ kind: String, _ sequence: Int, from: String, to: String,
              parent: RenameDestination? = nil) -> JournalRecord {
        let entry = header.plan!.entries[0]
        var record = record(header, kind, sequence)
        record.entryID = entry.id
        record.from = from
        record.to = to
        record.expected = entry.source.identity
        if header.schema >= 2 {
            record.fromParent = sourceDirectory(entry.source)
            record.toParent = parent ?? sourceDirectory(entry.source)
        }
        return record
    }

    func completed(_ header: JournalRecord) -> [JournalRecord] {
        let entry = header.plan!.entries[0]
        if entry.isUnchanged { return [header, record(header, "complete", 2)] }
        let temporary = ".reelfinch-\(header.operationID.uuidString)-0.tmp"
        return [header, move(header, "intent", 2, from: entry.source.leafName, to: temporary),
                move(header, "outcome", 3, from: entry.source.leafName, to: temporary),
                move(header, "intent", 4, from: temporary, to: entry.destinationLeaf, parent: entry.destination),
                move(header, "outcome", 5, from: temporary, to: entry.destinationLeaf, parent: entry.destination),
                record(header, "componentComplete", 6), record(header, "complete", 7)]
    }

    func bytes(_ records: [JournalRecord]) throws -> Data {
        try records.reduce(into: Data()) { $0.append(try $1.encodedFrame()) }
    }

    func decode(_ records: [JournalRecord]) throws -> JournalContents {
        try JournalContents.decode(bytes(records), operationID: records[0].operationID)
    }
}
