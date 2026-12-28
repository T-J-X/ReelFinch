import Foundation
import Testing
import ReelFinchDomain

@Suite("Sidecar association and planning")
struct RenamePlannerTests {
    let fixtures = DomainFixtures()

    @Test
    func `Sidecars preserve recognized language and flag suffixes`() throws {
        let video = fixtures.file("Film.2020.mkv")
        let subtitles = fixtures.file("Film.2020.en.forced.SRT", kind: .sidecar, inode: 101)
        let nfo = fixtures.file("Film.2020.nfo", kind: .sidecar, inode: 102)
        let groups = SidecarAssociator.groups(in: [video, subtitles, nfo])
        let group = try #require(groups.first { $0.primaryID == video.id })
        #expect(Set(group.sidecars.map(\.fileID)) == Set([subtitles.id, nfo.id]))
        #expect(group.sidecars.first { $0.fileID == subtitles.id }?.suffix == ".en.forced")
        #expect(group.sidecars.first { $0.fileID == nfo.id }?.suffix == "")
    }

    @Test
    func `VobSub associates only complete pairs`() throws {
        let video = fixtures.file("Film.mkv")
        let sub = fixtures.file("Film.en.sub", kind: .sidecar, inode: 101)
        let idx = fixtures.file("Film.en.idx", kind: .sidecar, inode: 102)
        let paired = try #require(SidecarAssociator.groups(in: [video, sub, idx]).first)
        #expect(Set(paired.sidecars.map(\.fileID)) == Set([sub.id, idx.id]))
        let orphaned = try #require(SidecarAssociator.groups(in: [video, sub]).first)
        #expect(orphaned.sidecars.isEmpty)
    }

    @Test(arguments: ["SUB", "IDX"])
    func `Either duplicate half makes the whole VobSub pair ambiguous`(extra: String) throws {
        let video = fixtures.file("Film.mkv")
        let sub = fixtures.file("Film.en.sub", kind: .sidecar, inode: 101)
        let idx = fixtures.file("Film.en.idx", kind: .sidecar, inode: 102)
        let duplicate = fixtures.file("Film.en.\(extra)", kind: .sidecar, inode: 103)
        let subtitle = fixtures.file("Film.en.srt", kind: .sidecar, inode: 104)
        let files = [video, sub, idx, duplicate, subtitle]
        let group = try #require(SidecarAssociator.groups(in: files).first)
        #expect(group.sidecars.map(\.fileID) == [subtitle.id])
        let plan = fixtures.plan(files: files, selections: [video.id: .init(kind: .movie, title: "New", year: 2020)])
        #expect(plan.canApply)
        #expect(Set(plan.entries.map(\.id)) == [video.id, subtitle.id])
    }

    @Test
    func `Competing encodes leave ambiguous sidecars unassigned`() {
        let first = fixtures.file("Film.mkv")
        let second = fixtures.file("Film.mp4", inode: 101)
        let sidecar = fixtures.file("Film.en.srt", kind: .sidecar, inode: 102)
        #expect(SidecarAssociator.groups(in: [first, second, sidecar]).allSatisfy { $0.sidecars.isEmpty })
    }

    @Test(arguments: ["Film", "Film.en"])
    func `Projected owners include both exact and language suffix matches`(otherTitle: String) {
        let first = fixtures.file("first.mkv")
        let second = fixtures.file("second.mp4", inode: 101)
        let subtitle = fixtures.file("first.en.srt", kind: .sidecar, inode: 102)
        let files = [first, second, subtitle]
        let selections = [first.id: MetadataSelection(kind: .movie, title: "Film"),
                          second.id: MetadataSelection(kind: .movie, title: otherTitle)]
        let policy = NamingPolicy(movieTemplate: .init(source: "{title}"))
        let plan = fixtures.plan(files: files, selections: selections, policy: policy)
        #expect(!plan.canApply)
        #expect(plan.issues.map(\.code) == ["companionOwner"])
        #expect(plan.issues.first?.fileID == first.id)
        #expect(plan.entries.first { $0.id == subtitle.id }?.destinationLeaf == "Film.en.srt")
        let preview = ReadOnlyNamePreview.make(files: files, selections: selections,
            selectedIDs: [first.id, second.id], policy: policy)
        #expect(preview.first { $0.id == subtitle.id }?.issues == plan.issues.map(\.message))
    }

