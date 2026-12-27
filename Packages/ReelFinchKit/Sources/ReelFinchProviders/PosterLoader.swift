import Foundation
import Synchronization
import ReelFinchDomain

/// Loads catalog artwork without API credentials. Only compressed bytes are cached, in memory.
public actor PosterLoader {
    private struct Flight {
        let id = UUID()
        var task: Task<Void, Never>?
        var consumers: [UUID: CheckedContinuation<Data, any Error>] = [:]
    }

    private let fetch: @Sendable (URL) async throws -> PosterResponse
    private let maximumConcurrent: Int
    private let maximumCacheBytes: Int
    private let maximumEntries: Int
    private var cache: [(url: URL, data: Data)] = []
    private var cacheBytes = 0
    private var flights: [URL: Flight] = [:]
    private var queue: [URL] = []
    private var active = 0
    private var generation: UUID
    private nonisolated let permittedGeneration: Mutex<UUID>

    /// Creates an isolated, ephemeral image client. Linux has no live transport.
    public init(generation: UUID = UUID()) {
        #if os(Linux)
        self.init(generation: generation) { _ in throw ProviderError.offline }
        #else
        let session = PosterSession()
        self.init(generation: generation) { try await session.fetch($0) }
        #endif
    }

    init(generation: UUID = UUID(), maximumConcurrent: Int = 3,
         maximumCacheBytes: Int = 24 * 1024 * 1024, maximumEntries: Int = 64,
         fetch: @escaping @Sendable (URL) async throws -> PosterResponse) {
        self.generation = generation
        self.permittedGeneration = Mutex(generation)
        self.maximumConcurrent = max(1, maximumConcurrent)
        self.maximumCacheBytes = max(0, maximumCacheBytes)
        self.maximumEntries = max(0, maximumEntries)
        self.fetch = fetch
    }

    /// Concurrent consumers of the same CDN URL share a download but cancel independently.
    public func data(for poster: CatalogPoster, size: CatalogPoster.Size, generation expected: UUID? = nil) async throws -> Data {
        try Task.checkCancellation()
        synchronizeGeneration()
        // A task from an old consent window may reach the actor after a reset.
        if let expected, expected != generation { throw CancellationError() }
        let url = poster.url(for: size)
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              (poster.provider == .tmdb && url.host == "image.tmdb.org") ||
              (poster.provider == .tvdb && url.host == "artworks.thetvdb.com") else {
            throw ProviderError.invalidRequest
        }
        if let index = cache.firstIndex(where: { $0.url == url }) {
            let hit = cache.remove(at: index)
            cache.append(hit)
            return hit.data
        }

        let consumer = UUID()
        let revision = generation
        let data: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if flights[url] == nil {
                    flights[url] = Flight()
                    queue.append(url)
                }
                flights[url]?.consumers[consumer] = continuation
                startPending()
            }
        } onCancel: {
            Task { await self.cancel(consumer, for: url) }
        }
        try Task.checkCancellation()
        guard generation == revision, permits(revision) else { throw CancellationError() }
        return data
    }

    /// Drop bytes rejected by the image decoder. A late failure must not evict
    /// a newer response for the same URL or disturb any in-flight requests.
    public func discard(_ data: Data, for poster: CatalogPoster, size: CatalogPoster.Size, generation expected: UUID? = nil) {
        if let expected, expected != generation { return }
        let url = poster.url(for: size)
        guard let index = cache.firstIndex(where: { $0.url == url && $0.data == data }) else { return }
        cacheBytes -= cache.remove(at: index).data.count
    }

    /// Revoke the old consent synchronously, even if actor cleanup must wait.
    /// A single actor keeps cancelled transports counted until they actually stop.
    public nonisolated func replaceSession() -> UUID {
        let next = UUID()
        permittedGeneration.withLock { $0 = next }
        Task { await self.synchronizeGeneration() }
        return next
    }

    public func clear() {
        permittedGeneration.withLock { $0 = UUID() }
        synchronizeGeneration()
    }

    private func permits(_ revision: UUID) -> Bool {
        permittedGeneration.withLock { $0 == revision }
    }

    private func synchronizeGeneration() {
        // Always read the latest value. Rapid toggles may schedule cleanup out of order.
        let current = permittedGeneration.withLock { $0 }
        guard generation != current else { return }
        generation = current
        cache.removeAll()
        cacheBytes = 0
        queue.removeAll()
        for flight in flights.values {
            flight.task?.cancel()
            for consumer in flight.consumers.values { consumer.resume(throwing: CancellationError()) }
        }
        flights.removeAll()
    }

    var consumerCount: Int { flights.values.reduce(0) { $0 + $1.consumers.count } }

    private func cancel(_ consumer: UUID, for url: URL) {
        guard let continuation = flights[url]?.consumers.removeValue(forKey: consumer) else { return }
        continuation.resume(throwing: CancellationError())
        if flights[url]?.consumers.isEmpty == true {
            let flight = flights.removeValue(forKey: url)
            if let task = flight?.task { task.cancel() }
            else { queue.removeAll { $0 == url } }
        }
    }

    private func startPending() {
        let revision = generation
        while active < maximumConcurrent, !queue.isEmpty {
            let url = queue.removeFirst()
            guard let id = flights[url]?.id else { continue }
            active += 1
            flights[url]?.task = Task {
                do {
                    try Task.checkCancellation()
                    guard permits(revision) else { throw CancellationError() }
                    let response = try await fetch(url)
                    try Task.checkCancellation()
                    finish(url, id: id, result: .success(try response.validatedData(for: url)))
                } catch {
                    finish(url, id: id, result: .failure(error))
                }
            }
        }
    }

    private func finish(_ url: URL, id: UUID, result: Result<Data, any Error>) {
        // A cancelled transport still occupies its slot until it actually returns.
        active -= 1
        synchronizeGeneration()
        defer { startPending() }
        guard flights[url]?.id == id, let flight = flights.removeValue(forKey: url) else { return }
        if case .success(let data) = result, maximumEntries > 0, data.count <= maximumCacheBytes {
            while cache.count >= maximumEntries || cacheBytes > maximumCacheBytes - data.count {
                cacheBytes -= cache.removeFirst().data.count
            }
            cache.append((url, data))
            cacheBytes += data.count
        }
        for consumer in flight.consumers.values { consumer.resume(with: result) }
    }
}

