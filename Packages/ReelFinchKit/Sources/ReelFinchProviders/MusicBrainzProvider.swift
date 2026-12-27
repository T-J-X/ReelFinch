import Foundation
import ReelFinchDomain

/// MusicBrainz recording and exact release-track metadata. No account or API key is needed.
public struct MusicBrainzProvider: MetadataProvider {
    public let identity: ProviderID = .musicBrainz
    public let capabilities = ProviderCapabilities(mediaKinds: [.music], episodeOrders: [], supportsTranslations: false, externalIDNamespaces: [])
    private let client: ProviderClient
    private let policy: ProviderPolicy
    private let userAgentContact: String?

    public init(userAgentContact: String? = nil, transport: any ProviderHTTPTransport = URLSessionProviderTransport(), clock: ProviderClock = ProviderClock(),
                policy: ProviderPolicy = ProviderPolicy(), rateLimiter: ProviderRequestLimiter? = nil) {
        var boundedPolicy = policy
        boundedPolicy.maximumConcurrentRequests = 1
        self.policy = boundedPolicy
        self.userAgentContact = userAgentContact
        client = ProviderClient(transport: PacedProviderTransport(transport: transport, limiter: rateLimiter ?? .musicBrainz), clock: clock, policy: boundedPolicy)
    }

    /// Checks the same contact policy used before a request, without contacting the catalog.
    public static func isValidContact(_ contact: String) -> Bool {
        (try? musicBrainzUserAgent(contact: contact)) != nil
    }

    public func search(_ query: MetadataQuery) async throws -> [MetadataCandidate] {
        try query.validate()
        guard query.kind == .music else { throw ProviderError.invalidRequest }
        var terms = ["recording:\(quoted(query.title))"]
        if let artist = query.artist { terms.append("artist:\(quoted(artist))") }
        if let album = query.album { terms.append("release:\(quoted(album))") }
        if let year = query.year { terms.append("date:\(year)") }
        let payload = try await get("/recording/", query: [.init(name: "query", value: terms.joined(separator: " AND ")),
                                                          .init(name: "limit", value: "25"), .init(name: "offset", value: "0")], ttl: policy.searchTTL)
        let result = try decodeProvider(SearchResults.self, from: payload)
        var candidates: [MetadataCandidate] = []
        var identities: Set<CatalogIdentity> = []
        for recording in result.recordings where recording.video != true {
            try Task.checkCancellation()
            _ = try mbid(recording.id)
            guard nonempty(recording.title) != nil else { throw ProviderError.malformedResponse }
            let releases = recording.releases ?? []
            if releases.isEmpty {
                let candidate = candidate(recording: recording, release: nil, medium: nil, track: nil, language: query.language, fetchedAt: payload.fetchedAt)
                if identities.insert(candidate.identity).inserted { candidates.append(candidate) }
            } else {
                for release in releases {
                    _ = try mbid(release.id)
                    var foundTrack = false
                    for medium in release.media ?? [] {
                        for track in medium.track ?? [] {
                            _ = try mbid(track.id)
                            foundTrack = true
                            let candidate = candidate(recording: recording, release: release, medium: medium, track: track, language: query.language, fetchedAt: payload.fetchedAt)
                            if identities.insert(candidate.identity).inserted { candidates.append(candidate) }
                        }
                    }
                    if !foundTrack {
                        let candidate = candidate(recording: recording, release: release, medium: nil, track: nil, language: query.language, fetchedAt: payload.fetchedAt)
                        if identities.insert(candidate.identity).inserted { candidates.append(candidate) }
                    }
                }
            }
            if candidates.count >= 100 { break }
        }
        return Array(candidates.prefix(100))
    }

