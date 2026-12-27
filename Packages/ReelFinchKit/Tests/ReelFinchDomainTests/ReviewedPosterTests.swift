import Foundation
import Testing
import ReelFinchDomain

@Suite("Catalog artwork and reviewed file identity")
struct ReviewedPosterTests {
    private let fixture = DomainFixtures()
    private let banners = "https://artworks.thetvdb.com/banners/"
    private let movie = CatalogIdentity(provider: .tmdb, kind: .movie, recordID: "42")
    private let series = CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42")
    private let retrieved = Date(timeIntervalSince1970: 1_700_000_000)

    private func selection(_ record: CatalogIdentity, confirmed: Bool = true) -> MetadataSelection {
        let episodes = record.episodeIDs.enumerated().map { EpisodeMetadata(number: $0.offset + 1, id: $0.element) }
        return MetadataSelection(kind: record.kind, title: "Synthetic", year: 2021,
                                 season: episodes.isEmpty ? nil : 1, episodes: episodes, order: record.order ?? .aired,
                                 provenance: .catalog(identity: record, retrievedAt: retrieved), confirmed: confirmed)
    }

    @Test func tmdbRequiresOneBoundedFilenameAndUsesOnlyKnownRenditions() throws {
        let name = String(repeating: "x", count: 126) + "_-.WebP"
        let poster = try #require(CatalogPoster(tmdbPath: "/" + name))
        #expect(poster.url(for: .thumbnail).absoluteString == "https://image.tmdb.org/t/p/w185/" + name)
        #expect(poster.url(for: .preview).absoluteString == "https://image.tmdb.org/t/p/w500/" + name)
        for path in ["", "cover.jpg", "//other.invalid/cover.jpg", "/../cover.jpg", "/folder/cover.jpg",
                     "/cover%2Ffile.jpg", "/cover.jpg?token=example", "/cover.jpg#size", "/cover.jpg.png",
                     "/cover.svg", "/.png", "/x" + name] {
            #expect(CatalogPoster(tmdbPath: path) == nil)
        }
    }

    @Test func tvdbRequiresTheExactArtworkOriginAndPosterDirectory() throws {
        let leaf = "series/42/posters/cover.jpeg"
        for value in ["http://artworks.thetvdb.com/banners/" + leaf,
                      "https://artworks.thetvdb.com.other.invalid/banners/" + leaf,
                      "https://user@artworks.thetvdb.com/banners/" + leaf,
                      "https://artworks.thetvdb.com:443/banners/" + leaf,
                      "https://artworks.thetvdb.com/" + leaf, banners + "series/42/backgrounds/cover.jpg",
                      banners + "series/42/posters/../cover.png", banners + "posters/a%2Fb.jpg",
                      banners + "posters//cover.png", banners + leaf + "?size=small", banners + leaf + "#x",
                      banners + String(repeating: "a/", count: 9) + "posters/cover.jpg",
                      banners + String(repeating: String(repeating: "x", count: 120) + "/", count: 4) + "posters/cover.jpg"] {
            #expect(CatalogPoster(tvdbImage: value) == nil)
        }
        let small = banners + "posters/small.png"
        let legacy = try #require(CatalogPoster(tvdbImage: nil, tvdbThumbnail: small))
        #expect(legacy.belongs(to: series))
        #expect(legacy.url(for: .preview).absoluteString == small)
        #expect(legacy.url(for: .thumbnail) == legacy.url(for: .preview))
        let fallback = try #require(CatalogPoster(tvdbImage: banners + leaf, tvdbThumbnail: "file:///tmp/example.jpg"))
        #expect(fallback.url(for: .thumbnail).absoluteString == banners + leaf)
    }

    @Test func bothRenditionsMustAgreeOnRecordAndMediaKind() throws {
        let correct = banners + "series/42/posters/large.jpg"
        let wrongID = banners + "SeRiEs/99/posters/small.jpg"
        let wrongKind = banners + "MoViEs/42/poster/small.jpg"
        for (large, small) in [(correct, wrongID), (wrongID, correct), (correct, wrongKind), (wrongKind, correct)] {
            let poster = try #require(CatalogPoster(tvdbImage: large, tvdbThumbnail: small))
            #expect(!poster.belongs(to: series))
            #expect(MetadataCandidate(identity: series, title: "Series", poster: poster).poster == nil)
        }
        let film = CatalogIdentity(provider: .tvdb, kind: .movie, recordID: "42")
        let filmPoster = try #require(CatalogPoster(tvdbImage: wrongKind))
        #expect(filmPoster.belongs(to: film))
        #expect(!filmPoster.belongs(to: movie))
        let override = CatalogIdentity(provider: .tvdb, kind: .movie, recordID: "99", seriesID: "42")
        #expect(!filmPoster.belongs(to: override))
        let seriesPoster = try #require(CatalogPoster(tvdbImage: wrongID))
        let conflicting = CatalogIdentity(provider: .tvdb, kind: .series, recordID: "42", seriesID: "99")
        #expect(!seriesPoster.belongs(to: conflicting))
        let legacy = try #require(CatalogPoster(tvdbImage: banners + "posters/legacy.jpg"))
        for invalid in [CatalogIdentity(provider: .tvdb, kind: .music, recordID: "42", releaseID: "9", trackID: "7"),
                        CatalogIdentity(provider: .tvdb, kind: .unknown, recordID: "42"),
                        CatalogIdentity(provider: .tvdb, kind: .episode, recordID: "42")] {
            #expect(!legacy.belongs(to: invalid))
        }
    }

