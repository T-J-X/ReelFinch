import Darwin
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Synchronization
import Testing

private let isCrashHelper = ProcessInfo.processInfo.environment["REELFINCH_CRASH_HELPER"] == "1"

@Suite("Process-crash recovery", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct RecoveryProcessTests {
    @Test("Child process crash checkpoints", .enabled(if: isCrashHelper, "Invoked only by the process-crash parent"))
    func crashHelper() async throws {
        let environment = ProcessInfo.processInfo.environment
        let directory = try #require(environment["REELFINCH_CRASH_DIRECTORY"])
        let checkpoint = try #require(environment["REELFINCH_CRASH_CHECKPOINT"])
        let fixture = try FileSystemFixture(reopening: URL(fileURLWithPath: directory))
        let checkpointParts = checkpoint.split(separator: ":")
        let occurrence = checkpointParts.count > 1 ? Int(checkpointParts[1]) ?? 1 : 1
        let counter = CrashCheckpointCounter()
        let hooks = FileSystemHooks { event, _ in
            if event == checkpointParts[0], counter.increment() == occurrence { _exit(71) }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let shape = environment["REELFINCH_CRASH_SHAPE"] ?? "single"
        let names: [String: String]
        switch shape {
        case "cycle": names = ["One.mkv": "Two.mkv", "Two.mkv": "One.mkv"]
        case "sidecar": names = ["One.mkv": "New.mkv", "One.en.srt": "New.en.srt"]
        default: names = ["One.mkv": "New.mkv"]
        }
        let plan = try await makePlan(engine: engine, fixture: fixture, names: names, groupID: UUID())
        _ = try await engine.execute(root: fixture.root, plan: plan)
        Issue.record("The requested crash checkpoint was not reached: \(checkpoint)")
    }

    @Test("Fresh processes reconcile durable intent and observed files", .enabled(if: !isCrashHelper), arguments: [
        "afterHeaderFlush", "beforeIntent", "afterIntent", "beforeRename", "afterRename", "afterOutcomeWrite",
        "afterOutcomeFlush", "afterComponent", "beforeComplete", "afterIntent:2", "afterRename:2",
        "afterOutcomeWrite:2", "afterOutcomeFlush:2"
    ], ["single", "cycle", "sidecar"])
    func crashAndRecover(checkpoint: String, shape: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "first fixture identity")
        if shape == "cycle" { try fixture.write("Two.mkv", contents: "second fixture identity") }
        if shape == "sidecar" { try fixture.write("One.en.srt", contents: "subtitle fixture identity") }

        let status = try await runCrashHelper(fixture: fixture, checkpoint: checkpoint, shape: shape)
        try #require(status == 71, "The helper must terminate abruptly at its requested checkpoint, not exit normally")

        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let operation = try #require(try await engine.history().first)
        #expect(!operation.isComplete)
        let recovery = try await engine.recoveryPlan(root: fixture.root, operationID: operation.id, direction: .continueRenaming)
        let repeated = try await engine.recoveryPlan(root: fixture.root, operationID: operation.id, direction: .continueRenaming)
        #expect(recovery.entries.map(\.source.relativePath) == repeated.entries.map(\.source.relativePath))
        #expect(recovery.entries.map(\.destinationLeaf) == repeated.entries.map(\.destinationLeaf))
        let report = try await engine.execute(root: fixture.root, plan: repeated)
        #expect(report.isComplete)
        if shape == "cycle" {
            #expect(try fixture.contents("Two.mkv") == "first fixture identity")
            #expect(try fixture.contents("One.mkv") == "second fixture identity")
        } else {
            #expect(try fixture.contents("New.mkv") == "first fixture identity")
            if shape == "sidecar" { #expect(try fixture.contents("New.en.srt") == "subtitle fixture identity") }
        }
        #expect(try fixture.names().allSatisfy { !$0.hasPrefix(".reelfinch-") })
        #expect(try await engine.history().allSatisfy { $0.isComplete || $0.isResolved })
    }

    @Test("Crashes between final members preserve a whole connected component", .enabled(if: !isCrashHelper), arguments: [
        "afterIntent:3", "afterIntent:4", "afterRename:3", "afterRename:4",
        "afterOutcomeWrite:3", "afterOutcomeWrite:4", "afterOutcomeFlush:3", "afterOutcomeFlush:4"
    ], ["cycle", "sidecar"])
    func crashBetweenFinalMembers(checkpoint: String, shape: String) async throws {
        try await crashAndRecover(checkpoint: checkpoint, shape: shape)
    }

    @Test("A crash before header flush leaves original media untouched", .enabled(if: !isCrashHelper))
    func crashBeforeDurableHeader() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "first fixture identity")
        #expect(try await runCrashHelper(fixture: fixture, checkpoint: "beforeHeaderFlush", shape: "single") == 71)
        #expect(try fixture.names() == ["One.mkv"])
        #expect(try fixture.contents("One.mkv") == "first fixture identity")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        #expect(try await engine.history().isEmpty)
        let retry = try await makePlan(engine: engine, fixture: fixture, names: ["One.mkv": "New.mkv"])
        #expect(try await engine.execute(root: fixture.root, plan: retry).isComplete)
        #expect(try fixture.contents("New.mkv") == "first fixture identity")
    }
}

private final class CrashCheckpointCounter: Sendable {
    private let count = Mutex(0)
    func increment() -> Int { count.withLock { $0 += 1; return $0 } }
}

private func runCrashHelper(fixture: FileSystemFixture, checkpoint: String, shape: String) async throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    var arguments: [String] = []
    var omitNext = false
    for argument in CommandLine.arguments.dropFirst() {
        if omitNext { omitNext = false; continue }
        if argument == "--filter" || argument == "--skip" { omitNext = true; continue }
        arguments.append(argument)
    }
    arguments.append(contentsOf: ["--filter", "RecoveryProcessTests/crashHelper"])
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["REELFINCH_CRASH_HELPER"] = "1"
    environment["REELFINCH_CRASH_DIRECTORY"] = fixture.directory.path
    environment["REELFINCH_CRASH_CHECKPOINT"] = checkpoint
    environment["REELFINCH_CRASH_SHAPE"] = shape
    process.environment = environment
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    return try await withCheckedThrowingContinuation { continuation in
        process.terminationHandler = { terminated in continuation.resume(returning: terminated.terminationStatus) }
        do { try process.run() } catch { continuation.resume(throwing: error) }
    }
}
