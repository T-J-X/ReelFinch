import Foundation

/// Redacted, actionable catalog failures. Response bodies and authorization are never included.
public enum ProviderError: Error, Sendable, Equatable, LocalizedError {
    case missingCredential, invalidCredential, accessDenied, offline, timedOut, unavailable
    case rateLimited(retryAt: Date?), malformedResponse, responseTooLarge, invalidRequest
    case unsupportedOrder, unsupportedLookup, missingEpisode, noCandidate, invalidated
    case ambiguousMusicTrack
    case missingProviderContact
    case jikanRetired

    public var errorDescription: String? {
        switch self {
        case .missingCredential: "Configure this provider in Settings."
        case .invalidCredential: "The provider rejected these credentials. Replace them in Settings."
        case .accessDenied: "This provider account does not permit this request."
        case .offline: "The catalog is unavailable while offline. Manual naming is still available."
        case .timedOut: "The catalog request timed out."
        case .unavailable: "The catalog is temporarily unavailable."
        case .rateLimited: "The catalog requested a pause. Try again later."
        case .malformedResponse: "The catalog returned incomplete or invalid metadata."
        case .responseTooLarge: "The catalog response exceeded the size limit."
        case .invalidRequest: "This catalog request is not valid."
        case .unsupportedOrder: "This episode order is not available from the selected catalog. Review its supported numbering before trying again."
        case .unsupportedLookup: "This external identifier is not supported by this catalog."
        case .missingEpisode: "An episode is missing or ambiguous in the selected order."
        case .noCandidate: "The catalog record could not be found."
        case .invalidated: "Credentials changed. Start a new catalog search."
        case .ambiguousMusicTrack: "This recording has an ambiguous or missing release track. Choose another release or enter the track information manually."
        case .missingProviderContact: "MusicBrainz requires a maintainer contact. Add a public HTTPS contact URL or email address in Settings."
        case .jikanRetired: "ReelFinch retired Jikan search after its announced 1 October 2026 cutoff. Your reviewed metadata is unchanged. You can enter metadata manually."
        }
    }
}

/// Immutable request boundary for synthetic transport tests; secrets only occur in headers or login body.
public struct ProviderHTTPRequest: Sendable {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let body: Data?
    public init(url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) {
        self.url = url; self.method = method; self.headers = headers; self.body = body
    }
}

/// A bounded response with lowercased HTTP header names.
public struct ProviderHTTPResponse: Sendable {
    public let status: Int
    public let headers: [String: String]
    public let data: Data
    public init(status: Int, headers: [String: String] = [:], data: Data) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
        self.data = data
    }
}

/// Injectable transport. Implementations must honor cancellation and maximum response size.
public protocol ProviderHTTPTransport: Sendable {
    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse
}

/// Historical Jikan URLs are valid only for injected catalog fixtures.
/// Both built-in transports reject them before any network operation.
func validateNetworkRequest(_ request: ProviderHTTPRequest, maximumBytes: Int) throws {
    guard maximumBytes > 0 else { throw ProviderError.invalidRequest }
    try validateProviderURL(request.url)
    try Task.checkCancellation()
    guard request.url.host != "api.jikan.moe" else { throw ProviderError.jikanRetired }
}

#if os(Linux)
/// Offline test host. Inject a fixture transport to exercise a provider.
/// FoundationNetworking lacks the native transport's bounded async byte stream.
public struct URLSessionProviderTransport: ProviderHTTPTransport {
    public init() {}
    public func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        try validateNetworkRequest(request, maximumBytes: maximumBytes)
        throw ProviderError.offline
    }
}
#else
private final class RejectRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        // Neither credentials nor title queries may follow a redirect, including one to another origin.
        completionHandler(nil)
    }
}

