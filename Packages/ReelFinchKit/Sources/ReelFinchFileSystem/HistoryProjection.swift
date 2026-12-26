import Foundation
import ReelFinchDomain

extension JournalContents {
    /// Projects recorded observations only. Pending intents never imply a successful syscall.
    var entryResults: [EntryResult] {
        guard let plan = header.plan else { return [] }
        let createdDirectories = directoryIdentities
        let entriesByID = Dictionary(uniqueKeysWithValues: plan.entries.map { ($0.id, $0) })
        var results = Dictionary(uniqueKeysWithValues: plan.entries.map { entry in
            (entry.id, EntryResult(id: entry.id, outcome: entry.isUnchanged ? .unchanged : .notStarted,
                                  lastRecordedLeaf: entry.source.leafName,
                                  lastRecordedLocation: header.schema >= 2 ?
                                    RecordedFileLocation(parent: sourceDirectory(entry.source), leafName: entry.source.leafName) : nil))
        })
        for record in records {
            guard let id = record.entryID, let entry = entriesByID[id], let previous = results[id] else { continue }
            switch record.kind {
            case "intent":
                let detail: String
                if let from = record.from, let to = record.to {
                    detail = "A rename from \(from) to \(to) was recorded without a verified outcome. Reconcile its current location."
                } else {
                    detail = "A pending rename requires reconciliation before its current location can be reported."
                }
                results[id] = EntryResult(id: id, outcome: .recoveryRequired, message: detail,
                                          lastRecordedLeaf: previous.lastRecordedLeaf, lastRecordedLocation: previous.lastRecordedLocation)
            case "outcome":
                guard let leaf = record.to, validLeaf(leaf, allowStaging: true),
                      record.expected?.matchesObject(entry.source.identity, allowDeviceChange: true) == true else {
                    results[id] = EntryResult(id: id, outcome: .recoveryRequired,
                                              message: "The recorded observation requires reconciliation.",
                                              lastRecordedLeaf: previous.lastRecordedLeaf, lastRecordedLocation: previous.lastRecordedLocation)
                    continue
                }
                let parent = record.toParent ?? sourceDirectory(entry.source)
                let expectedParent = entry.destinationParentIdentity ?? createdDirectories[
                    directoryAddressKey(rootID: entry.destinationRootID, components: entry.destinationParentComponents)]
                let reachedDestination = expectedParent.map { expected in
                    parent.parentIdentity?.matchesObject(expected, allowDeviceChange: true) == true &&
                        Array(leaf.utf8) == Array(entry.destinationLeaf.utf8)
                } ?? false
                results[id] = EntryResult(id: id, outcome: reachedDestination ? .completed : .recoveryRequired,
                                          message: reachedDestination ? nil : "A staging rename was verified. The reviewed destination has not been verified.",
                                          lastRecordedLeaf: leaf, lastRecordedLocation: record.schema >= 2 ?
                                            RecordedFileLocation(parent: parent, leafName: leaf) : nil)
            default:
                break
            }
        }
        return plan.entries.compactMap { results[$0.id] }
    }
}
