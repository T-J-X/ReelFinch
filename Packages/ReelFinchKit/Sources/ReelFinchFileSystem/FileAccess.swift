import Foundation
import Darwin
import ReelFinchDomain

final class Descriptor {
    let value: Int32
    init(_ value: Int32) throws {
        guard value >= 0 else { throw posixFailure("Open failed") }
        self.value = value
    }
    deinit { Darwin.close(value) }
}

func posixFailure(_ operation: String) -> FileSystemError {
    let code = errno
    return .failure("\(operation): \(String(cString: strerror(code))) (\(code)).")
}

func validLeaf(_ leaf: String, allowStaging: Bool = false) -> Bool {
    !leaf.isEmpty && leaf != "." && leaf != ".." && !leaf.contains("/") && !leaf.contains("\0")
        && (allowStaging || !leaf.hasPrefix(".reelfinch-"))
}

func objectIdentity(_ info: stat, volume: String) -> FileIdentity {
    FileIdentity(volumeUUID: volume, device: UInt64(UInt32(bitPattern: info.st_dev)), inode: UInt64(info.st_ino),
                 birthSeconds: Int64(info.st_birthtimespec.tv_sec), birthNanoseconds: Int64(info.st_birthtimespec.tv_nsec),
                 modificationSeconds: Int64(info.st_mtimespec.tv_sec), modificationNanoseconds: Int64(info.st_mtimespec.tv_nsec),
                 size: UInt64(max(0, info.st_size)), linkCount: UInt64(info.st_nlink))
}

func descriptorStat(_ descriptor: Int32) throws -> stat {
    var info = stat()
    guard fstat(descriptor, &info) == 0 else { throw posixFailure("Cannot inspect open item") }
    return info
}

func leafStat(_ leaf: String, in parent: Int32) throws -> stat? {
    guard validLeaf(leaf, allowStaging: true) else { throw FileSystemError.failure("Invalid filename component.") }
    var info = stat()
    let result = fstatat(parent, leaf, &info, AT_SYMLINK_NOFOLLOW)
    if result == 0 { return info }
    if errno == ENOENT { return nil }
    throw posixFailure("Cannot inspect directory entry")
}

func directoryLeaves(_ descriptor: Int32) throws -> [String] {
    try directoryListing(descriptor).leaves
}

/// Preserve the exact bytes of known directory names. An unknown type is
/// never evidence for dismissing a potential occupant.
func directoryListing(_ descriptor: Int32) throws -> (leaves: [String], directories: Set<Data>) {
    let copy = dup(descriptor)
    guard copy >= 0 else { throw posixFailure("Cannot read directory") }
    guard let directory = fdopendir(copy) else { close(copy); throw posixFailure("Cannot enumerate directory") }
    defer { closedir(directory) }
    rewinddir(directory)
    var leaves: [String] = []
    var directories: Set<Data> = []
    while true {
        errno = 0
        guard let entry = readdir(directory) else {
            if errno != 0 { throw posixFailure("Directory enumeration failed") }
            break
        }
        let length = Int(entry.pointee.d_namlen)
        let bytes = withUnsafeBytes(of: entry.pointee.d_name) { Array($0.prefix(length)) }
        guard let leaf = String(bytes: bytes, encoding: .utf8), Array(leaf.utf8) == bytes else {
            throw FileSystemError.failure("A directory contains a filename that cannot be represented safely.")
        }
        guard leaf != ".", leaf != ".." else { continue }
        leaves.append(leaf)
        if entry.pointee.d_type == UInt8(DT_DIR) { directories.insert(Data(bytes)) }
    }
    return (leaves.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }, directories)
}

func descriptorLeaf(_ descriptor: Int32) throws -> String {
    var bytes = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard fcntl(descriptor, F_GETPATH, &bytes) == 0,
          let path = String(validating: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) else {
        throw posixFailure("Cannot verify the open file's current spelling")
    }
    return (path as NSString).lastPathComponent
}

/// A successful lookup on APFS can hide a case or Unicode spelling change.
func verifySpelling(_ expected: String, descriptor: Int32) throws {
    let actual = try descriptorLeaf(descriptor)
    guard actual.utf8.elementsEqual(expected.utf8) else {
        throw FileSystemError.failure("A file or folder name differs from its reviewed spelling. Check the current paths before continuing.")
    }
}

final class RootAccess {
    let url: URL
    let descriptor: Descriptor
    let volume: String
    let identity: FileIdentity
    let caseSensitive: Bool
    let eligibility: String?
    private let scopeStarted: Bool

