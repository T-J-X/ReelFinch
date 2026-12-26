import Foundation
import Testing
import ReelFinchDomain

@Suite("Existing destination directory planning")
struct DestinationPlanningTests {
    let fixtures = DomainFixtures()
    let destinationRootID = UUID()

    @Test
    func `The same filename in another directory is a real transfer`() throws {
        let source = fixtures.file("Film (2020).mkv")
        let target = destination()
        let plan = plan(files: [source], destinations: [source.id: target])
        let entry = try #require(plan.entries.first)
        #expect(plan.canApply)
        #expect(plan.changedEntries.count == 1)
        #expect(!entry.isUnchanged)
        #expect(entry.source == source)
        #expect(entry.destinationRootID == destinationRootID)
        #expect(entry.destinationParentIdentity == target.parentIdentity)
        #expect(entry.destinationRelativeComponents == ["Movies", "Film (2020).mkv"])
        #expect(entry.destinationRelativePath == "Movies/Film (2020).mkv")
    }

    @Test
    func `Overlapping grants to the same physical parent remain unchanged`() throws {
        let source = fixtures.file("Film (2020).mkv")
        let target = RenameDestination(rootID: destinationRootID, parentComponents: [], parentIdentity: source.parentIdentity)
        let plan = plan(files: [source], destinations: [source.id: target], destinationRootIdentity: source.parentIdentity)
        let entry = try #require(plan.entries.first)
        #expect(plan.issues.isEmpty)
        #expect(entry.isUnchanged)
        #expect(!plan.canApply)
    }

    @Test
    func `Companions inherit the primary destination and exact suffix`() {
        let video = fixtures.file("Film.2020.mkv")
        let subtitle = fixtures.file("Film.2020.en.forced.SRT", kind: .sidecar, inode: 101)
        let target = destination()
        let ignoredSidecarTarget = RenameDestination(rootID: destinationRootID, parentComponents: ["Other"],
                                                     parentIdentity: fixtures.identity(inode: 31))
        let plan = plan(files: [video, subtitle], destinations: [video.id: target, subtitle.id: ignoredSidecarTarget])
        #expect(plan.canApply)
        #expect(plan.entries.count == 2)
        #expect(plan.entries.allSatisfy { $0.destination == target })
        #expect(plan.entries.first { $0.source.id == subtitle.id }?.destinationRelativePath == "Movies/Film (2020).en.forced.SRT")
    }

    @Test
    func `Destination inventories block every occupied name regardless of entry type`() {
        let source = fixtures.file("Film.2020.mkv")
        let target = destination()
        let occupied = DestinationOccupant(destination: target, leafName: "Film (2020).mkv")
        let plan = plan(files: [source], destinations: [source.id: target], occupants: [occupied])
        #expect(!plan.canApply)
        #expect(plan.issues.contains { $0.code == "occupied" && $0.fileID == source.id })
    }

    @Test
    func `Two source folders cannot converge on one equivalent destination`() {
        let first = fixtures.file("first.mkv", folder: ["One"])
        let second = fixtures.file("second.mkv", folder: ["Two"], inode: 101)
        let target = destination()
        let plan = plan(files: [first, second], destinations: [first.id: target, second.id: target])
        #expect(!plan.canApply)
        #expect(Set(plan.issues.filter { $0.code == "collision" }.compactMap(\.fileID)) == [first.id, second.id])
    }

    @Test
    func `Different grant IDs do not conceal one physical destination collision`() throws {
        let first = fixtures.file("first.mkv")
        let second = fixtures.file("second.mkv", inode: 101)
        let otherRootID = UUID()
        let target = destination()
        let alias = RenameDestination(rootID: otherRootID, parentComponents: [], parentIdentity: target.parentIdentity)
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [first, second], selections: [first.id: metadata, second.id: metadata],
            selectedIDs: [first.id, second.id], destinations: [first.id: target, second.id: alias],
            additionalRoots: [RenameRoot(id: destinationRootID, identity: fixtures.identity(inode: 20)),
                              RenameRoot(id: otherRootID, identity: try #require(target.parentIdentity))])
        #expect(!plan.canApply)
        #expect(plan.issues.filter { $0.code == "collision" }.count == 2)
    }

    @Test(arguments: [false, true])
    func `Only the exact selected source location may vacate an occupied name`(hasCaseVariantOccupant: Bool) {
        let source = fixtures.file("Film (2020).mkv")
        let target = RenameDestination(rootID: fixtures.rootID, parentComponents: [], parentIdentity: source.parentIdentity)
        var occupants = [DestinationOccupant(destination: target, leafName: source.leafName)]
        if hasCaseVariantOccupant { occupants.append(DestinationOccupant(destination: target, leafName: "film (2020).mkv")) }
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [source],
            selections: [source.id: MetadataSelection(kind: .movie, title: "FILM", year: 2020)], selectedIDs: [source.id],
            destinations: [source.id: target], destinationOccupants: occupants)
        #expect(plan.canApply == !hasCaseVariantOccupant)
        #expect(plan.issues.contains { $0.code == "occupied" } == hasCaseVariantOccupant)
    }

    @Test
    func `Declared roots retain mixed source locations for inverse planning`() {
        let original = fixtures.file("original.mkv")
        let transferred = FileSnapshot(rootID: destinationRootID, relativeComponents: ["Movies", "moved.mkv"],
            identity: fixtures.identity(inode: 101), parentIdentity: fixtures.identity(inode: 30), kind: .video)
        let restore = RenameDestination(rootID: fixtures.rootID, parentComponents: [], parentIdentity: original.parentIdentity)
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [original, transferred],
            selections: [original.id: MetadataSelection(kind: .movie, title: "Original", year: 2020),
                         transferred.id: MetadataSelection(kind: .movie, title: "Restored", year: 2020)],
            selectedIDs: [original.id, transferred.id], destinations: [transferred.id: restore],
            additionalRoots: [RenameRoot(id: destinationRootID, identity: fixtures.identity(inode: 20))])
        #expect(plan.canApply)
        #expect(Set(plan.entries.map(\.source.rootID)) == [fixtures.rootID, destinationRootID])
        #expect(plan.identityForRoot(fixtures.rootID) == fixtures.identity(inode: 2))
        #expect(plan.identityForRoot(destinationRootID) == fixtures.identity(inode: 20))
    }