    @Test(arguments: [
        "v4/season/99", "v4/EPISODE/42", "v4/person/42", "v4/collection/42", "v4/unknown/42",
        "seasons/42", "episodes/42", "people/42", "series/42/season/1", "v4/movie/42/characters/9"
    ])
    func unrelatedScopeInEitherRenditionDropsOnlyTheArtwork(scope: String) {
        let other = banners + scope + "/posters/unrelated.jpg"
        let legacy = banners + "posters/legacy.jpg"
        let film = CatalogIdentity(provider: .tvdb, kind: .movie, recordID: "42")
        for (full, small) in [(other, legacy), (legacy, other)] {
            let poster = CatalogPoster(tvdbImage: full, tvdbThumbnail: small)
            for identity in [film, series] {
                let result = MetadataCandidate(identity: identity, title: "North Pier", year: 1999, poster: poster)
                #expect(result.poster == nil)
                #expect(result.identity == identity && result.title == "North Pier" && result.year == 1999)
            }
        }
    }

    @Test func v4PostersAcceptOnlyTheMatchingTitleAndKeepLegacyThumbnails() throws {
        let film = CatalogIdentity(provider: .tvdb, kind: .movie, recordID: "42")
        let small = banners + "_cache/posters/small.jpg"
        for (scope, identity) in [("movie", film), ("movies", film), ("series", series)] {
            let large = banners + "v4/\(scope)/42/posters/fixture42.jpg"
            let poster = try #require(CatalogPoster(tvdbImage: large, tvdbThumbnail: small))
            #expect(poster.belongs(to: identity))
            #expect(!poster.belongs(to: identity == film ? series : film))
            #expect(poster.url(for: .preview).absoluteString == large)
            #expect(poster.url(for: .thumbnail).absoluteString == small)
        }
    }

    @Test func movieArtworkRequiresAnActiveConfirmedMatchAndDisappearsWhenItIsRemoved() throws {
        let file = fixture.file("Film.mkv")
        let image = try #require(CatalogPoster(tmdbPath: "/film.jpg"))
        let candidate = MetadataCandidate(identity: movie, title: "Film", poster: image)
        let match = selection(movie)
        let reviewed = try #require(ReviewedPoster(file: file, candidate: candidate, selection: match))
        #expect(reviewed.artwork(for: file, metadata: match, activeCatalog: .tmdb) == image)
        let edit = MetadataSelection(kind: .movie, title: "My title", provenance: match.provenance, overrides: ["title": "My title"])
        #expect(reviewed.artwork(for: file, metadata: edit, activeCatalog: .tmdb) == image)
        #expect(reviewed.artwork(for: file, metadata: nil, activeCatalog: .tmdb) == nil)
        for other in ProviderID.allCases where other != .tmdb {
            #expect(reviewed.artwork(for: file, metadata: match, activeCatalog: other) == nil)
        }
        let withoutImage = MetadataCandidate(identity: movie, title: "Film")
        #expect(ReviewedPoster(file: file, candidate: withoutImage, selection: match) == nil)
        for invalid in [selection(movie, confirmed: false), MetadataSelection(kind: .movie, title: match.title),
                        MetadataSelection(kind: .episode, title: match.title, provenance: match.provenance),
                        selection(.init(provider: .tmdb, kind: .movie, recordID: "99")),
                        selection(.init(provider: .tvdb, kind: .movie, recordID: "42")),
                        selection(.init(provider: .tmdb, kind: .series, recordID: "42"))] {
            #expect(ReviewedPoster(file: file, candidate: candidate, selection: invalid) == nil)
            #expect(reviewed.artwork(for: file, metadata: invalid, activeCatalog: .tmdb) == nil)
        }
    }

