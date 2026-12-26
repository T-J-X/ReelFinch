import Foundation
import Darwin
import ReelFinchDomain

func directoryAddressKey(rootID: UUID, components: [String]) -> String {
    rootID.uuidString + "/" + components.joined(separator: "/")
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

enum PlannedDirectories {
    /// Checks the complete missing-prefix graph and its existing anchors. It never adopts an occupant.
    static func check(access: OperationAccess, plan: RenamePlan) throws -> [PlannedDirectory] {
        let directories = (plan.plannedDirectories ?? []).sorted(by: directoryCreationOrder)
        var byAddress: [String: PlannedDirectory] = [:]
        var physical: Set<String> = []
        for directory in directories {
            let root = try access.access(for: directory.rootID)
            guard !directory.components.isEmpty,
                  directory.components.allSatisfy({ validLeaf($0) && !$0.hasPrefix(".") }),
                  directory.ancestorComponents.count < directory.components.count,
                  Array(directory.components.prefix(directory.ancestorComponents.count)) == directory.ancestorComponents,
                  byAddress[directory.id] == nil,
                  physical.insert(plannedDirectoryKey(directory, caseSensitive: root.caseSensitive)).inserted,
                  plan.entries.contains(where: { entry in
                      entry.destinationRootID == directory.rootID && entry.destinationParentIdentity == nil &&
                      Array(entry.destinationParentComponents.prefix(directory.components.count)) == directory.components
                  }) else {
                throw FileSystemError.failure("The reviewed folder creation paths are invalid, repeated, or unrelated to a selected file.")
            }
            let anchor = try root.parent(directory.ancestorComponents, expected: directory.ancestorIdentity)
            try root.verifyParent(directory.ancestorComponents, expected: directory.ancestorIdentity, descriptor: anchor.value)
            let maximum = fpathconf(anchor.value, _PC_NAME_MAX)
            for component in directory.missingComponents {
                try NamingEngine.validateDirectoryLeaf(component, maximumNameBytes: maximum > 0 ? maximum : 255)
            }
            guard let first = directory.missingComponents.first else {
                throw FileSystemError.failure("A planned folder must have a missing component.")
            }
            let equivalent = equivalentLeaf(first, caseSensitive: root.caseSensitive)
            guard !(try directoryLeaves(anchor.value)).contains(where: { equivalentLeaf($0, caseSensitive: root.caseSensitive) == equivalent }) else {
                throw FileSystemError.failure("A folder planned for creation is now occupied. Review a new preview.")
            }
            if directory.components.count > directory.ancestorComponents.count + 1 {
                let parentAddress = directoryAddressKey(rootID: directory.rootID, components: Array(directory.components.dropLast()))
                guard let parent = byAddress[parentAddress], parent.ancestorComponents == directory.ancestorComponents,
                      parent.ancestorIdentity.matchesObject(directory.ancestorIdentity, allowDeviceChange: true) else {
                    throw FileSystemError.failure("A planned folder is missing its reviewed parent creation.")
                }
            }
            byAddress[directory.id] = directory
        }
        for entry in plan.entries where entry.destinationParentIdentity == nil {
            guard byAddress[directoryAddressKey(rootID: entry.destinationRootID, components: entry.destinationParentComponents)] != nil else {
                throw FileSystemError.failure("A destination without an existing identity must have an exact reviewed folder creation.")
            }
        }
        return directories
    }

    static func create(access: OperationAccess, plan: RenamePlan, journal: Journal,
                       cancellation: FileOperationCancellation, hooks: FileSystemHooks?) throws -> [String: FileIdentity] {
        let directories = try check(access: access, plan: plan)
        var identities: [String: FileIdentity] = [:]
        for (index, directory) in directories.enumerated() {
            if cancellation.isCancelled { throw FileSystemError.cancelled }
            let step = index + 1
            let root = try access.access(for: directory.rootID)
            let parentComponents = Array(directory.components.dropLast())
            guard let leaf = directory.components.last else { throw FileSystemError.failure("Missing folder creation name.") }
            let parentIdentity: FileIdentity
            if parentComponents == directory.ancestorComponents { parentIdentity = directory.ancestorIdentity }
            else if let identity = identities[directoryAddressKey(rootID: directory.rootID, components: parentComponents)] {
                parentIdentity = identity
            } else { throw FileSystemError.failure("The planned parent folder has no durable creation identity.") }
            let parent = try root.parent(parentComponents, expected: parentIdentity)
            try root.verifyParent(parentComponents, expected: parentIdentity, descriptor: parent.value)
            let parentLocation = RenameDestination(rootID: directory.rootID, parentComponents: parentComponents, parentIdentity: parentIdentity)
            let attempt = UUID()
            try hooks?.onEvent("beforeDirectoryIntent", step)
            try journal.append(kind: "directoryIntent", directoryCreation: DirectoryCreationRecord(id: attempt,
                parent: parentLocation, leafName: leaf, createdIdentity: nil))
            try hooks?.onEvent("afterDirectoryIntent", step)
            try hooks?.onEvent("beforeMkdir", step)
            try root.verifyParent(parentComponents, expected: parentIdentity, descriptor: parent.value)
            guard mkdirat(parent.value, leaf, mode_t(0o755)) == 0 else {
                throw posixFailure("Exclusive folder creation stopped without adopting an existing directory")
            }
            let created = try Descriptor(openat(parent.value, leaf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
            let identity = objectIdentity(try descriptorStat(created.value), volume: root.volume)
            try hooks?.onEvent("afterMkdir", step)
            try root.verifyParent(parentComponents, expected: parentIdentity, descriptor: parent.value)
            try root.verifyParent(directory.components, expected: identity, descriptor: created.value)
            guard try directoryLeaves(created.value).isEmpty else {
                throw FileSystemError.failure("A newly created folder changed before its identity could be recorded.")
            }
            try synchronize(created.value, description: "created media directory", full: false)
            try synchronize(parent.value, description: "created directory parent", full: false)
            try hooks?.onEvent("afterDirectorySync", step)
            try hooks?.onEvent("beforeDirectoryOutcome", step)
            try root.verifyParent(parentComponents, expected: parentIdentity, descriptor: parent.value)
            try root.verifyParent(directory.components, expected: identity, descriptor: created.value)
            try journal.append(kind: "directoryOutcome", directoryCreation: DirectoryCreationRecord(id: attempt,
                parent: parentLocation, leafName: leaf, createdIdentity: identity))
            identities[directory.id] = identity
            try hooks?.onEvent("afterDirectoryOutcome", step)
        }
        return identities
    }
}
