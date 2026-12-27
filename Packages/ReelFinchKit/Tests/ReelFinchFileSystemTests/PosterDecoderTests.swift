#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import ReelFinchFileSystem
import Testing

@Suite("Read-only poster decoding")
struct PosterDecoderTests {
    // Read the existing application icon from the checkout. Never create links to the original.
    private var icon: URL {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let checkout = tests.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return checkout.appendingPathComponent("ReelFinch/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png")
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReelFinch-poster-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    @Test func imageIODownsamplesRealPNGAndCapsPreviewSize() throws {
        let bytes = try Data(contentsOf: icon)
        let input = CGImageSourceCreateWithData(bytes as CFData, nil)
        let source = try #require(input)
        let fullSize = CGImageSourceCreateImageAtIndex(source, 0, nil)
        let original = try #require(fullSize)
        #expect(original.width == 1024 && original.height == 1024)
        let tile = try PosterDecoder.decode(bytes, maxPixelSize: 185)
        #expect(tile.width == 185 && tile.height == 185)
        let preview = try PosterDecoder.decode(bytes, maxPixelSize: 1024)
        #expect(preview.width == 720 && preview.height == 720)
        #expect(preview.bytesPerRow * preview.height <= 8 * 1024 * 1024)
        #expect(throws: PosterReadError.unreadable) {
            _ = try PosterDecoder.decode(bytes, maxPixelSize: 0)
        }
    }

    @Test func unsupportedTruncatedAndOverBudgetResponsesAreRejected() throws {
        let malformed = [
            Data(), Data("Unrelated content".utf8), Data([0xff, 0xd8, 0xff]),
            Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Data("RIFF0000WEBP".utf8)
        ]
        for bytes in malformed {
            #expect(throws: PosterReadError.unreadable) {
                _ = try PosterDecoder.decode(bytes, maxPixelSize: 185)
            }
        }
        // Even an otherwise readable PNG with excess trailing bytes must fail the transfer cap.
        var overBudget = try Data(contentsOf: icon)
        let limit = 5 * 1024 * 1024
        try #require(overBudget.count <= limit)
        overBudget.append(Data(count: limit + 1 - overBudget.count))
        #expect(throws: PosterReadError.unreadable) {
            _ = try PosterDecoder.decode(overBudget, maxPixelSize: 185)
        }
    }

    @Test func singleSelectedCopyIsReadWithoutChangingItsBytesOrDirectory() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let selected = directory.appendingPathComponent("Selected artwork.png")
        try FileManager.default.copyItem(at: icon, to: selected)
        let original = try Data(contentsOf: icon)
        let image = try PosterDecoder.readSelection(selected)
        #expect(image.width == 720 && image.height == 720)
        let after = try Data(contentsOf: selected)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(after == original)
        #expect(names == [selected.lastPathComponent])
    }

    @Test func symbolicLinksAndMultipleHardLinksCannotAuthorizeASelection() throws {
        let manager = FileManager.default
        let directory = try temporaryDirectory()
        defer { try? manager.removeItem(at: directory) }
        let folder = directory.appendingPathComponent("Originals", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        let copy = folder.appendingPathComponent("Cover.png")
        try manager.copyItem(at: icon, to: copy)
        let sibling = folder.appendingPathComponent("Sibling.png")
        let linkedParent = directory.appendingPathComponent("Linked", isDirectory: true)
        try manager.createSymbolicLink(at: sibling, withDestinationURL: copy)
        try manager.createSymbolicLink(at: linkedParent, withDestinationURL: folder)
        #expect(throws: PosterReadError.unavailable) { _ = try PosterDecoder.readSelection(sibling) }
        #expect(throws: PosterReadError.unavailable) {
            _ = try PosterDecoder.readSelection(linkedParent.appendingPathComponent(copy.lastPathComponent))
        }
        // The ordinary target is still valid until another hard link exists.
        _ = try PosterDecoder.readSelection(copy)
        let hardLink = folder.appendingPathComponent("Another name.png")
        try manager.linkItem(at: copy, to: hardLink)
        for url in [copy, hardLink] {
            #expect(throws: PosterReadError.unavailable) { _ = try PosterDecoder.readSelection(url) }
        }
    }

    @Test func selectionRejectsNonFileURLsDirectoriesAndPackageContents() throws {
        let manager = FileManager.default
        let directory = try temporaryDirectory()
        defer { try? manager.removeItem(at: directory) }
        let package = directory.appendingPathComponent("Example.app", isDirectory: true)
        let contents = package.appendingPathComponent("Contents", isDirectory: true)
        try manager.createDirectory(at: contents, withIntermediateDirectories: true)
        let enclosed = contents.appendingPathComponent("Cover.png")
        try manager.copyItem(at: icon, to: enclosed)
        let nonFile = try #require(URL(string: "data:text/plain,unrelated"))
        for url in [nonFile, directory, package, enclosed] {
            #expect(throws: PosterReadError.unavailable) { _ = try PosterDecoder.readSelection(url) }
        }
    }

    @Test func localByteLimitIsCheckedBeforeImageDecoding() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let invalid = directory.appendingPathComponent("Malformed.png")
        try Data("Unrelated content".utf8).write(to: invalid, options: .withoutOverwriting)
        #expect(throws: PosterReadError.unreadable) { _ = try PosterDecoder.readSelection(invalid) }
        let tooLarge = directory.appendingPathComponent("Too large.png")
        try Data(count: 16 * 1024 * 1024 + 1).write(to: tooLarge, options: .withoutOverwriting)
        #expect(throws: PosterReadError.unavailable) { _ = try PosterDecoder.readSelection(tooLarge) }
    }
}
#endif
