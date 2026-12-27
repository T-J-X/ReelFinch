import Foundation
import Testing
import ReelFinchDomain
@testable import ReelFinchProviders

// Inert signatures only. No image files, credentials or live hosts are used.
private let jpeg = Data([0xff, 0xd8, 0xff])
private let png = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
private let webp = Data("RIFF0000WEBP".utf8)

private actor PosterFixture {
    private(set) var urls: [URL] = []
    private(set) var peak = 0
    private(set) var cancelled = 0
    private var blocked: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(blocked: Bool = false) { self.blocked = blocked }

    func fetch(_ url: URL) async -> PosterResponse {
        urls.append(url)
        let number = urls.count
        if blocked {
            peak = max(peak, waiting.count + 1)
            await withCheckedContinuation { waiting.append($0) }
        }
        // Deliberately deliver bytes even when the transfer was cancelled.
        if Task.isCancelled { cancelled += 1 }
        return PosterResponse(url: url, status: 200, mimeType: "image/jpeg", data: jpeg + Data([UInt8(number)]))
    }

    func release() {
        blocked = false
        for continuation in waiting { continuation.resume() }
        waiting.removeAll()
    }
}

private func waitForPosterState(_ condition: () async -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while !(await condition()) {
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline else { throw ProviderError.timedOut }
        await Task.yield()
    }
}

@Suite("Isolated poster loading")
struct PosterLoaderTests {
    @Test func approvedArtworkDoesNotExpandTheCatalogAPIAllowlist() async throws {
        let movie = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        let series = try #require(CatalogPoster(tvdbImage: "https://artworks.thetvdb.com/banners/series/42/posters/fixture42.jpg"))
        let fixture = PosterFixture()
        let loader = PosterLoader { await fixture.fetch($0) }
        for poster in [movie, series] {
            for size in [CatalogPoster.Size.thumbnail, .preview] {
                #expect(throws: ProviderError.invalidRequest) { try validateProviderURL(poster.url(for: size)) }
                _ = try await loader.data(for: poster, size: size)
            }
        }
        #expect(await fixture.urls == [movie.url(for: .thumbnail), movie.url(for: .preview), series.url(for: .thumbnail)])
        await loader.clear()
        _ = try await loader.data(for: series, size: .preview)
        #expect(await fixture.urls.count == 4)
    }

    @Test func verifiesStatusFinalURLSizeAndMatchingSignaturesBeforeCaching() async throws {
        let poster = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        let url = poster.url(for: .thumbnail)
        for (type, bytes) in [("image/jpeg", jpeg), ("image/PNG", png), ("image/webp", webp)] {
            let loader = PosterLoader { PosterResponse(url: $0, status: 200, mimeType: type, data: bytes) }
            let actual = try await loader.data(for: poster, size: .thumbnail)
            #expect(actual == bytes)
        }
        let tooLarge = jpeg + Data(repeating: 0, count: PosterResponse.maximumBytes + 1 - jpeg.count)
        let failures: [(PosterResponse, ProviderError)] = [
            (.init(url: poster.url(for: .preview), status: 200, mimeType: "image/jpeg", data: jpeg), .malformedResponse),
            (.init(url: nil, status: 200, mimeType: "image/jpeg", data: jpeg), .malformedResponse),
            (.init(url: url, status: 302, mimeType: "image/jpeg", data: jpeg), .malformedResponse),
            (.init(url: url, status: 404, mimeType: "image/jpeg", data: jpeg), .noCandidate),
            (.init(url: url, status: 429, mimeType: "image/jpeg", data: jpeg), .rateLimited(retryAt: nil)),
            (.init(url: url, status: 503, mimeType: "image/jpeg", data: jpeg), .unavailable),
            (.init(url: url, status: 200, mimeType: nil, data: jpeg), .malformedResponse),
            (.init(url: url, status: 200, mimeType: "image/svg+xml", data: jpeg), .malformedResponse),
            (.init(url: url, status: 200, mimeType: "image/jpeg", data: png), .malformedResponse),
            (.init(url: url, status: 200, mimeType: "image/png", data: Data()), .malformedResponse),
            (.init(url: url, status: 200, mimeType: "image/webp", data: Data("RIFF0000WAVE".utf8)), .malformedResponse),
            (.init(url: url, status: 200, mimeType: "image/jpeg", data: tooLarge), .responseTooLarge)
        ]
        for (invalid, error) in failures {
            let fixture = PosterFixture()
            let loader = PosterLoader { requested in
                let valid = await fixture.fetch(requested)
                return await fixture.urls.count == 1 ? invalid : valid
            }
            await #expect(throws: error) { try await loader.data(for: poster, size: .thumbnail) }
            let retry = try await loader.data(for: poster, size: .thumbnail)
            #expect(retry == jpeg + Data([2]))
        }
    }

