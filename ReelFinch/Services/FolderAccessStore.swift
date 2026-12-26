import AppKit
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem

/// Small app-container reads and writes share one bounded queue.
struct AppStorageWorker: Sendable {
    private let queue = DispatchQueue(label: "app.reelfinch.storage", qos: .utility)

    func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    /// Pure snapshot work can poll cancellation; storage and grant I/O must use `run`.
    /// Cancellation resumes only after the queue reaches or finishes this work item.
    func runCancellable<Value: Sendable>(
        _ work: @escaping @Sendable (FileOperationCancellation) throws -> Value
    ) async throws -> Value {
        let cancellation = FileOperationCancellation()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let value: Value = try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result {
                        guard !cancellation.isCancelled else { throw CancellationError() }
                        let value = try work(cancellation)
                        guard !cancellation.isCancelled else { throw CancellationError() }
                        return value
                    })
                }
            }
            try Task.checkCancellation()
            return value
        } onCancel: {
            cancellation.cancel()
        }
    }
}

struct FolderGrant: Codable, Sendable, Identifiable {
    let id: UUID
    let displayName: String
    var bookmark: Data
    var rootIdentity: FileIdentity?
    /// Absent on historical grants, which retain their original source-folder behavior.
    var role: FolderGrantRole?
}

enum FolderGrantRole: String, Codable, Sendable { case source, destination }

enum FolderAccessError: LocalizedError {
    case unavailable, missingGrant, denied
    var errorDescription: String? {
        switch self {
        case .unavailable: "This folder is unavailable. Reconnect its volume or choose it again."
        case .missingGrant: "Choose the original folder again to grant access to this operation."
        case .denied: "ReelFinch cannot access this folder. Choose it again to grant access."
        }
    }
}

/// A job owns a lease until its last filesystem call returns, including cancellation.
@MainActor
final class FolderLease {
    let url: URL
    private var didStart: Bool

    init(url: URL) {
        self.url = url
        didStart = url.startAccessingSecurityScopedResource()
    }

    func close() {
        if didStart {
            url.stopAccessingSecurityScopedResource()
            didStart = false
        }
    }
}

@MainActor
final class FolderLeaseGroup {
    let urls: [UUID: URL]
    private var leases: [FolderLease]

    init(_ values: [(UUID, FolderLease)]) {
        urls = Dictionary(uniqueKeysWithValues: values.map { ($0.0, $0.1.url) })
        leases = values.map(\.1)
    }

    func close() {
        for lease in leases { lease.close() }
        leases = []
    }
}

@MainActor
final class FolderAccessStore {
    private(set) var grants: [FolderGrant] = []
    private let fileURL: URL
    private let worker = AppStorageWorker()
    private var fixtureURLs: [UUID: URL] = [:]
    private var pendingBookmarkRefresh: [UUID: Data] = [:]
    private var fixtureIdentities: [UUID: FileIdentity] = [:]

    init(directory: URL) { fileURL = directory.appendingPathComponent("folder-grants.json") }

    func load() async throws {
        let fileURL = fileURL
        grants = try await worker.run {
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
            return try JSONDecoder().decode([FolderGrant].self, from: Data(contentsOf: fileURL))
        }
    }

    func add(_ url: URL, replacing id: UUID? = nil, role: FolderGrantRole = .source,
             verifiedIdentity: FileIdentity? = nil) async throws -> FolderGrant {
        let lease = FolderLease(url: url)
        defer { lease.close() }
        let bookmark = try await worker.run {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey])
            guard values.isDirectory == true, values.isReadable == true else { throw FolderAccessError.denied }
            return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        let previous = grants.first { $0.id == id }
        let grant = FolderGrant(id: id ?? UUID(), displayName: url.lastPathComponent, bookmark: bookmark,
                                rootIdentity: verifiedIdentity ?? previous?.rootIdentity, role: previous?.role ?? role)
        let previousGrants = grants
        grants.removeAll { $0.id == grant.id }
        grants.append(grant)
        do { try await persist() }
        catch { grants = previousGrants; throw error }
        pendingBookmarkRefresh[grant.id] = nil
        return grant
    }

    func acquire(_ id: UUID) async throws -> FolderLease {
        if let fixtureURL = fixtureURLs[id] { return FolderLease(url: fixtureURL) }
        guard let index = grants.firstIndex(where: { $0.id == id }) else { throw FolderAccessError.missingGrant }
        let bookmark = grants[index].bookmark
        let resolved = try await worker.run { () -> (URL, Bool) in
            var isStale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                              relativeTo: nil, bookmarkDataIsStale: &isStale)
            return (url, isStale)
        }
        let lease = FolderLease(url: resolved.0)
        do {
            try await worker.run {
                let values = try resolved.0.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey])
                guard values.isDirectory == true, values.isReadable == true else { throw FolderAccessError.unavailable }
            }
            if resolved.1 {
                let refreshed = try await worker.run {
                    try resolved.0.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
                }
                pendingBookmarkRefresh[id] = refreshed
            }
            return lease
        } catch {
            lease.close()
            throw error
        }
    }

    func acquireMany(_ ids: Set<UUID>) async throws -> FolderLeaseGroup {
        var acquired: [(UUID, FolderLease)] = []
        do {
            for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
                try Task.checkCancellation()
                acquired.append((id, try await acquire(id)))
            }
            try Task.checkCancellation()
            return FolderLeaseGroup(acquired)
        } catch {
            for (_, lease) in acquired { lease.close() }
            throw error
        }
    }

    /// Only called by the explicit UI-test launch mode for newly generated container fixtures.
    func registerFixture(_ url: URL, id: UUID) { fixtureURLs[id] = url }

    func validateRootIdentity(_ current: FileIdentity, for id: UUID) async throws {
        if fixtureURLs[id] != nil {
            if let previous = fixtureIdentities[id], !previous.matchesObject(current, allowDeviceChange: true) {
                throw AppModelError.message("The selected folder's identity changed. Choose the original folder again.")
            }
            fixtureIdentities[id] = current
            return
        }
        guard let index = grants.firstIndex(where: { $0.id == id }) else { throw FolderAccessError.missingGrant }
        if let previous = grants[index].rootIdentity, !previous.matchesObject(current, allowDeviceChange: true) {
            throw AppModelError.message("The granted folder's identity changed. Reconnect the original folder before continuing.")
        }
        grants[index].rootIdentity = current
        if let refreshed = pendingBookmarkRefresh.removeValue(forKey: id) { grants[index].bookmark = refreshed }
        try await persist()
    }

    private func persist() async throws {
        let fileURL = fileURL
        let records = grants
        try await worker.run {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(records)
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
    }
}
