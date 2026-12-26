import Foundation
import ReelFinchDomain

func parentKey(_ source: FileSnapshot) -> String { directoryKey(source.parentIdentity) }

func directoryKey(_ identity: FileIdentity) -> String {
    "\(identity.volumeUUID):\(identity.inode):\(identity.birthSeconds):\(identity.birthNanoseconds)"
}

func equivalentLeaf(_ leaf: String, caseSensitive: Bool) -> String {
    let normalized = leaf.precomposedStringWithCanonicalMapping
    return caseSensitive ? normalized : normalized.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
}

/// Keep a media group and all renames that need one another's source names in one staging pass.
func executionComponents(_ entries: [RenameEntry], caseSensitive: Bool) -> [[RenameEntry]] {
    let changed = entries.filter { !$0.isUnchanged }
    var parents = Array(changed.indices)
    // A reverse dependency chain can otherwise make every entry walk the full chain.
    var sizes = Array(repeating: 1, count: changed.count)
    func find(_ value: Int) -> Int {
        var result = value
        while parents[result] != result {
            let grandparent = parents[parents[result]]
            parents[result] = grandparent
            result = grandparent
        }
        return result
    }
    func unite(_ lhs: Int, _ rhs: Int) {
        var left = find(lhs)
        var right = find(rhs)
        guard left != right else { return }
        if sizes[left] < sizes[right] { swap(&left, &right) }
        parents[right] = left
        sizes[left] += sizes[right]
    }
    var groups: [String: Int] = [:]
    var sources: [String: Int] = [:]
    for (index, entry) in changed.enumerated() {
        let parent = parentKey(entry.source)
        let key = entry.groupID.uuidString
        if let other = groups[key] { unite(index, other) } else { groups[key] = index }
        sources[parent + ":" + equivalentLeaf(entry.source.leafName, caseSensitive: caseSensitive)] = index
    }
    for (index, entry) in changed.enumerated() {
        guard let identity = entry.destinationParentIdentity else { continue }
        let key = directoryKey(identity) + ":" + equivalentLeaf(entry.destinationLeaf, caseSensitive: caseSensitive)
        if let other = sources[key] { unite(index, other) }
    }
    var grouped: [Int: [RenameEntry]] = [:]
    for (index, entry) in changed.enumerated() { grouped[find(index), default: []].append(entry) }
    return grouped.values.sorted { $0[0].source.relativePath.utf8.lexicographicallyPrecedes($1[0].source.relativePath.utf8) }
}

func directoryCreationOrder(_ lhs: PlannedDirectory, _ rhs: PlannedDirectory) -> Bool {
    if lhs.components.count != rhs.components.count { return lhs.components.count < rhs.components.count }
    return lhs.id.utf8.lexicographicallyPrecedes(rhs.id.utf8)
}

func plannedDirectoryKey(_ directory: PlannedDirectory, caseSensitive: Bool) -> String {
    directoryKey(directory.ancestorIdentity) + "/" + directory.missingComponents.map {
        equivalentLeaf($0, caseSensitive: caseSensitive)
    }.joined(separator: "/")
}

/// The reviewed plan keeps nil identities for absent folders. Runtime entries use only identities
/// durably recorded after exclusive creation; this does not change the reviewed plan or its digest.
func resolvedEntries(plan: RenamePlan, directoryIdentities: [String: FileIdentity]) throws -> [RenameEntry] {
    try plan.entries.map { entry in
        guard let destination = entry.destination, destination.parentIdentity == nil else { return entry }
        let key = directoryAddressKey(rootID: destination.rootID, components: destination.parentComponents)
        guard let identity = directoryIdentities[key] else {
            throw FileSystemError.failure("A planned destination folder has no durable creation identity.")
        }
        return RenameEntry(id: entry.id, source: entry.source, destinationLeaf: entry.destinationLeaf,
            groupID: entry.groupID, metadata: entry.metadata,
            destination: RenameDestination(rootID: destination.rootID, parentComponents: destination.parentComponents,
                parentIdentity: identity))
    }
}
