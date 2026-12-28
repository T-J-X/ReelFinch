import Foundation
import ReelFinchDomain
@testable import ReelFinchFileSystem
import Testing

@Suite("Execution dependencies and planned directory identities")
struct ExecutionGroupTests {
    private let rootID = UUID()

    private func identity(_ inode: UInt64, birth: Int64 = 7, volume: String = "group-fixture") -> FileIdentity {
        FileIdentity(volumeUUID: volume, device: 1, inode: inode, birthSeconds: 100, birthNanoseconds: birth,
                     modificationSeconds: 150, modificationNanoseconds: 9, size: 512, linkCount: 1)
    }

    private func entry(_ number: UInt64, _ name: String, _ proposed: String,
                       parent: RenameDestination? = nil, destination: RenameDestination? = nil,
                       group: UUID = UUID(), kind: FileKind = .video, metadata: MetadataSelection? = nil) -> RenameEntry {
        let source = FileSnapshot(rootID: parent?.rootID ?? rootID, relativeComponents: (parent?.parentComponents ?? []) + [name],
            identity: identity(10_000 + number), parentIdentity: parent?.parentIdentity ?? identity(1), kind: kind)
        return RenameEntry(id: source.id, source: source, destinationLeaf: proposed, groupID: group,
                           metadata: metadata, destination: destination)
    }

    @Test("Discovering a missing title never permits replacing or recreating its selected category")
    func requiredDirectoryIdentity() throws {
        let category = RenameDestination(rootID: rootID, parentComponents: ["Movies"], parentIdentity: identity(5))
        let root = RenameDestination(rootID: rootID, parentComponents: [], parentIdentity: identity(1))
        let bindings = try RequiredDestinationDirectories(rootID: rootID, expected: [root, category, category])
        try bindings.verify([], identity: identity(1))
        try bindings.verify(["Movies"], identity: identity(5))
        try bindings.verify(["Movies", "Harbor (2021)"], identity: nil)
        try bindings.verify(["TV"], identity: nil)
        #expect(throws: FileSystemError.self) { try bindings.verify([], identity: identity(6)) }
        #expect(throws: FileSystemError.self) { try bindings.verify(["Movies"], identity: nil) }
        #expect(throws: FileSystemError.self) { try bindings.verify(["Movies"], identity: identity(6)) }
        #expect(throws: FileSystemError.self) { try bindings.verify(["Movies"], identity: identity(5, birth: 8)) }
        #expect(throws: FileSystemError.self) { try bindings.verify(["Movies"], identity: identity(5, volume: "other")) }
    }