    @Test(arguments: [true, false])
    func `Only unselected videos in the projected parent compete for subtitles`(sameParent: Bool) {
        let video = fixtures.file("old.mkv")
        let subtitle = fixtures.file("old.en.srt", kind: .sidecar, inode: 101)
        let sibling = fixtures.file("Film (2020).mp4", folder: sameParent ? [] : ["Other"], inode: 102)
        let audio = fixtures.file("Film (2020).flac", kind: .audio, inode: 103)
        let plan = fixtures.plan(files: [video, subtitle, sibling, audio],
            selections: [video.id: .init(kind: .movie, title: "Film", year: 2020)], selectedIDs: [video.id])
        #expect(plan.canApply == !sameParent)
        #expect(plan.issues.contains { $0.code == "companionOwner" } == sameParent)
    }

    @Test(arguments: [true, false])
    func `A renamed video must not make an excluded subtitle ambiguous in its folder`(sameParent: Bool) {
        let incoming = fixtures.file("Incoming.mkv")
        let folder: [String] = sameParent ? [] : ["Other"]
        let owner = fixtures.file("Film (2020) - pt2.mp4", folder: folder, inode: 101)
        let subtitle = fixtures.file("Film (2020) - pt2.en.forced.srt", folder: folder, kind: .sidecar, inode: 102)
        let files = [incoming, owner, subtitle]
        let group = SidecarAssociator.groups(in: files).first { $0.primaryID == owner.id }
        #expect(group?.sidecars.map(\.fileID) == [subtitle.id])
        let selections = [incoming.id: MetadataSelection(kind: .movie, title: "Film", year: 2020, part: 2)]
        let plan = fixtures.plan(files: files, selections: selections,
            selectedIDs: [incoming.id], policy: NamingPreset.plex.policy)
        #expect(plan.entries.map(\.id) == [incoming.id])
        #expect(plan.entries.first?.destinationLeaf == "Film (2020) - pt2.mkv")
        #expect(plan.canApply == !sameParent)
        #expect(plan.issues.map(\.code) == (sameParent ? ["companionOwner"] : []))
        if sameParent { #expect(plan.issues.first?.fileID == incoming.id) }
        let preview = ReadOnlyNamePreview.make(files: files, selections: selections,
            selectedIDs: [incoming.id], policy: NamingPreset.plex.policy)
        #expect(preview.map(\.id) == [incoming.id])
        #expect(preview.first?.issues.count == (sameParent ? 1 : 0))
        #expect(preview.first?.issues == plan.issues.map(\.message))
    }

    @Test
    func `An existing library subtitle keeps its owner at review and on a fresh inventory`() throws {
        let incoming = fixtures.file("Incoming.mkv")
        let target = RenameDestination(rootID: fixtures.rootID, parentComponents: ["Movies", "Film (2020)"],
            parentIdentity: fixtures.identity(inode: 30))
        let owner = DestinationOccupant(destination: target, leafName: "Film (2020) - pt2.mp4")
        let orphan = DestinationOccupant(destination: target, leafName: "Unrelated.en.srt")
        let subtitle = DestinationOccupant(destination: target, leafName: "Film (2020) - pt2.en.forced.SRT")
        func plan(_ occupants: [DestinationOccupant]) -> RenamePlan {
            RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: incoming.parentIdentity,
                generation: fixtures.generation, files: [incoming],
                selections: [incoming.id: .init(kind: .movie, title: "Film", year: 2020, part: 2)],
                selectedIDs: [incoming.id], policy: NamingPreset.plex.policy,
                destinations: [incoming.id: target], destinationOccupants: occupants)
        }
        let reviewed = plan([owner, orphan])
        try #require(reviewed.canApply)
        #expect(RenamePlanner.liveCompanionIssues(for: reviewed, destinationOccupants: [owner, orphan]).isEmpty)
        let inventory = [owner, orphan, subtitle]
        let blocked = plan(inventory)
        #expect(!blocked.canApply)
        #expect(blocked.issues.map(\.code) == ["companionOwner"])
        #expect(blocked.issues.first?.fileID == incoming.id)
        let live = RenamePlanner.liveCompanionIssues(for: reviewed, destinationOccupants: inventory)
        #expect(live.map(\.code) == ["companionOwner"])
        #expect(live.first?.fileID == incoming.id)
        #expect(reviewed.validateDigest())
    }

