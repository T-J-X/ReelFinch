import AppKit
import Observation
import ReelFinchDomain
import ReelFinchFileSystem
import ReelFinchProviders

/// A reference is valid only in the workspace and catalog session that issued it.
enum ArtworkSource: Hashable, Sendable {
    case online(CatalogPoster, UUID)
    case local(row: UUID, version: UUID)

    var credit: String {
        switch self {
        case .online(let poster, _): poster.provider.displayName
        case .local: String(localized: "Local artwork")
        }
    }
}

/// An action on a specific in-memory choice from one completed scan.
/// Do not retain an image payload in the menu or treat a path as authority.
struct UnlistedPoster: Identifiable, Sendable {
    let id: UUID
    let row: UUID
    let path: String
    let scan: UUID
}

struct LocalPosterChoice: Identifiable {
    let id = UUID()
    private(set) var file: FileSnapshot
    let image: CGImage

    func matches(_ current: FileSnapshot) -> Bool {
        current.id == file.id && current.rootID == file.rootID && current.kind == .video &&
            current.identity.matchesContent(file.identity, allowDeviceChange: true)
    }

    mutating func refreshLocation(_ current: FileSnapshot) -> Bool {
        guard matches(current),
              !file.relativeComponents.elementsEqual(current.relativeComponents, by: { $0.utf8.elementsEqual($1.utf8) })
        else { return false }
        file = current
        return true
    }
}

/// The selected poster never changes review membership or the rename plan.
/// Local selections are decoded from a single user-chosen URL and kept only
/// for the workspace session. No image is written alongside the user's files.
@MainActor @Observable
final class WorkspaceArtwork {
    @ObservationIgnored private let worker = AppStorageWorker()
    @ObservationIgnored private let loader: PosterLoader
    @ObservationIgnored private let decoded = NSCache<NSString, CGImage>()
    @ObservationIgnored private var decoding: [String: Task<CGImage, any Error>] = [:]
    private var reviewed: [UUID: ReviewedPoster] = [:]
    @ObservationIgnored private var pendingReviews: [UUID: ReviewedPoster] = [:]
    private var local: [UUID: LocalPosterChoice] = [:]
    private var searches: [UUID: Set<CatalogPoster>] = [:]
    private(set) var generation: UUID

    init() {
        let session = UUID()
        generation = session
        loader = PosterLoader(generation: session)
        decoded.countLimit = 64
        decoded.totalCostLimit = 16 * 1024 * 1024
    }

    func register(_ matches: CatalogSearchResults, rows: [UUID], session: UUID?) {
        guard generation == session else { return }
        let links = Set(matches.candidates.compactMap(\.poster))
        for row in rows { searches[row] = links.isEmpty ? nil : links }
    }

    func source(for poster: CatalogPoster?, row: UUID) -> ArtworkSource? {
        guard let poster, searches[row]?.contains(poster) == true else { return nil }
        return .online(poster, generation)
    }

    func confirm(_ match: MetadataCandidate, for file: FileSnapshot, selection: MetadataSelection,
                 deferredSession: UUID? = nil) {
        let binding = ReviewedPoster(file: file, candidate: match, selection: selection)
        guard let poster = match.poster, searches[file.id]?.contains(poster) == true else {
            reviewed[file.id] = nil
            // The user confirmed metadata with posters off. A reset during
            // resolution invalidates even this undisplayed reference.
            pendingReviews[file.id] = deferredSession == generation ? binding : nil
            return
        }
        pendingReviews[file.id] = nil
        reviewed[file.id] = binding
    }

    /// After opt-in, use current scan evidence. A partial scan can omit
    /// rows that still need validation when the next snapshot arrives.
    func activatePendingReviews(files: [UUID: FileSnapshot], metadata: [UUID: MetadataSelection],
                                activeCatalog: ProviderID) {
        for (id, binding) in pendingReviews {
            guard let file = files[id] else { continue }
            pendingReviews[id] = nil
            guard let selection = metadata[id],
                  binding.artwork(for: file, metadata: selection, activeCatalog: activeCatalog) != nil,
                  reviewed[id]?.artwork(for: file, metadata: selection, activeCatalog: activeCatalog) == nil
            else { continue }
            reviewed[id] = binding
        }
    }

    /// A user can opt in after confirming a movie. Reuse only the same
    /// reviewed record and source, never a title or a list position.
    func restoreReviewedPoster(from matches: CatalogSearchResults, file: FileSnapshot,
                               selection: MetadataSelection) {
        guard case .catalog(let identity, _) = selection.provenance,
              let match = matches.candidates.first(where: {
                  $0.identity.provider == identity.provider && $0.identity.recordID == identity.recordID
              }), let binding = ReviewedPoster(file: file, candidate: match, selection: selection) else { return }
        reviewed[file.id] = binding
    }