    @Test(arguments: [true, false])
    func evictsLeastRecentlyUsedByBytesOrCount(limitByBytes: Bool) async throws {
        let a = try #require(CatalogPoster(tmdbPath: "/a.jpg"))
        let b = try #require(CatalogPoster(tmdbPath: "/b.jpg"))
        let c = try #require(CatalogPoster(tmdbPath: "/c.jpg"))
        let fixture = PosterFixture()
        let loader = PosterLoader(maximumCacheBytes: limitByBytes ? 8 : 100, maximumEntries: limitByBytes ? 10 : 2) {
            await fixture.fetch($0)
        }
        for poster in [a, b, a, c, a, b] { _ = try await loader.data(for: poster, size: .thumbnail) }
        let expected = [a, b, c, b].map { $0.url(for: .thumbnail) }
        #expect(await fixture.urls == expected)
    }

    @Test func rejectedBytesRefetchOnlyTheirRenditionAndReleaseTheirCacheCost() async throws {
        let poster = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        let fixture = PosterFixture()
        // Identical bytes at different URLs make a bytes-only discard incorrect.
        let loader = PosterLoader(maximumCacheBytes: jpeg.count * 2) { url in
            _ = await fixture.fetch(url)
            return PosterResponse(url: url, status: 200, mimeType: "image/jpeg", data: jpeg)
        }
        _ = try await loader.data(for: poster, size: .thumbnail)
        let rejected = try await loader.data(for: poster, size: .preview)
        await loader.discard(rejected, for: poster, size: .preview)
        _ = try await loader.data(for: poster, size: .preview)
        // Both entries still fit if the rejected preview's cost was removed.
        _ = try await loader.data(for: poster, size: .thumbnail)
        #expect(await fixture.urls == [poster.url(for: .thumbnail), poster.url(for: .preview), poster.url(for: .preview)])
    }

    @Test func lateDecodeFailurePreservesNewerBytesAtTheSameURL() async throws {
        let poster = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        let fixture = PosterFixture()
        let loader = PosterLoader { await fixture.fetch($0) }
        let original = try await loader.data(for: poster, size: .thumbnail)
        await loader.discard(original, for: poster, size: .thumbnail)
        let replacement = try await loader.data(for: poster, size: .thumbnail)
        #expect(replacement != original)
        // A second consumer of the original finishes after the successful retry.
        await loader.discard(original, for: poster, size: .thumbnail)
        let cached = try await loader.data(for: poster, size: .thumbnail)
        #expect(cached == replacement)
        #expect(await fixture.urls == [poster.url(for: .thumbnail), poster.url(for: .thumbnail)])
    }

    @Test func startsThreeTransfersAndDrainsTheQueueWithoutDuplicates() async throws {
        let posters = try (1...9).map { index in
            try #require(CatalogPoster(tmdbPath: "/fixture\(index).jpg"))
        }
        let fixture = PosterFixture(blocked: true)
        let loader = PosterLoader { await fixture.fetch($0) }
        let loads = posters.map { poster in Task { try await loader.data(for: poster, size: .thumbnail) } }
        try await waitForPosterState { await loader.consumerCount == loads.count }
        try await waitForPosterState { await fixture.urls.count >= 3 }
        #expect(await fixture.urls.count == 3)
        await fixture.release()
        for load in loads { _ = try await load.value }
        #expect(await fixture.peak == 3)
        let requests = await fixture.urls
        #expect(requests.count == posters.count)
        #expect(Set(requests) == Set(posters.map { $0.url(for: .thumbnail) }))
        #expect(await loader.consumerCount == 0)
    }

