import Foundation
import Testing
import ReelFinchDomain

@Suite("Frozen plan and identity integrity")
struct PlanIntegrityTests {
    let fixtures = DomainFixtures()

    @Test
    func `Plan round-trip retains fractional timestamps and integrity`() throws {
        let plan = makePlan()
        let data = try JSONEncoder().encode(plan)
        let decoded = try JSONDecoder().decode(RenamePlan.self, from: data)
        #expect(decoded == plan)
        #expect(decoded.validateDigest())
        #expect(decoded.entries.first?.source.identity.modificationNanoseconds == 123_456_789)
    }

    @Test
    func `Controlled plan fields yield the same canonical digest`() {
        let first = makePlan()
        let second = RenamePlan(id: first.id, rootID: first.rootID, rootIdentity: first.rootIdentity, generation: first.generation,
                                entries: first.entries, issues: first.issues, policy: first.policy,
                                createdAt: first.createdAt)
        #expect(first.digest == second.digest)
        #expect(first.digest.count == 64)
    }

    @Test(arguments: ["destination", "destinationDirectory", "additionalRoots", "identity", "rootIdentity", "metadata", "generation", "policy", "issues"])
    func `Tampering with frozen inputs invalidates the digest`(field: String) throws {
        let data = try JSONEncoder().encode(makePlan())
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var entries = try #require(object["entries"] as? [[String: Any]])
        switch field {
        case "destination":
            entries[0]["destinationLeaf"] = "Changed.mkv"
        case "destinationDirectory":
            let source = try #require(entries[0]["source"] as? [String: Any])
            let root = try #require(object["rootID"] as? String)
            let parent = try #require(source["parentIdentity"] as? [String: Any])
            entries[0]["destination"] = ["rootID": root, "parentComponents": ["Movies"], "parentIdentity": parent]
        case "additionalRoots":
            let identity = try #require(object["rootIdentity"] as? [String: Any])
            object["additionalRoots"] = [["id": UUID().uuidString, "identity": identity]]
        case "identity":
            var source = try #require(entries[0]["source"] as? [String: Any])
            var identity = try #require(source["identity"] as? [String: Any])
            identity["modificationNanoseconds"] = 123_456_790
            source["identity"] = identity
            entries[0]["source"] = source
        case "metadata":
            var metadata = try #require(entries[0]["metadata"] as? [String: Any])
            metadata["title"] = "Changed"
            entries[0]["metadata"] = metadata
        case "rootIdentity":
            var identity = try #require(object["rootIdentity"] as? [String: Any])
            identity["inode"] = 999
            object["rootIdentity"] = identity
        case "generation":
            object["generation"] = UUID().uuidString
        case "policy":
            var policy = try #require(object["policy"] as? [String: Any])
            policy["version"] = 2
            object["policy"] = policy
        default:
            object["issues"] = [["code": "blocked", "message": "Changed after review"]]
        }
        object["entries"] = entries
        let tampered = try JSONDecoder().decode(RenamePlan.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(!tampered.validateDigest())
        #expect(!tampered.canApply)
    }

    @Test
    func `Unicode normalization spelling is a real rename`() {
        let source = fixtures.file("Cafe\u{301}.mkv")
        let entry = RenameEntry(source: source, destinationLeaf: "Café.mkv", groupID: source.id)
        #expect(source.leafName == entry.destinationLeaf)
        #expect(!entry.isUnchanged)
    }

    @Test
    func `Nanosecond changes invalidate content stability`() {
        let identity = fixtures.identity()
        let changed = fixtures.identity(modificationNanoseconds: 123_456_790)
        #expect(identity.matchesObject(changed))
        #expect(!identity.matchesContent(changed))
    }

    @Test
    func `A remount requires explicit device-change allowance`() {
        let original = fixtures.identity()
        let remounted = fixtures.identity(device: 2)
        #expect(!original.matchesObject(remounted))
        #expect(original.matchesObject(remounted, allowDeviceChange: true))
        #expect(original.matchesContent(remounted, allowDeviceChange: true))
        #expect(!original.matchesObject(fixtures.identity(inode: 101), allowDeviceChange: true))
    }

    private func makePlan() -> RenamePlan {
        let source = fixtures.file("source.mkv")
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let entry = RenameEntry(source: source, destinationLeaf: "Film (2020).mkv", groupID: source.id, metadata: metadata)
        return RenamePlan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 42), generation: fixtures.generation, entries: [entry],
                          createdAt: Date(timeIntervalSince1970: 1_700_000_200.125))
    }
}
