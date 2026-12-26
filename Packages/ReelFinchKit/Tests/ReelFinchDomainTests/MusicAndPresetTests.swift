import Foundation
import Testing
import ReelFinchDomain

@Suite("Music naming and media-server presets")
struct MusicAndPresetTests {
    let fixtures = DomainFixtures()

    @Test(arguments: NamingPreset.allCases)
    func `Every preset has exact movie episode and music examples`(preset: NamingPreset) throws {
        let movie = MetadataSelection(kind: .movie, title: "Example Film", year: 2020)
        #expect(try NamingEngine.destinationLeaf(for: fixtures.file("movie.mkv"), metadata: movie, policy: preset.policy) ==
                "Example Film (2020).mkv")

        let episode = MetadataSelection(kind: .episode, title: "Example Series", year: 2022, season: 1,
                                        episodes: [.init(number: 2, title: "Second Steps")])
        let series = preset == .standard ? "Example Series" : "Example Series (2022)"
        #expect(try NamingEngine.destinationLeaf(for: fixtures.file("episode.mkv"), metadata: episode, policy: preset.policy) ==
                "\(series) - S01E02 - Second Steps.mkv")

        let music = MetadataSelection(kind: .music, title: "Blue Hour", music: .init(
            artist: "Example Artist", trackNumber: 3, discNumber: 1, discCount: 1))
        let track = preset == .standard ? "Example Artist - Blue Hour.flac" : "03 - Blue Hour.flac"
        #expect(try NamingEngine.destinationLeaf(for: fixtures.file("track.flac", kind: .audio), metadata: music,
                                                policy: preset.policy) == track)
    }

    @Test(arguments: NamingPreset.allCases)
    func `Recognized movie editions and split parts survive reimport`(preset: NamingPreset) throws {
        let metadata = MetadataSelection(kind: .movie, title: "Example Film", year: 2020, edition: "Director's Cut", part: 2)
        let file = fixtures.file("source.MkV")
        let leaf = try NamingEngine.destinationLeaf(for: file, metadata: metadata, policy: preset.policy)
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.title == metadata.title)
        #expect(parsed.kind == .movie)
        #expect(parsed.year == metadata.year)
        #expect(parsed.edition == metadata.edition)
        #expect(parsed.part == metadata.part)

        let reviewed = MetadataSelection(kind: .movie, title: parsed.title, year: parsed.year,
                                          edition: parsed.edition, part: parsed.part)
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: reviewed, policy: preset.policy) == leaf)
    }

    @Test(arguments: ["mp3", "flac", "m4a", "aac", "alac", "aiff", "aif", "wav", "ogg", "opus"])
    func audioFilenameHintsRemainUnconfirmedEvidence(pathExtension: String) {
        let parsed = FilenameParser.parse("07 - Artist - Track.\(pathExtension.uppercased())")
        #expect(parsed.kind == .music)
        #expect(parsed.title == "Track")
        #expect(parsed.music?.artist == "Artist")
        #expect(parsed.music?.trackNumber == 7)
        #expect(parsed.music?.album == nil)
        #expect(parsed.music?.discNumber == nil)
        #expect(parsed.season == nil && parsed.episodes.isEmpty)
        #expect(!parsed.warnings.isEmpty)
    }

    @Test
    func audioParserDoesNotInventDiscOrTelevisionMappings() {
        let numbered = FilenameParser.parse("201 - Track.flac")
        #expect(numbered.kind == .music)
        #expect(numbered.music?.trackNumber == 201)
        #expect(numbered.music?.discNumber == nil)
        #expect(numbered.music?.discCount == nil)
        let seasonLike = FilenameParser.parse("Artist - S01E02.M4A")
        #expect(seasonLike.kind == .music)
        #expect(seasonLike.season == nil && seasonLike.episodes.isEmpty)
        #expect(FilenameParser.parse("00 - Track.mp3").music?.trackNumber == nil)
        #expect(FilenameParser.parse("Artist - Track.flac").music?.trackNumber == nil)
    }

    @Test
    func selectedAudioIsAnIndependentPrimaryWithoutAlbumAttachments() throws {
        let audio = fixtures.file("Track.flac", folder: ["Album"], kind: .audio, inode: 100)
        let secondAudio = fixtures.file("Other.mp3", folder: ["Album"], kind: .audio, inode: 101)
        let attachmentNames = ["Track.nfo", "Track.en.srt", "Track.lrc", "Track.jpg", "cover.jpg", "Album.cue"]
        let attachments = attachmentNames.enumerated().map { offset, leaf in
            fixtures.file(leaf, folder: ["Album"], kind: .sidecar, inode: UInt64(102 + offset))
        }
        let files = [audio, secondAudio] + attachments
        #expect(SidecarAssociator.groups(in: files).isEmpty)
        let metadata = MetadataSelection(kind: .music, title: "New Track", music: .init(artist: "Artist"))
        let plan = fixtures.plan(files: files, selections: [audio.id: metadata], selectedIDs: [audio.id])
        #expect(plan.canApply)
        let entry = try #require(plan.entries.first)
        #expect(plan.entries.count == 1)
        #expect(entry.source.id == audio.id)
        #expect(entry.groupID == audio.id)
        #expect(entry.destinationLeaf == "Artist - New Track.flac")
        #expect(entry.source.parentComponents == ["Album"])
    }

    @Test
    func matchingAudioStemDoesNotStealAVideoSubtitle() throws {
        let audio = fixtures.file("Shared.flac", kind: .audio, inode: 100)
        let video = fixtures.file("Shared.mkv", inode: 101)
        let subtitle = fixtures.file("Shared.en.srt", kind: .sidecar, inode: 102)
        let groups = SidecarAssociator.groups(in: [audio, video, subtitle])
        let videoGroup = try #require(groups.first)
        #expect(groups.count == 1)
        #expect(videoGroup.primaryID == video.id)
        #expect(videoGroup.sidecars.map(\.fileID) == [subtitle.id])
    }

    @Test
    func musicTokensUseExplicitFactsAndPreserveOriginalExtensionBytes() throws {
        let file = fixtures.file("source.FLaC", kind: .audio)
        let metadata = MetadataSelection(kind: .music, title: "Jo\u{301}ga", music: .init(
            artist: "Bjo\u{308}rk", album: "Homogenic", albumArtist: "Björk", trackNumber: 2, discNumber: 1))
        let policy = NamingPolicy(musicTemplate: .init(source: "{albumArtist} - {album} - D{disc:02}T{track:02} - {artist} - {title}"))
        let leaf = try NamingEngine.destinationLeaf(for: file, metadata: metadata, policy: policy)
        #expect(leaf == "Björk - Homogenic - D01T02 - Björk - Jóga.FLaC")
        #expect(Array(leaf.utf8) == Array(leaf.precomposedStringWithCanonicalMapping.utf8))
        #expect(Array((leaf as NSString).pathExtension.utf8) == Array(file.pathExtension.utf8))
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: metadata) == "Björk - Jóga.FLaC")
    }

    @Test(arguments: ["{artist}/{album}/{title}", "../{title}", "{title}.{ext}", "{track:04}", "{artist:02}", "{discPrefix:02}"])
    func musicTemplateLanguageCannotCreatePathsOrInventFormatting(source: String) {
        #expect(throws: (any Error).self) { try NamingEngine.validate(.init(source: source)) }
    }

    @Test
    func missingMusicFactsBlockOnlyTemplatesThatRequireThem() throws {
        let file = fixtures.file("source.m4a", kind: .audio)
        let absentArtist = MetadataSelection(kind: .music, title: "Track", music: .init(trackNumber: 7))
        #expect(throws: (any Error).self) { try NamingEngine.destinationLeaf(for: file, metadata: absentArtist) }
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: absentArtist, policy: NamingPreset.plex.policy) == "07 - Track.m4a")
        let absentTrack = MetadataSelection(kind: .music, title: "Track", music: .init(artist: "Artist"))
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: file, metadata: absentTrack, policy: NamingPreset.plex.policy)
        }
        let requiresAlbumArtist = NamingPolicy(musicTemplate: .init(source: "{albumArtist} - {title}"))
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: file, metadata: absentTrack, policy: requiresAlbumArtist)
        }
        let suggestion = MetadataSelection(kind: .music, title: "Track", confirmed: false, music: .init(artist: "Artist"))
        #expect(throws: (any Error).self) { try NamingEngine.destinationLeaf(for: file, metadata: suggestion) }
    }

    @Test(arguments: [
        MusicMetadata(artist: "Artist", trackNumber: 0),
        MusicMetadata(artist: "Artist", trackNumber: -1),
        MusicMetadata(artist: "Artist", trackNumber: 1, discNumber: 0),
        MusicMetadata(artist: "Artist", trackNumber: 1, discNumber: 3, discCount: 2)
    ])
    func impossibleMusicNumberingCannotProduceAReviewedName(music: MusicMetadata) {
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mp3", kind: .audio),
                metadata: .init(kind: .music, title: "Track", music: music))
        }
    }

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func serverMusicPresetsDistinguishSingleAndMultipleDiscs(preset: NamingPreset) throws {
        let file = fixtures.file("source.MP3", kind: .audio)
        for (disc, count, expected) in [(1, 1, "03 - Track.MP3"), (1, 2, "103 - Track.MP3"), (2, 2, "203 - Track.MP3")] {
            let metadata = MetadataSelection(kind: .music, title: "Track", music: .init(trackNumber: 3, discNumber: disc, discCount: count))
            #expect(try NamingEngine.destinationLeaf(for: file, metadata: metadata, policy: preset.policy) == expected)
        }
        let unspecifiedCount = MetadataSelection(kind: .music, title: "Track", music: .init(trackNumber: 3, discNumber: 2))
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: unspecifiedCount, policy: preset.policy) == "203 - Track.MP3")
        let missingDisc = MetadataSelection(kind: .music, title: "Track", music: .init(trackNumber: 3, discCount: 2))
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: file, metadata: missingDisc, policy: preset.policy)
        }
    }

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func serverMovieAndEpisodeNamesUseTheirDocumentedFilenameForms(preset: NamingPreset) throws {
        let file = fixtures.file("source.MkV")
        let movie = MetadataSelection(kind: .movie, title: "A? Film: Cut/One", year: 2020, edition: "Director's Cut", part: 2)
        let edition = preset == .plex ? " {edition-Director's Cut}" : " - Director's Cut"
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: movie, policy: preset.policy) ==
                "A- Film - Cut - One (2020)\(edition) - pt2.MkV")
        let episode = MetadataSelection(kind: .episode, title: "A? Show", year: 2024, season: 1,
                                        episodes: [.init(number: 2, title: "Pilot: Part/One")])
        #expect(try NamingEngine.destinationLeaf(for: file, metadata: episode, policy: preset.policy) ==
                "A- Show (2024) - S01E02 - Pilot - Part - One.MkV")
        let noYear = MetadataSelection(kind: .episode, title: "Show", season: 1, episodes: [.init(number: 2, title: "Pilot")])
        #expect(throws: (any Error).self) { try NamingEngine.destinationLeaf(for: file, metadata: noYear, policy: preset.policy) }
    }

    @Test(arguments: [String(repeating: "x", count: 33), "Cut{Extra}"])
    func invalidPlexEditionIdentifiersRequireAnEdit(edition: String) {
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"),
                metadata: .init(kind: .movie, title: "Film", year: 2020, edition: edition), policy: NamingPreset.plex.policy)
        }
    }

    @Test(arguments: [NamingPreset.plex, .jellyfin])
    func onlyConsecutiveServerEpisodesBecomeARange(preset: NamingPreset) throws {
        let contiguous = MetadataSelection(kind: .episode, title: "Show", year: 2024, season: 1,
            episodes: [.init(number: 1, title: "First"), .init(number: 2, title: "Second"), .init(number: 3, title: "Third")])
        #expect(try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: contiguous, policy: preset.policy) ==
                "Show (2024) - S01E01-E03 - First + Second + Third.mkv")
        let separated = MetadataSelection(kind: .episode, title: "Show", year: 2024, season: 1,
            episodes: [.init(number: 1, title: "First"), .init(number: 3, title: "Third")])
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: separated, policy: preset.policy)
        }
        let standardLeaf = try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: separated)
        #expect(standardLeaf == "Show - S01E01E03 - First + Third.mkv")
        #expect(FilenameParser.parse(standardLeaf).episodes == [1, 3])
        let standardContiguous = try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"), metadata: contiguous)
        #expect(FilenameParser.parse(standardContiguous).episodes == [1, 2, 3])
    }

    @Test(arguments: ["A/B:C\u{0}\nTrack", "../Hidden", "Track<>\"|?*", "Cafe\u{301} 🎵"])
    func providerMusicTextCannotEscapeAParentOrLeaveServerForbiddenCharacters(title: String) throws {
        let metadata = MetadataSelection(kind: .music, title: title, music: .init(trackNumber: 1))
        let leaf = try NamingEngine.destinationLeaf(for: fixtures.file("source.OpUs", kind: .audio), metadata: metadata,
                                                    policy: NamingPreset.jellyfin.policy)
        #expect(!leaf.contains("/") && !leaf.contains(":"))
        #expect(!leaf.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
        #expect(!leaf.contains { "<>\"|?*".contains($0) })
        #expect(leaf.hasSuffix(".OpUs"))
    }

    @Test
    func audioExtensionBytesCountTowardTheComponentLimit() {
        let metadata = MetadataSelection(kind: .music, title: String(repeating: "界", count: 8), music: .init(artist: "A"))
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.FLAC", kind: .audio), metadata: metadata,
                                             policy: NamingPolicy(maximumNameBytes: 32))
        }
    }

    @Test
    func catalogKindCannotSilentlyConvertBetweenAudioAndVideo() {
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.flac", kind: .audio),
                                             metadata: .init(kind: .movie, title: "Film", year: 2020))
        }
        #expect(throws: (any Error).self) {
            try NamingEngine.destinationLeaf(for: fixtures.file("source.mkv"),
                metadata: .init(kind: .music, title: "Track", music: .init(artist: "Artist")))
        }
    }
}
