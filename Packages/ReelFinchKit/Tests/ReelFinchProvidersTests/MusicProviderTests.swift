import Foundation
import Synchronization
import Testing
import ReelFinchDomain
@testable import ReelFinchProviders

private let recordingID = "11111111-1111-4111-8111-111111111111"
private let releaseID = "22222222-2222-4222-8222-222222222222"
private let secondReleaseID = "33333333-3333-4333-8333-333333333333"
private let trackID = "44444444-4444-4444-8444-444444444444"
private let secondTrackID = "55555555-5555-4555-8555-555555555555"

private func musicResponse(_ json: String, status: Int = 200) -> ProviderHTTPResponse {
    ProviderHTTPResponse(status: status, data: Data(json.utf8))
}
private actor MusicFixtureTransport: ProviderHTTPTransport {
    let handler: @Sendable (ProviderHTTPRequest, Int) async throws -> ProviderHTTPResponse
    var requests: [ProviderHTTPRequest] = []
    init(_ handler: @escaping @Sendable (ProviderHTTPRequest, Int) async throws -> ProviderHTTPResponse) { self.handler = handler }
    func send(_ request: ProviderHTTPRequest, maximumBytes: Int) async throws -> ProviderHTTPResponse {
        requests.append(request)
        return try await handler(request, requests.count)
    }
}
private final class MusicClock: Sendable {
    private let instant = Mutex(Date(timeIntervalSince1970: 100))
    let pauses = Mutex<[TimeInterval]>([])
    var clock: ProviderClock {
        ProviderClock(now: { self.instant.withLock { $0 } }, sleep: { seconds in
            self.pauses.withLock { $0.append(seconds) }
            self.instant.withLock { $0 = $0.addingTimeInterval(seconds) }
        })
    }
    func limiter(_ interval: TimeInterval = 1.05) -> ProviderRequestLimiter { ProviderRequestLimiter(minimumInterval: interval, clock: clock) }
}

