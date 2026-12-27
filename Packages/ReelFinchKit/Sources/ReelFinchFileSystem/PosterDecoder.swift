#if os(macOS)
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PosterReadError: LocalizedError, Sendable, Equatable {
    case unreadable, unavailable, oversized

    public var errorDescription: String? {
        switch self {
        case .unreadable:
            String(localized: "ReelFinch couldn’t read this poster. Use a single-frame JPEG, PNG or WebP image.")
        case .unavailable:
            String(localized: "Choose a downloaded image up to 16 MiB on a local drive.")
        case .oversized:
            String(localized: "Choose a poster up to 8,192 pixels per side and 32 megapixels in total.")
        }
    }
}

/// Synchronous, read-only work for the app's bounded storage queue.
public enum PosterDecoder {
    private static let remoteByteLimit = 5 * 1_024 * 1_024
    private static let localByteLimit = 16 * 1_024 * 1_024
    private static let thumbnailLimit = 720

    private static let unreadable = PosterReadError.unreadable
    private static let unavailable = PosterReadError.unavailable

    public nonisolated static func decode(_ data: Data, maxPixelSize: Int) throws -> CGImage {
        guard data.count <= remoteByteLimit else { throw unreadable }
        return try thumbnail(data, maxPixelSize: maxPixelSize)
    }

    /// Only an explicit Open panel selection may enter this path. The scope ends
    /// before ImageIO receives the verified in-memory bytes.
    public nonisolated static func readSelection(_ url: URL) throws -> CGImage {
        let bytes = try selectedBytes(url)
        return try thumbnail(bytes, maxPixelSize: thumbnailLimit)
    }

    private static func thumbnail(_ data: Data, maxPixelSize: Int) throws -> CGImage {
        // Reject unrelated formats before asking ImageIO to inspect the container.
        guard maxPixelSize > 0, let type = imageType(data) else { throw unreadable }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let identifier = CGImageSourceGetType(source), identifier as String == type.identifier,
              CGImageSourceGetStatus(source) == .statusComplete, CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw unreadable }
        guard width <= 8_192, height <= 8_192, width * height <= 32_000_000 else {
            throw PosterReadError.oversized
        }

        let limit = min(maxPixelSize, thumbnailLimit, max(width, height))
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              (1...limit).contains(image.width), (1...limit).contains(image.height),
              image.bytesPerRow <= (8 * 1_024 * 1_024) / image.height else { throw unreadable }
        return image
    }

    private static func imageType(_ data: Data) -> UTType? {
        if data.starts(with: [0xff, 0xd8, 0xff]) { return .jpeg }
        if data.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) { return .png }
        guard data.starts(with: "RIFF".utf8), data.dropFirst(8).starts(with: "WEBP".utf8) else { return nil }
        // A still-only WebP reader may expose just the first frame of an animation.
        let chunk = data.dropFirst(12)
        if chunk.starts(with: "VP8X".utf8) {
            guard let flags = chunk.dropFirst(8).first, flags & 0x02 == 0 else { return nil }
        }
        return .webP
    }

    private static func selectedBytes(_ selection: URL) throws -> Data {
        guard selection.isFileURL, selection.baseURL == nil, !selection.hasDirectoryPath,
              selection.host?.isEmpty != false || selection.host == "localhost",
              selection.user == nil, selection.password == nil, selection.port == nil,
              selection.query == nil, selection.fragment == nil, selection.path.hasPrefix("/"),
              !selection.path.utf8.contains(0), !selection.pathComponents.contains(".."),
              !selection.pathComponents.contains(".") else { throw unavailable }
        let started = selection.startAccessingSecurityScopedResource()
        defer { if started { selection.stopAccessingSecurityScopedResource() } }

        let url = localURL(selection)
        let expected = try validatedFile(url)
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard descriptor >= 0 else { throw unavailable }
        defer { Darwin.close(descriptor) }
        var volume = statfs()
        var held = stat()
        guard fstatfs(descriptor, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0,
              fstat(descriptor, &held) == 0, matches(held, expected) else { throw unavailable }

        var data = Data(count: Int(expected.st_size))
        try data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            guard let base = bytes.baseAddress else { throw unavailable }
            var offset = 0
            while offset < bytes.count {
                let amount = Darwin.read(descriptor, base.advanced(by: offset), bytes.count - offset)
                if amount < 0 && errno == EINTR { continue }
                guard amount > 0 else { throw unavailable }
                offset += amount
            }
        }
        guard fstat(descriptor, &held) == 0, matches(held, expected),
              matches(try validatedFile(url), expected) else { throw unavailable }
        return data
    }

    /// Accept only the fixed system aliases used in macOS temporary paths.
    /// Never resolve a user-selected symbolic link.
    private static func localURL(_ selection: URL) -> URL {
        for alias in ["/var", "/tmp"] where selection.path.hasPrefix(alias + "/") {
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: alias),
                  target == "/private" + alias || target == "private" + alias else { continue }
            return URL(fileURLWithPath: "/private" + selection.path, isDirectory: false)
        }
        return selection
    }

    private static func validatedFile(_ url: URL) throws -> stat {
        var parent = URL(fileURLWithPath: "/", isDirectory: true)
        for component in url.pathComponents.dropFirst().dropLast() {
            parent.appendPathComponent(component, isDirectory: true)
            var info = stat()
            guard lstat(parent.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_flags & UInt32(SF_DATALESS) == 0, isAvailable(parent) else { throw unavailable }
        }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_flags & UInt32(SF_DATALESS) == 0,
              info.st_size > 0, info.st_size <= off_t(localByteLimit), isAvailable(url) else { throw unavailable }
        return info
    }

    private static func isAvailable(_ url: URL) -> Bool {
        var item = url
        item.removeAllCachedResourceValues()
        guard let values = try? item.resourceValues(forKeys: [.volumeIsLocalKey, .isPackageKey, .isAliasFileKey,
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.volumeIsLocal == true, values.isPackage != true, values.isAliasFile != true else { return false }
        return values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus == .current ||
            values.ubiquitousItemDownloadingStatus == .downloaded
    }

    private static func matches(_ actual: stat, _ expected: stat) -> Bool {
        actual.st_dev == expected.st_dev && actual.st_ino == expected.st_ino &&
            actual.st_mode == expected.st_mode && actual.st_nlink == 1 && actual.st_flags == expected.st_flags &&
            actual.st_size == expected.st_size &&
            actual.st_birthtimespec.tv_sec == expected.st_birthtimespec.tv_sec &&
            actual.st_birthtimespec.tv_nsec == expected.st_birthtimespec.tv_nsec &&
            actual.st_mtimespec.tv_sec == expected.st_mtimespec.tv_sec &&
            actual.st_mtimespec.tv_nsec == expected.st_mtimespec.tv_nsec &&
            actual.st_ctimespec.tv_sec == expected.st_ctimespec.tv_sec &&
            actual.st_ctimespec.tv_nsec == expected.st_ctimespec.tv_nsec
    }
}
#endif