    @Test func consentChangesShareSlotsUntilRetiredTransfersStop() async throws {
        let posters = try (1...6).map { try #require(CatalogPoster(tmdbPath: "/fixture\($0).jpg")) }
        let fixture = PosterFixture(blocked: true)
        let first = UUID()
        let loader = PosterLoader(generation: first) { await fixture.fetch($0) }
        let retired = posters.prefix(3).map { poster in
            Task { try await loader.data(for: poster, size: .thumbnail, generation: first) }
        }
        do {
            try await waitForPosterState { await fixture.urls.count == 3 }
            let queued = Task { try await loader.data(for: posters[0], size: .preview, generation: first) }
            try await waitForPosterState { await loader.consumerCount == 4 }
            let current = loader.replaceSession()
            await #expect(throws: CancellationError.self) { try await queued.value }
            let fresh = posters.suffix(3).map { poster in
                Task { try await loader.data(for: poster, size: .thumbnail, generation: current) }
            }
            try await waitForPosterState { await loader.consumerCount == fresh.count }
            #expect(await fixture.urls.count == 3)
            await fixture.release()
            for request in retired { await #expect(throws: CancellationError.self) { try await request.value } }
            for request in fresh { _ = try await request.value }
        } catch {
            await fixture.release()
            await loader.clear()
            throw error
        }
        #expect(await fixture.peak == 3)
        #expect(await fixture.cancelled == 3)
        #expect(await fixture.urls.count == 6)
        #expect(await loader.consumerCount == 0)
    }

    @Test func staleSessionCannotStartWorkReadANewHitOrDiscardIdenticalBytes() async throws {
        let poster = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        let stale = UUID()
        let fixture = PosterFixture()
        let loader = PosterLoader(generation: stale) { await fixture.fetch($0) }
        let intermediate = loader.replaceSession()
        let current = loader.replaceSession()
        await #expect(throws: CancellationError.self) {
            try await loader.data(for: poster, size: .preview, generation: intermediate)
        }
        await #expect(throws: CancellationError.self) {
            try await loader.data(for: poster, size: .preview, generation: stale)
        }
        let data = try await loader.data(for: poster, size: .thumbnail, generation: current)
        await #expect(throws: CancellationError.self) {
            try await loader.data(for: poster, size: .thumbnail, generation: stale)
        }
        await loader.discard(data, for: poster, size: .thumbnail, generation: stale)
        #expect(try await loader.data(for: poster, size: .thumbnail, generation: current) == data)
        #expect(await fixture.urls == [poster.url(for: .thumbnail)])
    }

    @Test func sharedTransferSurvivesOneConsumerCancelling() async throws {
        let poster = try #require(CatalogPoster(tvdbImage: "https://artworks.thetvdb.com/banners/series/42/posters/fixture42.jpg"))
        let fixture = PosterFixture(blocked: true)
        let loader = PosterLoader { await fixture.fetch($0) }
        let first = Task { try await loader.data(for: poster, size: .thumbnail) }
        let second = Task { try await loader.data(for: poster, size: .preview) }
        try await waitForPosterState { await loader.consumerCount == 2 }
        first.cancel()
        try await waitForPosterState { await loader.consumerCount == 1 }
        await fixture.release()
        await #expect(throws: CancellationError.self) { try await first.value }
        let actual = try await second.value
        #expect(actual == jpeg + Data([1]))
        #expect(await fixture.urls.count == 1)
        #expect(await fixture.cancelled == 0)
    }

    @Test(arguments: [true, false])
    func cancelledAndClearedWorkCannotRefillOrReplaceANewFlight(clearAll: Bool) async throws {
        let poster = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        let fixture = PosterFixture(blocked: true)
        let loader = PosterLoader(maximumConcurrent: 1) { await fixture.fetch($0) }
        let active = Task { try await loader.data(for: poster, size: .thumbnail) }
        try await waitForPosterState { await fixture.urls.count == 1 }
        let queued = Task { try await loader.data(for: poster, size: .preview) }
        try await waitForPosterState { await loader.consumerCount == 2 }
        if clearAll { await loader.clear() }
        else { active.cancel(); queued.cancel() }
        try await waitForPosterState { await loader.consumerCount == 0 }
        let replacement = Task { try await loader.data(for: poster, size: .thumbnail) }
        try await waitForPosterState { await loader.consumerCount == 1 }
        await fixture.release()
        await #expect(throws: CancellationError.self) { try await active.value }
        await #expect(throws: CancellationError.self) { try await queued.value }
        let fresh = try await replacement.value
        let cached = try await loader.data(for: poster, size: .thumbnail)
        #expect(fresh == jpeg + Data([2]) && cached == fresh)
        #expect(await fixture.cancelled == 1)
        #expect(await fixture.peak == 1)
        #expect(await fixture.urls == [poster.url(for: .thumbnail), poster.url(for: .thumbnail)])
    }

    #if os(Linux)
    @Test func defaultLinuxTransportIsOffline() async throws {
        let poster = try #require(CatalogPoster(tmdbPath: "/fixture42.jpg"))
        await #expect(throws: ProviderError.offline) { try await PosterLoader().data(for: poster, size: .thumbnail) }
    }
    #endif
}
