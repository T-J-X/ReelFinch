import Foundation
import ReelFinchDomain

/// The media scan omits unsupported leaves, directories and later arrivals.
/// Fresh names are collision evidence only. They never extend the selection.
enum PreviewSourceOccupancy {
    static func merge(rootID: UUID, expectedRoot: FileIdentity, actualRoot: FileIdentity,
                      files: [FileSnapshot], includedIDs: Set<UUID>, destinationOccupants: [DestinationOccupant],
                      cancellation: FileOperationCancellation,
                      listing: (RenameDestination) throws -> (leaves: [String], directories: Set<Data>)) throws -> [DestinationOccupant] {
        func checkCancellation() throws {
            if cancellation.isCancelled { throw FileSystemError.cancelled }
        }
        try checkCancellation()
        let changed = FileSystemError.failure("A source folder changed. Rescan it before previewing names.")
        guard expectedRoot.matchesObject(actualRoot) else { throw changed }
        var parents: [[Data]: RenameDestination] = [:]
        for file in files {
            try checkCancellation()
            guard file.kind != .sidecar, includedIDs.contains(file.id) else { continue }
            let components = file.parentComponents
            let identity = file.parentIdentity
            guard file.rootID == rootID, identity.device == actualRoot.device,
                  identity.volumeUUID == actualRoot.volumeUUID,
                  !components.isEmpty || identity.matchesObject(actualRoot) else { throw changed }
            let key = components.map { Data($0.utf8) }
            if let existing = parents[key] {
                guard existing.parentIdentity?.matchesObject(identity) == true else { throw changed }
            } else {
                parents[key] = RenameDestination(rootID: rootID, parentComponents: components, parentIdentity: identity)
            }
        }
        // Preserve evidence from overlapping grants. The planner identifies
        // retained owners by physical parent and exact leaf bytes.
        var result = destinationOccupants
        for parent in parents.values {
            try checkCancellation()
            let contents = try listing(parent)
            try checkCancellation()
            for leaf in contents.leaves {
                try checkCancellation()
                result.append(DestinationOccupant(destination: parent, leafName: leaf,
                                                  isDirectory: contents.directories.contains(Data(leaf.utf8))))
            }
        }
        try checkCancellation()
        return result
    }
}