/// HTTPS-only, ephemeral URLSession transport; rejects redirects and limits bytes before decoding.
public struct URLSessionProviderTransport: ProviderHTTPTransport {
    private let session: URLSession
    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        configuration.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }
    public func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        try validateNetworkRequest(request, maximumBytes: maximumBytes)
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.allHTTPHeaderFields = request.headers
        urlRequest.httpBody = request.body
        do {
            let (bytes, response) = try await session.bytes(for: urlRequest)
            defer { bytes.task.cancel() }
            guard let response = response as? HTTPURLResponse, response.url == request.url else {
                throw ProviderError.malformedResponse
            }
            guard response.expectedContentLength <= Int64(maximumBytes) else { throw ProviderError.responseTooLarge }
            var data = Data()
            data.reserveCapacity(min(maximumBytes, 32_768))
            for try await byte in bytes {
                try Task.checkCancellation()
                guard data.count < maximumBytes else { throw ProviderError.responseTooLarge }
                data.append(byte)
            }
            var headers: [String: String] = [:]
            for (key, value) in response.allHeaderFields { headers[String(describing: key).lowercased()] = String(describing: value) }
            return ProviderHTTPResponse(status: response.statusCode, headers: headers, data: data)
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

func validateProviderURL(_ url: URL) throws {
    guard url.scheme == "https", ["api.themoviedb.org", "api4.thetvdb.com", "musicbrainz.org", "itunes.apple.com", "api.jikan.moe"].contains(url.host),
          url.port == nil || url.port == 443, url.user == nil, url.password == nil, url.fragment == nil else {
        throw ProviderError.invalidRequest
    }
}

func providerURL(host: String, path: String, query: [URLQueryItem] = []) throws -> URL {
    var components = URLComponents()
    components.scheme = "https"; components.host = host; components.path = path
    if !query.isEmpty { components.queryItems = query }
    guard let url = components.url else { throw ProviderError.invalidRequest }
    try validateProviderURL(url)
    return url
}

func numericID(_ id: String) throws -> String {
    guard !id.isEmpty, id.count <= 20, id.allSatisfy({ $0.isASCII && $0.isNumber }),
          let value = UInt64(id), value > 0 else { throw ProviderError.invalidRequest }
    return id
}

/// Testable time and backoff without live networking or real sleeps.
public struct ProviderClock: Sendable {
    public let now: @Sendable () -> Date
    public let sleep: @Sendable (TimeInterval) async throws -> Void
    public init(now: @escaping @Sendable () -> Date = Date.init,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.now = now; self.sleep = sleep
    }
}

/// Provisional bounded cache/retry policy, independent from provider licensing qualification.
public struct ProviderPolicy: Sendable {
    public var searchTTL: TimeInterval = 300
    public var detailTTL: TimeInterval = 604_800
    public var maximumResponseBytes: Int = 2_000_000
    public var maximumCacheBytes: Int = 8_000_000
    public var maximumCacheEntries: Int = 128
    public var maximumConcurrentRequests: Int = 2
    public var maximumAttempts: Int = 3
    public var maximumEpisodePages: Int = 100
    public init() {}
}

struct ProviderPayload: Sendable {
    let data: Data
    let fetchedAt: Date
    let isStale: Bool
    let responseID = UUID()

    /// A successful HTTP status does not prove that a catalog returned the
    /// requested record. Let an explicit retry replace this exact response.
    func validated<Value: Sendable>(by client: ProviderClient,
                                    _ read: @Sendable () throws -> Value) async throws -> Value {
        do { return try read() }
        catch let error as ProviderError where error == .malformedResponse || error == .missingEpisode {
            // A published season can gain episodes before its normal expiry.
            // Let the next explicit request replace only the incomplete response.
            await client.discard(self)
            throw error
        }
    }
}

/// An available catalog's connection test bypasses cached replies. Keep
/// that choice local to this task so concurrent searches retain their cache.
private enum ConnectionProbe {
    @TaskLocal static var active = false
}

public extension MetadataProvider {
    func testConnection(language: String) async throws {
        let query: MetadataQuery
        switch identity {
        case .musicBrainz, .iTunes:
            query = MetadataQuery(title: "Clair de lune", kind: .music, language: language, artist: "Claude Debussy")
        case .jikan:
            query = MetadataQuery(title: "Spirited Away", kind: .movie, year: 2001, language: language)
        case .tmdb, .tvdb:
            query = MetadataQuery(title: "Arrival", kind: .movie, year: 2016, language: language)
        }
        try query.validate()
        try await ConnectionProbe.$active.withValue(true) {
            try Task.checkCancellation()
            _ = try await search(query)
            try Task.checkCancellation()
        }
    }
}

/// Owns the request queue, bounded cache, and consumer-aware coalescing for one provider instance.
actor ProviderClient {
    private struct Entry { let payload: ProviderPayload; let expires: Date }
    private struct Flight {
        let id: UUID
        let task: Task<Void, Never>
        var consumers: [UUID: CheckedContinuation<ProviderPayload, any Error>]
    }
    private let transport: any ProviderHTTPTransport
    private let clock: ProviderClock
    let policy: ProviderPolicy
    private var entries: [String: Entry] = [:]
    private var cacheGeneration = UUID()
    private var flights: [String: Flight] = [:]
    private var queue: [(UUID, CheckedContinuation<Void, any Error>)] = []
    private var active = 0
    private var invalidated = false

    init(transport: any ProviderHTTPTransport, clock: ProviderClock, policy: ProviderPolicy) {
        self.transport = transport; self.clock = clock; self.policy = policy
    }

    func request(_ request: ProviderHTTPRequest, ttl: TimeInterval) async throws -> ProviderPayload {
        try Task.checkCancellation()
        guard !invalidated else { throw ProviderError.invalidated }
        try validateProviderURL(request.url)
        // This cache is per provider and schema 1. Authentication is deliberately excluded.
        let generation = cacheGeneration
        let fresh = request.method == "GET" && ConnectionProbe.active
        let key = (fresh ? UUID() : generation).uuidString + "|" + request.method + "|" + request.url.absoluteString
        if request.method == "GET", let entry = entries[key], entry.expires > clock.now() { return entry.payload }
        let consumer = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if var flight = flights[key] {
                    flight.consumers[consumer] = continuation; flights[key] = flight
                } else {
                    let flightID = UUID()
                    let task = Task {
                        do {
                            let payload = try await self.perform(request)
                            self.finish(key, id: flightID, result: .success(payload),
                                        ttl: fresh || generation != cacheGeneration ? 0 : ttl)
                        }
                        catch { self.finish(key, id: flightID, result: .failure(error), ttl: ttl) }
                    }
                    flights[key] = Flight(id: flightID, task: task, consumers: [consumer: continuation])
                }
            }
        } onCancel: { Task { await self.cancelConsumer(consumer, key: key) } }
    }

    func discard(_ payload: ProviderPayload) {
        discard(responseIDs: [payload.responseID])
    }

    func discard(responseIDs: Set<UUID>) {
        // Match only the bytes that failed validation, never a later refill
        // for the same URL. Page checks retain IDs rather than response bodies.
        entries = entries.filter { !responseIDs.contains($0.value.payload.responseID) }
    }

    func clearCache() {
        // Already waiting clients may finish. Their responses cannot refill
        // the cache or be joined by a request made after Clear.
        cacheGeneration = UUID()
        entries.removeAll()
    }

    func invalidate() {
        invalidated = true; entries.removeAll()
        for flight in flights.values {
            flight.task.cancel()
            for consumer in flight.consumers.values { consumer.resume(throwing: ProviderError.invalidated) }
        }
        flights.removeAll()
    }

    private func cancelConsumer(_ id: UUID, key: String) {
        guard var flight = flights[key], let consumer = flight.consumers.removeValue(forKey: id) else { return }
        consumer.resume(throwing: CancellationError())
        if flight.consumers.isEmpty {
            flights.removeValue(forKey: key)
            flight.task.cancel()
        } else { flights[key] = flight }
    }

    private func finish(_ key: String, id: UUID, result: Result<ProviderPayload, any Error>, ttl: TimeInterval) {
        guard flights[key]?.id == id else { return }
        guard let flight = flights.removeValue(forKey: key) else { return }
        if case .success(let payload) = result, ttl > 0, !invalidated, !flight.consumers.isEmpty {
            entries[key] = Entry(payload: payload, expires: clock.now().addingTimeInterval(ttl))
            while entries.count > max(1, policy.maximumCacheEntries) || entries.values.reduce(0, { $0 + $1.payload.data.count }) > policy.maximumCacheBytes {
                guard let oldest = entries.min(by: { $0.value.payload.fetchedAt < $1.value.payload.fetchedAt })?.key else { break }
                entries.removeValue(forKey: oldest)
            }
        }
        for consumer in flight.consumers.values { consumer.resume(with: result) }
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if active < max(1, policy.maximumConcurrentRequests) { active += 1; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { queue.append((id, $0)) }
        } onCancel: { Task { await self.cancelQueued(id) } }
    }

    private func cancelQueued(_ id: UUID) {
        guard let index = queue.firstIndex(where: { $0.0 == id }) else { return }
        queue.remove(at: index).1.resume(throwing: CancellationError())
    }

    private func release() {
        if queue.isEmpty { active -= 1 } else { queue.removeFirst().1.resume() }
    }

    private func perform(_ request: ProviderHTTPRequest) async throws -> ProviderPayload {
        try await acquire()
        defer { release() }
        for attempt in 0..<max(1, policy.maximumAttempts) {
            try Task.checkCancellation()
            guard !invalidated else { throw ProviderError.invalidated }
            let response: ProviderHTTPResponse
            do { response = try await transport.send(request, maximumBytes: policy.maximumResponseBytes) }
            catch let error as ProviderError where error == .timedOut || error == .unavailable {
                guard request.method == "GET", attempt + 1 < policy.maximumAttempts else { throw error }
                try await clock.sleep(pow(2, Double(attempt)) * Double.random(in: 0.8...1.2))
                continue
            }
            guard response.data.count <= policy.maximumResponseBytes else { throw ProviderError.responseTooLarge }
            switch response.status {
            case 200..<300:
                return ProviderPayload(data: response.data, fetchedAt: clock.now(), isStale: false)
            case 401: throw ProviderError.invalidCredential
            case 403: throw ProviderError.accessDenied
            case 404: throw ProviderError.noCandidate
            case 429, 500...599:
                let retry = retryDate(response.headers["retry-after"])
                let delay = retry.map { max(0, $0.timeIntervalSince(clock.now())) } ?? (pow(2, Double(attempt)) * Double.random(in: 0.8...1.2))
                guard request.method == "GET", attempt + 1 < policy.maximumAttempts, delay <= 30 else {
                    throw response.status == 429 ? ProviderError.rateLimited(retryAt: retry) : ProviderError.unavailable
                }
                try await clock.sleep(delay)
            default: throw ProviderError.unavailable
            }
        }
        throw ProviderError.unavailable
    }

    private func retryDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        if let seconds = Double(value), seconds.isFinite { return clock.now().addingTimeInterval(max(0, seconds)) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        return formatter.date(from: value)
    }
}

func decodeProvider<T: Decodable>(_ type: T.Type, from payload: ProviderPayload) throws -> T {
    do { return try JSONDecoder().decode(type, from: payload.data) }
    catch { throw ProviderError.malformedResponse }
}
