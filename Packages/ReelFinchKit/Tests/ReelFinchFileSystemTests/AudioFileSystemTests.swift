import Darwin
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Testing

private let audioFixtureExtensions = ["MP3", "flac", "m4a", "aac", "alac", "aiff", "aif", "wav", "ogg", "opus"]

@Suite("Read-only audio inventory")
struct AudioScannerTests {
    @Test("Persisted snapshot identities retain pre-audio video and sidecar compatibility",
          arguments: [FileKind.video, .sidecar, .audio])
    func persistedSnapshotCompatibility(kind: FileKind) throws {
        let persisted = Data("""
        {
          "id": "F361C62D-C353-4FDE-BB2F-14D5F08D5F15",
          "rootID": "B9B7B9EE-B2DA-4F86-9282-29658277141B",
          "relativeComponents": ["Library", "Original.MP4"],
          "identity": {
            "volumeUUID": "fixture-volume", "device": 42, "inode": 1001,
            "birthSeconds": 1700000000, "birthNanoseconds": 123456789,
            "modificationSeconds": 1700000001, "modificationNanoseconds": 987654321,
            "size": 321, "linkCount": 1
          },
          "parentIdentity": {
            "volumeUUID": "fixture-volume", "device": 42, "inode": 1000,
            "birthSeconds": 1600000000, "birthNanoseconds": 456789123,
            "modificationSeconds": 1700000002, "modificationNanoseconds": 654321987,
            "size": 96, "linkCount": 2
          },
          "kind": "\(kind.rawValue)"
        }
        """.utf8)
        let snapshot = try JSONDecoder().decode(FileSnapshot.self, from: persisted)
        #expect(snapshot.kind == kind)
        #expect(snapshot.relativeComponents == ["Library", "Original.MP4"])
        #expect(snapshot.identity.inode == 1001)
        #expect(snapshot.identity.modificationNanoseconds == 987654321)
        #expect(snapshot.parentIdentity.inode == 1000)
        #expect(snapshot.parentIdentity.birthNanoseconds == 456789123)
        let roundTrip = try JSONDecoder().decode(FileSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(roundTrip == snapshot)
    }

    @Test("A mixed inventory distinguishes audio, video, and subtitles without including artwork or playlists")
    func mixedMediaKinds() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        for pathExtension in audioFixtureExtensions {
            try fixture.write("Track.\(pathExtension)", contents: "audio fixture \(pathExtension)")
        }
        try fixture.write("Film.m4v", contents: "video fixture")
        try fixture.write("Film.en.srt", contents: "subtitle fixture")
        for leaf in ["cover.jpg", "Album.cue", "Album.m3u", "Album.m3u8", "Track.lrc", "Track.lyrics"] {
            try fixture.write(leaf, contents: "excluded companion \(leaf)")
        }
        let before = try fixture.names()
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        try #require(result.isComplete)
        let kinds = Dictionary(uniqueKeysWithValues: result.files.map { ($0.leafName, $0.kind) })
        #expect(kinds.count == audioFixtureExtensions.count + 2)
        for pathExtension in audioFixtureExtensions {
            #expect(kinds["Track.\(pathExtension)"] == .audio)
        }
        #expect(kinds["Track.m4a"] == .audio)
        #expect(kinds["Film.m4v"] == .video)
        #expect(kinds["Film.en.srt"] == .sidecar)
        #expect(result.skippedCount >= 6)
        #expect(try fixture.names() == before)
        #expect(try fixture.contents("Track.MP3") == "audio fixture MP3")
        #expect(try fixture.contents("Album.cue") == "excluded companion Album.cue")
    }

