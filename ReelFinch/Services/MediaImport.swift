import Darwin
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem

struct MediaImportSelection: Sendable {
    let folderURL: URL
    /// Nil means an entire folder; file imports contain only explicitly selected primary leaves.
    let selectedFiles: SelectedMediaFiles?
}

enum MediaImportValidator {
    /// Inspect names and filesystem metadata only. The caller runs this on a bounded worker.
    static func validate(_ input: [URL]) throws -> MediaImportSelection {
        guard !input.isEmpty, input.count <= 10_000, input.allSatisfy(\.isFileURL) else {
            throw AppModelError.message("Drop one folder or supported audio and video files from the same folder.")
        }
        let scopes = input.filter { $0.startAccessingSecurityScopedResource() }
        defer { for url in scopes { url.stopAccessingSecurityScopedResource() } }
        let urls = Array(Set(input.map { canonicalSystemPath($0.standardizedFileURL) }))
        var directories: [URL] = []
        var media: [(url: URL, identity: FileIdentity)] = []
        for url in urls {
            try validateAncestors(of: url)
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw AppModelError.message("A dropped item is unavailable. Choose it again or reconnect its volume.") }
            let type = info.st_mode & S_IFMT
            guard type != S_IFLNK else { throw AppModelError.message("Symbolic links cannot be imported. Choose the original folder or media files.") }
            guard info.st_flags & UInt32(SF_DATALESS) == 0 else { throw AppModelError.message("Download cloud files locally before importing them.") }
            let properties = try url.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey, .isUbiquitousItemKey,
                                                              .ubiquitousItemDownloadingStatusKey, .volumeUUIDStringKey])
            guard properties.isPackage != true, properties.isAliasFile != true else {
                throw AppModelError.message("Packages and aliases cannot be imported. Choose an ordinary media folder or file.")
            }
            if properties.isUbiquitousItem == true, properties.ubiquitousItemDownloadingStatus != .current {
                throw AppModelError.message("Download cloud files locally before importing them.")
            }
            if type == S_IFDIR { directories.append(url) }
            else if type == S_IFREG {
                let supported = ScanRequest.videoExtensions.union(ScanRequest.audioExtensions)
                guard supported.contains(url.pathExtension.lowercased()), !url.lastPathComponent.hasPrefix("."), info.st_nlink == 1 else {
                    throw AppModelError.message("Import supported audio or video files without hard links. Associated subtitles and sidecars are found automatically.")
                }
                media.append((url, ScanRequest.importedIdentity(status: info, volumeUUID: properties.volumeUUIDString ?? "")))
            } else { throw AppModelError.message("Only regular media files or one ordinary folder can be imported.") }
        }
        if directories.count == 1, media.isEmpty { return MediaImportSelection(folderURL: directories[0], selectedFiles: nil) }
        guard directories.isEmpty, let parent = media.first?.url.deletingLastPathComponent(),
              media.allSatisfy({ $0.url.deletingLastPathComponent() == parent }),
              let selectedFiles = SelectedMediaFiles(media.map { (leaf: $0.url.lastPathComponent, identity: $0.identity) }) else {
            throw AppModelError.message("Import one folder at a time, or select media files that share the same containing folder.")
        }
        return MediaImportSelection(folderURL: parent, selectedFiles: selectedFiles)
    }

    private static func validateAncestors(of url: URL) throws {
        var ancestor = url.deletingLastPathComponent()
        while ancestor.path != "/" {
            var info = stat()
            guard lstat(ancestor.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
                throw AppModelError.message("The import path includes an unavailable folder or symbolic link. Choose the original media location.")
            }
            if try ancestor.resourceValues(forKeys: [.isPackageKey]).isPackage == true {
                throw AppModelError.message("Files inside application or document packages cannot be imported.")
            }
            ancestor.deleteLastPathComponent()
        }
    }

    /// macOS exposes these fixed system aliases in temporary-file URLs. Never resolve a dropped leaf link.
    private static func canonicalSystemPath(_ url: URL) -> URL {
        for (alias, target) in [("/var", "/private/var"), ("/tmp", "/private/tmp")] {
            guard url.path.hasPrefix(alias + "/"),
                  let actual = try? FileManager.default.destinationOfSymbolicLink(atPath: alias),
                  actual == target || "/" + actual == target else { continue }
            return URL(fileURLWithPath: target + url.path.dropFirst(alias.count), isDirectory: url.hasDirectoryPath)
        }
        return url
    }
}