    init(url: URL) throws {
        self.url = url
        scopeStarted = url.startAccessingSecurityScopedResource()
        do {
            descriptor = try Descriptor(open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
            try validateRootStructure(url, descriptor: descriptor.value)
            let values = try url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeSupportsCaseSensitiveNamesKey])
            volume = values.volumeUUIDString ?? ""
            caseSensitive = values.volumeSupportsCaseSensitiveNames ?? false
            identity = objectIdentity(try descriptorStat(descriptor.value), volume: volume)
            var filesystem = statfs()
            guard fstatfs(descriptor.value, &filesystem) == 0 else { throw posixFailure("Cannot inspect volume") }
            let kind = withUnsafeBytes(of: filesystem.f_fstypename) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
            if kind != "apfs" || filesystem.f_flags & UInt32(MNT_LOCAL) == 0 {
                eligibility = "Apply requires a local APFS volume. Preview is available."
            } else if volume.isEmpty || values.volumeSupportsCaseSensitiveNames == nil {
                eligibility = "The volume's identity or filename behavior could not be verified."
            } else if filesystem.f_flags & UInt32(MNT_RDONLY) != 0 {
                eligibility = "This volume is read-only."
            } else { eligibility = nil }
        } catch {
            if scopeStarted { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }
    deinit { if scopeStarted { url.stopAccessingSecurityScopedResource() } }

    func verifyRoot() throws {
        let current = try Descriptor(open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        guard identity.matchesObject(objectIdentity(try descriptorStat(current.value), volume: volume)) else {
            throw FileSystemError.failure("The selected folder moved or changed. Choose it again.")
        }
        try validateRootStructure(url, descriptor: current.value)
        if eligibility == nil { try verifySpelling(url.lastPathComponent, descriptor: current.value) }
    }

    func parent(_ components: [String], expected: FileIdentity? = nil) throws -> Descriptor {
        var result = try Descriptor(dup(descriptor.value))
        var currentURL = url
        for component in components {
            guard validLeaf(component), !component.hasPrefix(".") else { throw FileSystemError.failure("Unsupported parent path.") }
            result = try Descriptor(openat(result.value, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
            guard try descriptorStat(result.value).st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0 else {
                throw FileSystemError.failure("A parent folder is hidden or unavailable.")
            }
            currentURL.appendPathComponent(component)
            let properties = try currentURL.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey,
                .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
            guard properties.isPackage != true, properties.isAliasFile != true,
                  !(properties.isUbiquitousItem == true && properties.ubiquitousItemDownloadingStatus != .current &&
                    properties.ubiquitousItemDownloadingStatus != .downloaded) else {
                throw FileSystemError.failure("A package, alias, or unavailable cloud folder is outside the supported folder scope.")
            }
            guard (try descriptorStat(result.value)).st_dev == dev_t(truncatingIfNeeded: identity.device) else {
                throw FileSystemError.failure("A nested volume is outside the selected folder's rename scope.")
            }
            if expected != nil, eligibility == nil { try verifySpelling(component, descriptor: result.value) }
        }
        if let expected, !expected.matchesObject(objectIdentity(try descriptorStat(result.value), volume: volume), allowDeviceChange: true) {
            throw FileSystemError.failure("A parent folder's identity changed. Rescan before renaming.")
        }
        return result
    }

    func verifyParent(_ snapshot: FileSnapshot, descriptor: Int32) throws {
        try verifyParent(snapshot.parentComponents, expected: snapshot.parentIdentity, descriptor: descriptor)
    }

    func verifyParent(_ components: [String], expected: FileIdentity, descriptor: Int32) throws {
        try verifyRoot()
        let resolved = try parent(components, expected: expected)
        guard objectIdentity(try descriptorStat(resolved.value), volume: volume).matchesObject(objectIdentity(try descriptorStat(descriptor), volume: volume)) else {
            throw FileSystemError.failure("A parent folder moved during the operation. Recovery is required.")
        }
    }
}

private func validateRootStructure(_ url: URL, descriptor: Int32) throws {
    let properties = try url.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey, .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey])
    guard properties.isPackage != true, properties.isAliasFile != true,
          !(properties.isUbiquitousItem == true && properties.ubiquitousItemDownloadingStatus != .current &&
            properties.ubiquitousItemDownloadingStatus != .downloaded),
          try descriptorStat(descriptor).st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0 else {
        throw FileSystemError.failure("A selected folder is hidden, unavailable, an alias, or a package. Choose an ordinary available folder.")
    }
}

/// All scopes are held on the dedicated worker for the complete operation.
final class OperationAccess {
    let primary: RootAccess
    let roots: [UUID: RootAccess]

    init(roots urls: [UUID: URL], plan: RenamePlan, expectedPrimaryIdentity: FileIdentity? = nil) throws {
        guard let primaryIdentity = plan.rootIdentity ?? expectedPrimaryIdentity else {
            throw FileSystemError.failure("The reviewed source folder identity is missing. Rescan before applying.")
        }
        var identities = [plan.rootID: primaryIdentity]
        for root in plan.additionalRoots ?? [] {
            guard identities[root.id] == nil else { throw FileSystemError.failure("The reviewed plan repeats a folder grant.") }
            identities[root.id] = root.identity
        }
        var opened: [UUID: RootAccess] = [:]
        for id in identities.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let url = urls[id], let expected = identities[id] else {
                throw FileSystemError.failure("Grant access to every source and destination folder in this operation.")
            }
            let access = try RootAccess(url: url)
            guard expected.matchesObject(access.identity, allowDeviceChange: true) else {
                throw FileSystemError.failure("A source or destination root changed. Choose the original folder and review again.")
            }
            opened[id] = access
        }
        guard let primary = opened[plan.rootID] else { throw FileSystemError.failure("The original source folder is unavailable.") }
        self.primary = primary
        roots = opened
    }

    func access(for rootID: UUID) throws -> RootAccess {
        guard let access = roots[rootID] else { throw FileSystemError.failure("A file location refers to an unreviewed folder grant.") }
        return access
    }
}

func equivalentLeaf(_ leaf: String, caseSensitive: Bool) -> String {
    let normalized = leaf.precomposedStringWithCanonicalMapping
    return caseSensitive ? normalized : normalized.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
}