    @Test("Audio eligibility excludes links, hidden items, and package members")
    func unsafeAudioEntriesAreExcluded() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let visible = try fixture.write("Visible.ogg", contents: "eligible audio")
        let hardLinked = try fixture.write("Shared.flac", contents: "shared audio bytes")
        try FileManager.default.linkItem(at: hardLinked, to: fixture.root.appendingPathComponent("Shared copy.flac"))
        try FileManager.default.createSymbolicLink(at: fixture.root.appendingPathComponent("Audio link.ogg"), withDestinationURL: visible)
        try fixture.write(".hidden.mp3", contents: "hidden audio bytes")
        let finderHidden = try fixture.write("Finder hidden.aac", contents: "Finder-hidden audio bytes")
        try #require(chflags(finderHidden.path, UInt32(UF_HIDDEN)) == 0)
        try fixture.write("Bundle.app/Contents/Package audio.m4a", contents: "package audio bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let result = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        #expect(result.isComplete)
        #expect(result.files.map(\.leafName) == ["Visible.ogg"])
        #expect(result.files.first?.kind == .audio)
        #expect(result.skippedCount >= 6)
        #expect(try fixture.contents("Shared.flac") == "shared audio bytes")
        #expect(try fixture.contents("Shared copy.flac") == "shared audio bytes")
        #expect(try fixture.contents("Bundle.app/Contents/Package audio.m4a") == "package audio bytes")
    }
}

@Suite("APFS audio rename and Undo", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct AudioRenameTests {
    @Test("Explicit mixed-file selection leaves every unselected companion unchanged", arguments: [false, true])
    func mixedSelectionIsExact(includeVideo: Bool) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let originalContents = [
            "Selected.MP3": "selected audio bytes",
            "Unselected.flac": "unselected audio bytes",
            "Film.m4v": "video bytes",
            "Film.en.srt": "unselected subtitle bytes",
            "cover.jpg": "album artwork bytes",
            "Album.cue": "shared cue bytes",
            "Album.m3u": "shared playlist bytes",
            "Selected.lrc": "unselected lyrics bytes"
        ]
        for (leaf, contents) in originalContents { try fixture.write(leaf, contents: contents) }
        var selected = ["Selected.MP3": "Artist - Selected.MP3"]
        if includeVideo { selected["Film.m4v"] = "New Film.m4v" }
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: selected)
        #expect(plan.entries.count == (includeVideo ? 2 : 1))
        let applied = try await engine.execute(root: fixture.root, plan: plan)
        try #require(applied.isComplete)
        #expect(applied.entries.count == selected.count)
        for (leaf, contents) in originalContents {
            #expect(try fixture.contents(selected[leaf] ?? leaf) == contents)
            if selected[leaf] != nil { #expect(!fixture.exists(leaf)) }
        }
        #expect(try fixture.names().count == originalContents.count)
        let inverse = try await engine.undoPlan(root: fixture.root, operationID: applied.operationID)
        #expect(try await engine.execute(root: fixture.root, plan: inverse).isComplete)
        #expect(try fixture.names() == originalContents.keys.sorted())
        for (leaf, contents) in originalContents { #expect(try fixture.contents(leaf) == contents) }
    }

    @Test("Audio Apply and Undo preserve every byte and original extension spelling", arguments: audioFixtureExtensions)
    func renameAndUndoAudio(pathExtension: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let source = "01 - Untagged.\(pathExtension)"
        let destination = "Artist - Album - 01 - Track.\(pathExtension)"
        var payload = Data([0x49, 0x44, 0x33, 0x00, 0xFF, 0xFE, 0x80])
        payload.append(Data("synthetic tag-like and audio bytes: \(pathExtension)".utf8))
        try payload.write(to: fixture.root.appendingPathComponent(source))
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: [source: destination])
        #expect(plan.entries.first?.source.kind == .audio)
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)
        let applied = try await engine.execute(root: fixture.root, plan: plan)
        try #require(applied.isComplete)
        #expect(try fixture.names() == [destination])
        #expect(try Data(contentsOf: fixture.root.appendingPathComponent(destination)) == payload)
        let history = try #require(try await engine.history().first { $0.id == applied.operationID })
        #expect(history.entries.first?.source.kind == .audio)
        #expect(history.outcomes.first?.outcome == .completed)
        #expect(history.outcomes.first?.lastRecordedLeaf == destination)

        let inverse = try await engine.undoPlan(root: fixture.root, operationID: applied.operationID)
        #expect(inverse.entries.first?.source.kind == .audio)
        #expect(inverse.entries.first?.destinationLeaf == source)
        let undone = try await engine.execute(root: fixture.root, plan: inverse)
        #expect(undone.isComplete)
        #expect(try fixture.names() == [source])
        #expect(try Data(contentsOf: fixture.root.appendingPathComponent(source)) == payload)
    }
}