    public func resolve(_ candidate: MetadataCandidate, season: Int? = nil, episodeNumbers: [Int] = [],
                        language: String = "en", order: EpisodeOrder = .aired) async throws -> MetadataSelection {
        guard candidate.identity.provider == identity, candidate.identity.kind == .music else { throw ProviderError.invalidRequest }
        let recordingID = try mbid(candidate.identity.recordID)
        let payload = try await get("/recording/\(recordingID)", query: [.init(name: "inc", value: "artists")], ttl: policy.detailTTL)
        let recording = try decodeProvider(Recording.self, from: payload)
        guard recording.id == recordingID, recording.video != true, let recordingTitle = nonempty(recording.title) else { throw ProviderError.malformedResponse }
        guard let rawReleaseID = candidate.identity.releaseID else {
            return MetadataSelection(kind: .music, title: recordingTitle, year: catalogYear(recording.firstReleaseDate), language: language,
                                     provenance: .catalog(identity: candidate.identity, retrievedAt: payload.fetchedAt), confirmed: false,
                                     catalogURL: URL(string: "https://musicbrainz.org/recording/\(recordingID)"),
                                     music: MusicMetadata(artist: credit(recording.artistCredit)))
        }
        let releaseID = try mbid(rawReleaseID)
        let releasePayload = try await get("/release/\(releaseID)", query: [.init(name: "inc", value: "recordings+artist-credits")], ttl: policy.detailTTL)
        let release = try decodeProvider(Release.self, from: releasePayload)
        guard release.id == releaseID, let media = release.media, !media.isEmpty,
              Set(media.compactMap(\.position)) == Set(1...media.count) else { throw ProviderError.malformedResponse }
        var matching: [(Medium, Track)] = []
        for medium in media {
            // Lookups must contain the complete medium, not a truncated search projection.
            guard let tracks = medium.tracks, medium.trackCount == tracks.count,
                  Set(tracks.compactMap(\.position)) == Set(tracks.indices.map { $0 + 1 }) else { throw ProviderError.malformedResponse }
            for track in tracks where track.recording?.id == recordingID {
                if let selectedTrackID = candidate.identity.trackID, selectedTrackID != track.id { continue }
                matching.append((medium, track))
            }
        }
        guard matching.count == 1, let (medium, track) = matching.first else { throw ProviderError.ambiguousMusicTrack }
        _ = try mbid(track.id)
        guard let trackNumber = positive(track.position), let discNumber = positive(medium.position) else { throw ProviderError.malformedResponse }
        let resolvedIdentity = CatalogIdentity(provider: .musicBrainz, kind: .music, recordID: recordingID, releaseID: releaseID, trackID: track.id)
        let music = MusicMetadata(artist: credit(track.artistCredit) ?? credit(recording.artistCredit), album: nonempty(release.title),
                                  albumArtist: credit(release.artistCredit), trackNumber: trackNumber, discNumber: discNumber,
                                  discCount: media.count, releaseID: releaseID)
        return MetadataSelection(kind: .music, title: nonempty(track.title) ?? recordingTitle, year: catalogYear(release.date), language: language,
                                 provenance: .catalog(identity: resolvedIdentity, retrievedAt: releasePayload.fetchedAt), confirmed: false,
                                 catalogURL: URL(string: "https://musicbrainz.org/release/\(releaseID)"), music: music)
    }

    public func lookup(externalID: String, namespace: ExternalIDNamespace, kind: MediaKind, language: String) async throws -> [MetadataCandidate] {
        throw ProviderError.unsupportedLookup
    }
    public func invalidate() async { await client.invalidate() }
    public func clearCache() async { await client.clearCache() }

    private func get(_ path: String, query: [URLQueryItem], ttl: TimeInterval) async throws -> ProviderPayload {
        let userAgent = try musicBrainzUserAgent(contact: userAgentContact)
        let url = try providerURL(host: "musicbrainz.org", path: "/ws/2" + path, query: query + [.init(name: "fmt", value: "json")])
        return try await client.request(ProviderHTTPRequest(url: url, headers: ["Accept": "application/json", "User-Agent": userAgent]), ttl: ttl)
    }

