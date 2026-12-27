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

/// Subtitles use exact stem bytes even on a case-insensitive volume.
private struct CompanionDependencies {
    private struct Stem: Hashable {
        let parent: String
        let bytes: Data
    }
    private var tracks: [Stem: [Int]] = [:]
    var isEmpty: Bool { tracks.isEmpty }

    mutating func add(_ index: Int, leaf: String, parent: String) {
        let name = leaf as NSString
        let ext = name.pathExtension.lowercased()
        guard SidecarAssociator.sidecarExtensions.contains(ext) else { return }
        for (stem, _) in SidecarAssociator.ownerCandidates(for: name.deletingPathExtension, isNFO: ext == "nfo") {
            tracks[Stem(parent: parent, bytes: Data(stem.utf8)), default: []].append(index)
        }
    }

    mutating func join(_ video: Int, stem: String, parent: String, using unite: (Int, Int) -> Void) {
        let key = Stem(parent: parent, bytes: Data(stem.utf8))
        guard let matches = tracks[key], let first = matches.first else { return }
        for track in matches { unite(video, track) }
        // Further encodes at this stem need only one link to the joined tracks.
        if matches.count > 1 { tracks[key] = [first] }
    }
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
    var departing = CompanionDependencies()
    var arriving = CompanionDependencies()
    for (index, entry) in changed.enumerated() {
        let parent = parentKey(entry.source)
        let key = entry.groupID.uuidString
        if let other = groups[key] { unite(index, other) } else { groups[key] = index }
        sources[parent + ":" + equivalentLeaf(entry.source.leafName, caseSensitive: caseSensitive)] = index
        if entry.source.kind == .sidecar { departing.add(index, leaf: entry.source.leafName, parent: parent) }
    }
    for (index, entry) in changed.enumerated() {
        guard let identity = entry.destinationParentIdentity else { continue }
        let parent = directoryKey(identity)
        let key = parent + ":" + equivalentLeaf(entry.destinationLeaf, caseSensitive: caseSensitive)
        if let other = sources[key] { unite(index, other) }
        if entry.source.kind == .sidecar { arriving.add(index, leaf: entry.destinationLeaf, parent: parent) }
    }
    // Stop can occur between groups. A video and another group's companion
    // must never briefly share an owner stem across that boundary.
    if !departing.isEmpty || !arriving.isEmpty {
        for (index, entry) in changed.enumerated() where entry.source.kind == .video {
            arriving.join(index, stem: entry.source.basename, parent: parentKey(entry.source), using: unite)
            if let identity = entry.destinationParentIdentity {
                departing.join(index, stem: (entry.destinationLeaf as NSString).deletingPathExtension,
                               parent: directoryKey(identity), using: unite)
            }
        }
    }
    var grouped: [Int: [RenameEntry]] = [:]
    for (index, entry) in changed.enumerated() { grouped[find(index), default: []].append(entry) }
    return grouped.values.sorted { $0[0].source.relativePath.utf8.lexicographicallyPrecedes($1[0].source.relativePath.utf8) }
}

func directoryCreationOrder(_ lhs: PlannedDirectory, _ rhs: PlannedDirectory) -> Bool {
    if lhs.components.count != rhs.components.count { return lhs.components.count < rhs.components.count }
    return lhs.id.utf8.lexicographicallyPrecedes(rhs.id.utf8)
}

/// Every prefix of a missing destination parent is referenced by that entry.
/// A flat trie keeps each prefix once and preserves Swift component equality.
struct PlannedDirectoryUsage: Sendable {
    private enum Edge: Hashable, Sendable {
        case root(UUID)
        case child(Int, String)
    }
    private var nodes: [Edge: Int] = [:]

    init(entries: [RenameEntry]) {
        for entry in entries {
            guard let destination = entry.destination, destination.parentIdentity == nil else { continue }
            var node = insert(.root(destination.rootID))
            for name in destination.parentComponents { node = insert(.child(node, name)) }
        }
    }

    private mutating func insert(_ edge: Edge) -> Int {
        if let node = nodes[edge] { return node }
        let node = nodes.count
        nodes[edge] = node
        return node
    }

    func contains(_ directory: PlannedDirectory) -> Bool {
        guard var node = nodes[.root(directory.rootID)] else { return false }
        for name in directory.components {
            guard let child = nodes[.child(node, name)] else { return false }
            node = child
        }
        return true
    }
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
