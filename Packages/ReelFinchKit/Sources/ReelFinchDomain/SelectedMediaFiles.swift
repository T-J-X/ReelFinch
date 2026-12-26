import Foundation

/// The primary files chosen in a single folder, before obtaining the folder grant.
/// Keep this ephemeral. Saved grants authorize browsing, never future inclusion.
public struct SelectedMediaFiles: Sendable {
    private let identities: [Data: FileIdentity]
    private var edits: [Item: Bool] = [:]

    private struct Item: Sendable, Hashable {
        let path: Data
        let identity: FileIdentity

        init(_ file: FileSnapshot) {
            path = Data(file.relativePath.utf8)
            identity = file.identity
        }
    }

    /// Reject ambiguous names and non-single-link files at the selection boundary.
    public init?(_ files: [(leaf: String, identity: FileIdentity)]) {
        guard !files.isEmpty else { return nil }
        var identities: [Data: FileIdentity] = [:]
        for (leaf, identity) in files {
            guard !leaf.isEmpty, !leaf.hasPrefix("."), !leaf.contains("/"), !leaf.contains("\0"),
                  identity.linkCount == 1,
                  identities.updateValue(identity, forKey: Data(leaf.utf8)) == nil else { return nil }
        }
        self.identities = identities
    }

    /// Explicit changes made to a partial scan must survive a second scan.
    /// Scanner-generated row IDs may change when a partial result disappears.
    public mutating func setIncluded(_ included: Bool, for files: [FileSnapshot]) {
        for file in files where file.kind != .sidecar && file.identity.linkCount == 1 {
            edits[Item(file)] = included
        }
    }

    /// A completed import must match every original pick, even if it was
    /// subsequently excluded. Compare the selection's size, mtime and identity
    /// evidence without opening the media. Companions are resolved separately.
    public func matchingIDs(in files: [FileSnapshot], complete: Bool) -> Set<UUID>? {
        var matches: Set<UUID> = []
        var matchedNames: Set<Data> = []
        var matchedAdditions: Set<Item> = []
        for file in files where file.kind != .sidecar {
            let item = Item(file)
            let chosen = file.relativeComponents.count == 1 && identities[item.path] == file.identity
            if chosen, !matchedNames.insert(item.path).inserted { return nil }
            let edited = edits[item]
            if edited == true, !matchedAdditions.insert(item).inserted { return nil }
            if edited ?? chosen, !matches.insert(file.id).inserted { return nil }
        }
        guard !complete || (matchedNames.count == identities.count &&
                            matchedAdditions.count == edits.values.count(where: { $0 })) else { return nil }
        return matches
    }
}
