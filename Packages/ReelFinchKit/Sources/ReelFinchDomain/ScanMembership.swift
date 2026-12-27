import Foundation

/// Session-only evidence for one granted source. A partial rescan must not
/// replace the user's choices about files the scanner has not reached yet.
public struct ScanMembership: Sendable {
    private struct Observation: Sendable {
        let root: UUID
        let identity: FileIdentity
        let kind: FileKind
        let leaf: String

        func stillMatches(_ file: FileSnapshot) -> Bool {
            root == file.rootID && kind == file.kind &&
                (identity == file.identity || identity.matchesContent(file.identity, allowDeviceChange: true))
        }
    }

    public struct Result: Sendable {
        /// Inclusion is always restricted to the input batch.
        public let included: Set<UUID>
        /// A stable scanner ID alone cannot authorize reuse of an earlier metadata review.
        public let invalidated: Set<UUID>
        /// The file still matches, but its old name can no longer identify
        /// a transient search. Keep inclusion and confirmed metadata.
        public let renamed: Set<UUID>
    }

    private var observations: [UUID: Observation] = [:]
    private var choices: [UUID: Bool] = [:]

    public init() {}

    /// A new Load Files request within the same root replaces all earlier
    /// inclusion choices, including files outside the current scan depth.
    public mutating func resetChoices() {
        choices.removeAll()
    }

    public mutating func setIncluded(_ included: Bool, for ids: Set<UUID>) {
        for id in ids where observations[id] != nil { choices[id] = included }
    }

    /// Scanner IDs follow physical files through a rename. Preserve a review
    /// only while its object, content evidence and media kind still match.
    public mutating func observe(_ files: [FileSnapshot], includeNew: Bool,
                                 importedIDs: Set<UUID>? = nil) -> Result {
        var included: Set<UUID> = []
        var invalidated: Set<UUID> = []
        var renamed: Set<UUID> = []
        for file in files {
            if let previous = observations[file.id] {
                if !previous.stillMatches(file) {
                    invalidated.insert(file.id)
                    choices[file.id] = false
                } else if !previous.leaf.utf8.elementsEqual(file.leafName.utf8) {
                    renamed.insert(file.id)
                }
            }
            observations[file.id] = Observation(root: file.rootID, identity: file.identity, kind: file.kind, leaf: file.leafName)
            let chosen = importedIDs?.contains(file.id) ?? choices[file.id] ?? includeNew
            let include = file.kind != .sidecar && file.identity.linkCount == 1 && chosen
            choices[file.id] = include
            if include { included.insert(file.id) }
        }
        return Result(included: included, invalidated: invalidated, renamed: renamed.subtracting(invalidated))
    }
}
