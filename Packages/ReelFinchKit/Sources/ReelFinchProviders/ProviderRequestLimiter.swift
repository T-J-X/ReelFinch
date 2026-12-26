import Foundation

/// Serial request pacing shared by public music-provider instances. Tests can inject a clock.
public actor ProviderRequestLimiter {
    static let musicBrainz = ProviderRequestLimiter(minimumInterval: 1.05)
    static let iTunes = ProviderRequestLimiter(minimumInterval: 3.1)
    private let minimumInterval: TimeInterval
    private let clock: ProviderClock
    private var previousStart: Date?
    private var occupied = false
    private var waiting: [(UUID, CheckedContinuation<Void, any Error>)] = []

    public init(minimumInterval: TimeInterval, clock: ProviderClock = ProviderClock()) {
        self.minimumInterval = max(0, minimumInterval); self.clock = clock
    }

    func send(_ request: ProviderHTTPRequest, maximumBytes: Int,
              through transport: any ProviderHTTPTransport) async throws -> ProviderHTTPResponse {
        try await acquire()
        defer { release() }
        try Task.checkCancellation()
        if let previousStart {
            let pause = max(0, previousStart.addingTimeInterval(minimumInterval).timeIntervalSince(clock.now()))
            if pause > 0 { try await clock.sleep(pause) }
        }
        try Task.checkCancellation()
        previousStart = clock.now()
        return try await transport.send(request, maximumBytes: maximumBytes)
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if !occupied { occupied = true; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting.append((id, $0)) }
        } onCancel: { Task { await self.cancel(id) } }
    }
    private func cancel(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.0 == id }) else { return }
        waiting.remove(at: index).1.resume(throwing: CancellationError())
    }
    private func release() {
        if waiting.isEmpty { occupied = false } else { waiting.removeFirst().1.resume() }
    }
}

struct PacedProviderTransport: ProviderHTTPTransport {
    let transport: any ProviderHTTPTransport
    let limiter: ProviderRequestLimiter
    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        try await limiter.send(request, maximumBytes: maximumBytes, through: transport)
    }
}