    @Test("Selected categories require consistent grants, identities and exact spelling")
    func requiredDirectoryEvidence() throws {
        let path = ["M\u{e9}dia"]
        let selected = RenameDestination(rootID: rootID, parentComponents: path, parentIdentity: identity(5))
        let invalid = [
            RenameDestination(rootID: UUID(), parentComponents: path, parentIdentity: identity(5)),
            RenameDestination(rootID: rootID, parentComponents: path, parentIdentity: nil),
            RenameDestination(rootID: rootID, parentComponents: path, parentIdentity: identity(6)),
            RenameDestination(rootID: rootID, parentComponents: path, parentIdentity: identity(5, volume: "")),
            RenameDestination(rootID: rootID, parentComponents: ["Me\u{301}dia"], parentIdentity: identity(5))
        ]
        for directory in invalid {
            #expect(throws: FileSystemError.self) {
                _ = try RequiredDestinationDirectories(rootID: rootID, expected: [selected, directory])
            }
        }
        let bindings = try RequiredDestinationDirectories(rootID: rootID, expected: [selected])
        let remounted = FileIdentity(volumeUUID: "group-fixture", device: 7, inode: 5, birthSeconds: 100,
            birthNanoseconds: 7, modificationSeconds: 300, modificationNanoseconds: 0, size: 4096, linkCount: 2)
        try bindings.verify(path, identity: remounted)
        #expect(throws: FileSystemError.self) { try bindings.verify(["Me\u{301}dia"], identity: remounted) }
    }

    @Test("Swaps and longer cycles stage together and leave independent work separate", arguments: [2, 3, 9])
    func cycles(_ length: Int) {
        let cycle = (0..<length).map { index in
            entry(UInt64(index), "Movie-\(index).mkv", "Movie-\((index + 1) % length).mkv")
        }
        let other = entry(100, "Zebra.mkv", "Zebra (2020).mkv")
        let groups = executionComponents([other] + cycle, caseSensitive: true)
        #expect(groups == [cycle, [other]])
    }

    @Test("A stop must not leave a subtitle shared by a departing and arriving video", arguments: [true, false])
    func mixedExtensionOwnership(_ caseSensitive: Bool) {
        let first = UUID(), second = UUID()
        let one = entry(1, "First.mkv", "Second.mkv", group: first)
        let two = entry(2, "Second.mp4", "First.mp4", group: second)
        let subtitle = entry(3, "First.en.srt", "Second.en.srt", group: first, kind: .sidecar)
        let other = entry(4, "Unrelated.mkv", "Separate.mkv")
        let groups = executionComponents([one, two, subtitle, other], caseSensitive: caseSensitive)
        #expect(groups == [[one, two, subtitle], [other]])
        #expect(executionComponents([one, two], caseSensitive: caseSensitive) == [[one], [two]])
    }

    @Test("Moving a video into a subtitle's old owner set also joins both groups")
    func departingCompanionOwnership() {
        let first = entry(1, "A.mkv", "Film.en.mkv")
        let owner = entry(2, "Film.mp4", "Third.mp4")
        let captions = entry(3, "Film.en.cc.srt", "Third.en.cc.srt", group: owner.groupID, kind: .sidecar)
        let entries = [first, owner, captions]
        #expect(executionComponents(entries, caseSensitive: true) == [entries])
    }

    @Test("Only exact owner candidates in the same physical directory join groups")
    func incomingCompanionOwnership() {
        let target = RenameDestination(rootID: rootID, parentComponents: ["Movies"], parentIdentity: identity(2))
        let alias = RenameDestination(rootID: UUID(), parentComponents: [], parentIdentity: identity(2))
        let incoming = entry(1, "Source.mkv", "Café.mkv", destination: target)
        let track = entry(2, "Source.pt-BR.forced.srt", "Café.pt-BR.forced.srt", destination: target,
                          group: incoming.groupID, kind: .sidecar)
        let outgoing = entry(3, "Café.pt-BR.mov", "Other.mov", parent: alias)
        let separate = entry(4, "Café.mp4", "Moved.mp4")
        let caseVariant = entry(5, "café.mp4", "Renamed.mp4", parent: alias)
        let byteVariant = entry(6, "Cafe\u{301}.avi", "Elsewhere.avi", parent: alias)
        let groups = executionComponents([incoming, track, outgoing, separate, caseVariant, byteVariant], caseSensitive: false)
        #expect(groups.count == 4)
        #expect(groups.contains([incoming, track, outgoing]))
        #expect(groups.contains([separate]) && groups.contains([caseVariant]) && groups.contains([byteVariant]))
    }

    @Test("A dependency between videos joins both companion groups and leaves unchanged rows untouched")
    func linkedCompanions() {
        let first = UUID(), second = UUID()
        let video = entry(1, "One.mkv", "Two.mkv", group: first)
        let subtitle = entry(2, "One.en.srt", "Two.en.srt", group: first, kind: .sidecar)
        let next = entry(3, "Two.mkv", "Three.mkv", group: second)
        let captions = entry(4, "Two.fr.srt", "Three.fr.srt", group: second, kind: .sidecar)
        let unchanged = entry(5, "Still.mkv", "Still.mkv", group: first)
        let groups = executionComponents([video, unchanged, captions, next, subtitle], caseSensitive: false)
        #expect(groups == [[video, captions, next, subtitle]])
        #expect(executionComponents([unchanged], caseSensitive: false).isEmpty)
        #expect(executionComponents([], caseSensitive: true).isEmpty)
    }

    @Test("Overlapping grants share one physical parent while reused inodes and foreign volumes stay separate")
    func physicalParents() {
        let target = RenameDestination(rootID: rootID, parentComponents: ["Library"], parentIdentity: identity(2))
        let alias = RenameDestination(rootID: UUID(), parentComponents: [], parentIdentity: identity(2))
        let recycled = RenameDestination(rootID: UUID(), parentComponents: [], parentIdentity: identity(2, birth: 8))
        let foreign = RenameDestination(rootID: UUID(), parentComponents: [], parentIdentity: identity(2, volume: "other"))
        let incoming = entry(1, "Source.mkv", "Taken.mkv", destination: target)
        let outgoing = entry(2, "Taken.mkv", "Next.mkv", parent: alias)
        let unrelated = entry(3, "Taken.mkv", "Other.mkv", parent: recycled)
        let elsewhere = entry(4, "Taken.mkv", "Later.mkv", parent: foreign)
        let groups = executionComponents([incoming, outgoing, unrelated, elsewhere], caseSensitive: true)
        #expect(groups.count == 3)
        #expect(groups.contains([incoming, outgoing]))
        #expect(groups.contains([unrelated]))
        #expect(groups.contains([elsewhere]))
    }

    @Test("Case folding follows the volume and canonical equivalents always share a dependency",
          arguments: [true, false])
    func spellingDependencies(_ caseSensitive: Bool) {
        let incoming = entry(1, "Source.mkv", "FILM.mkv")
        let outgoing = entry(2, "film.mkv", "Next.mkv")
        let groups = executionComponents([incoming, outgoing], caseSensitive: caseSensitive)
        #expect(groups == (caseSensitive ? [[incoming], [outgoing]] : [[incoming, outgoing]]))
        let composed = entry(3, "Old.mkv", "Café.mkv")
        let decomposed = entry(4, "Cafe\u{301}.mkv", "Archive.mkv")
        #expect(executionComponents([composed, decomposed], caseSensitive: caseSensitive) == [[composed, decomposed]])

        let caseOnly = entry(5, "A.mkv", "a.mkv")
        let normalizationOnly = entry(6, "Café.mkv", "Cafe\u{301}.mkv")
        #expect(executionComponents([caseOnly, normalizationOnly], caseSensitive: caseSensitive) == [[caseOnly], [normalizationOnly]])
    }

    @Test("A long reverse chain forms one component in the reviewed order")
    func reverseChain() throws {
        let chain = (0..<4096).map { index in
            entry(UInt64(index), "Clip-\(index).mkv", index == 0 ? "First.mkv" : "Clip-\(index - 1).mkv")
        }
        let groups = executionComponents(chain, caseSensitive: true)
        try #require(groups.count == 1)
        #expect(groups[0].map(\.id) == chain.map(\.id))
    }

    @Test("Creation order puts ancestors first and uses byte spelling to break depth ties")
    func directoryOrdering() {
        let first = PlannedDirectory(rootID: rootID, components: ["Alpha"], ancestorComponents: [], ancestorIdentity: identity(1))
        let next = PlannedDirectory(rootID: rootID, components: ["Zulu"], ancestorComponents: [], ancestorIdentity: identity(1))
        let season = PlannedDirectory(rootID: rootID, components: ["Alpha", "Season 01"], ancestorComponents: [], ancestorIdentity: identity(1))
        #expect([season, next, first].sorted(by: directoryCreationOrder) == [first, next, season])
    }

    @Test("Only missing destination parents reference prefixes under their own grant")
    func plannedDirectoryUsage() {
        let other = UUID()
        let season = RenameDestination(rootID: rootID, parentComponents: ["TV", "Café", "Season 01"], parentIdentity: nil)
        let foreign = RenameDestination(rootID: other, parentComponents: ["TV", "North"], parentIdentity: nil)
        let existing = RenameDestination(rootID: rootID, parentComponents: ["Movies"], parentIdentity: identity(3))
        let local = entry(1, "A.mkv", "First.mkv", parent: existing)
        let known = entry(2, "B.mkv", "Second.mkv", destination: existing)
        let usage = PlannedDirectoryUsage(entries: [
            local, known, entry(3, "C.mkv", "Third.mkv", destination: season),
            entry(4, "C.srt", "Third.srt", destination: season, kind: .sidecar),
            entry(5, "D.mkv", "Fourth.mkv", destination: foreign)
        ])
        func folder(_ root: UUID, _ path: [String]) -> PlannedDirectory {
            PlannedDirectory(rootID: root, components: path, ancestorComponents: [], ancestorIdentity: identity(1))
        }
        #expect(usage.contains(folder(rootID, ["TV"])))
        #expect(usage.contains(folder(rootID, ["TV", "Cafe\u{301}"])))
        #expect(usage.contains(folder(rootID, season.parentComponents)))
        #expect(!usage.contains(folder(rootID, ["TV", "Cafe"])))
        #expect(!usage.contains(folder(rootID, ["tv"])))
        #expect(!usage.contains(folder(rootID, ["TV/Café"])))
        #expect(!usage.contains(folder(rootID, ["Movies"])))
        #expect(!usage.contains(folder(rootID, foreign.parentComponents)))
        #expect(usage.contains(folder(other, foreign.parentComponents)))
        // An empty prefix is present only for a referenced root. Preflight rejects empty creations separately.
        #expect(usage.contains(folder(rootID, [])))
        #expect(!PlannedDirectoryUsage(entries: [local, known]).contains(folder(rootID, [])))
    }

    @Test("Deep directory usage keeps exact component boundaries at every level")
    func deepPlannedDirectoryUsage() {
        let path = (1...4096).map { "Level \($0)" }
        let target = RenameDestination(rootID: rootID, parentComponents: path, parentIdentity: nil)
        let usage = PlannedDirectoryUsage(entries: [entry(1, "A.mkv", "B.mkv", destination: target)])
        func contains(_ components: [String]) -> Bool {
            usage.contains(PlannedDirectory(rootID: rootID, components: components,
                ancestorComponents: [], ancestorIdentity: identity(1)))
        }
        #expect(contains(Array(path.prefix(2048))))
        #expect(contains(path))
        #expect(!contains(path + ["Another"]))
        #expect(!contains(Array(path.dropFirst())))
    }

    @Test("Directory keys use the physical ancestor and only the missing path components", arguments: [true, false])
    func plannedAliases(_ caseSensitive: Bool) {
        let first = PlannedDirectory(rootID: rootID, components: ["Library", "Café", "Season 01"],
            ancestorComponents: ["Library"], ancestorIdentity: identity(2))
        let alias = PlannedDirectory(rootID: UUID(), components: ["Cafe\u{301}", "Season 01"],
            ancestorComponents: [], ancestorIdentity: identity(2))
        let lower = PlannedDirectory(rootID: alias.rootID, components: ["café", "Season 01"],
            ancestorComponents: [], ancestorIdentity: identity(2))
        let other = PlannedDirectory(rootID: rootID, components: first.components,
            ancestorComponents: first.ancestorComponents, ancestorIdentity: identity(3))
        let key = plannedDirectoryKey(first, caseSensitive: caseSensitive)
        #expect(key.utf8.elementsEqual(plannedDirectoryKey(alias, caseSensitive: caseSensitive).utf8))
        #expect((key == plannedDirectoryKey(lower, caseSensitive: caseSensitive)) == !caseSensitive)
        #expect(key != plannedDirectoryKey(other, caseSensitive: caseSensitive))
    }

    @Test("Only the recorded root and complete directory address resolve a planned destination")
    func resolvePlannedFolder() throws {
        let folder = PlannedDirectory(rootID: rootID, components: ["Movies"], ancestorComponents: [], ancestorIdentity: identity(1))
        let destination = RenameDestination(rootID: rootID, parentComponents: folder.components, parentIdentity: nil)
        let group = UUID()
        let video = entry(1, "Old.mkv", "Film (2020).mkv", destination: destination, group: group,
                          metadata: .init(kind: .movie, title: "Film", year: 2020))
        let subtitle = entry(2, "Old.en.srt", "Film (2020).en.srt", destination: destination, group: group, kind: .sidecar)
        let existing = RenameDestination(rootID: rootID, parentComponents: ["TV"], parentIdentity: identity(3))
        let episode = entry(3, "Episode.mkv", "Episode.mkv", destination: existing)
        let local = entry(4, "Source.mkv", "Target.mkv")
        let plan = RenamePlan(rootID: rootID, rootIdentity: identity(1), generation: UUID(),
            entries: [video, subtitle, episode, local], plannedDirectories: [folder])
        try #require(plan.canApply)
        let digest = plan.digest
        let created = identity(4)
        let wrongRoot = directoryAddressKey(rootID: UUID(), components: folder.components)
        let wrongPath = directoryAddressKey(rootID: rootID, components: ["Movies", "Other"])
        #expect(throws: FileSystemError.self) {
            try resolvedEntries(plan: plan, directoryIdentities: [wrongRoot: created, wrongPath: created])
        }
        let resolved = try resolvedEntries(plan: plan, directoryIdentities: [folder.id: created])
        try #require(resolved.count == plan.entries.count)
        for (original, runtime) in zip(plan.entries.prefix(2), resolved.prefix(2)) {
            #expect(runtime.destinationParentIdentity == created)
            #expect(runtime.destinationParentComponents == original.destinationParentComponents)
            #expect(runtime.destinationRootID == original.destinationRootID)
            #expect(runtime.destinationLeaf == original.destinationLeaf)
            #expect(runtime.id == original.id && runtime.groupID == original.groupID)
            #expect(runtime.source == original.source && runtime.metadata == original.metadata)
            #expect(original.destinationParentIdentity == nil)
        }
        #expect(Array(resolved.suffix(2)) == [episode, local])
        #expect(plan.digest == digest && plan.validateDigest())
    }
}

