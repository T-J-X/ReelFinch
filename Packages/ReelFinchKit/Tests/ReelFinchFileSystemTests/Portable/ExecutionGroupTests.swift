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

    @Test("Swaps and longer cycles stage together and leave independent work separate", arguments: [2, 3, 9])
    func cycles(_ length: Int) {
        let cycle = (0..<length).map { index in
            entry(UInt64(index), "Movie-\(index).mkv", "Movie-\((index + 1) % length).mkv")
        }
        let other = entry(100, "Zebra.mkv", "Zebra (2020).mkv")
        let groups = executionComponents([other] + cycle, caseSensitive: true)
        #expect(groups == [cycle, [other]])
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
