import Foundation
import Darwin
import CryptoKit
import ReelFinchDomain

public extension ScanRequest {
    /// Use the scanner's identity format for a file chosen before its folder is granted.
    static func importedIdentity(status: stat, volumeUUID: String) -> FileIdentity {
        objectIdentity(status, volume: volumeUUID)
    }
}

enum Scanner {
    static func scan(root: URL, request: ScanRequest, cancellation: FileOperationCancellation,
                     progress: (@Sendable (ScanProgress) -> Void)?) throws -> ScanResult {
        let access = try RootAccess(url: root)
        var files: [FileSnapshot] = []
        var batch: [FileSnapshot] = []
        var skipped = 0
        var inspected = 0
        var issues: [String] = []
        var seen: Set<String> = []
        var pending: [[String]] = [[]]
        while let components = pending.popLast(), !cancellation.isCancelled {
            do {
                let parent = try access.parent(components)
                let parentIdentity = objectIdentity(try descriptorStat(parent.value), volume: access.volume)
                for leaf in try directoryLeaves(parent.value) {
                    if cancellation.isCancelled { break }
                    inspected += 1
                    guard !leaf.hasPrefix("."), let info = try leafStat(leaf, in: parent.value) else { skipped += 1; continue }
                    let relative = components + [leaf]
                    let itemURL = relative.reduce(root) { $0.appendingPathComponent($1) }
                    let type = info.st_mode & S_IFMT
                    guard info.st_dev == dev_t(truncatingIfNeeded: access.identity.device),
                          type == S_IFREG || type == S_IFDIR,
                          info.st_flags & (UInt32(SF_DATALESS) | UInt32(UF_HIDDEN)) == 0 else { skipped += 1; continue }
                    let properties = try itemURL.resourceValues(forKeys: [.isAliasFileKey, .isPackageKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
                    guard properties.isAliasFile != true, properties.isPackage != true,
                          !(properties.isUbiquitousItem == true && properties.ubiquitousItemDownloadingStatus != .current && properties.ubiquitousItemDownloadingStatus != .downloaded) else { skipped += 1; continue }
                    if type == S_IFDIR {
                        if request.recursive { pending.append(relative) } else { skipped += 1 }
                        continue
                    }
                    guard info.st_nlink == 1 else { skipped += 1; continue }
                    let ext = (leaf as NSString).pathExtension.lowercased()
                    guard request.extensions.contains(ext) else { skipped += 1; continue }
                    let identity = objectIdentity(info, volume: access.volume)
                    let key = "\(identity.volumeUUID):\(identity.inode):\(identity.birthSeconds):\(identity.birthNanoseconds)"
                    guard seen.insert(key).inserted else { skipped += 1; continue }
                    let item = FileSnapshot(id: stableID(key), rootID: request.rootID, relativeComponents: relative,
                                            identity: identity, parentIdentity: parentIdentity,
                                            kind: ScanRequest.sidecarExtensions.contains(ext) ? .sidecar :
                                                (ScanRequest.audioExtensions.contains(ext) ? .audio : .video))
                    files.append(item); batch.append(item)
                    if batch.count == 128 {
                        progress?(ScanProgress(files: batch, inspectedCount: inspected)); batch.removeAll(keepingCapacity: true)
                    }
                }
            } catch { issues.append("\(components.joined(separator: "/")): \(error.localizedDescription)") }
        }
        if !batch.isEmpty { progress?(ScanProgress(files: batch, inspectedCount: inspected)) }
        files.sort { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) }
        if cancellation.isCancelled { issues.append("Scan cancelled; the inventory is incomplete.") }
        return ScanResult(rootIdentity: access.identity, rootID: request.rootID, generation: UUID(), files: files, skippedCount: skipped,
                          issues: issues, isComplete: issues.isEmpty && !cancellation.isCancelled,
                          applyEligibility: access.eligibility, caseSensitive: access.caseSensitive)
    }

    private static func stableID(_ text: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
