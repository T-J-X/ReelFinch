import CryptoKit
import Foundation
import ReelFinchFileSystem
import Testing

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
        let hooks = FileSystemHooks { event, _ in
            if event == "beforeHeaderFlush" { throw InjectedJournalFailure() }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        do {
            let report = try await engine.execute(root: fixture.root, plan: plan)
            #expect(!report.isComplete)
        } catch { }
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "original bytes")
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

private func completedOperation(in fixture: FileSystemFixture) async throws -> (RenameCoordinator, UUID) {
    try fixture.write("Original.mkv", contents: "original bytes")
    let engine = RenameCoordinator(journalDirectory: fixture.journals)
    let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
    let report = try await engine.execute(root: fixture.root, plan: plan)
    try #require(report.isComplete)
    return (engine, report.operationID)
}
