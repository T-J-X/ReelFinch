import Darwin
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Testing

@Suite("Read-only media scanning")
struct ScannerTests {
    @Test("Recursion excludes hidden trees, links, packages, and artwork")
    func scansOnlySupportedRegularFiles() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Film.MKV", contents: "video")
        try fixture.write("Film.en.forced.srt", contents: "subtitle")
        try fixture.write("Season/Episode.mp4", contents: "episode")
        try fixture.write(".hidden.mkv", contents: "hidden")
        try fixture.write(".hidden-directory/Hidden.mp4", contents: "hidden nested")
        try fixture.write("Bundle.app/Contents/Hidden.mkv", contents: "package member")
        try fixture.write("poster.jpg", contents: "artwork")
        try fixture.write("Film-poster.jpg", contents: "artwork")
        try fixture.write(".reelfinch-protected.tmp", contents: "recovery evidence")
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("linked.mkv"), withDestinationURL: fixture.root.appendingPathComponent("Film.MKV"))
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("linked-directory"), withDestinationURL: fixture.root.appendingPathComponent("Season"))
        let before = try fixture.names()

        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let rootID = UUID()
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: rootID))

        #expect(result.isComplete)
        #expect(result.rootID == rootID)
        #expect(Set(result.files.map(\.relativePath)) == ["Film.MKV", "Film.en.forced.srt", "Season/Episode.mp4"])
        #expect(result.skippedCount >= 5)
        #expect(try fixture.names() == before)
        #expect(try fixture.contents("Film.MKV") == "video")
        #expect(try fixture.contents(".reelfinch-protected.tmp") == "recovery evidence")
    }

    @Test("Nonrecursive scan stays in the selected folder")
    func honorsRecursionOption() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Film.mkv", contents: "video")
        try fixture.write("Season/Episode.mp4", contents: "episode")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID(), recursive: false))
        #expect(result.files.map(\.relativePath) == ["Film.mkv"])
    }

    @Test("Multiple hard links are ineligible")
    func excludesHardLinks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let source = try fixture.write("Film.mkv", contents: "shared bytes")
        try FileManager.default.linkItem(at: source, to: fixture.root.appendingPathComponent("Second.mkv"))
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        #expect(result.files.isEmpty)
        #expect(result.skippedCount >= 2)
        #expect(try fixture.contents("Film.mkv") == "shared bytes")
        #expect(try fixture.contents("Second.mkv") == "shared bytes")
    }

    @Test("Finder-hidden flags exclude files and descendant directories")
    func excludesFinderHiddenItems() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let hiddenFile = try fixture.write("Hidden.mkv", contents: "hidden file bytes")
        try fixture.write("Hidden folder/Nested.mkv", contents: "hidden directory bytes")
        try fixture.write("Visible.mkv", contents: "visible bytes")
        try #require(chflags(hiddenFile.path, UInt32(UF_HIDDEN)) == 0)
        try #require(chflags(fixture.root.appendingPathComponent("Hidden folder").path, UInt32(UF_HIDDEN)) == 0)
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        #expect(result.isComplete)
        #expect(result.files.map(\.relativePath) == ["Visible.mkv"])
        #expect(result.skippedCount >= 2)
        #expect(try fixture.contents("Hidden.mkv") == "hidden file bytes")
        #expect(try fixture.contents("Hidden folder/Nested.mkv") == "hidden directory bytes")
    }

    @Test("Cancellation cannot appear as a complete inventory")
    func cancellationIsExplicit() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Film.mkv", contents: "video")
        let cancellation = FileOperationCancellation()
        cancellation.cancel()
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        do {
            let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()), cancellation: cancellation)
            #expect(!result.isComplete)
        } catch FileSystemError.cancelled {
            // An explicit cancellation error is also a valid incomplete-scan result.
        }
        #expect(try fixture.contents("Film.mkv") == "video")
    }
}

func makePlan(engine: RenameCoordinator, fixture: FileSystemFixture, names: [String: String], groupID: UUID? = nil) async throws -> RenamePlan {
    let scan = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
    let entries = scan.files.compactMap { file -> RenameEntry? in
        guard let destination = names[file.relativePath] else { return nil }
        return RenameEntry(source: file, destinationLeaf: destination, groupID: groupID ?? UUID())
    }
    try #require(entries.count == names.count, "Every requested synthetic source must have been scanned")
    return RenamePlan(rootID: scan.rootID, rootIdentity: scan.rootIdentity, generation: scan.generation, entries: entries)
}
