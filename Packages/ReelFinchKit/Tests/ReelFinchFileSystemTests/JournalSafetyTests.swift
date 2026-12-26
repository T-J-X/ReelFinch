import CryptoKit
import Foundation
import ReelFinchFileSystem
import Testing
import Synchronization

@Suite("Journal integrity", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct JournalSafetyTests {
    @Test("An incomplete final frame preserves verified history")
    func tornFinalRecordIsIgnored() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, operationID) = try await completedOperation(in: fixture)
        let url = fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0, 0, 8]))
        try handle.close()
        let history = try await engine.history()
        #expect(history.count == 1)
        #expect(history.first?.isComplete == true)
        #expect(try fixture.contents("New.mkv") == "original bytes")
    }

    @Test("Earlier journal corruption blocks history without deleting evidence")
    func earlierCorruptionBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, operationID) = try await completedOperation(in: fixture)
        let url = fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog")
        var bytes = try Data(contentsOf: url)
        try #require(bytes.count > 40)
        bytes[40] ^= 1
        try bytes.write(to: url)
        let history = try await engine.history()
        #expect(history.first?.isComplete == false)
        #expect(history.first?.isResolved == false)
        #expect(history.first?.message != nil)
        let fresh = try await makePlan(engine: engine, fixture: fixture, names: ["New.mkv": "Another.mkv"])
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: fresh) }
        #expect(try Data(contentsOf: url) == bytes)
        #expect(try fixture.contents("New.mkv") == "original bytes")
    }

    @Test("An unknown journal schema fails closed")
    func unknownSchemaBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, operationID) = try await completedOperation(in: fixture)
        let url = fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog")
        let bytes = try Data(contentsOf: url)
        let oldLength = bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let oldEnd = 36 + Int(oldLength)
        var header = try #require(try JSONSerialization.jsonObject(with: bytes[36..<oldEnd]) as? [String: Any])
        header["schema"] = 999
        let payload = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
        var length = UInt32(payload.count).bigEndian
        var modified = withUnsafeBytes(of: &length) { Data($0) }
        modified.append(contentsOf: SHA256.hash(data: payload))
        modified.append(payload)
        modified.append(bytes[oldEnd...])
        try modified.write(to: url)
        let history = try await engine.history()
        #expect(history.first?.isComplete == false)
        #expect(history.first?.isResolved == false)
        #expect(history.first?.message != nil)
        let fresh = try await makePlan(engine: engine, fixture: fixture, names: ["New.mkv": "Another.mkv"])
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: fresh) }
        #expect(try Data(contentsOf: url) == modified)
        #expect(try fixture.contents("New.mkv") == "original bytes")
    }

    @Test("Header durability failure causes no media mutation")
    func headerFailurePreservesOriginal() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "original bytes")
        let fault = HeaderFault()
        let hooks = FileSystemHooks { event, _ in
            if event == "beforeHeaderFlush", fault.isFirstAttempt() { throw InjectedJournalFailure() }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        await #expect(throws: InjectedJournalFailure.self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "original bytes")
        #expect(try await engine.history().isEmpty)
        let retry = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        #expect(try await engine.execute(root: fixture.root, plan: retry).isComplete)
        #expect(try await engine.history().count == 1)
        #expect(try fixture.contents("New.mkv") == "original bytes")
    }

    @Test("An externally linked journal cannot be reopened or appended to")
    func linkedHistoryIsPreservedAndBlocked() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, operationID) = try await completedOperation(in: fixture)
        let url = fixture.journals.appendingPathComponent("\(operationID.uuidString).rflog")
        let bytes = try Data(contentsOf: url)
        try FileManager.default.linkItem(at: url, to: fixture.directory.appendingPathComponent("preserved-link"))
        let summary = try #require(try await engine.history().first)
        #expect(!summary.isComplete && summary.entries.isEmpty)
        await #expect(throws: (any Error).self) { try await engine.undoPlan(root: fixture.root, operationID: operationID) }
        #expect(try Data(contentsOf: url) == bytes)
        #expect(try fixture.contents("New.mkv") == "original bytes")
    }

    @Test("A truncated active journal cannot authorize a move", arguments: ["afterPreflight", "afterIntent", "beforeRename"])
    func truncatedJournalStopsTheFirstRename(checkpoint: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "before truncation")
        let hooks = FileSystemHooks { event, _ in
            guard event == checkpoint else { return }
            let logs = try FileManager.default.contentsOfDirectory(at: fixture.journals, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "rflog" }
            guard logs.count == 1, let url = logs.first else { throw InjectedJournalFailure() }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.truncate(atOffset: 0)
            try handle.synchronize()
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "before truncation")
        let url = fixture.journals.appendingPathComponent("\(report.operationID.uuidString).rflog")
        #expect(try Data(contentsOf: url).isEmpty)
        let summary = try #require(try await engine.history().first)
        #expect(!summary.canReview && summary.entries.isEmpty)
    }

    @Test("Replacing the History directory or lock cannot detach a move from its evidence", arguments: [true, false])
    func displacedStoreStopsTheOperation(replaceDirectory: Bool) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "preserved media")
        let displaced = fixture.directory.appendingPathComponent("displaced")
        let hooks = FileSystemHooks { event, _ in
            guard event == "afterPreflight" else { return }
            if replaceDirectory {
                try FileManager.default.moveItem(at: fixture.journals, to: displaced)
                try FileManager.default.createDirectory(at: fixture.journals, withIntermediateDirectories: false)
            } else {
                let lock = fixture.journals.appendingPathComponent(".lock")
                try FileManager.default.moveItem(at: lock, to: displaced)
                try Data().write(to: lock, options: .withoutOverwriting)
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete && report.lastDurableSequence == 1)
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "preserved media")
        await #expect(throws: FileSystemError.self) { try await engine.history() }
        let kept = (replaceDirectory ? displaced : fixture.journals).appendingPathComponent(report.operationID.uuidString + ".rflog")
        #expect(try !Data(contentsOf: kept).isEmpty)
    }

    @Test("A second coordinator cannot own the same journal store")
    func secondStoreOwnerIsRejected() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let (engine, _) = try await completedOperation(in: fixture)
        let competing = RenameCoordinator(journalDirectory: fixture.journals)
        await #expect(throws: (any Error).self) { try await competing.history() }
        #expect(try await engine.history().count == 1)
        #expect(try fixture.contents("New.mkv") == "original bytes")
    }
}

private struct InjectedJournalFailure: Error {}

private final class HeaderFault: Sendable {
    private let pending = Mutex(true)
    func isFirstAttempt() -> Bool {
        pending.withLock { value in
            defer { value = false }
            return value
        }
    }
}

private func completedOperation(in fixture: FileSystemFixture) async throws -> (RenameCoordinator, UUID) {
    try fixture.write("Original.mkv", contents: "original bytes")
    let engine = RenameCoordinator(journalDirectory: fixture.journals)
    let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
    let report = try await engine.execute(root: fixture.root, plan: plan)
    try #require(report.isComplete)
    return (engine, report.operationID)
}