extension ExecutionGroupTests {
    private func revision(_ n: Int, in folder: UInt64 = 1) -> CompanionRevision {
        CompanionRevision(identity: identity(folder), changeSeconds: 1, changeNanoseconds: Int64(n))
    }

    @Test("An arrival during or after an earlier group survives stamp updates", arguments: [true, false])
    func lateSubtitleAtGroupBoundary(_ duringMove: Bool) throws {
        let one = entry(1, "One.mkv", "New One.mkv")
        let two = entry(2, "Two.mkv", "New Two.mkv")
        let folder = sourceDirectory(one.source)
        let key = parentKey(one.source)
        let checks = CompanionCheckpoints(entries: [one, two])
        try checks.check(folder, revision: { revision(1) }, listing: { (["One.mkv", "Two.mkv"], []) })
        checks.didMove(in: key, revision: { revision(2) })
        checks.staged(one, in: [one])
        try checks.check(folder, revision: { revision(duringMove ? 3 : 2) }, listing: {
            (["One.tmp", "Two.mkv", "Two.en.srt"], [])
        })
        checks.didMove(in: key, revision: { revision(4) })
        checks.published(one)
        checks.finish([one])
        let next = duringMove ? 4 : 5
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(next) }, listing: {
                (["New One.mkv", "Two.mkv", "Two.en.srt"], [])
            })
        }
        // A failed check never authorizes the same stamp without reading it.
        try checks.check(folder, revision: { revision(next) }, listing: {
            (["New One.mkv", "Two.mkv", "New One.en.srt", "Two.en.srt"], [Data("Two.en.srt".utf8)])
        })
    }

    @Test("Removed sources, unstable readings and changed parent identities fail closed")
    func unsafeCompanionListing() throws {
        let first = entry(1, "A.mkv", "B.mkv")
        let second = entry(2, "A.mp4", "C.mp4")
        let checks = CompanionCheckpoints(entries: [first, second])
        let folder = sourceDirectory(first.source)
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(1) }, listing: { (["A.mkv", "A.en.srt"], []) })
        }
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(1, in: 2) }, listing: { (["A.mkv", "A.mp4"], []) })
        }
        var reads = 0
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { reads += 1; return revision(reads) },
                             listing: { (["A.mkv", "A.mp4"], []) })
        }
        try checks.check(folder, revision: { revision(1) }, listing: { (["A.mkv", "A.mp4"], []) })
    }

    @Test("A new source owner interrupts an active group even after its video has been staged",
          arguments: ["Film.mp4", "Film.en.m4v"])
    func lateSourceCompetition(_ other: String) throws {
        let video = entry(1, "Film.mkv", "Movie.mkv")
        let track = entry(2, "Film.en.srt", "Movie.en.srt", group: video.groupID, kind: .sidecar)
        let group = [video, track]
        let folder = sourceDirectory(video.source)
        let checks = CompanionCheckpoints(entries: group)
        try checks.check(folder, revision: { revision(1) }, listing: { (["Film.mkv", "Film.en.srt"], []) })
        checks.staged(video, in: group)
        checks.didMove(in: parentKey(video.source), revision: { revision(2) })
        let leaves = ["Stage.tmp", "Film.en.srt", other]
        try checks.check(folder, revision: { revision(3) }, listing: { (leaves, [Data(other.utf8)]) })
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(4) }, listing: { (leaves, []) })
        }
    }

    @Test("Resolve ownership separately for each physical parent, including a newly created target")
    func lateTargetCompetition() throws {
        let target = RenameDestination(rootID: rootID, parentComponents: ["Movies"], parentIdentity: identity(2))
        let video = entry(1, "Film.mkv", "Movie.mkv", destination: target)
        let track = entry(2, "Film.en.srt", "Movie.en.srt", destination: target, group: video.groupID, kind: .sidecar)
        let checks = CompanionCheckpoints(entries: [video, track])
        try checks.check(sourceDirectory(video.source), revision: { revision(1) }, listing: {
            (["Film.mkv", "Film.en.srt", "Movie.mp4"], [])
        })
        try checks.check(target, revision: { revision(1, in: 2) }, listing: { ([], []) })
        #expect(throws: FileSystemError.self) {
            try checks.check(target, revision: { revision(2, in: 2) }, listing: { (["Movie.mp4"], []) })
        }
    }

    @Test("Unrelated additions cannot reinterpret a transient owner of an already ambiguous subtitle")
    func unrelatedDirectoryChange() throws {
        let first = entry(1, "A.mkv", "B.mkv")
        let second = entry(2, "C.avi", "A.avi")
        let checks = CompanionCheckpoints(entries: [first, second])
        let folder = sourceDirectory(first.source)
        try checks.check(folder, revision: { revision(1) }, listing: {
            (["A.mkv", "A.mp4", "A.srt", "C.avi"], [])
        })
        checks.finish([first])
        try checks.check(folder, revision: { revision(2) }, listing: {
            (["B.mkv", "A.mp4", "A.srt", "C.avi", "Notes.txt", "Other.en.srt"], [])
        })
    }

    @Test("Custom video extensions still provide exact source evidence")
    func customMovieExtension() throws {
        let clip = entry(1, "Clip.mxf", "New Clip.mxf")
        let checks = CompanionCheckpoints(entries: [clip])
        try checks.check(sourceDirectory(clip.source), revision: { revision(1) }, listing: { (["Clip.mxf"], []) })
    }

    @Test("Recheck ownership while earlier members of the same group are hidden or already published")
    func midGroupChanges() throws {
        let movie = entry(1, "Film.mkv", "Final.mkv")
        let track = entry(2, "Film.en.srt", "Final.en.srt", group: movie.groupID, kind: .sidecar)
        let component = [track, movie]
        let checks = CompanionCheckpoints(entries: component)
        let folder = sourceDirectory(movie.source)
        try checks.check(folder, revision: { revision(1) }, listing: { (["Film.mkv", "Film.en.srt"], []) })
        checks.staged(track, in: component)
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(2) }, listing: { (["Film.mkv", "Film.fr.srt"], []) })
        }
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(3) }, listing: { (["Film.mkv", "Film.en.srt"], []) })
        }
        checks.staged(movie, in: component)
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(4) }, listing: { (["Final.mp4"], []) })
        }
        checks.published(track)
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(5) }, listing: { (["Final.en.srt", "Final.en.mp4"], []) })
        }
        try checks.check(folder, revision: { revision(6) }, listing: { (["Final.en.srt", "Other.mp4"], []) })
    }

    @Test("Known rename revisions avoid repeated directory scans")
    func boundedCompanionChecks() throws {
        let videos = (0..<1_000).map { entry(UInt64($0), "Clip \($0).mkv", "Result \($0).mkv") }
        let checks = CompanionCheckpoints(entries: videos)
        var reads = 0
        var names = videos.map(\.source.leafName)
        for (index, video) in videos.enumerated() {
            let key = parentKey(video.source)
            for _ in 0..<2 {
                try checks.check(sourceDirectory(video.source), revision: { revision(index) }, listing: {
                    reads += 1
                    return (names, [])
                })
            }
            names[index] = video.destinationLeaf
            checks.didMove(in: key, revision: { revision(index + 1) })
            checks.finish([video])
        }
        #expect(reads == 1)
    }

    @Test("A newly completed VobSub pair must stay with its existing owner")
    func incompleteVobSubBecomesOwned() throws {
        let movie = entry(1, "Old.mkv", "New.mkv")
        let checks = CompanionCheckpoints(entries: [movie])
        let folder = sourceDirectory(movie.source)
        try checks.check(folder, revision: { revision(1) }, listing: { (["Old.mkv", "Old.en.idx"], []) })
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(2) }, listing: {
                (["Old.mkv", "Old.en.idx", "Old.en.SUB"], [])
            })
        }
    }

    @Test("A reviewed stationary video can receive a corrected companion name")
    func unchangedPrimaryRetainsItsGroup() throws {
        let movie = entry(1, "Film.mkv", "Film.mkv")
        let captions = entry(2, "Film.en.srt", "Film.fr.srt", group: movie.groupID, kind: .sidecar)
        let entries = [movie, captions]
        let plan = RenamePlan(rootID: rootID, rootIdentity: identity(1), generation: UUID(), entries: entries)
        let folder = sourceDirectory(movie.source)
        let names = entries.map { $0.source.leafName }
        let inventory = names.map { DestinationOccupant(destination: folder, leafName: $0) }
        try #require(plan.canApply && RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: inventory).isEmpty)
        try CompanionCheckpoints(entries: entries).check(folder, revision: { revision(1) }, listing: { (names, []) })
    }

    @Test("A stationary movie cannot conceal a third half of a renamed VobSub pair",
          arguments: ["Film.en.SUB", "Film.fr.IDX"])
    func stationaryVideoPair(_ additional: String) throws {
        let movie = entry(1, "Film.mkv", "Film.mkv")
        let index = entry(2, "Film.en.idx", "Film.fr.idx", group: movie.groupID, kind: .sidecar)
        let subtitles = entry(3, "Film.en.sub", "Film.fr.sub", group: movie.groupID, kind: .sidecar)
        let entries = [movie, index, subtitles]
        let folder = sourceDirectory(movie.source)
        let names = entries.map(\.source.leafName)
        let checks = CompanionCheckpoints(entries: entries)
        try checks.check(folder, revision: { revision(1) }, listing: { (names, []) })
        let expanded = names + [additional]
        let inventory = expanded.map { DestinationOccupant(destination: folder, leafName: $0) }
        let plan = RenamePlan(rootID: rootID, rootIdentity: identity(1), generation: UUID(), entries: entries)
        let issues = RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: inventory)
        #expect(issues.map(\.code) == ["companionPair"])
        #expect(issues.first?.fileID == movie.groupID)
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(2) }, listing: { (expanded, []) })
        }
    }

    @Test("Two valid language suffixes cannot split an existing VobSub pair at a stationary movie")
    func splitVobSubDestination() {
        let movie = entry(1, "Film.mkv", "Film.mkv")
        let index = entry(2, "Film.en.idx", "Film.fr.idx", group: movie.groupID, kind: .sidecar)
        let subtitles = entry(3, "Film.en.sub", "Film.de.sub", group: movie.groupID, kind: .sidecar)
        let folder = sourceDirectory(movie.source)
        func liveIssues(_ entries: [RenameEntry]) -> [PlanIssue] {
            let plan = RenamePlan(rootID: rootID, rootIdentity: identity(1), generation: UUID(), entries: entries)
            let inventory = entries.map { DestinationOccupant(destination: folder, leafName: $0.source.leafName) }
            return RenamePlanner.liveCompanionIssues(for: plan, destinationOccupants: inventory)
        }

        // A previously grouped text .sub alone does not establish a VobSub pair.
        #expect(liveIssues([movie, subtitles]).isEmpty)
        let valid = entry(3, "Film.en.sub", "Film.fr.sub", group: movie.groupID, kind: .sidecar)
        #expect(liveIssues([valid, index, movie]).isEmpty)
        let otherIndex = entry(4, "Film.de.IDX", "Film.fr.IDX", group: movie.groupID, kind: .sidecar)
        let otherTrack = entry(5, "Film.de.SUB", "Film.fr.SUB", group: movie.groupID, kind: .sidecar)
        // Different case can avoid exact filename collisions on APFSX, but a
        // single output stem would still have four competing halves.
        #expect(liveIssues([movie, index, valid, otherTrack, otherIndex]).map(\.code) == ["companionPair"])
        let later = RenameDestination(rootID: rootID, parentComponents: ["Movies"], parentIdentity: nil)
        let elsewhere = entry(3, "Film.en.sub", "Film.fr.sub", destination: later, group: movie.groupID, kind: .sidecar)
        #expect(liveIssues([elsewhere, index, movie]).map(\.code) == ["companionPair"])
        let entries = [movie, index, subtitles]
        let issues = liveIssues(entries)
        #expect(issues.map(\.code) == ["companionPair"])
        #expect(issues.first?.fileID == movie.groupID)
        #expect(throws: FileSystemError.self) {
            try CompanionCheckpoints(entries: entries).check(folder, revision: { revision(1) },
                listing: { (entries.map(\.source.leafName), []) })
        }
    }

    @Test("A late track cannot switch to a future group's owner while its current movie is being staged")
    func delayedOwnerSwitch() throws {
        let original = entry(1, "First.en.mkv", "Third.mkv")
        let captions = entry(2, "First.en.de.srt", "Third.de.srt", group: original.groupID, kind: .sidecar)
        let incoming = entry(3, "Second.mp4", "First.mp4")
        let entries = [captions, original, incoming]
        let groups = executionComponents(entries, caseSensitive: true)
        try #require(groups == [[captions, original], [incoming]])
        let checks = CompanionCheckpoints(entries: entries)
        let folder = sourceDirectory(original.source)
        try checks.check(folder, revision: { revision(1) }, listing: { (entries.map { $0.source.leafName }, []) })
        checks.staged(captions, in: groups[0])
        // First.en.srt is an exact match now. It would silently become a
        // language track for the other movie after both groups finish.
        #expect(throws: FileSystemError.self) {
            try checks.check(folder, revision: { revision(2) }, listing: {
                (["First.en.srt", "First.en.mkv", "Second.mp4"], [])
            })
        }
    }
}
