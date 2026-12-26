import Foundation
import Testing
import ReelFinchDomain

@Suite("Frozen new-directory plans")
struct PlannedDirectoryTests {
    let fixtures = DomainFixtures()
    let targetRootID = UUID()
    private var rootIdentity: FileIdentity { fixtures.identity(inode: 20) }
    private var target: RenameDestination {
        .init(rootID: targetRootID, parentComponents: ["Movies", "Film (2020)"], parentIdentity: nil)
    }
    private var directories: [PlannedDirectory] {
        [["Movies"], ["Movies", "Film (2020)"]].map {
            .init(rootID: targetRootID, components: $0, ancestorComponents: [], ancestorIdentity: rootIdentity)
        }
    }

    @Test
    func `Future parents preserve same-name transfers and round-trip frozen creation intent`() throws {
        let plan = makePlan(directories: directories)
        let entry = try #require(plan.entries.first)
        #expect(plan.canApply)
        #expect(entry.destinationParentIdentity == nil)
        #expect(!entry.isUnchanged)
        #expect(plan.changedEntries.count == 1)
        #expect(plan.plannedDirectories == directories)
        let restored = try JSONDecoder().decode(RenamePlan.self, from: JSONEncoder().encode(plan))
        #expect(restored == plan)
        #expect(restored.validateDigest())
    }

    @Test(arguments: ["missingTarget", "missingPrefix", "unreferenced", "unsafe"])
    func `Incomplete unrelated and unsafe directory creation stays blocked`(failure: String) {
        var proposed = directories
        switch failure {
        case "missingTarget": proposed = []
        case "missingPrefix": proposed.removeFirst()
        case "unreferenced": proposed.append(.init(rootID: targetRootID, components: ["Unrelated"], ancestorComponents: [], ancestorIdentity: rootIdentity))
        default: proposed.append(.init(rootID: targetRootID, components: ["Package.app"], ancestorComponents: [], ancestorIdentity: rootIdentity))
        }
        let plan = makePlan(directories: proposed)
        #expect(!plan.canApply)
        #expect(!plan.issues.isEmpty)
    }

    @Test
    func `An existing occupant blocks a planned directory name`() {
        let parent = RenameDestination(rootID: targetRootID, parentComponents: [], parentIdentity: rootIdentity)
        let plan = makePlan(directories: directories, occupants: [.init(destination: parent, leafName: "Movies")])
        #expect(!plan.canApply)
        #expect(plan.issues.contains { $0.code == "directoryOccupied" })
    }

    @Test
    func `Proposed media names cannot collide with planned directories`() {
        let first = fixtures.file("first.mkv")
        let second = fixtures.file("second.mkv", inode: 101)
        let newFolder = "Film (2020).mkv"
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [first, second],
            selections: [first.id: .init(kind: .movie, title: "Film", year: 2020),
                         second.id: .init(kind: .movie, title: "Other", year: 2020)], selectedIDs: [first.id, second.id],
            destinations: [first.id: .init(rootID: targetRootID, parentComponents: [], parentIdentity: rootIdentity),
                           second.id: .init(rootID: targetRootID, parentComponents: [newFolder], parentIdentity: nil)],
            additionalRoots: [.init(id: targetRootID, identity: rootIdentity)],
            plannedDirectories: [.init(rootID: targetRootID, components: [newFolder], ancestorComponents: [], ancestorIdentity: rootIdentity)])
        #expect(!plan.canApply)
        #expect(plan.issues.contains { $0.code == "directoryFileCollision" && $0.fileID == first.id })
    }

    @Test
    func `Changing a planned directory invalidates the canonical digest`() throws {
        let plan = makePlan(directories: directories)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any])
        var planned = try #require(object["plannedDirectories"] as? [[String: Any]])
        planned[0]["components"] = ["Other"]
        object["plannedDirectories"] = planned
        let changed = try JSONDecoder().decode(RenamePlan.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(!changed.validateDigest())
        #expect(!changed.canApply)
    }

    @Test
    func `Read-only comparison can show future paths without granting confirmation`() throws {
        let file = fixtures.file("Film.2020.mkv")
        let rows = ReadOnlyNamePreview.make(files: [file], selections: [:], selectedIDs: [file.id], policy: NamingPolicy(),
            rootIdentity: fixtures.identity(inode: 2), destinations: [file.id: target],
            additionalRoots: [.init(id: targetRootID, identity: rootIdentity)], plannedDirectories: directories)
        let row = try #require(rows.first)
        #expect(row.destinationRelativePath == "Movies/Film (2020)/Film (2020).mkv")
        #expect(row.issues.isEmpty && row.usesFilenameHints)
        #expect(row.isUnchanged == false)
        #expect(!fixtures.plan(files: [file], selections: [:]).canApply)
    }

    private func makePlan(directories: [PlannedDirectory], occupants: [DestinationOccupant] = []) -> RenamePlan {
        let file = fixtures.file("Film (2020).mkv")
        return RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2), generation: fixtures.generation,
            files: [file], selections: [file.id: .init(kind: .movie, title: "Film", year: 2020)], selectedIDs: [file.id],
            destinations: [file.id: target], additionalRoots: [.init(id: targetRootID, identity: rootIdentity)],
            destinationOccupants: occupants, plannedDirectories: directories)
    }
}