    func source(for row: LibraryRow, activeCatalog: ProviderID) -> ArtworkSource? {
        if let choice = local[row.id], choice.matches(row.snapshot) {
            return .local(row: row.id, version: choice.id)
        }
        guard let poster = reviewed[row.id]?.artwork(for: row.snapshot, metadata: row.metadata,
                                                     activeCatalog: activeCatalog) else { return nil }
        return .online(poster, generation)
    }

    func clearSearch(for id: UUID) { searches[id] = nil }

    func clearSearchResults() { searches.removeAll() }

    /// A later shallow scan may omit a file moved in a prior scan.
    /// Keep the removal menu's label current without replacing its image.
    func observeLocalPaths(in batch: [FileSnapshot]) {
        guard !local.isEmpty else { return }
        for file in batch {
            guard var choice = local[file.id], choice.refreshLocation(file) else { continue }
            local[file.id] = choice
        }
    }

    func discard(_ id: UUID) {
        local[id] = nil
        reviewed[id] = nil
        pendingReviews[id] = nil
        searches[id] = nil
    }

    func retainVisibleFiles(_ ids: Set<UUID>) {
        local = local.filter { ids.contains($0.key) }
        reviewed = reviewed.filter { ids.contains($0.key) }
        pendingReviews = pendingReviews.filter { ids.contains($0.key) }
        searches = searches.filter { ids.contains($0.key) }
    }

    func clearOnline() {
        generation = loader.replaceSession()
        searches.removeAll()
        reviewed.removeAll()
        pendingReviews.removeAll()
        for task in decoding.values { task.cancel() }
        decoding.removeAll()
        decoded.removeAllObjects()
    }

    func reset() {
        local.removeAll()
        clearOnline()
    }

    func removeLocal(for row: UUID) { local[row] = nil }

    var atLocalLimit: Bool { local.count >= 16 }

    func unlistedPosters(files: [UUID: FileSnapshot], scan: UUID) -> [UnlistedPoster] {
        guard atLocalLimit else { return [] }
        return local.compactMap { row, choice -> UnlistedPoster? in
            guard files[row] == nil else { return nil }
            return UnlistedPoster(id: choice.id, row: row, path: choice.file.relativePath, scan: scan)
        }.sorted {
            if $0.path.utf8.elementsEqual($1.path.utf8) { return $0.id.uuidString < $1.id.uuidString }
            return $0.path.utf8.lexicographicallyPrecedes($1.path.utf8)
        }
    }

    func removeUnlistedPoster(_ choice: UnlistedPoster) {
        guard local[choice.row]?.id == choice.id else { return }
        local[choice.row] = nil
    }

    func save(_ choice: LocalPosterChoice, for file: FileSnapshot) throws {
        guard choice.matches(file) else { throw CancellationError() }
        // Bound retained local images even during a very large import. Never
        // silently replace a prior choice when the user reaches the limit.
        guard local[file.id] != nil || !atLocalLimit else {
            throw AppModelError.message(String(localized: "You can keep up to 16 local posters in this workspace. Remove a local poster before adding another."))
        }
        local[file.id] = choice
    }

    func readSelection(_ url: URL, for file: FileSnapshot) async throws -> LocalPosterChoice {
        try Task.checkCancellation()
        let image = try await worker.run { try PosterDecoder.readSelection(url) }
        try Task.checkCancellation()
        return LocalPosterChoice(file: file, image: image)
    }

    func image(for source: ArtworkSource, size: CatalogPoster.Size) async throws -> CGImage {
        try Task.checkCancellation()
        switch source {
        case .local(let row, let version):
            guard let choice = local[row], choice.id == version else { throw CancellationError() }
            return choice.image
        case .online(let poster, let session):
            guard session == generation else { throw CancellationError() }
            let pixels = size == .thumbnail ? 185 : 720
            let key = "\(pixels)|\(poster.url(for: size).absoluteString)"
            if let image = decoded.object(forKey: key as NSString) { return image }
            let data = try await loader.data(for: poster, size: size, generation: session)
            try Task.checkCancellation()
            guard session == generation else { throw CancellationError() }
            if let image = decoded.object(forKey: key as NSString) { return image }

            // A series can be visible in many rows. Share one decode after
            // the byte loader releases its independent download consumers.
            if let pending = decoding[key] {
                let image = try await pending.value
                try Task.checkCancellation()
                guard session == generation else { throw CancellationError() }
                return image
            }
            let task = Task { [worker, loader] in
                do {
                    return try await worker.runCancellable { flag in
                        if flag.isCancelled { throw CancellationError() }
                        return try PosterDecoder.decode(data, maxPixelSize: pixels)
                    }
                } catch is CancellationError { throw CancellationError() }
                catch {
                    await loader.discard(data, for: poster, size: size, generation: session)
                    throw error
                }
            }
            decoding[key] = task
            defer { if session == generation { decoding[key] = nil } }
            let image = try await task.value
            guard session == generation else { throw CancellationError() }
            decoded.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
            try Task.checkCancellation()
            return image
        }
    }
}
