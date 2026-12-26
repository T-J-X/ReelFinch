import Darwin
import Foundation
import Testing

let fixtureBaseDirectory: URL = {
    if let parent = ProcessInfo.processInfo.environment["REELFINCH_TEST_ROOT"] {
        return URL(fileURLWithPath: parent, isDirectory: true)
    }
    return FileManager.default.temporaryDirectory
}()

/// Every test owns a unique disposable tree; no test accepts a media-library path.
struct FileSystemFixture: Sendable {
    let directory: URL
    let root: URL
    let journals: URL

    init() throws {
        directory = fixtureBaseDirectory
            .appendingPathComponent("ReelFinch-tests-\(UUID().uuidString)", isDirectory: true)
        root = directory.appendingPathComponent("media", isDirectory: true)
        journals = directory.appendingPathComponent("journals", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: journals, withIntermediateDirectories: true)
    }

    init(reopening directory: URL) throws {
        let temporary = fixtureBaseDirectory.resolvingSymlinksInPath().path
        let resolved = directory.resolvingSymlinksInPath()
        try #require(resolved.deletingLastPathComponent().path == temporary)
        try #require(resolved.lastPathComponent.hasPrefix("ReelFinch-tests-"))
        self.directory = directory
        root = directory.appendingPathComponent("media", isDirectory: true)
        journals = directory.appendingPathComponent("journals", isDirectory: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    func write(_ relativePath: String, contents: String) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func contents(_ relativePath: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
    }

    func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(relativePath).path)
    }
}

/// Unsupported hosts skip APFS qualification explicitly instead of simulating it.
let fixtureVolumeIsAPFS: Bool = {
    var information = statfs()
    let result = fixtureBaseDirectory.path.withCString { statfs($0, &information) }
    guard result == 0 else { return false }
    let capacity = MemoryLayout.size(ofValue: information.f_fstypename)
    return withUnsafePointer(to: &information.f_fstypename) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: capacity) {
            String(cString: $0) == "apfs"
        }
    }
}()

@Suite("Darwin exclusive rename qualification", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct ExclusiveRenameQualificationTests {
    @Test("RENAME_EXCL preserves an existing destination and its source")
    func existingDestinationIsNeverReplaced() throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("source.mkv", contents: "source fixture bytes")
        try fixture.write("destination.mkv", contents: "foreign destination bytes")

        let descriptor = fixture.root.path.withCString { open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW) }
        #expect(descriptor >= 0)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }

        let result = renameatx_np(descriptor, "source.mkv", descriptor, "destination.mkv", UInt32(RENAME_EXCL))
        let error = errno
        #expect(result == -1)
        #expect(error == EEXIST)
        #expect(try fixture.contents("source.mkv") == "source fixture bytes")
        #expect(try fixture.contents("destination.mkv") == "foreign destination bytes")
    }
}
