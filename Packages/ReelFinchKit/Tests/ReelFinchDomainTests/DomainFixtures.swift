import Foundation
import ReelFinchDomain

struct DomainFixtures {
    let rootID = UUID()
    let generation = UUID()

    func file(_ leaf: String, folder: [String] = [], kind: FileKind = .video,
              inode: UInt64 = 100) -> FileSnapshot {
        let parentInode = folder.joined(separator: "/").utf8.reduce(UInt64(2)) {
            ($0 &* 109_951_162_821) ^ UInt64($1)
        }
        return FileSnapshot(rootID: rootID, relativeComponents: folder + [leaf],
                            identity: identity(inode: inode), parentIdentity: identity(inode: parentInode), kind: kind)
    }

    func identity(inode: UInt64 = 100, device: UInt64 = 1,
                  modificationNanoseconds: Int64 = 123_456_789,
                  size: UInt64 = 512, linkCount: UInt64 = 1) -> FileIdentity {
        FileIdentity(volumeUUID: "synthetic-apfs-volume", device: device, inode: inode,
                     birthSeconds: 1_700_000_000, birthNanoseconds: 987_654_321,
                     modificationSeconds: 1_700_000_100,
                     modificationNanoseconds: modificationNanoseconds, size: size, linkCount: linkCount)
    }

    func plan(files: [FileSnapshot], selections: [UUID: MetadataSelection],
              selectedIDs: Set<UUID>? = nil, policy: NamingPolicy = NamingPolicy()) -> RenamePlan {
        RenamePlanner.plan(rootID: rootID, generation: generation, files: files,
                           selections: selections,
                           selectedIDs: selectedIDs ?? Set(files.filter { $0.kind == .video }.map(\.id)),
                           policy: policy)
    }
}
