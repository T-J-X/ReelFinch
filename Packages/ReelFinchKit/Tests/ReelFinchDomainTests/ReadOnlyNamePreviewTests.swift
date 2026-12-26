import Foundation
import Testing
import ReelFinchDomain

@Suite("Read-only filename comparisons")
struct ReadOnlyNamePreviewTests {
    let fixtures = DomainFixtures()
    let titleless = NamingPolicy(episodeTemplate: .episodeWithoutTitle)

    @Test
    func `Filename hints compare ten episodes without confirming metadata`() {
        let files = (1...10).map { number in
            let suffix = number == 6 ? ".mp4" : " .mp4"
            return fixtures.file(String(format: "Silo S03E%02d", number) + suffix, inode: UInt64(100 + number))
        }
        let selected = Set(files.map(\.id))
        let rows = ReadOnlyNamePreview.make(files: files, selections: [:], selectedIDs: selected, policy: titleless)
        #expect(rows.map(\.proposedName) == (1...10).map { String(format: "Silo - S03E%02d.mp4", $0) })
        #expect(rows.allSatisfy { $0.usesFilenameHints && $0.issues.isEmpty })
        #expect(rows.allSatisfy { $0.destinationRootID == fixtures.rootID && $0.destinationRelativePath == $0.proposedName })
        let actualReview = fixtures.plan(files: files, selections: [:], selectedIDs: selected, policy: titleless)
        #expect(!actualReview.canApply)
        #expect(actualReview.entries.isEmpty)
        #expect(actualReview.issues.count == 10)
    }

