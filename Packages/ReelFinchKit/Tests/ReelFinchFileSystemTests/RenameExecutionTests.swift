import Darwin
import Foundation
import ReelFinchDomain
import ReelFinchFileSystem
import Synchronization
import Testing

@Suite("APFS rename execution", .enabled(if: fixtureVolumeIsAPFS, "Requires a local APFS temporary volume"))
struct RenameExecutionTests {
    @Test("A reviewed rename preserves bytes and supports a validated Undo")
    func renameAndUndo() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.MKV", contents: "synthetic original bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.MKV": "Movie (2024).MKV"])
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)

        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(report.isComplete)
        #expect(report.entries.allSatisfy { $0.outcome == .completed })
        #expect(try fixture.names() == ["Movie (2024).MKV"])
        #expect(try fixture.contents("Movie (2024).MKV") == "synthetic original bytes")

        let inverse = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
        let undo = try await engine.execute(root: fixture.root, plan: inverse)
        #expect(undo.isComplete)
        #expect(try fixture.names() == ["Original.MKV"])
        #expect(try fixture.contents("Original.MKV") == "synthetic original bytes")
    }

    @Test("Swaps and cycles preserve identities through Apply and Undo", arguments: [2, 3])
    func cycles(length: Int) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        var names: [String: String] = [:]
        for index in 0..<length {
            try fixture.write("Movie-\(index).mkv", contents: "identity-\(index)")
            names["Movie-\(index).mkv"] = "Movie-\((index + 1) % length).mkv"
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: names)
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(report.isComplete)
        for index in 0..<length {
            #expect(try fixture.contents("Movie-\((index + 1) % length).mkv") == "identity-\(index)")
        }
        #expect(try fixture.names().allSatisfy { !$0.hasPrefix(".reelfinch-") })

        let inverse = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
        #expect(try await engine.execute(root: fixture.root, plan: inverse).isComplete)
        for index in 0..<length {
            #expect(try fixture.contents("Movie-\(index).mkv") == "identity-\(index)")
        }
    }

    @Test("Case-only renames record the requested directory spelling")
    func caseOnlyRename() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("movie.mkv", contents: "same bytes")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["movie.mkv": "Movie.mkv"])
        #expect(try await engine.execute(root: fixture.root, plan: plan).isComplete)
        #expect(try fixture.names() == ["Movie.mkv"])
        #expect(try fixture.contents("Movie.mkv") == "same bytes")
    }

    @Test("Unicode-equivalent rename preserves the requested UTF-8 spelling")
    func normalizationOnlyRename() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let original = "Cafe\u{301}.mkv"
        let destination = "Caf\u{e9}.mkv"
        try fixture.write(original, contents: "unicode fixture")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: [original: destination])
        #expect(plan.entries.first?.isUnchanged == false)
        #expect(try await engine.execute(root: fixture.root, plan: plan).isComplete)
        let spelling = try #require(try fixture.names().first)
        #expect(Array(spelling.utf8) == Array(destination.utf8))
        #expect(try fixture.contents(destination) == "unicode fixture")
    }

    @Test("An external case or normalization change invalidates the frozen source",
          arguments: ["caf\u{e9}.mkv", "Cafe\u{301}.mkv"])
    func changedSourceSpellingBlocks(_ changed: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let original = "Caf\u{e9}.mkv"
        let temporary = "Intermediate.mkv"
        try fixture.write(temporary, contents: "unchanged payload")
        // Pass exact UTF-8 spellings to Darwin without a URL conversion on either rename.
        let folder = open(fixture.root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        try #require(folder >= 0)
        defer { close(folder) }
        func renameFixture(_ from: String, _ to: String) throws {
            let status = renameatx_np(folder, from, folder, to, UInt32(RENAME_EXCL))
            try #require(status == 0)
        }
        try renameFixture(temporary, original)
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: [original: "Final.mkv"])
        try #require(plan.entries.first?.source.leafName.utf8.elementsEqual(original.utf8) == true)
        try #require(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)
        try renameFixture(original, temporary)
        try renameFixture(temporary, changed)
        let observed = try #require(try fixture.names().first)
        try #require(observed.utf8.elementsEqual(changed.utf8))
        let issues = try await engine.preflight(root: fixture.root, plan: plan)
        #expect(issues.contains { $0.fileID == plan.entries.first?.source.id && $0.code == "preflight" })
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try await engine.history().isEmpty)
        #expect(try fixture.names().map { Data($0.utf8) } == [Data(changed.utf8)])
        #expect(try fixture.contents(changed) == "unchanged payload")
    }

    @Test("A case change after intent leaves the externally renamed file in place")
    func sourceSpellingChangesDuringIntent() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        let source = try fixture.write("Original.mkv", contents: "unchanged payload")
        let hooks = FileSystemHooks { event, step in
            guard event == "afterIntent", step == 1 else { return }
            let temporary = fixture.root.appendingPathComponent("Intermediate.mkv")
            try FileManager.default.moveItem(at: source, to: temporary)
            try FileManager.default.moveItem(at: temporary, to: fixture.root.appendingPathComponent("original.mkv"))
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Final.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(report.lastDurableSequence == 2)
        #expect(try fixture.names() == ["original.mkv"])
        #expect(try fixture.contents("original.mkv") == "unchanged payload")
    }

    @Test("A destination occupied by an unselected file blocks without mutation")
    func existingDestinationBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        try fixture.write("Foreign.mkv", contents: "foreign")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "Foreign.mkv"])
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty == false)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.contents("Original.mkv") == "source")
        #expect(try fixture.contents("Foreign.mkv") == "foreign")
    }

    @Test("An in-place companion cannot acquire a second owner after review",
          arguments: ["Old.mp4", "Old.en.M4V", "Film (2020).mp4", "Film (2020).en.M4V"])
    func competingVideoAfterReview(_ lateName: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Old.mkv", contents: "original video")
        try fixture.write("Old.en.srt", contents: "original subtitle")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let scan = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        let video = try #require(scan.files.first { $0.kind == .video })
        let plan = RenamePlanner.plan(rootID: scan.rootID, rootIdentity: scan.rootIdentity,
            generation: scan.generation, files: scan.files,
            selections: [video.id: .init(kind: .movie, title: "Film", year: 2020)], selectedIDs: [video.id])
        try #require(plan.canApply && plan.changedEntries.count == 2)
        try #require(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)

        try fixture.write(lateName, contents: "other video")
        let issues = try await engine.preflight(root: fixture.root, plan: plan)
        #expect(issues.map(\.code) == ["companionOwner"])
        #expect(issues.first?.fileID == video.id)
        let error = await #expect(throws: FileSystemError.self) {
            try await engine.execute(root: fixture.root, plan: plan)
        }
        guard case let .blocked(blockers)? = error else {
            Issue.record("Apply must fail at preflight before opening an operation journal.")
            return
        }
        #expect(blockers.map(\.code) == ["companionOwner"])
        #expect(try await engine.history().isEmpty)
        #expect(try fixture.names() == [lateName, "Old.en.srt", "Old.mkv"].sorted())
        #expect(try fixture.contents("Old.mkv") == "original video")
        #expect(try fixture.contents("Old.en.srt") == "original subtitle")
        #expect(try fixture.contents(lateName) == "other video")
    }

    @Test("A video-like directory owns no subtitles and Undo preserves recorded names")
    func directoryAndHistoricalCompanions() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        // A historical pair can have original spellings outside today's association rules.
        try fixture.write("Old.mkv", contents: "original video")
        try fixture.write("Captions.en.srt", contents: "original subtitle")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture,
            names: ["Old.mkv": "Film.mkv", "Captions.en.srt": "Film.en.srt"], groupID: UUID())
        try fixture.write("Film.mp4/marker.txt", contents: "directory contents")
        try #require(try await engine.preflight(root: fixture.root, plan: plan).isEmpty)
        let report = try await engine.execute(root: fixture.root, plan: plan)
        try #require(report.isComplete)
        #expect(try fixture.contents("Film.mkv") == "original video")
        #expect(try fixture.contents("Film.en.srt") == "original subtitle")

        let undo = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
        try #require(try await engine.preflight(root: fixture.root, plan: undo).isEmpty)
        #expect(try await engine.execute(root: fixture.root, plan: undo).isComplete)
        #expect(try fixture.names() == ["Captions.en.srt", "Film.mp4", "Old.mkv"])
        #expect(try fixture.contents("Old.mkv") == "original video")
        #expect(try fixture.contents("Captions.en.srt") == "original subtitle")
        #expect(try fixture.contents("Film.mp4/marker.txt") == "directory contents")
    }

    @Test("Duplicate destinations block the entire reviewed plan")
    func duplicateDestinationsBlock() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "one")
        try fixture.write("Two.mkv", contents: "two")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["One.mkv": "Same.mkv", "Two.mkv": "Same.mkv"])
        #expect(try await engine.preflight(root: fixture.root, plan: plan).isEmpty == false)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.names() == ["One.mkv", "Two.mkv"])
    }

    @Test("Changed media invalidate the frozen preview")
    func sourceChangeBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "old")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        try fixture.write("Original.mkv", contents: "externally changed content")
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try fixture.names() == ["Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "externally changed content")
    }

    @Test("A destination occupied after preflight leaves the original unstaged")
    func concurrentDestinationCreation() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let hooks = FileSystemHooks { event, _ in
            if event == "afterPreflight" { try fixture.write("New.mkv", contents: "concurrent foreign bytes") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(try fixture.contents("New.mkv") == "concurrent foreign bytes")
        #expect(report.lastDurableSequence == 1)
        #expect(report.entries.first?.outcome == .notStarted)
        #expect(try fixture.names() == ["New.mkv", "Original.mkv"])
        #expect(try fixture.contents("Original.mkv") == "source")
    }

    @Test("A new conflict between groups preserves the completed group and leaves the next source visible")
    func destinationOccupiedBetweenGroups() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "first")
        try fixture.write("Two.mkv", contents: "second")
        let hooks = FileSystemHooks { event, step in
            if event == "afterComponent", step == 2 { try fixture.write("New Two.mkv", contents: "foreign") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture,
            names: ["One.mkv": "New One.mkv", "Two.mkv": "New Two.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(report.entries.map(\.outcome) == [.completed, .notStarted])
        let history = try #require(try await engine.history().first)
        #expect(history.outcomes.map(\.outcome) == report.entries.map(\.outcome))
        #expect(try fixture.names() == ["New One.mkv", "New Two.mkv", "Two.mkv"])
        #expect(try fixture.contents("New One.mkv") == "first")
        #expect(try fixture.contents("Two.mkv") == "second")
        #expect(try fixture.contents("New Two.mkv") == "foreign")
    }

    @Test("A late subtitle keeps its owner after an earlier group or a flushed intent",
          arguments: ["afterComponent", "afterRename", "afterIntent", "unrelated"])
    func lateSubtitleOwner(_ boundary: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "first")
        try fixture.write("Two.mkv", contents: "second")
        let unrelated = boundary == "unrelated"
        let leaf = unrelated ? "Other.en.srt" : "Two.en.srt"
        let hook = unrelated ? "afterComponent" : boundary
        let step = hook == "afterRename" ? 1 : (hook == "afterIntent" ? 3 : 2)
        let hooks = FileSystemHooks { event, current in
            if event == hook && current == step { try fixture.write(leaf, contents: "captions") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture,
            names: ["One.mkv": "New One.mkv", "Two.mkv": "New Two.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        let expected: EntryOutcome = unrelated ? .completed : (boundary == "afterIntent" ? .recoveryRequired : .notStarted)
        #expect(report.isComplete == unrelated)
        #expect(report.entries.map(\.outcome) == [.completed, expected])
        let second = unrelated ? "New Two.mkv" : "Two.mkv"
        #expect(try fixture.names() == ["New One.mkv", second, leaf].sorted())
        #expect(try fixture.contents("New One.mkv") == "first")
        #expect(try fixture.contents(second) == "second")
        #expect(try fixture.contents(leaf) == "captions")
    }

    @Test("A new owner conflict during staging or publication preserves every file",
          arguments: [2, 3, 4])
    func lateOwnerDuringGroup(_ boundary: Int) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Film.mkv", contents: "movie")
        try fixture.write("Film.en.srt", contents: "captions")
        let intruder = boundary == 2 ? "Film.fr.srt" : (boundary == 3 ? "Final.mp4" : "Final.en.mp4")
        let hooks = FileSystemHooks { event, step in
            if event == "afterIntent", step == boundary { try fixture.write(intruder, contents: "other") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture,
            names: ["Film.mkv": "Final.mkv", "Film.en.srt": "Final.en.srt"], groupID: UUID())
        try #require(plan.entries.map(\.source.leafName) == ["Film.en.srt", "Film.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        let track: EntryOutcome = boundary == 4 ? .completed : .recoveryRequired
        #expect(report.entries.map(\.outcome) == [track, .recoveryRequired])
        let names = try fixture.names()
        #expect(names.count == 3 && !names.contains("Final.mkv"))
        #expect(try fixture.contents(intruder) == "other")
        let contents = try names.map { try fixture.contents($0) }
        #expect(contents.sorted() == ["captions", "movie", "other"])
        if boundary == 2 { #expect(try fixture.contents("Film.mkv") == "movie") }
        if boundary == 4 { #expect(try fixture.contents("Final.en.srt") == "captions") }
    }

    @Test("A late subtitle conflict stops the whole group before the first staging rename",
          arguments: ["afterPreflight", "afterIntent"])
    func companionDestinationConflict(_ boundary: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Film.mkv", contents: "movie")
        try fixture.write("Film.srt", contents: "subtitle")
        let hooks = FileSystemHooks { event, step in
            if event == boundary, step <= 1 { try fixture.write("Final.srt", contents: "foreign") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture,
            names: ["Film.mkv": "Final.mkv", "Film.srt": "Final.srt"], groupID: UUID())
        try #require(plan.entries.first?.source.leafName == "Film.mkv")
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(report.lastDurableSequence == (boundary == "afterPreflight" ? 1 : 2))
        #expect(report.entries.first?.outcome == (boundary == "afterPreflight" ? .notStarted : .recoveryRequired))
        #expect(report.entries.last?.outcome == .notStarted)
        let history = try #require(try await engine.history().first)
        #expect(history.outcomes.map(\.outcome) == report.entries.map(\.outcome))
        #expect(try fixture.names() == ["Film.mkv", "Film.srt", "Final.srt"])
        #expect(try fixture.contents("Film.mkv") == "movie")
        #expect(try fixture.contents("Film.srt") == "subtitle")
        #expect(try fixture.contents("Final.srt") == "foreign")
    }

    @Test("Exclusive publication preserves a destination arriving at the final syscall")
    func destinationArrivesAtPublication() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let hooks = FileSystemHooks { event, step in
            if event == "beforeRename", step == 2 { try fixture.write("New.mkv", contents: "foreign") }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(report.lastDurableSequence == 4)
        #expect(report.entries.first?.outcome == .recoveryRequired)
        let names = try fixture.names()
        let staged = try #require(names.first { $0.hasPrefix(".reelfinch-") })
        #expect(names.count == 2)
        #expect(try fixture.contents(staged) == "source")
        #expect(try fixture.contents("New.mkv") == "foreign")
    }

    @Test("Substitution during the intent flush or at the syscall is detected and preserves available bytes",
          arguments: ["afterIntent", "beforeRename", "atRenameSyscall"])
    func sourceSubstitutionIsDetected(_ boundary: String) async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "reviewed source bytes")
        let hooks = FileSystemHooks { event, step in
            if event == boundary, step == 1 {
                try FileManager.default.moveItem(at: fixture.root.appendingPathComponent("Original.mkv"),
                                                to: fixture.root.appendingPathComponent("External saved.mkv"))
                try fixture.write("Original.mkv", contents: "externally substituted bytes")
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        #expect(!report.isComplete)
        #expect(report.entries.contains { $0.outcome == .recoveryRequired })
        #expect(!fixture.exists("New.mkv"))
        #expect(try fixture.contents("External saved.mkv") == "reviewed source bytes")
        let others = try fixture.names().filter { $0 != "External saved.mkv" }
        #expect(others.count == 1)
        let substituted = try #require(others.first)
        if boundary == "atRenameSyscall" { #expect(substituted.hasPrefix(".reelfinch-")) }
        else { #expect(substituted == "Original.mkv") }
        #expect(try fixture.contents(substituted) == "externally substituted bytes")
        let recovery = try await engine.recoveryPlan(root: fixture.root, operationID: report.operationID, direction: .continueRenaming)
        #expect(!recovery.issues.isEmpty)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: recovery) }
    }

    @Test("Undo cannot overwrite a foreign file at the original name")
    func undoConflictBlocks() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let engine = RenameCoordinator(journalDirectory: fixture.journals)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan)
        try fixture.write("Original.mkv", contents: "foreign")
        do {
            let inverse = try await engine.undoPlan(root: fixture.root, operationID: report.operationID)
            await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: inverse) }
        } catch { }
        #expect(try fixture.contents("Original.mkv") == "foreign")
        #expect(try fixture.contents("New.mkv") == "source")
    }

    @Test("Cancellation never splits a mixed-extension swap from its subtitle")
    func stopDuringMixedExtensionSwap() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("First.mkv", contents: "one")
        try fixture.write("First.en.srt", contents: "first captions")
        try fixture.write("Second.mp4", contents: "two")
        try fixture.write("Third.mov", contents: "three")
        let cancellation = FileOperationCancellation()
        let hooks = FileSystemHooks { event, _ in
            if event == "afterComponent" { cancellation.cancel() }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let scan = try await engine.scan(root: fixture.root, request: ScanRequest(rootID: UUID()))
        let titles = ["First.mkv": "Second", "Second.mp4": "First", "Third.mov": "Fourth"]
        var selections: [UUID: MetadataSelection] = [:]
        for file in scan.files where file.kind == .video {
            selections[file.id] = .init(kind: .movie, title: try #require(titles[file.leafName]))
        }
        let plan = RenamePlanner.plan(rootID: scan.rootID, rootIdentity: scan.rootIdentity, generation: scan.generation,
            files: scan.files, selections: selections, selectedIDs: Set(selections.keys),
            policy: NamingPolicy(movieTemplate: .init(source: "{title}")))
        try #require(plan.canApply && plan.changedEntries.count == 4)
        let report = try await engine.execute(root: fixture.root, plan: plan, cancellation: cancellation)
        #expect(!report.isComplete)
        #expect(report.entries.count(where: { $0.outcome == .completed }) == 3)
        #expect(report.entries.count(where: { $0.outcome == .notStarted }) == 1)
        #expect(try fixture.names() == ["First.mp4", "Second.en.srt", "Second.mkv", "Third.mov"])
        #expect(try fixture.contents("First.mp4") == "two")
        #expect(try fixture.contents("Second.mkv") == "one")
        #expect(try fixture.contents("Second.en.srt") == "first captions")
        #expect(try fixture.contents("Third.mov") == "three")
    }

    @Test("Cancellation finishes the active group and does not start another")
    func cancellationBetweenComponents() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("One.mkv", contents: "one")
        try fixture.write("Two.mkv", contents: "two")
        let cancellation = FileOperationCancellation()
        let hooks = FileSystemHooks { event, _ in
            if event == "afterComponent" { cancellation.cancel() }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["One.mkv": "New One.mkv", "Two.mkv": "New Two.mkv"])
        let report = try await engine.execute(root: fixture.root, plan: plan, cancellation: cancellation)
        #expect(!report.isComplete)
        #expect(report.entries.count(where: { $0.outcome == .completed }) == 1)
        #expect(report.entries.count(where: { $0.outcome == .notStarted }) == 1)
        #expect(try fixture.names().allSatisfy { !$0.hasPrefix(".reelfinch-") })
        let history = try #require(try await engine.history().first { $0.id == report.operationID })
        #expect(history.outcomes.count(where: { $0.outcome == .completed }) == 1)
        #expect(history.outcomes.count(where: { $0.outcome == .notStarted }) == 1)
        for entry in plan.entries {
            let outcome = try #require(history.outcomes.first { $0.id == entry.id })
            #expect(outcome.lastRecordedLeaf == (outcome.outcome == .completed ? entry.destinationLeaf : entry.source.leafName))
        }
    }

    @Test("A coordinator rejects concurrent Apply while its worker is active")
    func concurrentApplyIsRejected() async throws {
        let fixture = try FileSystemFixture()
        defer { fixture.remove() }
        try fixture.write("Original.mkv", contents: "source")
        let entered = HookSignal()
        let hooks = FileSystemHooks { event, _ in
            if event == "afterHeaderFlush" {
                entered.markEntered()
                // This hook runs on the dedicated worker, never a cooperative executor.
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        let engine = RenameCoordinator(journalDirectory: fixture.journals, hooks: hooks)
        let plan = try await makePlan(engine: engine, fixture: fixture, names: ["Original.mkv": "New.mkv"])
        let first = Task { try await engine.execute(root: fixture.root, plan: plan) }
        for _ in 0..<1_000 {
            if entered.isEntered { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(entered.isEntered)
        await #expect(throws: (any Error).self) { try await engine.execute(root: fixture.root, plan: plan) }
        #expect(try await first.value.isComplete)
        #expect(try fixture.contents("New.mkv") == "source")
    }
}

private final class HookSignal: Sendable {
    private let state = Mutex(false)
    var isEntered: Bool { state.withLock { $0 } }
    func markEntered() { state.withLock { $0 = true } }
}