    @Test func lateSubtitleKeepsItsOriginalOwnerEvenDuringASwap() throws {
        let first = fixtures.file("First.mkv")
        let second = fixtures.file("Second.mp4", inode: 101)
        let parent = RenameDestination(rootID: first.rootID, parentComponents: [], parentIdentity: first.parentIdentity)
        let live = ["First.mkv", "Second.mp4", "First.en.srt"].map { DestinationOccupant(destination: parent, leafName: $0) }
        let policy = NamingPolicy(movieTemplate: .init(source: "{title}"))
        for (one, two, responsible) in [("First", "First", second.id), ("Second", "First", second.id), ("Third", "Second", first.id)] {
            let plan = fixtures.plan(files: [first, second], selections: [
                first.id: .init(kind: .movie, title: one), second.id: .init(kind: .movie, title: two)
            ], policy: policy)
            try #require(plan.canApply)
            let issues = RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: live)
            #expect(issues.map(\.code) == ["companionOwner"])
            #expect(issues.first?.fileID == responsible)
            #expect(issues.first?.message.contains("First.en.srt") == true)
            #expect(plan.validateDigest())
        }
    }

    @Test func alreadyAmbiguousSubtitleCannotBeAttributedToAnOutgoingVideo() {
        let first = fixtures.file("First.mkv")
        let other = fixtures.file("First.mp4", inode: 101)
        let incoming = fixtures.file("Second.avi", inode: 102)
        let subtitle = fixtures.file("First.en.srt", kind: .sidecar, inode: 103)
        let plan = fixtures.plan(files: [first, other, incoming, subtitle], selections: [
            first.id: .init(kind: .movie, title: "Third"), incoming.id: .init(kind: .movie, title: "First")
        ], selectedIDs: [first.id, incoming.id], policy: NamingPolicy(movieTemplate: .init(source: "{title}")))
        #expect(plan.canApply)
        #expect(plan.issues.isEmpty)
    }

    @Test func retainedCompanionsUseImportSuffixAndPairRules() throws {
        let source = fixtures.file("Incoming.mkv")
        let parent = RenameDestination(rootID: source.rootID, parentComponents: [], parentIdentity: source.parentIdentity)
        let plan = fixtures.plan(files: [source], selections: [source.id: .init(kind: .movie, title: "Film")],
                                 policy: NamingPolicy(movieTemplate: .init(source: "{title}")))
        try #require(plan.canApply)
        func issues(_ names: [String]) -> [PlanIssue] {
            let inventory = names.map { DestinationOccupant(destination: parent, leafName: $0) }
            return RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: inventory)
        }
        for names in [["Film.mp4", "Film.en.SUB", "Film.en.idx"], ["Film.mp4", "Film.nfo"],
                      ["Film.en.mp4", "Film.en.srt"], ["Film.mp4", "Film.fr-CA.cc.srt"]] {
            let blockers = issues(names)
            #expect(blockers.map(\.code) == ["companionOwner"])
            #expect(blockers.first?.fileID == source.id)
        }
        for names in [["Film.mp4", "Film.en.SUB"], ["Film.mp4", "Film.en.SUB", "Film.en.idx", "Film.en.IDX"],
                      ["Film.mp4", "Film.notes.srt"], ["Film.mp4", "film.en.srt"], ["Film.en.mp4", "Film.en.nfo"],
                      ["Film.en.srt"], ["Film.mp4", "Film.poster.jpg"]] {
            #expect(issues(names).isEmpty)
        }
        let occupants = [DestinationOccupant(destination: parent, leafName: "Film.mp4"),
                         DestinationOccupant(destination: parent, leafName: "Film.en.srt", isDirectory: true)]
        #expect(RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: occupants).isEmpty)
    }

    @Test func repeatedArrivalStemsProduceOnlyOneConflictPerVideo() {
        let sources = (1...60).map { fixtures.file("Incoming\($0).mkv", inode: UInt64(100 + $0)) }
        let existing = fixtures.file("Film.mp4", inode: 200)
        let parent = RenameDestination(rootID: existing.rootID, parentComponents: [], parentIdentity: existing.parentIdentity)
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        let subtitles = (0..<120).map { index -> DestinationOccupant in
            let a = letters[index / letters.count]
            let b = letters[index % letters.count]
            return DestinationOccupant(destination: parent, leafName: "Film.\(a)\(b).srt")
        }
        let selection = MetadataSelection(kind: .movie, title: "Film")
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, generation: fixtures.generation,
            files: sources + [existing], selections: Dictionary(uniqueKeysWithValues: sources.map { ($0.id, selection) }),
            selectedIDs: Set(sources.map(\.id)), policy: NamingPolicy(movieTemplate: .init(source: "{title}")),
            destinationOccupants: subtitles)
        let conflicts = plan.issues.filter { $0.code == "companionOwner" }
        #expect(conflicts.count == sources.count)
        #expect(Set(conflicts.compactMap(\.fileID)) == Set(sources.map(\.id)))
        #expect(conflicts.allSatisfy { $0.message.contains("Film.aa.srt") })
    }

    @Test(arguments: ["Old", "Film"], ["IDX", "SUB"])
    func lateCaseVariantCannotSplitAReviewedVobSubPair(stem: String, ext: String) throws {
        let video = fixtures.file("Old.mkv")
        let files = [video, fixtures.file("Old.en.sub", kind: .sidecar, inode: 101),
                     fixtures.file("Old.en.idx", kind: .sidecar, inode: 102)]
        let plan = fixtures.plan(files: files, selections: [video.id: .init(kind: .movie, title: "Film")],
                                 policy: NamingPolicy(movieTemplate: .init(source: "{title}")))
        try #require(plan.canApply && plan.changedEntries.count == 3)
        let root = RenameDestination(rootID: video.rootID, parentComponents: [], parentIdentity: video.parentIdentity)
        let originals = files.map { DestinationOccupant(destination: root, leafName: $0.leafName) }
        let name = stem + ".en." + ext
        for isDirectory in [true, false] {
            let late = DestinationOccupant(destination: root, leafName: name, isDirectory: isDirectory)
            let issues = RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: originals + [late])
            #expect(issues.map(\.code) == (isDirectory ? [] : ["companionPair"]))
            if !isDirectory { #expect(issues.first?.fileID == video.id) }
        }
    }

    @Test("A late VobSub half during a swap directs review to the incoming movie in either entry order")
    func swappedVobSubConflictUsesIncomingOwner() throws {
        let first = fixtures.file("First.mkv")
        let second = fixtures.file("Second.mkv", inode: 101)
        let files = [first, second,
                     fixtures.file("First.en.idx", kind: .sidecar, inode: 102),
                     fixtures.file("First.en.sub", kind: .sidecar, inode: 103),
                     fixtures.file("Second.en.idx", kind: .sidecar, inode: 104),
                     fixtures.file("Second.en.sub", kind: .sidecar, inode: 105)]
        let plan = fixtures.plan(files: files, selections: [
            first.id: .init(kind: .movie, title: "Second"), second.id: .init(kind: .movie, title: "First")
        ], policy: NamingPolicy(movieTemplate: .init(source: "{title}")))
        try #require(plan.canApply && plan.changedEntries.count == 6)
        let parent = RenameDestination(rootID: first.rootID, parentComponents: [], parentIdentity: first.parentIdentity)
        let inventory = files.map { DestinationOccupant(destination: parent, leafName: $0.leafName) }
        for entries in [plan.entries, Array(plan.entries.reversed())] {
            let proposed = RenamePlan(rootID: first.rootID, generation: plan.generation, entries: entries)
            for (leaf, incoming) in [("First.en.IDX", second), ("Second.en.SUB", first)] {
                let extra = DestinationOccupant(destination: parent, leafName: leaf)
                let issues = RenamePlanner.liveCompanionIssues(for: proposed, destinationOccupants: inventory + [extra, extra])
                #expect(issues.map(\.code) == ["companionPair"])
                #expect(issues.first?.fileID == incoming.id)
            }
        }
    }

    @Test func duplicateInventoryAndManyRetainedCompanionsProduceOneStableBlockerPerArrival() {
        let source = fixtures.file("Incoming.mkv")
        let owner = fixtures.file("Film.mp4", inode: 101)
        let parent = RenameDestination(rootID: source.rootID, parentComponents: [], parentIdentity: source.parentIdentity)
        let files = [source, owner, fixtures.file("Film.en.srt", kind: .sidecar, inode: 102),
                     fixtures.file("Film.de.srt", kind: .sidecar, inode: 103)]
        let inventory = files.map { DestinationOccupant(destination: parent, leafName: $0.leafName) }
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: source.parentIdentity,
            generation: fixtures.generation, files: files, selections: [source.id: .init(kind: .movie, title: "Film")],
            selectedIDs: [source.id], policy: NamingPolicy(movieTemplate: .init(source: "{title}")),
            destinationOccupants: inventory)
        #expect(plan.issues.map(\.code) == ["companionOwner"])
        #expect(plan.issues.first?.fileID == source.id)
        #expect(plan.issues.first?.message.contains("Film.de.srt") == true)
        #expect(RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: inventory.reversed()) == plan.issues)
    }

    @Test(arguments: [true, false])
    func invalidSubtitleNeverHidesAValidSibling(invalidFirst: Bool) throws {
        let first = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let last = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
        let video = fixtures.file("Film.mkv")
        let long = FileSnapshot(id: invalidFirst ? first : last, rootID: fixtures.rootID, relativeComponents: ["Film.en.forced.srt"],
            identity: fixtures.identity(inode: 101), parentIdentity: video.parentIdentity, kind: .sidecar)
        let short = FileSnapshot(id: invalidFirst ? last : first, rootID: fixtures.rootID, relativeComponents: ["Film.en.srt"],
            identity: fixtures.identity(inode: 102), parentIdentity: video.parentIdentity, kind: .sidecar)
        let files = [video, long, short]
        let policy = NamingPolicy(maximumNameBytes: 30)
        let selections = [video.id: MetadataSelection(kind: .movie, title: "Long Film Title", year: 2020)]
        let plan = fixtures.plan(files: files, selections: selections, policy: policy)
        #expect(!plan.canApply)
        #expect(plan.issues.map(\.fileID) == [long.id])
        #expect(plan.issues.first?.message.contains(long.leafName) == true)
        let preview = ReadOnlyNamePreview.make(files: files, selections: selections, selectedIDs: [video.id], policy: policy)
        #expect(preview.count == 3)
        #expect(preview.first { $0.id == short.id }?.proposedName == "Long Film Title (2020).en.srt")
        #expect(preview.first { $0.id == short.id }?.issues.isEmpty == true)
        #expect(preview.first { $0.id == video.id }?.issues == plan.issues.map(\.message))
        #expect(preview.first { $0.id == long.id }?.issues == plan.issues.map(\.message))
    }

    @Test func occupiedSubtitleBlocksItsOwningVideoInReadOnlyPreview() {
        let video = fixtures.file("Old.mkv")
        let sidecar = fixtures.file("Old.en.srt", kind: .sidecar, inode: 101)
        let occupied = fixtures.file("Film (2020).en.srt", kind: .sidecar, inode: 102)
        let preview = ReadOnlyNamePreview.make(files: [video, sidecar, occupied], selections: [
            video.id: .init(kind: .movie, title: "Film", year: 2020)
        ], selectedIDs: [video.id], policy: NamingPolicy())
        #expect(preview.count == 2)
        let errors = preview.first { $0.id == sidecar.id }?.issues
        #expect(errors?.count == 1)
        #expect(preview.first { $0.id == video.id }?.issues == errors)
    }

    @Test(arguments: ["MP4", "m4v", "flac", "txt"])
    func `Destination inventory considers only possible video owners`(ext: String) {
        let video = fixtures.file("old.mkv")
        let subtitle = fixtures.file("old.en.srt", kind: .sidecar, inode: 101)
        let target = RenameDestination(rootID: fixtures.rootID, parentComponents: ["Movies"],
            parentIdentity: fixtures.identity(inode: 30))
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: video.parentIdentity,
            generation: fixtures.generation, files: [video, subtitle],
            selections: [video.id: .init(kind: .movie, title: "Film", year: 2020)], selectedIDs: [video.id],
            destinations: [video.id: target],
            destinationOccupants: [.init(destination: target, leafName: "Film (2020).\(ext)")])
        let conflict = ext == "MP4" || ext == "m4v"
        #expect(plan.canApply == !conflict)
        #expect(plan.issues.contains { $0.code == "companionOwner" } == conflict)
    }

    @Test(arguments: ["Film (2020).mp4", "Film (2020).en.M4V"])
    func `A competing video arriving after review invalidates a projected subtitle`(name: String) throws {
        let video = fixtures.file("old.mkv")
        let subtitle = fixtures.file("old.en.srt", kind: .sidecar, inode: 101)
        let plan = fixtures.plan(files: [video, subtitle],
            selections: [video.id: .init(kind: .movie, title: "Film", year: 2020)])
        try #require(plan.canApply)
        let sameParent = RenameDestination(rootID: UUID(), parentComponents: ["Inbox"], parentIdentity: video.parentIdentity)
        let otherParent = RenameDestination(rootID: fixtures.rootID, parentComponents: ["Other"],
            parentIdentity: fixtures.identity(inode: 30))
        let harmless = [DestinationOccupant(destination: otherParent, leafName: name),
                        DestinationOccupant(destination: sameParent, leafName: name, isDirectory: true)]
        #expect(RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: harmless).isEmpty)
        let issues = RenamePlanner.liveCompanionIssues(for: plan,
            destinationOccupants: [.init(destination: sameParent, leafName: name)])
        #expect(issues.map(\.code) == ["companionOwner"])
        #expect(issues.first?.fileID == video.id)
        #expect(plan.validateDigest())
    }

    @Test(arguments: ["mp4", "mkv"])
    func `Video-like directories block exact destinations but do not own subtitles`(ext: String) {
        let video = fixtures.file("old.mkv")
        let subtitle = fixtures.file("old.en.srt", kind: .sidecar, inode: 101)
        let target = RenameDestination(rootID: fixtures.rootID, parentComponents: ["Movies"],
            parentIdentity: fixtures.identity(inode: 30))
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: video.parentIdentity,
            generation: fixtures.generation, files: [video, subtitle],
            selections: [video.id: .init(kind: .movie, title: "Film", year: 2020)], selectedIDs: [video.id],
            destinations: [video.id: target],
            destinationOccupants: [.init(destination: target, leafName: "Film (2020).\(ext)", isDirectory: true)])
        #expect(plan.canApply == (ext == "mp4"))
        #expect(plan.issues.map(\.code) == (ext == "mkv" ? ["occupied"] : []))
    }

    @Test(arguments: [true, false])
    func `Companions retain one owner across planned destination folders`(sameParent: Bool) {
        let video = fixtures.file("first.mkv")
        let subtitle = fixtures.file("first.srt", kind: .sidecar, inode: 101)
        let other = fixtures.file("second.mp4", inode: 102)
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let first = RenameDestination(rootID: fixtures.rootID, parentComponents: ["One"], parentIdentity: nil)
        let second = RenameDestination(rootID: fixtures.rootID, parentComponents: ["Two"], parentIdentity: nil)
        let directories = (sameParent ? [first] : [first, second]).map {
            PlannedDirectory(rootID: fixtures.rootID, components: $0.parentComponents,
                             ancestorComponents: [], ancestorIdentity: video.parentIdentity)
        }
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: video.parentIdentity,
            generation: fixtures.generation, files: [video, other, subtitle],
            selections: [video.id: metadata, other.id: metadata], selectedIDs: [video.id, other.id],
            destinations: [video.id: first, other.id: sameParent ? first : second], plannedDirectories: directories)
        #expect(plan.canApply == !sameParent)
        #expect(plan.issues.map(\.code) == (sameParent ? ["companionOwner"] : []))
        #expect(plan.entries.first { $0.id == subtitle.id }?.destination == first)
    }

    @Test
    func `A competing video leaving for a planned folder vacates its current stem`() throws {
        let video = fixtures.file("old.mkv")
        let subtitle = fixtures.file("old.en.srt", kind: .sidecar, inode: 101)
        let departing = fixtures.file("Film (2020).mp4", inode: 102)
        let departingSubtitle = fixtures.file("Film (2020).fr.srt", kind: .sidecar, inode: 103)
        let files = [video, subtitle, departing, departingSubtitle]
        let current = RenameDestination(rootID: fixtures.rootID, parentComponents: [], parentIdentity: video.parentIdentity)
        let target = RenameDestination(rootID: fixtures.rootID, parentComponents: ["Archive"], parentIdentity: nil)
        let directory = PlannedDirectory(rootID: fixtures.rootID, components: target.parentComponents,
            ancestorComponents: [], ancestorIdentity: video.parentIdentity)
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: video.parentIdentity,
            generation: fixtures.generation, files: files, selections: [video.id: metadata, departing.id: metadata],
            selectedIDs: [video.id, departing.id], destinations: [departing.id: target], plannedDirectories: [directory])
        try #require(plan.canApply && plan.changedEntries.count == 4)
        let live = files.map { DestinationOccupant(destination: current, leafName: $0.leafName) }
        #expect(RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: live).isEmpty)
    }

    @Test
    func `Swapping video stems vacates old ownership before evaluating the new names`() {
        let first = fixtures.file("First.mkv")
        let second = fixtures.file("Second.mp4", inode: 101)
        let subtitle = fixtures.file("First.en.srt", kind: .sidecar, inode: 102)
        let parent = RenameDestination(rootID: fixtures.rootID, parentComponents: [], parentIdentity: first.parentIdentity)
        let files = [first, second, subtitle]
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: first.parentIdentity,
            generation: fixtures.generation, files: files,
            selections: [first.id: .init(kind: .movie, title: "Second"), second.id: .init(kind: .movie, title: "First")],
            selectedIDs: [first.id, second.id], policy: NamingPolicy(movieTemplate: .init(source: "{title}")),
            destinationOccupants: files.map { .init(destination: parent, leafName: $0.leafName) })
        #expect(plan.canApply)
        #expect(plan.entries.first { $0.id == subtitle.id }?.destinationLeaf == "Second.en.srt")
        let live = files.map { DestinationOccupant(destination: parent, leafName: $0.leafName) }
        #expect(RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: live).isEmpty)
        let competing = DestinationOccupant(destination: parent, leafName: "Second.MP4")
        let issues = RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: [competing])
        #expect(issues.map(\.code) == ["companionOwner"])
    }

    @Test(arguments: ["season", "TVShow"])
    func `A reviewed file companion cannot become a generic library NFO`(title: String) {
        let first = fixtures.file("first.mkv")
        let nfo = fixtures.file("first.nfo", kind: .sidecar, inode: 101)
        let plan = fixtures.plan(files: [first, nfo], selections: [first.id: .init(kind: .movie, title: title)],
            policy: NamingPolicy(movieTemplate: .init(source: "{title}")))
        #expect(!plan.canApply)
        #expect(plan.issues.map(\.code) == ["companionOwner"])
    }

    @Test
    func `Association does not cross folders or guess unrelated suffixes`() throws {
        let video = fixtures.file("Film.mkv", folder: ["One"])
        let foreign = fixtures.file("Film.en.srt", folder: ["Two"], kind: .sidecar, inode: 101)
        let unrelated = fixtures.file("Film.alternate-release.srt", folder: ["One"], kind: .sidecar, inode: 102)
        let generic = fixtures.file("season.nfo", folder: ["One"], kind: .sidecar, inode: 103)
        let group = try #require(SidecarAssociator.groups(in: [video, foreign, unrelated, generic]).first)
        #expect(group.sidecars.isEmpty)
    }

    @Test
    func `Selecting a primary includes the reviewed sidecar group`() {
        let video = fixtures.file("Film.2020.mkv")
        let subtitle = fixtures.file("Film.2020.en.forced.SRT", kind: .sidecar, inode: 101)
        let metadata = MetadataSelection(kind: .movie, title: "New Film", year: 2020)
        let plan = fixtures.plan(files: [video, subtitle], selections: [video.id: metadata], selectedIDs: [video.id])
        #expect(plan.canApply)
        #expect(plan.entries.count == 2)
        #expect(plan.entries.first { $0.source.id == video.id }?.destinationLeaf == "New Film (2020).mkv")
        #expect(plan.entries.first { $0.source.id == subtitle.id }?.destinationLeaf == "New Film (2020).en.forced.SRT")
        #expect(Set(plan.entries.map(\.groupID)).count == 1)
        #expect(plan.entries.allSatisfy { $0.source.parentComponents.isEmpty })
    }

    @Test
    func `Unresolved selected rows prevent Apply until explicitly deselected`() {
        let resolved = fixtures.file("first.mkv")
        let unresolved = fixtures.file("second.mkv", inode: 101)
        let selections = [resolved.id: MetadataSelection(kind: .movie, title: "Film", year: 2020)]
        let blocked = fixtures.plan(files: [resolved, unresolved], selections: selections)
        #expect(!blocked.canApply)
        #expect(blocked.issues.contains { $0.fileID == unresolved.id })
        let selected = fixtures.plan(files: [resolved, unresolved], selections: selections, selectedIDs: [resolved.id])
        #expect(selected.canApply)
        #expect(selected.entries.count == 1)
    }

    @Test
    func `Suggested metadata never authorizes a rename`() {
        let file = fixtures.file("source.mkv")
        let suggestion = MetadataSelection(kind: .movie, title: "Film", year: 2020, confirmed: false)
        let plan = fixtures.plan(files: [file], selections: [file.id: suggestion])
        #expect(!plan.canApply)
        #expect(plan.issues.contains { $0.fileID == file.id })
    }

    @Test(arguments: [("Film", "film"), ("Café", "Cafe\u{301}")])
    func `Equivalent planned destinations block both encodes`(firstTitle: String, secondTitle: String) {
        let first = fixtures.file("first.mkv")
        let second = fixtures.file("second.mkv", inode: 101)
        let plan = fixtures.plan(files: [first, second], selections: [
            first.id: .init(kind: .movie, title: firstTitle, year: 2020),
            second.id: .init(kind: .movie, title: secondTitle, year: 2020)
        ])
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `An unselected existing media file blocks its destination`() {
        let first = fixtures.file("source.mkv")
        let occupied = fixtures.file("Film (2020).mkv", inode: 101)
        let plan = fixtures.plan(files: [first, occupied], selections: [
            first.id: .init(kind: .movie, title: "Film", year: 2020)
        ], selectedIDs: [first.id])
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `Identical destinations in different folders remain independent`() {
        let first = fixtures.file("first.mkv", folder: ["One"])
        let second = fixtures.file("second.mkv", folder: ["Two"], inode: 101)
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let plan = fixtures.plan(files: [first, second], selections: [first.id: metadata, second.id: metadata])
        #expect(plan.canApply)
        #expect(plan.entries.count == 2)
    }

    @Test
    func `Case-only renames are visible changes`() throws {
        let file = fixtures.file("film (2020).mkv")
        let plan = fixtures.plan(files: [file], selections: [file.id: .init(kind: .movie, title: "Film", year: 2020)])
        let entry = try #require(plan.entries.first)
        #expect(plan.canApply)
        #expect(!entry.isUnchanged)
    }

    @Test
    func `Unchanged names cannot start an empty mutation`() {
        let file = fixtures.file("Film (2020).mkv")
        let plan = fixtures.plan(files: [file], selections: [file.id: .init(kind: .movie, title: "Film", year: 2020)])
        #expect(plan.issues.isEmpty)
        #expect(plan.entries.count == 1)
        #expect(plan.changedEntries.isEmpty)
        #expect(!plan.canApply)
    }

    @Test
    func `Sidecar suffix length can block an otherwise valid primary`() {
        let video = fixtures.file("Film.mkv")
        let subtitle = fixtures.file("Film.en.forced.srt", kind: .sidecar, inode: 101)
        let metadata = MetadataSelection(kind: .movie, title: "Long Film Title", year: 2020)
        let plan = fixtures.plan(files: [video, subtitle], selections: [video.id: metadata],
                                 policy: NamingPolicy(maximumNameBytes: 30))
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `Plan leaves and ordering do not depend on scan or dictionary order`() {
        let first = fixtures.file("zebra.mkv")
        let second = fixtures.file("alpha.mkv", inode: 101)
        let firstSelection = MetadataSelection(kind: .movie, title: "Zebra", year: 2020)
        let secondSelection = MetadataSelection(kind: .movie, title: "Alpha", year: 2021)
        let forward = fixtures.plan(files: [first, second], selections: [first.id: firstSelection, second.id: secondSelection])
        let reversed = fixtures.plan(files: [second, first], selections: [second.id: secondSelection, first.id: firstSelection])
        #expect(forward.entries.map(\.source.id) == reversed.entries.map(\.source.id))
        #expect(forward.entries.map(\.destinationLeaf) == reversed.entries.map(\.destinationLeaf))
    }
}