    @Test(arguments: NamingPreset.allCases)
    func `Presets retain missing year and episode title blockers`(preset: NamingPreset) throws {
        let file = fixtures.file("Silo S03E01 .mp4")
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [:], selectedIDs: [file.id],
                                                       policy: preset.policy).first)
        #expect(row.proposedName == nil)
        #expect(row.destinationRootID == nil && row.destinationRelativePath == nil)
        #expect(row.usesFilenameHints)
        #expect(row.issues.contains { $0.contains(preset == .standard ? "episode title" : "year") })
    }

    @Test
    func `Unconfirmed selections stay blocked and never fall back to hints`() throws {
        let file = fixtures.file("Film.2020.mkv")
        let suggestion = MetadataSelection(kind: .movie, title: "Other Film", year: 2024, confirmed: false)
        let selections = [file.id: suggestion]
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: selections,
                                                       selectedIDs: [file.id], policy: NamingPolicy()).first)
        #expect(row.proposedName == nil)
        #expect(!row.usesFilenameHints)
        #expect(row.issues.contains { $0.contains("Confirm") })
        #expect(selections[file.id] == suggestion)
        #expect(selections[file.id]?.confirmed == false)
        #expect(!fixtures.plan(files: [file], selections: selections).canApply)
    }

    @Test
    func `Cleared selected facts are never refilled from a filename`() throws {
        let file = fixtures.file("Film.2020.mkv")
        let selected = MetadataSelection(kind: .movie, title: "Reviewed Film", year: nil)
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [file.id: selected],
                                                       selectedIDs: [file.id], policy: NamingPolicy()).first)
        #expect(row.proposedName == nil)
        #expect(!row.usesFilenameHints)
        #expect(row.issues.contains { $0.contains("year") })
    }

    @Test
    func `A subset includes only its associated video companions`() {
        let video = fixtures.file("Show.S01E02.mkv")
        let subtitle = fixtures.file("Show.S01E02.en.forced.SRT", kind: .sidecar, inode: 101)
        let other = fixtures.file("Show.S01E03.mkv", inode: 102)
        let otherSubtitle = fixtures.file("Show.S01E03.en.srt", kind: .sidecar, inode: 103)
        let rows = ReadOnlyNamePreview.make(files: [video, subtitle, other, otherSubtitle], selections: [:],
                                            selectedIDs: [video.id], policy: titleless)
        #expect(Set(rows.map(\.id)) == [video.id, subtitle.id])
        #expect(rows.first { $0.id == video.id }?.proposedName == "Show - S01E02.mkv")
        #expect(rows.first { $0.id == subtitle.id }?.proposedName == "Show - S01E02.en.forced.SRT")
        #expect(rows.allSatisfy { $0.usesFilenameHints && $0.issues.isEmpty })
    }

    @Test
    func `A blocked primary keeps its companion visible and blocked`() throws {
        let video = fixtures.file("Show.S01E02.mkv")
        let subtitle = fixtures.file("Show.S01E02.en.srt", kind: .sidecar, inode: 101)
        let rows = ReadOnlyNamePreview.make(files: [video, subtitle], selections: [:], selectedIDs: [video.id],
                                            policy: NamingPolicy())
        #expect(Set(rows.map(\.id)) == [video.id, subtitle.id])
        let primary = try #require(rows.first { $0.id == video.id })
        let companion = try #require(rows.first { $0.id == subtitle.id })
        #expect(primary.proposedName == nil && companion.proposedName == nil)
        #expect(!primary.issues.isEmpty)
        #expect(companion.issues == primary.issues)
        #expect(companion.usesFilenameHints)
    }

    @Test
    func `Excluded encodes still prevent ambiguous subtitle association`() {
        let selected = fixtures.file("Film.2020.mkv")
        let excluded = fixtures.file("Film.2020.mp4", inode: 101)
        let subtitle = fixtures.file("Film.2020.en.srt", kind: .sidecar, inode: 102)
        let rows = ReadOnlyNamePreview.make(files: [selected, excluded, subtitle], selections: [:],
                                            selectedIDs: [selected.id], policy: NamingPolicy())
        #expect(rows.map(\.id) == [selected.id])
    }

    @Test
    func `The full inventory exposes an occupied destination and blocks companions`() throws {
        let file = fixtures.file("Film.2020.mkv")
        let subtitle = fixtures.file("Film.2020.en.srt", kind: .sidecar, inode: 101)
        let occupant = fixtures.file("Film (2020).mkv", inode: 102)
        let rows = ReadOnlyNamePreview.make(files: [file, subtitle, occupant], selections: [:],
                                            selectedIDs: [file.id], policy: NamingPolicy())
        let primary = try #require(rows.first { $0.id == file.id })
        let companion = try #require(rows.first { $0.id == subtitle.id })
        #expect(rows.count == 2)
        #expect(primary.proposedName == "Film (2020).mkv")
        #expect(primary.issues.contains { $0.contains("occupies") })
        #expect(companion.issues == primary.issues)
    }

    @Test
    func `Equivalent proposed destinations remain visible with collision issues`() {
        let first = fixtures.file("Film.2020.mkv")
        let second = fixtures.file("film (2020).mkv", inode: 101)
        let rows = ReadOnlyNamePreview.make(files: [first, second], selections: [:],
                                            selectedIDs: [first.id, second.id], policy: NamingPolicy())
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.proposedName != nil && $0.issues.contains { $0.contains("equivalent destination") } })
    }

    @Test
    func `Mixed media retains each parsed kind and leaves unknown videos blocked`() {
        let movie = fixtures.file("Film.2020.mkv")
        let episode = fixtures.file("Show.S01E02.mkv", inode: 101)
        let music = fixtures.file("07 - Artist - Track.FLAC", kind: .audio, inode: 102)
        let unknown = fixtures.file("Unidentified.mkv", inode: 103)
        let files = [movie, episode, music, unknown]
        let rows = ReadOnlyNamePreview.make(files: files, selections: [:], selectedIDs: Set(files.map(\.id)),
                                            policy: titleless)
        #expect(rows.count == 4)
        #expect(rows.first { $0.id == movie.id }?.proposedName == "Film (2020).mkv")
        #expect(rows.first { $0.id == episode.id }?.proposedName == "Show - S01E02.mkv")
        #expect(rows.first { $0.id == music.id }?.proposedName == "Artist - Track.FLAC")
        #expect(rows.first { $0.id == unknown.id }?.proposedName == nil)
        #expect(rows.first { $0.id == unknown.id }?.issues.isEmpty == false)
    }

    @Test
    func `Explicit destinations appear as complete paths for primary and companion`() throws {
        let video = fixtures.file("Show.S01E02.mkv", folder: ["Incoming"])
        let subtitle = fixtures.file("Show.S01E02.en.SRT", folder: ["Incoming"], kind: .sidecar, inode: 101)
        let targetRoot = RenameRoot(id: UUID(), identity: fixtures.identity(inode: 20))
        let target = RenameDestination(rootID: targetRoot.id, parentComponents: ["Series", "Show", "Season 01"],
                                       parentIdentity: fixtures.identity(inode: 30))
        let rows = ReadOnlyNamePreview.make(files: [video, subtitle], selections: [:], selectedIDs: [video.id],
            policy: titleless, rootIdentity: fixtures.identity(inode: 2), destinations: [video.id: target],
            additionalRoots: [targetRoot])
        let primary = try #require(rows.first { $0.id == video.id })
        let companion = try #require(rows.first { $0.id == subtitle.id })
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.destinationRootID == targetRoot.id && $0.usesFilenameHints && $0.issues.isEmpty })
        #expect(primary.file.relativePath == "Incoming/Show.S01E02.mkv")
        #expect(primary.destinationRelativePath == "Series/Show/Season 01/Show - S01E02.mkv")
        #expect(companion.destinationRelativePath == "Series/Show/Season 01/Show - S01E02.en.SRT")
        let actualReview = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [video, subtitle], selections: [:], selectedIDs: [video.id],
            policy: titleless, destinations: [video.id: target], additionalRoots: [targetRoot])
        #expect(!actualReview.canApply)
        #expect(actualReview.entries.isEmpty)
    }

    @Test
    func `Every supplied destination occupant remains a visible comparison blocker`() throws {
        let video = fixtures.file("Film.2020.mkv")
        let subtitle = fixtures.file("Film.2020.en.srt", kind: .sidecar, inode: 101)
        let targetRoot = RenameRoot(id: UUID(), identity: fixtures.identity(inode: 20))
        let target = RenameDestination(rootID: targetRoot.id, parentComponents: ["Movies"],
                                       parentIdentity: fixtures.identity(inode: 30))
        let occupant = DestinationOccupant(destination: target, leafName: "Film (2020).mkv")
        let rows = ReadOnlyNamePreview.make(files: [video, subtitle], selections: [:], selectedIDs: [video.id],
            policy: NamingPolicy(), rootIdentity: fixtures.identity(inode: 2), destinations: [video.id: target],
            additionalRoots: [targetRoot], destinationOccupants: [occupant])
        let primary = try #require(rows.first { $0.id == video.id })
        let companion = try #require(rows.first { $0.id == subtitle.id })
        #expect(primary.destinationRelativePath == "Movies/Film (2020).mkv")
        #expect(primary.issues.contains { $0.contains("occupies") })
        #expect(companion.issues == primary.issues)
        #expect(rows.count == 2)
    }

    @Test(arguments: [false, true])
    func `Explicit targets cannot borrow an unfrozen root identity`(usesSourceRoot: Bool) throws {
        let file = fixtures.file("Film.2020.mkv")
        let target = RenameDestination(rootID: usesSourceRoot ? fixtures.rootID : UUID(), parentComponents: ["Movies"],
                                       parentIdentity: fixtures.identity(inode: 30))
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [:], selectedIDs: [file.id],
            policy: NamingPolicy(), destinations: [file.id: target]).first)
        #expect(row.proposedName == "Film (2020).mkv")
        #expect(row.destinationRelativePath == "Movies/Film (2020).mkv")
        #expect(row.issues.contains { $0.contains("frozen access grant") })
    }

    @Test
    func `Distinct source folders expose collisions when their chosen destinations converge`() {
        let first = fixtures.file("Film.2020.mkv", folder: ["One"])
        let second = fixtures.file("Film.2020.mkv", folder: ["Two"], inode: 101)
        let targetRoot = RenameRoot(id: UUID(), identity: fixtures.identity(inode: 20))
        let target = RenameDestination(rootID: targetRoot.id, parentComponents: ["Movies"],
                                       parentIdentity: fixtures.identity(inode: 30))
        let rows = ReadOnlyNamePreview.make(files: [first, second], selections: [:], selectedIDs: [first.id, second.id],
            policy: NamingPolicy(), rootIdentity: fixtures.identity(inode: 2),
            destinations: [first.id: target, second.id: target], additionalRoots: [targetRoot])
        #expect(rows.count == 2)
        #expect(rows.allSatisfy {
            $0.destinationRelativePath == "Movies/Film (2020).mkv" && $0.issues.contains { $0.contains("equivalent destination") }
        })
    }

    @Test(arguments: [false, true])
    func `Change status distinguishes transfers from overlapping grants`(samePhysicalParent: Bool) throws {
        let file = fixtures.file("Film (2020).mkv")
        let targetRoot = RenameRoot(id: UUID(), identity: samePhysicalParent ? file.parentIdentity : fixtures.identity(inode: 20))
        let target = RenameDestination(rootID: targetRoot.id, parentComponents: [], parentIdentity: targetRoot.identity)
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [:], selectedIDs: [file.id],
            policy: NamingPolicy(), rootIdentity: fixtures.identity(inode: 2), destinations: [file.id: target],
            additionalRoots: [targetRoot]).first)
        #expect(row.proposedName == file.leafName)
        #expect(row.issues.isEmpty)
        #expect(row.isUnchanged == samePhysicalParent)
    }

    @Test
    func `Motorsport filename hints render session titles directly in read-only preview`() throws {
        let file = fixtures.file("F1.2024.Round01.Bahrain.Practice.1.1080p.SkyF1.mkv")
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [:], selectedIDs: [file.id],
            policy: NamingPolicy()).first)
        #expect(row.proposedName == "Formula 1 - S2024E01 - Bahrain Grand Prix - Free Practice 1.mkv")
        #expect(row.usesFilenameHints)
        #expect(row.issues.isEmpty)
        #expect(!fixtures.plan(files: [file], selections: [:]).canApply)
    }

    @Test(arguments: ["Show.S01E02.Remastered.mkv", "Show.S01E02.{edition-Preview}.mkv",
                      "F1.2024.Round02.Bahrain.GP.mkv"])
    func `An edition or an event without a session cannot bypass a required episode title`(leaf: String) throws {
        let file = fixtures.file(leaf)
        let row = try #require(ReadOnlyNamePreview.make(files: [file], selections: [:],
            selectedIDs: [file.id], policy: NamingPolicy()).first)
        #expect(row.usesFilenameHints && row.proposedName == nil)
        #expect(row.issues.contains { $0.contains("episode title") })
        let numbersOnly = try #require(ReadOnlyNamePreview.make(files: [file], selections: [:],
            selectedIDs: [file.id], policy: titleless).first)
        #expect(numbersOnly.issues.isEmpty && numbersOnly.proposedName != nil)
    }

    @Test
    func `Missing motorsport numbering blocks even a title-free preview while a movie remains a movie`() throws {
        let race = fixtures.file("NASCAR.2024.Daytona.500.Race.mkv")
        let movie = fixtures.file("F1 (2025).mkv", inode: 101)
        let rows = ReadOnlyNamePreview.make(files: [movie, race], selections: [:],
            selectedIDs: [movie.id, race.id], policy: titleless)
        let unresolved = try #require(rows.first { $0.id == race.id })
        #expect(unresolved.proposedName == nil && !unresolved.issues.isEmpty)
        #expect(rows.first { $0.id == movie.id }?.proposedName == "F1 (2025).mkv")
    }
}
