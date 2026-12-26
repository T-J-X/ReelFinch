import Foundation
import ReelFinchDomain

/// Index a validated family once. Recovery only considers recorded spellings
/// of the same physical file, including interrupted staging moves.
struct RecoveryLocations {
    struct Folder {
        let parent: RenameDestination
        let physicalKey: String
        let names: Set<Data>
    }

    private var locations: [String: [RecordedFileLocation]] = [:]
    private var sources: [UUID: [String: FileSnapshot]] = [:]
    private var ancestors: [UUID: UUID] = [:]

    init(selected: JournalContents, family: [JournalContents], created: [String: FileIdentity],
         sourcesOnly: Bool) throws {
        // Keep the selected source grant first for overlapping paths to the same parent.
        let ordered = [selected] + family.filter { $0.operationID != selected.operationID }
        for journal in ordered {
            guard let plan = journal.header.plan else {
                throw FileSystemError.corruptJournal("A related file plan is missing.")
            }
            ancestors[journal.operationID] = journal.header.relatedOperationID
            var files: [String: FileSnapshot] = [:]
            var entries: [UUID: FileSnapshot] = [:]
            for entry in plan.entries {
                let file = entry.source
                let key = directoryKey(file.identity)
                guard files.updateValue(file, forKey: key) == nil, entries.updateValue(file, forKey: entry.id) == nil else {
                    throw FileSystemError.corruptJournal("A recovery plan contains duplicate file identities.")
                }
                locations[key, default: []].append(.init(parent: sourceDirectory(file), leafName: file.leafName))
                if !sourcesOnly, let parent = resolvedDirectory(destinationDirectory(entry), identities: created) {
                    locations[key, default: []].append(.init(parent: parent, leafName: entry.destinationLeaf))
                }
            }
            sources[journal.operationID] = files
            guard !sourcesOnly else { continue }
            for record in journal.records where record.kind == "intent" || record.kind == "outcome" {
                guard let id = record.entryID, let file = entries[id],
                      record.expected?.matchesObject(file.identity, allowDeviceChange: true) == true else {
                    throw FileSystemError.corruptJournal("A recorded move has no matching file identity.")
                }
                let key = directoryKey(file.identity)
                if let leaf = record.from {
                    locations[key, default: []].append(.init(parent: record.fromParent ?? sourceDirectory(file), leafName: leaf))
                }
                if let leaf = record.to {
                    locations[key, default: []].append(.init(parent: record.toParent ?? sourceDirectory(file), leafName: leaf))
                }
            }
        }
    }

    func candidateFolders(for file: FileSnapshot) throws -> [Folder] {
        var paths: [(RenameDestination, String)] = []
        var names: [String: Set<Data>] = [:]
        var visited: [String: Set<Data>] = [:]
        for candidate in locations[directoryKey(file.identity)] ?? [] {
            let folder = candidate.parent
            guard let identity = folder.parentIdentity, validLeaf(candidate.leafName, allowStaging: true) else {
                throw FileSystemError.corruptJournal("A recorded media location has an invalid name or no verified folder identity.")
            }
            let key = directoryKey(identity)
            names[key, default: []].insert(Data(candidate.leafName.utf8))
            let address = Data(directoryAddressKey(rootID: folder.rootID, components: folder.parentComponents).utf8)
            if visited[key, default: []].insert(address).inserted { paths.append((folder, key)) }
        }
        return paths.map { Folder(parent: $0.0, physicalKey: $0.1, names: names[$0.1] ?? []) }
    }

    /// Earlier schema versions can leave a staging name in a recovery header.
    /// Trace only that same identity through its actual predecessors.
    func originalLocation(for file: FileSnapshot, origin: UUID) throws -> RecordedFileLocation {
        let key = directoryKey(file.identity)
        var next: UUID? = origin
        var visited: Set<UUID> = []
        while let id = next, visited.insert(id).inserted, let source = sources[id]?[key],
              source.identity.matchesObject(file.identity, allowDeviceChange: true) {
            if !source.leafName.hasPrefix(".reelfinch-") {
                return RecordedFileLocation(parent: sourceDirectory(source), leafName: source.leafName)
            }
            next = ancestors[id]
        }
        throw FileSystemError.corruptJournal("The original location of a recorded file could not be established.")
    }
}

func resolvedDirectory(_ directory: RenameDestination, identities: [String: FileIdentity]) -> RenameDestination? {
    if directory.parentIdentity != nil { return directory }
    guard let identity = identities[directoryAddressKey(rootID: directory.rootID, components: directory.parentComponents)] else { return nil }
    return RenameDestination(rootID: directory.rootID, parentComponents: directory.parentComponents, parentIdentity: identity)
}