    private func candidate(recording: Recording, release: Release?, medium: Medium?, track: Track?, language: String, fetchedAt: Date) -> MetadataCandidate {
        let identity = CatalogIdentity(provider: .musicBrainz, kind: .music, recordID: recording.id, releaseID: release?.id, trackID: track?.id)
        let music = MusicMetadata(artist: credit(track?.artistCredit) ?? credit(recording.artistCredit), album: nonempty(release?.title),
                                  albumArtist: credit(release?.artistCredit), trackNumber: track?.number.flatMap(Int.init).flatMap(positive),
                                  discNumber: medium?.position.flatMap(positive), releaseID: release?.id)
        let link = release.map { "https://musicbrainz.org/release/\($0.id)" } ?? "https://musicbrainz.org/recording/\(recording.id)"
        return MetadataCandidate(identity: identity, title: nonempty(track?.title) ?? recording.title,
                                 year: release == nil ? catalogYear(recording.firstReleaseDate) : catalogYear(release?.date),
                                 overview: nonempty(release?.disambiguation) ?? nonempty(recording.disambiguation), language: language,
                                 retrievedAt: fetchedAt, catalogURL: URL(string: link), music: music)
    }

    private func mbid(_ raw: String) throws -> String {
        guard let identifier = UUID(uuidString: raw), identifier.uuidString.lowercased() == raw.lowercased() else { throw ProviderError.malformedResponse }
        return raw.lowercased()
    }
    private func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    private func positive(_ value: Int?) -> Int? { value.flatMap { $0 > 0 ? $0 : nil } }
    private func credit(_ values: [ArtistCredit]?) -> String? {
        guard let values, !values.isEmpty else { return nil }
        var text = ""
        for value in values {
            guard let name = nonempty(value.name) ?? nonempty(value.artist?.name), name != "[unknown]" else { return nil }
            text += name + (value.joinphrase ?? "")
        }
        return nonempty(text)
    }

    private struct SearchResults: Decodable { let recordings: [Recording] }
    private struct ArtistCredit: Decodable { let name: String?; let joinphrase: String?; let artist: Artist? }
    private struct Artist: Decodable { let name: String }
    private struct Recording: Decodable {
        let id: String; let title: String; let video: Bool?; let artistCredit: [ArtistCredit]?
        let firstReleaseDate: String?; let releases: [Release]?; let disambiguation: String?
        enum CodingKeys: String, CodingKey { case id, title, video, releases, disambiguation; case artistCredit = "artist-credit", firstReleaseDate = "first-release-date" }
    }
    private struct Release: Decodable {
        let id: String; let title: String?; let date: String?; let artistCredit: [ArtistCredit]?; let media: [Medium]?; let disambiguation: String?
        enum CodingKeys: String, CodingKey { case id, title, date, media, disambiguation; case artistCredit = "artist-credit" }
    }
    private struct Medium: Decodable {
        let position: Int?; let trackCount: Int?; let track: [Track]?; let tracks: [Track]?
        enum CodingKeys: String, CodingKey { case position, track, tracks; case trackCount = "track-count" }
    }
    private struct Track: Decodable {
        let id: String; let number: String?; let position: Int?; let title: String?; let recording: Recording?; let artistCredit: [ArtistCredit]?
        enum CodingKeys: String, CodingKey { case id, number, position, title, recording; case artistCredit = "artist-credit" }
    }
}

/// Validate the contact transmitted by MusicBrainz's required identifying header.
func musicBrainzUserAgent(contact: String?) throws -> String {
    guard let raw = contact, !raw.isEmpty else { throw ProviderError.missingProviderContact }
    let contact = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !contact.isEmpty, contact.count <= 200,
          !raw.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
          !contact.contains(where: { $0.isWhitespace || $0 == "(" || $0 == ")" }) else { throw ProviderError.missingProviderContact }
    let isURL: Bool
    if let url = URL(string: contact), url.scheme == "https", let host = url.host, host.contains("."),
       !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.allSatisfy({ $0.isNumber || $0 == "." }),
       url.user == nil, url.password == nil, url.port == nil || url.port == 443,
       url.query == nil, url.fragment == nil {
        // Contact details are public. Query strings may carry pasted access tokens.
        isURL = true
    } else { isURL = false }
    let email = contact.split(separator: "@", omittingEmptySubsequences: false)
    let isEmail = email.count == 2 && !email[0].isEmpty && email[0].count <= 64 && email[1].contains(".") &&
        email[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._%+-".contains($0)) }) &&
        email[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) &&
        !email[1].hasPrefix(".") && !email[1].hasSuffix(".")
    guard isURL || isEmail else { throw ProviderError.missingProviderContact }
    return "ReelFinch/0.1 (\(contact))"
}
