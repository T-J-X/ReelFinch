import Foundation
import Testing
import ReelFinchDomain

@Suite("Safe leaf naming")
struct NamingEngineTests {
    let fixtures = DomainFixtures()

    @Test
    func `Manual movie naming preserves extension spelling`() throws {
        let file = fixtures.file("Arrival.2016.1080p.MKV")
        let metadata = MetadataSelection(kind: .movie, title: "Arrival", year: 2016)
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: metadata) == "Arrival (2016).MKV")
    }

    @Test
    func `Episode names join resolved titles and episode numbers`() throws {
        let file = fixtures.file("Show.S01E02E03.mkv")
        let metadata = MetadataSelection(kind: .episode, title: "Series", season: 1,
                                         episodes: [.init(number: 2, title: "First"), .init(number: 3, title: "Second")])
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: metadata) ==
                "Series - S01E02-E03 - First + Second.mkv")
    }

    @Test
    func `Specials retain season zero`() throws {
        let metadata = MetadataSelection(kind: .episode, title: "Series", season: 0,
                                         episodes: [.init(number: 1, title: "Special")])
        #expect(try NamingEngine.destinationLeaf(for: fixtures.file("special.mp4"), metadata: metadata) ==
                "Series - S00E01 - Special.mp4")
    }

    @Test
    func `An explicit titleless template permits missing episode titles`() throws {
        let metadata = MetadataSelection(kind: .episode, title: "Series", season: 1,
                                         episodes: [.init(number: 2)])
        let policy = NamingPolicy(episodeTemplate: .episodeWithoutTitle)
        #expect(try NamingEngine.destinationLeaf(for: fixtures.file("episode.mkv"), metadata: metadata,
                                                policy: policy) == "Series - S01E02.mkv")
    }

    @Test(arguments: [
        MetadataSelection(kind: .movie, title: "Arrival"),
        MetadataSelection(kind: .movie, title: "", year: 2016),
        MetadataSelection(kind: .movie, title: "..", year: 2016),
        MetadataSelection(kind: .episode, title: "Series", episodes: [.init(number: 1, title: "Pilot")]),
        MetadataSelection(kind: .episode, title: "Series", season: 1),
        MetadataSelection(kind: .episode, title: "Series", season: 1, episodes: [.init(number: 1)])
    ])
    func `Missing required metadata blocks rendering`(metadata: MetadataSelection) {
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: metadata)
        }
    }

    @Test(arguments: ["{title}.{ext}", "{title} {unknown}", "../{title}", "{title}/{year}", "{title", "{year:invalid}"])
    func `Unsafe or unsupported templates are rejected`(source: String) {
        #expect(throws: (any Error).self) {
            try NamingEngine.validate(NamingTemplate(source: source))
        }
    }

    @Test(arguments: ["../Name: / Film\u{0}\nTitle", "Cafe\u{301} 🎬", "日本語 / 映画", "A\tB\rC"])
    func `Untrusted titles stay in one normalized safe component`(title: String) throws {
        let metadata = MetadataSelection(kind: .movie, title: title, year: 2020)
        let file = fixtures.file("source.Mp4")
        let leaf = try NamingEngine.destinationLeaf(for: file, metadata: metadata)
        #expect(!leaf.contains("/"))
        #expect(!leaf.contains(":"))
        #expect(!leaf.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
        #expect(leaf.hasSuffix(".Mp4"))
        #expect(Array(leaf.utf8) == Array(leaf.precomposedStringWithCanonicalMapping.utf8))
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: metadata) == leaf)
    }

    @Test
    func `UTF8 length accounts for the original extension`() {
        let metadata = MetadataSelection(kind: .movie, title: String(repeating: "界", count: 10), year: 2020)
        let policy = NamingPolicy(maximumNameBytes: 32)
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: metadata, policy: policy)
        }
    }

    @Test
    func `Optional edition and part preserve explicit distinctions`() throws {
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020,
                                         edition: "Director's Cut", part: 2)
        let leaf = try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: metadata)
        #expect(leaf == "Film (2020) [Director's Cut] - Part 2.mkv")
    }

    @Test
    func `A provider ID template cannot invent catalog provenance for manual values`() {
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let policy = NamingPolicy(movieTemplate: .init(source: "{title} ({year}) [{providerID}]"))
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: metadata, policy: policy)
        }
    }

    @Test(arguments: NamingPreset.allCases)
    func `An edition erased by sanitization cannot emit an empty edition marker`(preset: NamingPreset) throws {
        let file = fixtures.file("source.mkv")
        let unusable = MetadataSelection(kind: .movie, title: "Film", year: 2020, edition: " ... ", part: 2)
        let plan = fixtures.plan(files: [file], selections: [file.id: unusable], policy: preset.policy)
        #expect(!plan.canApply && plan.entries.isEmpty)
        #expect(plan.issues.map(\.code) == ["edition"])
        let cleared = MetadataSelection(kind: .movie, title: "Film", year: 2020, edition: "  ")
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: cleared, policy: preset.policy) == "Film (2020).mkv")
        let titleOnly = NamingPolicy(movieTemplate: .init(source: "{title}"), preset: preset)
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: unusable, policy: titleOnly) == "Film.mkv")
    }

    @Test(arguments: [0, 1, 2024])
    func `Episode zero is invalid even for specials and title-free filenames`(season: Int) {
        let metadata = MetadataSelection(kind: .episode, title: "Show", season: season,
            episodes: [.init(number: 0, title: "Pilot")])
        let file = fixtures.file("show.mkv")
        let plan = fixtures.plan(files: [file], selections: [file.id: metadata],
            policy: NamingPolicy(episodeTemplate: .episodeWithoutTitle))
        #expect(!plan.canApply)
        #expect(plan.issues.map(\.code) == ["episodes"])
    }

    @Test(arguments: [[2, 2], [3, 2], [-1], [0], [0, 1]])
    func `Invalid episode numbering blocks a plausible filename`(numbers: [Int]) {
        let metadata = MetadataSelection(kind: .episode, title: "Series", season: 1,
                                         episodes: numbers.map { .init(number: $0, title: "Episode") })
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: metadata)
        }
    }
}