    @Test(arguments: ["missingRoot", "parentTraversal", "crossVolume"])
    func `Unbound unsafe or cross-volume destinations remain blocked`(failure: String) {
        let source = fixtures.file("Film.2020.mkv")
        let device: UInt64 = failure == "crossVolume" ? 2 : 1
        let target = RenameDestination(rootID: destinationRootID,
            parentComponents: failure == "parentTraversal" ? ["..", "Movies"] : ["Movies"],
            parentIdentity: fixtures.identity(inode: 30, device: device))
        let roots = failure == "missingRoot" ? [] : [RenameRoot(id: destinationRootID, identity: fixtures.identity(inode: 20, device: device))]
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [source],
            selections: [source.id: MetadataSelection(kind: .movie, title: "Film", year: 2020)], selectedIDs: [source.id],
            destinations: [source.id: target], additionalRoots: roots)
        #expect(!plan.canApply)
        let expected = failure == "missingRoot" ? "destinationRoot" : (failure == "parentTraversal" ? "destinationPath" : "destinationVolume")
        #expect(plan.issues.contains { $0.code == expected })
    }

    @Test
    func `Destination roots and paths survive encoding with a valid digest`() throws {
        let source = fixtures.file("Film.2020.mkv")
        let plan = plan(files: [source], destinations: [source.id: destination()])
        let restored = try JSONDecoder().decode(RenamePlan.self, from: JSONEncoder().encode(plan))
        #expect(restored == plan)
        #expect(restored.validateDigest())
        #expect(restored.entries.first?.destination == destination())
        #expect(restored.additionalRoots == [RenameRoot(id: destinationRootID, identity: fixtures.identity(inode: 20))])
    }

    @Test
    func `Empty additional roots retain the legacy encoding`() throws {
        let plan = RenamePlan(rootID: fixtures.rootID, generation: fixtures.generation, entries: [], additionalRoots: [])
        #expect(plan.additionalRoots == nil)
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any])
        #expect(object["additionalRoots"] == nil)
        #expect(plan.validateDigest())
    }

    @Test
    func `Duplicate root declarations fail closed`() {
        let source = fixtures.file("Film.2020.mkv")
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [source],
            selections: [source.id: MetadataSelection(kind: .movie, title: "Film", year: 2020)], selectedIDs: [source.id],
            additionalRoots: [RenameRoot(id: fixtures.rootID, identity: fixtures.identity(inode: 99))])
        #expect(!plan.canApply)
        #expect(plan.issues.contains { $0.code == "duplicateRoot" })
        #expect(plan.identityForRoot(fixtures.rootID) == nil)
    }

    private func destination() -> RenameDestination {
        RenameDestination(rootID: destinationRootID, parentComponents: ["Movies"], parentIdentity: fixtures.identity(inode: 30))
    }

    private func plan(files: [FileSnapshot], destinations: [UUID: RenameDestination],
                      occupants: [DestinationOccupant] = [], destinationRootIdentity: FileIdentity? = nil) -> RenamePlan {
        let primaryFiles = files.filter { $0.kind != .sidecar }
        let metadata = MetadataSelection(kind: .movie, title: "Film", year: 2020)
        return RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: files,
            selections: Dictionary(uniqueKeysWithValues: primaryFiles.map { ($0.id, metadata) }),
            selectedIDs: Set(primaryFiles.map(\.id)), destinations: destinations,
            additionalRoots: [RenameRoot(id: destinationRootID, identity: destinationRootIdentity ?? fixtures.identity(inode: 20))],
            destinationOccupants: occupants)
    }
}