/// The transport checks headers before streaming. Repeat those checks at the shared cache boundary.
struct PosterResponse: Sendable {
    static let maximumBytes = 5 * 1024 * 1024
    let url: URL?
    let status: Int
    let mimeType: String?
    var data = Data()

    func validateHeaders(for request: URL) throws {
        guard url?.absoluteString == request.absoluteString else { throw ProviderError.malformedResponse }
        switch status {
        case 200: break
        case 404: throw ProviderError.noCandidate
        case 429: throw ProviderError.rateLimited(retryAt: nil)
        case 500...599: throw ProviderError.unavailable
        default: throw ProviderError.malformedResponse
        }
        guard let mimeType, ["image/jpeg", "image/png", "image/webp"].contains(mimeType.lowercased()) else {
            throw ProviderError.malformedResponse
        }
    }

    func validatedData(for request: URL) throws -> Data {
        try validateHeaders(for: request)
        guard data.count <= Self.maximumBytes else { throw ProviderError.responseTooLarge }
        let matches: Bool
        switch mimeType?.lowercased() {
        case "image/jpeg": matches = data.starts(with: [0xff, 0xd8, 0xff])
        case "image/png": matches = data.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        case "image/webp": matches = data.starts(with: "RIFF".utf8) && data.dropFirst(8).starts(with: "WEBP".utf8)
        default: matches = false
        }
        guard matches else { throw ProviderError.malformedResponse }
        return data
    }
}

#if !os(Linux)
private final class RejectPosterRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct PosterSession: Sendable {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 30
        session = URLSession(configuration: configuration)
    }

    func fetch(_ url: URL) async throws -> PosterResponse {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("image/jpeg, image/png, image/webp", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: RejectPosterRedirects())
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { throw ProviderError.malformedResponse }
            var image = PosterResponse(url: http.url, status: http.statusCode, mimeType: http.mimeType)
            try image.validateHeaders(for: url)
            guard http.expectedContentLength <= Int64(PosterResponse.maximumBytes) else { throw ProviderError.responseTooLarge }
            if http.expectedContentLength > 0 { image.data.reserveCapacity(Int(http.expectedContentLength)) }
            for try await byte in bytes {
                if image.data.count.isMultiple(of: 8192) { try Task.checkCancellation() }
                guard image.data.count < PosterResponse.maximumBytes else { throw ProviderError.responseTooLarge }
                image.data.append(byte)
            }
            try Task.checkCancellation()
            return image
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost: throw ProviderError.offline
            case .timedOut: throw ProviderError.timedOut
            default: throw ProviderError.unavailable
            }
        }
    }
}
#endif
