import Foundation
import Darwin
import ReelFinchDomain

enum DestinationDiscovery {
    static func inventory(root: URL, rootID: UUID, cancellation: FileOperationCancellation) throws -> DestinationInventory {
        if cancellation.isCancelled { throw FileSystemError.cancelled }
        let access = try RootAccess(url: root)
        let properties = try root.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey, .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey])
        guard properties.isPackage != true, properties.isAliasFile != true,
              !(properties.isUbiquitousItem == true && properties.ubiquitousItemDownloadingStatus != .current &&
                properties.ubiquitousItemDownloadingStatus != .downloaded),
              try descriptorStat(access.descriptor.value).st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0 else {
            throw FileSystemError.failure("Choose an available ordinary destination folder, outside packages and cloud placeholders.")
        }
        try access.verifyRoot()
        let listing = try directoryListing(access.descriptor.value)
        var directories = [DestinationDirectory(
            destination: RenameDestination(rootID: rootID, parentComponents: [], parentIdentity: access.identity),
            listing: listing)]
        for name in listing.leaves where validLeaf(name) && !name.hasPrefix(".") {
            if cancellation.isCancelled { throw FileSystemError.cancelled }
            guard let information = try leafStat(name, in: access.descriptor.value),
                  information.st_mode & S_IFMT == S_IFDIR,
                  information.st_dev == dev_t(truncatingIfNeeded: access.identity.device),
                  information.st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0 else { continue }
            let childURL = root.appendingPathComponent(name, isDirectory: true)
            let childProperties = try childURL.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey,
                .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            guard childProperties.isPackage != true, childProperties.isAliasFile != true,
                  !(childProperties.isUbiquitousItem == true && childProperties.ubiquitousItemDownloadingStatus != .current &&
                    childProperties.ubiquitousItemDownloadingStatus != .downloaded) else { continue }
            let identity = objectIdentity(information, volume: access.volume)
            let parent = try access.parent([name], expected: identity)
            try access.verifyParent([name], expected: identity, descriptor: parent.value)
            directories.append(DestinationDirectory(
                destination: RenameDestination(rootID: rootID, parentComponents: [name], parentIdentity: identity),
                listing: try directoryListing(parent.value)))
        }
        if cancellation.isCancelled { throw FileSystemError.cancelled }
        try access.verifyRoot()
        return DestinationInventory(rootID: rootID, rootIdentity: access.identity, directories: directories,
                                    plannedDirectories: [], applyEligibility: access.eligibility, caseSensitive: access.caseSensitive)
    }

    /// Resolves only the requested paths. Missing components are recorded, never created during preview.
    static func resolve(root: URL, rootID: UUID, requestedPaths: [[String]],
                        requiredDirectories: [RenameDestination],
                        cancellation: FileOperationCancellation) throws -> DestinationInventory {
        if cancellation.isCancelled { throw FileSystemError.cancelled }
        let bindings = try RequiredDestinationDirectories(rootID: rootID, expected: requiredDirectories)
        let access = try RootAccess(url: root)
        try bindings.verify([], identity: access.identity)
        var directories: [DestinationDirectory] = []
        var planned: [String: PlannedDirectory] = [:]
        var seen: Set<Data> = []
        // Share a read-only lookup for siblings during this one discovery pass.
        // Every matching component is still inspected and opened without following links.
        var namesByParent: [String: [String: [String]]] = [:]
        for components in requestedPaths {
            if cancellation.isCancelled { throw FileSystemError.cancelled }
            guard components.allSatisfy({ validLeaf($0) && !$0.hasPrefix(".") }) else {
                throw FileSystemError.failure("An organization folder contains an unsupported path component.")
            }
            let address = directoryAddressKey(rootID: rootID, components: components)
            guard seen.insert(Data(address.utf8)).inserted else { continue }
            var existing: [String] = []
            var identity = access.identity
            var parent = try access.parent([], expected: identity)
            var missing = false
            for component in components {
                if cancellation.isCancelled { throw FileSystemError.cancelled }
                try access.verifyParent(existing, expected: identity, descriptor: parent.value)
                let key = directoryKey(identity)
                if namesByParent[key] == nil {
                    namesByParent[key] = Dictionary(grouping: try directoryLeaves(parent.value)) {
                        equivalentLeaf($0, caseSensitive: access.caseSensitive)
                    }
                }
                let lookup = equivalentLeaf(component, caseSensitive: access.caseSensitive)
                let matches = namesByParent[key]?[lookup] ?? []
                if matches.isEmpty { missing = true; break }
                guard matches.count == 1, let actual = matches.first, actual.utf8.elementsEqual(component.utf8),
                      let information = try leafStat(actual, in: parent.value), information.st_mode & S_IFMT == S_IFDIR else {
                    throw FileSystemError.failure("An organization folder is occupied or differs in spelling: \(component). Choose its exact existing folder name.")
                }
                existing.append(component)
                identity = objectIdentity(information, volume: access.volume)
                try bindings.verify(existing, identity: identity)
                parent = try access.parent(existing, expected: identity)
            }
            try access.verifyParent(existing, expected: identity, descriptor: parent.value)
            if missing {
                let maximum = fpathconf(parent.value, _PC_NAME_MAX)
                for count in (existing.count + 1)...components.count {
                    let prefix = Array(components.prefix(count))
                    try bindings.verify(prefix, identity: nil)
                    try NamingEngine.validateDirectoryLeaf(components[count - 1], maximumNameBytes: maximum > 0 ? maximum : 255)
                    let directory = PlannedDirectory(rootID: rootID, components: prefix,
                        ancestorComponents: existing, ancestorIdentity: identity)
                    planned[directory.id] = directory
                }
                directories.append(DestinationDirectory(destination: RenameDestination(rootID: rootID,
                    parentComponents: components, parentIdentity: nil), listing: ([], [])))
            } else {
                directories.append(DestinationDirectory(destination: RenameDestination(rootID: rootID,
                    parentComponents: components, parentIdentity: identity), listing: try directoryListing(parent.value)))
            }
        }
        try access.verifyRoot()
        if cancellation.isCancelled { throw FileSystemError.cancelled }
        return DestinationInventory(rootID: rootID, rootIdentity: access.identity, directories: directories,
            plannedDirectories: planned.values.sorted(by: directoryCreationOrder),
            applyEligibility: access.eligibility, caseSensitive: access.caseSensitive)
    }
}