@Suite("Music provider fixtures")
struct MusicProviderTests {
    @Test func musicBrainzSearchSeparatesReleasesAndArtistCredits() async throws {
        let transport = MusicFixtureTransport { _, _ in musicResponse("""
        {"recordings":[{"id":"\(recordingID)","title":"Moon","artist-credit":[{"name":"Performer A","joinphrase":" feat. "},{"name":"Performer B"}],"releases":[
          {"id":"\(releaseID)","title":"Studio Album","date":"2020","artist-credit":[{"name":"Album Artist"}],"media":[{"position":1,"track":[{"id":"\(trackID)","number":"3","title":"Moon"}]}]},
          {"id":"\(secondReleaseID)","title":"Compilation","date":"2024","artist-credit":[{"name":"Various Artists"}],"media":[{"position":2,"track":[{"id":"\(secondTrackID)","number":"A1","title":"Moon"}]}]}]}]}
        """) }
        let time = MusicClock()
        let provider = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: time.limiter())
        let candidates = try await provider.search(MetadataQuery(title: "Moon \"Live\"", kind: .music, artist: "Performer A", album: "Studio Album"))
        #expect(candidates.count == 2)
        #expect(Set(candidates.map(\.id)).count == 2)
        #expect(candidates[0].music?.artist == "Performer A feat. Performer B")
        #expect(candidates[0].music?.albumArtist == "Album Artist")
        #expect(candidates[0].music?.trackNumber == 3)
        #expect(candidates[0].music?.discCount == nil)
        #expect(candidates[1].music?.trackNumber == nil)
        #expect(candidates[1].year == 2024)
        let request = try #require(await transport.requests.first)
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "query" })?.value
        #expect(query == #"recording:"Moon \"Live\"" AND artist:"Performer A" AND release:"Studio Album""#)
        #expect(request.headers["User-Agent"]?.hasPrefix("ReelFinch/") == true)
        #expect(request.headers["Authorization"] == nil)
    }

    @Test func musicBrainzResolvesExactReleaseTrackAndDisc() async throws {
        let transport = MusicFixtureTransport { request, _ in
            if request.url.path.contains("/recording/") {
                return musicResponse("""
                {"id":"\(recordingID)","title":"Recording Title","first-release-date":"1990","artist-credit":[{"name":"Recording Performer"}]}
                """)
            }
            return musicResponse("""
            {"id":"\(releaseID)","title":"Selected Album","date":"2023-05-10","artist-credit":[{"name":"Various Artists"}],"media":[
              {"position":1,"track-count":0,"tracks":[]},
              {"position":2,"track-count":1,"tracks":[{"id":"\(trackID)","position":1,"number":"1","title":"Release Track Title","artist-credit":[{"name":"Credited Guest"}],"recording":{"id":"\(recordingID)","title":"Recording Title"}}]}]}
            """)
        }
        let time = MusicClock()
        let provider = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: time.limiter())
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .musicBrainz, kind: .music, recordID: recordingID, releaseID: releaseID, trackID: trackID), title: "Moon")
        let selection = try await provider.resolve(candidate)
        #expect(selection.title == "Release Track Title")
        #expect(selection.year == 2023)
        #expect(selection.music?.artist == "Credited Guest")
        #expect(selection.music?.albumArtist == "Various Artists")
        #expect(selection.music?.discNumber == 2)
        #expect(selection.music?.discCount == 2)
        #expect(selection.music?.trackNumber == 1)
        #expect(!selection.confirmed)
        guard case .catalog(let identity, _) = selection.provenance else { Issue.record("Missing provenance"); return }
        #expect(identity.recordID == recordingID)
        #expect(identity.releaseID == releaseID)
        #expect(identity.trackID == trackID)
    }

    @Test func repeatedRecordingNeedsExactTrackSelection() async throws {
        let transport = MusicFixtureTransport { request, _ in
            if request.url.path.contains("/recording/") { return musicResponse("{\"id\":\"\(recordingID)\",\"title\":\"Moon\"}") }
            return musicResponse("""
            {"id":"\(releaseID)","title":"Repeated Album","media":[{"position":1,"track-count":2,"tracks":[
            {"id":"\(trackID)","position":1,"title":"First appearance","recording":{"id":"\(recordingID)","title":"Moon"}},
            {"id":"\(secondTrackID)","position":2,"title":"Second appearance","recording":{"id":"\(recordingID)","title":"Moon"}}]}]}
            """)
        }
        let time = MusicClock()
        let provider = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: time.limiter())
        let ambiguous = MetadataCandidate(identity: CatalogIdentity(provider: .musicBrainz, kind: .music, recordID: recordingID, releaseID: releaseID), title: "Moon")
        await #expect(throws: ProviderError.ambiguousMusicTrack) { try await provider.resolve(ambiguous) }
        let exact = MetadataCandidate(identity: CatalogIdentity(provider: .musicBrainz, kind: .music, recordID: recordingID, releaseID: releaseID, trackID: secondTrackID), title: "Moon")
        let selection = try await provider.resolve(exact)
        #expect(selection.title == "Second appearance")
        #expect(selection.music?.trackNumber == 2)
        #expect(selection.music?.artist == nil)
        #expect(selection.year == nil)
    }

    @Test func musicBrainzRejectsNoncontiguousReleasePositions() async throws {
        for (discPosition, trackPosition) in [(2, 1), (1, 2), (0, 1), (1, 0)] {
            let transport = MusicFixtureTransport { request, _ in
                if request.url.path.contains("/recording/") {
                    return musicResponse("{\"id\":\"\(recordingID)\",\"title\":\"Moon\"}")
                }
                return musicResponse("""
                {"id":"\(releaseID)","title":"Album","media":[{"position":\(discPosition),"track-count":1,"tracks":[
                {"id":"\(trackID)","position":\(trackPosition),"title":"Moon","recording":{"id":"\(recordingID)","title":"Moon"}}]}]}
                """)
            }
            let time = MusicClock()
            let provider = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport,
                                              clock: time.clock, rateLimiter: time.limiter())
            let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .musicBrainz, kind: .music,
                recordID: recordingID, releaseID: releaseID, trackID: trackID), title: "Moon")
            await #expect(throws: ProviderError.malformedResponse) { try await provider.resolve(candidate) }
        }
    }

    @Test func recordingWithoutReleaseDoesNotInventAlbumOrNumber() async throws {
        let transport = MusicFixtureTransport { _, _ in musicResponse("""
        {"id":"\(recordingID)","title":"Moon","artist-credit":[{"name":"[unknown]"}]}
        """) }
        let time = MusicClock()
        let provider = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: time.limiter())
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .musicBrainz, kind: .music, recordID: recordingID), title: "Moon")
        let selection = try await provider.resolve(candidate)
        #expect(selection.music?.artist == nil)
        #expect(selection.music?.album == nil)
        #expect(selection.music?.trackNumber == nil)
        #expect(selection.music?.discNumber == nil)
        #expect(selection.music?.discCount == nil)
        #expect(selection.year == nil)
    }

    @Test func iTunesSearchAndLookupKeepStorefrontAndDistinctAlbumArtist() async throws {
        let transport = MusicFixtureTransport { _, _ in musicResponse("""
        {"resultCount":2,"results":[
        {"wrapperType":"track","kind":"song","trackId":42,"collectionId":21,"trackName":"Moon","artistName":"Performer","collectionName":"Compilation","collectionArtistName":"Various Artists","trackNumber":3,"discNumber":2,"discCount":2,"releaseDate":"2024-01-02T12:00:00Z","trackViewUrl":"https://music.apple.com/gb/album/moon/21?i=42"},
        {"wrapperType":"track","kind":"music-video","trackId":43,"trackName":"Video"}]}
        """) }
        let time = MusicClock()
        let provider = ITunesProvider(transport: transport, clock: time.clock, rateLimiter: time.limiter(3.1))
        let candidates = try await provider.search(MetadataQuery(title: "Moon", kind: .music, language: "fr-FR", region: "GB", artist: "Performer"))
        #expect(candidates.count == 1)
        let selection = try await provider.resolve(candidates[0], language: "fr-FR")
        #expect(selection.music?.artist == "Performer")
        #expect(selection.music?.albumArtist == "Various Artists")
        #expect(selection.music?.trackNumber == 3)
        #expect(selection.music?.discNumber == 2)
        #expect(selection.music?.discCount == 2)
        #expect(selection.music?.storefront == "GB")
        #expect(selection.actualTitleLanguage == nil)
        #expect(selection.year == 2024)
        #expect(!selection.confirmed)
        let requests = await transport.requests
        #expect(requests.count == 2)
        for request in requests {
            let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems
            #expect(query?.first(where: { $0.name == "country" })?.value == "GB")
            #expect(query?.first(where: { $0.name == "lang" })?.value == "en_us")
            #expect(request.headers["Authorization"] == nil)
            #expect(request.body == nil)
        }
    }

    @Test func iTunesPreservesMissingFieldsAndRejectsUntrustedCatalogLinks() async throws {
        let transport = MusicFixtureTransport { _, _ in musicResponse(#"{"resultCount":1,"results":[{"wrapperType":"track","kind":"song","trackId":42,"trackName":"Moon","trackNumber":0,"discNumber":0,"trackViewUrl":"https://untrusted.invalid/steal"}]}"#) }
        let time = MusicClock()
        let candidates = try await ITunesProvider(transport: transport, clock: time.clock, rateLimiter: time.limiter()).search(MetadataQuery(title: "Moon", kind: .music))
        #expect(candidates[0].catalogURL == nil)
        #expect(candidates[0].music?.albumArtist == nil)
        #expect(candidates[0].music?.artist == nil)
        #expect(candidates[0].music?.album == nil)
        #expect(candidates[0].music?.trackNumber == nil)
        #expect(candidates[0].music?.discNumber == nil)
    }

    @Test func iTunesRequiresSelectedStorefrontAndConsistentTrackIdentity() async throws {
        let transport = MusicFixtureTransport { _, _ in throw ProviderError.unavailable }
        let time = MusicClock()
        let provider = ITunesProvider(transport: transport, clock: time.clock, rateLimiter: time.limiter())
        let noStorefront = MetadataCandidate(identity: CatalogIdentity(provider: .iTunes, kind: .music, recordID: "42", trackID: "42"), title: "Moon")
        let inconsistentTrack = MetadataCandidate(identity: CatalogIdentity(provider: .iTunes, kind: .music, recordID: "42", trackID: "43"),
                                                   title: "Moon", music: MusicMetadata(storefront: "GB"))
        await #expect(throws: ProviderError.invalidRequest) { try await provider.resolve(noStorefront) }
        await #expect(throws: ProviderError.invalidRequest) { try await provider.resolve(inconsistentTrack) }
        #expect(await transport.requests.isEmpty)
    }

    @Test func iTunesRejectsAChangedReleaseForTheSelectedTrack() async throws {
        let transport = MusicFixtureTransport { _, _ in musicResponse(#"{"resultCount":1,"results":[{"wrapperType":"track","kind":"song","trackId":42,"collectionId":22,"trackName":"Moon"}]}"#) }
        let time = MusicClock()
        let provider = ITunesProvider(transport: transport, clock: time.clock, rateLimiter: time.limiter())
        let candidate = MetadataCandidate(identity: CatalogIdentity(provider: .iTunes, kind: .music, recordID: "42", releaseID: "21", trackID: "42"),
                                          title: "Moon", music: MusicMetadata(releaseID: "21", storefront: "GB"))
        await #expect(throws: ProviderError.malformedResponse) { try await provider.resolve(candidate) }
        #expect(await transport.requests.count == 1)
    }

    @Test func videoProvidersRejectMusicWithoutNetworking() async {
        let transport = MusicFixtureTransport { _, _ in throw ProviderError.unavailable }
        let query = MetadataQuery(title: "Moon", kind: .music)
        await #expect(throws: ProviderError.invalidRequest) { try await TMDbProvider(token: "dummy", transport: transport).search(query) }
        await #expect(throws: ProviderError.invalidRequest) { try await TVDBProvider(apiKey: "dummy", transport: transport).search(query) }
        #expect(await transport.requests.isEmpty)
    }

    @Test func musicQueryRejectsFilePathsInArtistOrAlbum() async {
        let transport = MusicFixtureTransport { _, _ in throw ProviderError.unavailable }
        let time = MusicClock()
        let provider = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: time.limiter())
        await #expect(throws: ProviderError.invalidRequest) { try await provider.search(MetadataQuery(title: "Moon", kind: .music, artist: "/Users/example/private")) }
        await #expect(throws: ProviderError.invalidRequest) { try await provider.search(MetadataQuery(title: "Moon", kind: .music, album: "C:\\Private\\Album")) }
        #expect(await transport.requests.isEmpty)
    }

    @Test func sharedMusicLimiterPacesDifferentProviderInstances() async throws {
        let time = MusicClock()
        let limiter = time.limiter()
        let starts = Mutex<[Date]>([])
        let transport = MusicFixtureTransport { _, _ in
            starts.withLock { $0.append(time.clock.now()) }
            return musicResponse(#"{"recordings":[]}"#)
        }
        let first = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: limiter)
        let second = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, clock: time.clock, rateLimiter: limiter)
        async let a = first.search(MetadataQuery(title: "One", kind: .music))
        async let b = second.search(MetadataQuery(title: "Two", kind: .music))
        _ = try await (a, b)
        let values = starts.withLock { $0 }
        #expect(values.count == 2)
        #expect(values[1].timeIntervalSince(values[0]) >= 1)
    }

    @Test func cancelledMusicRequestWaitingForPacerDoesNotSend() async throws {
        let limiter = ProviderRequestLimiter(minimumInterval: 1.05)
        let transport = MusicFixtureTransport { _, _ in
            try await Task.sleep(for: .milliseconds(80))
            return musicResponse(#"{"recordings":[]}"#)
        }
        let first = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, rateLimiter: limiter)
        let second = MusicBrainzProvider(userAgentContact: "https://example.com/reelfinch", transport: transport, rateLimiter: limiter)
        let a = Task { try await first.search(MetadataQuery(title: "One", kind: .music)) }
        while await transport.requests.isEmpty { await Task.yield() }
        let b = Task { try await second.search(MetadataQuery(title: "Two", kind: .music)) }
        try await Task.sleep(for: .milliseconds(10))
        b.cancel()
        await #expect(throws: CancellationError.self) { try await b.value }
        _ = try await a.value
        #expect(await transport.requests.count == 1)
    }

    @Test func musicBrainzRequiresValidContactBeforeNetworking() async throws {
        let transport = MusicFixtureTransport { _, _ in throw ProviderError.unavailable }
        let query = MetadataQuery(title: "Moon", kind: .music)
        for contact in [nil, "", "not a contact", "https://example.com\r\nAuthorization: bad", "http://example.com", "https://127.0.0.1",
                        "https://example.com/contact?token=FIXTURE-NOT-A-SECRET",
                        "https://example.com/contact?"] as [String?] {
            let provider = MusicBrainzProvider(userAgentContact: contact, transport: transport)
            await #expect(throws: ProviderError.missingProviderContact) { try await provider.search(query) }
            #expect(!MusicBrainzProvider.isValidContact(contact ?? ""))
        }
        #expect(await transport.requests.isEmpty)
        #expect(try musicBrainzUserAgent(contact: "https://example.com/reelfinch") == "ReelFinch/0.1 (https://example.com/reelfinch)")
        #expect(try musicBrainzUserAgent(contact: "maintainer@example.com") == "ReelFinch/0.1 (maintainer@example.com)")
        #expect(MusicBrainzProvider.isValidContact("https://example.com/reelfinch"))
        #expect(MusicBrainzProvider.isValidContact("maintainer@example.com"))
    }
}
