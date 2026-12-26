import Foundation
import Testing
import ReelFinchDomain

@Suite("Pre-music journal compatibility")
struct LegacyPlanCompatibilityTests {
    // Fixed version-1 payload created from the original movie-only contract, with
    // an independently calculated sorted-JSON SHA-256 digest. Do not regenerate
    // the digest from current models: this fixture is a historical contract test.
    private let legacyJSON = #"""
{"createdAt":1700000200.125,"digest":"24abd29af5044e3016f3f25696a6e2f41687e6b395427841a7f06d05e16aca08","entries":[{"destinationLeaf":"Film (2020).mkv","groupID":"22222222-2222-2222-2222-222222222222","id":"22222222-2222-2222-2222-222222222222","metadata":{"confirmed":true,"episodes":[],"kind":"movie","language":"en","order":"aired","overrides":{},"provenance":{"manual":{"revision":1,"selectionID":"55555555-5555-5555-5555-555555555555"}},"title":"Film","year":2020},"source":{"id":"22222222-2222-2222-2222-222222222222","identity":{"birthNanoseconds":987654321,"birthSeconds":1700000000,"device":1,"inode":100,"linkCount":1,"modificationNanoseconds":123456789,"modificationSeconds":1700000100,"size":512,"volumeUUID":"legacy-apfs-volume"},"kind":"video","parentIdentity":{"birthNanoseconds":987654321,"birthSeconds":1700000000,"device":1,"inode":2,"linkCount":1,"modificationNanoseconds":123456789,"modificationSeconds":1700000100,"size":512,"volumeUUID":"legacy-apfs-volume"},"relativeComponents":["source.mkv"],"rootID":"11111111-1111-1111-1111-111111111111"}}],"generation":"44444444-4444-4444-4444-444444444444","id":"33333333-3333-3333-3333-333333333333","issues":[],"policy":{"episodeTemplate":{"source":"{series} - S{season:02}E{episode:02} - {episodeTitle}"},"maximumNameBytes":255,"movieTemplate":{"source":"{title} ({year}){edition}{part}"},"version":1},"rootID":"11111111-1111-1111-1111-111111111111","rootIdentity":{"birthNanoseconds":987654321,"birthSeconds":1700000000,"device":1,"inode":2,"linkCount":1,"modificationNanoseconds":123456789,"modificationSeconds":1700000100,"size":512,"volumeUUID":"legacy-apfs-volume"}}
"""#

    @Test
    func `Old movie plans retain their original canonical digest`() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let plan = try decoder.decode(RenamePlan.self, from: Data(legacyJSON.utf8))
        #expect(plan.validateDigest())
        #expect(plan.policy.musicTemplate == nil)
        #expect(plan.policy.preset == nil)
        #expect(plan.additionalRoots == nil)
        #expect(plan.plannedDirectories == nil)
        #expect(plan.entries.first?.destination == nil)
        #expect(plan.entries.first?.metadata?.anime == nil)
        #expect(plan.entries.first?.metadata?.music == nil)
        #expect(plan.entries.first?.source.identity.modificationNanoseconds == 123_456_789)
        let encoded = try JSONEncoder().encode(plan)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["additionalRoots"] == nil)
        #expect(object["plannedDirectories"] == nil)
        let entries = try #require(object["entries"] as? [[String: Any]])
        #expect(entries.first?["destination"] == nil)
        let metadata = try #require(entries.first?["metadata"] as? [String: Any])
        #expect(metadata["anime"] == nil)
        let policy = try #require(object["policy"] as? [String: Any])
        #expect(policy["musicTemplate"] == nil)
        #expect(policy["preset"] == nil)
        let roundTrip = try JSONDecoder().decode(RenamePlan.self, from: encoded)
        #expect(roundTrip.digest == plan.digest)
        #expect(roundTrip.validateDigest())
    }

    private let legacyCatalogJSON = #"""
{"createdAt":1700000200.125,"digest":"f313bee154847dace733deea61dc80f767eb34e1c1d6197bf6890f09890a1397","entries":[{"destinationLeaf":"Film (2020).mkv","groupID":"22222222-2222-2222-2222-222222222222","id":"22222222-2222-2222-2222-222222222222","metadata":{"confirmed":true,"episodes":[],"kind":"movie","language":"en","order":"aired","overrides":{},"provenance":{"catalog":{"identity":{"episodeIDs":[],"kind":"movie","provider":"tmdb","recordID":"42"},"retrievedAt":1700000100.75}},"title":"Film","year":2020},"source":{"id":"22222222-2222-2222-2222-222222222222","identity":{"birthNanoseconds":987654321,"birthSeconds":1700000000,"device":1,"inode":100,"linkCount":1,"modificationNanoseconds":123456789,"modificationSeconds":1700000100,"size":512,"volumeUUID":"legacy-apfs-volume"},"kind":"video","parentIdentity":{"birthNanoseconds":987654321,"birthSeconds":1700000000,"device":1,"inode":2,"linkCount":1,"modificationNanoseconds":123456789,"modificationSeconds":1700000100,"size":512,"volumeUUID":"legacy-apfs-volume"},"relativeComponents":["source.mkv"],"rootID":"11111111-1111-1111-1111-111111111111"}}],"generation":"44444444-4444-4444-4444-444444444444","id":"33333333-3333-3333-3333-333333333333","issues":[],"policy":{"episodeTemplate":{"source":"{series} - S{season:02}E{episode:02} - {episodeTitle}"},"maximumNameBytes":255,"movieTemplate":{"source":"{title} ({year}){edition}{part}"},"version":1},"rootID":"11111111-1111-1111-1111-111111111111","rootIdentity":{"birthNanoseconds":987654321,"birthSeconds":1700000000,"device":1,"inode":2,"linkCount":1,"modificationNanoseconds":123456789,"modificationSeconds":1700000100,"size":512,"volumeUUID":"legacy-apfs-volume"}}
"""#

    @Test
    func `Old catalog plans retain provenance and their original digest`() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let plan = try decoder.decode(RenamePlan.self, from: Data(legacyCatalogJSON.utf8))
        #expect(plan.validateDigest())
        let encoded = try JSONEncoder().encode(plan)
        let restored = try JSONDecoder().decode(RenamePlan.self, from: encoded)
        #expect(restored.validateDigest())
        #expect(restored.entries.first?.metadata?.music == nil)
        guard let provenance = restored.entries.first?.metadata?.provenance,
              case .catalog(let identity, _) = provenance else {
            Issue.record("Catalog provenance was not retained")
            return
        }
        #expect(identity.provider == .tmdb)
        #expect(identity.recordID == "42")
        #expect(identity.releaseID == nil)
        #expect(identity.trackID == nil)
    }

    @Test
    func `Old catalog identity JSON omits new release and track keys on roundtrip`() throws {
        let old = Data(#"{"provider":"tmdb","kind":"movie","recordID":"42","episodeIDs":[]}"#.utf8)
        let identity = try JSONDecoder().decode(CatalogIdentity.self, from: old)
        #expect(identity.releaseID == nil)
        #expect(identity.trackID == nil)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(identity)) as? [String: Any])
        #expect(object["releaseID"] == nil)
        #expect(object["trackID"] == nil)
    }
}