    @Test func seriesPosterBindsToTheExactReviewedEpisodesAndOrder() throws {
        let file = fixture.file("Series.S01E01E02.mkv")
        let image = try #require(CatalogPoster(tvdbImage: banners + "series/42/posters/series.jpg"))
        let candidate = MetadataCandidate(identity: series, title: "Series", poster: image)
        func episode(seriesID: String = "42", ids: [String] = ["101", "102"], order: EpisodeOrder = .aired,
                     raw: String = "official") -> MetadataSelection {
            selection(.init(provider: .tvdb, kind: .episode, recordID: "42", seriesID: seriesID,
                            episodeIDs: ids, order: order, orderRawValue: raw))
        }
        let reviewed = try #require(ReviewedPoster(file: file, candidate: candidate, selection: episode()))
        #expect(reviewed.artwork(for: file, metadata: episode(), activeCatalog: .tvdb) == image)
        for invalid in [selection(series), episode(seriesID: "99"), episode(seriesID: ""),
                        selection(.init(provider: .tvdb, kind: .movie, recordID: "42"))] {
            #expect(ReviewedPoster(file: file, candidate: candidate, selection: invalid) == nil)
        }
        for changed in [episode(ids: ["101", "103"]), episode(ids: ["102", "101"]),
                        episode(order: .dvd), episode(raw: "default")] {
            #expect(reviewed.artwork(for: file, metadata: changed, activeCatalog: .tvdb) == nil)
        }
    }

    @Test func sameObjectSurvivesRenameAndRemountButNotReplacementOrAdditionalLinks() throws {
        let original = fixture.file("Film.mkv")
        let image = try #require(CatalogPoster(tmdbPath: "/film.jpg"))
        let candidate = MetadataCandidate(identity: movie, title: "Film", poster: image)
        let match = selection(movie)
        let reviewed = try #require(ReviewedPoster(file: original, candidate: candidate, selection: match))
        func copy(id: UUID? = nil, root: UUID? = nil, identity: FileIdentity? = nil, kind: FileKind = .video) -> FileSnapshot {
            FileSnapshot(id: id ?? original.id, rootID: root ?? original.rootID, relativeComponents: original.relativeComponents,
                         identity: identity ?? original.identity, parentIdentity: original.parentIdentity, kind: kind)
        }
        let moved = FileSnapshot(id: original.id, rootID: original.rootID, relativeComponents: ["Movies", "Renamed.mkv"],
                                 identity: fixture.identity(device: 9), parentIdentity: fixture.identity(inode: 8, device: 9))
        #expect(reviewed.artwork(for: moved, metadata: match, activeCatalog: .tmdb) == image)
        let old = original.identity
        func remounted(volume: String, birth: Int64) -> FileIdentity {
            FileIdentity(volumeUUID: volume, device: 9, inode: old.inode, birthSeconds: old.birthSeconds,
                         birthNanoseconds: birth, modificationSeconds: old.modificationSeconds,
                         modificationNanoseconds: old.modificationNanoseconds, size: old.size, linkCount: old.linkCount)
        }
        let ineligible = [copy(kind: .audio), copy(kind: .sidecar), copy(identity: fixture.identity(linkCount: 2)),
                          copy(identity: fixture.identity(linkCount: 0))]
        for invalid in ineligible {
            #expect(ReviewedPoster(file: invalid, candidate: candidate, selection: match) == nil)
        }
        let replacements = [copy(id: UUID()), copy(root: UUID()), copy(identity: fixture.identity(inode: 101)),
                            copy(identity: fixture.identity(size: old.size + 1)),
                            copy(identity: fixture.identity(modificationNanoseconds: old.modificationNanoseconds + 1)),
                            copy(identity: remounted(volume: "other-volume", birth: old.birthNanoseconds)),
                            copy(identity: remounted(volume: old.volumeUUID, birth: old.birthNanoseconds + 1))]
        for changed in replacements + ineligible {
            #expect(reviewed.artwork(for: changed, metadata: match, activeCatalog: .tmdb) == nil)
        }
    }

    @Test func candidateSerializationRetainsItsCatalogLinkButCannotPersistOrInjectArtwork() throws {
        let link = try #require(URL(string: "https://www.themoviedb.org/movie/42"))
        let image = try #require(CatalogPoster(tmdbPath: "/transient.jpg"))
        func candidate(_ poster: CatalogPoster?) -> MetadataCandidate {
            MetadataCandidate(identity: movie, title: "Film", retrievedAt: retrieved, catalogURL: link, poster: poster)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let encoded = try encoder.encode(candidate(image))
        let legacy = try encoder.encode(candidate(nil))
        #expect(encoded == legacy)
        var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(json["poster"] == nil)
        json["poster"] = ["preview": image.url(for: .preview).absoluteString, "thumbnail": "file:///tmp/example.jpg"]
        let injected = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(MetadataCandidate.self, from: injected)
        #expect(decoded == candidate(nil))
        #expect(decoded.catalogURL == link && decoded.poster == nil)
    }
}
