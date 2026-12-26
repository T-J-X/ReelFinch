import Darwin
import Foundation
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("Synthetic inventory measurement", .serialized)
struct ScanPerformanceTests {
    @Test("10,000 files and cancellation measured on disposable fixtures",
          .enabled(if: ProcessInfo.processInfo.environment["REELFINCH_SKIP_SCAN_MEASUREMENT"] != "1", "Timing measurement is explicitly disabled for this qualification run"))
    func tenThousandFileScan() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            DispatchQueue(label: "app.reelfinch.test-fixtures").async {
                do {
                    for index in 0..<10_000 {
                        try fixture.write("Batch-\(index / 100)/Film-\(index).mkv", contents: "fixture-\(index)")
                    }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let start = ContinuousClock.now
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        let elapsed = start.duration(to: .now)
        #expect(result.isComplete)
        #expect(result.files.count == 10_000)

        let cancellation = FileOperationCancellation()
        let cancellationTime = TestCancellationTime()
        let cancelled = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()), cancellation: cancellation) { _ in
            cancellationTime.recordIfNeeded()
            cancellation.cancel()
        }
        let finished = ContinuousClock.now
        #expect(!cancelled.isComplete)
        #expect(cancelled.files.count < 10_000)
        let requested = try #require(cancellationTime.value)
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print("REELFINCH_SCAN_MEASUREMENT count=10000 scan=\(elapsed) cancellation=\(requested.duration(to: finished)) peakProcessResidentBytes=\(usage.ru_maxrss) physicalMemoryBytes=\(ProcessInfo.processInfo.physicalMemory)")
    }
}

private final class TestCancellationTime: Sendable {
    private let instant = Mutex<ContinuousClock.Instant?>(nil)
    var value: ContinuousClock.Instant? { instant.withLock { $0 } }
    func recordIfNeeded() {
        instant.withLock { if $0 == nil { $0 = .now } }
    }
}
