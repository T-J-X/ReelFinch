import Foundation
import Testing
import ReelFinchDomain

@Suite("Jellyfin movie versions use the actual destination parent")
struct JellyfinVersionParentTests {
    let fixtures = DomainFixtures()
    let destinationRootID = UUID()
    let annotatedParent = "Film (2020) [tmdbid-42]"

    @Test(arguments: [("Film (2020)", true), ("Film (2020) [tmdbid-42]", false), ("Another Film (2020)", false)])
    func `In-place versions are checked against the scanned parent`(parent: String, permitted: Bool) throws {
        let file = fixtures.file("source.mkv", folder: [parent])
        let plan = plan(file, metadata: movie())
        let entry = try #require(plan.entries.first)
        #expect(plan.canApply == permitted)
        #expect(versionIssues(plan).isEmpty == permitted)
        #expect(entry.destination == nil)
        #expect(entry.source == file)
        #expect(entry.destinationLeaf == "Film (2020) - Director's Cut.mkv")
        #expect(versionIssues(plan).allSatisfy { $0.fileID == file.id })
    }

    @Test(arguments: [0, 1, 2, 3])
    func `An in-place granted root needs its own actual directory name`(context: Int) {
        let file = fixtures.file("source.mkv")
        let names: [UUID: String]
        switch context {
        case 0: names = [fixtures.rootID: "Film (2020)"]
        case 1: names = [fixtures.rootID: annotatedParent]
        case 2: names = [destinationRootID: "Film (2020)"]
        default: names = [:]
        }
        let plan = plan(file, metadata: movie(), rootNames: names)
        #expect(plan.canApply == (context == 0))
        #expect(versionIssues(plan).isEmpty == (context == 0))
        #expect(plan.entries.count == 1)
    }

    @Test(arguments: [false, true])
    func `A direct root destination uses the destination grant name instead of the source`(matching: Bool) {
        let file = fixtures.file("source.mkv", folder: ["Film (2020)"])
        let destination = target([])
        let names = [fixtures.rootID: "Film (2020)", destinationRootID: matching ? "Film (2020)" : annotatedParent]
        let plan = plan(file, metadata: movie(), destination: destination, rootNames: names)
        #expect(plan.canApply == matching)
        #expect(versionIssues(plan).isEmpty == matching)
        #expect(plan.entries.first?.destination == destination)
    }

    @Test
    func `A direct nested destination uses its last component before the root name`() {
        let file = fixtures.file("source.mkv", folder: ["Unrelated Source"])
        let destination = target(["Movies", "Film (2020)"])
        let plan = plan(file, metadata: movie(), destination: destination,
                        rootNames: [fixtures.rootID: "Wrong Source", destinationRootID: "Wrong Destination"])
        #expect(plan.canApply)
        #expect(plan.issues.isEmpty)
        #expect(plan.entries.first?.destination == destination)
    }

    @Test(arguments: [false, true])
    func `A selected annotated movie root qualifies only the actual matching custom leaf`(custom: Bool) throws {
        let file = fixtures.file("source.mkv")
        let metadata = movie()
        let organization = LibraryOrganization.plan(files: [file], selections: [file.id: metadata], selectedIDs: [file.id],
            preset: .jellyfin, root: destinationRoot, rootPathComponents: ["Media", "Movies", annotatedParent],
            directories: [directory([], names: [])])
        #expect(organization.issues.isEmpty)
        let path = try #require(organization.requestedPaths[file.id])
        #expect(path.isEmpty)
        let policy = custom ? annotatedPolicy : NamingPreset.jellyfin.policy
        let plan = plan(file, metadata: metadata, policy: policy, destination: target(path),
                        rootNames: [destinationRootID: annotatedParent])
        #expect(plan.canApply == custom)
        #expect(versionIssues(plan).isEmpty == custom)
        #expect(plan.entries.first?.destinationParentComponents == [])
    }

    @Test(arguments: [false, true])
    func `An existing annotated child is reused before checking the rendered version`(custom: Bool) throws {
        let file = fixtures.file("source.mkv")
        let metadata = movie()
        let path = ["Movies", annotatedParent]
        let organization = LibraryOrganization.plan(files: [file], selections: [file.id: metadata], selectedIDs: [file.id],
            preset: .jellyfin, root: destinationRoot, rootPathComponents: ["Media"],
            directories: [directory([], names: ["Movies"]), directory(["Movies"], names: [annotatedParent], inode: 21),
                          directory(path, names: [], inode: 22)])
        #expect(organization.issues.isEmpty)
        #expect(organization.requestedPaths[file.id] == path)
        let plan = plan(file, metadata: metadata, policy: custom ? annotatedPolicy : NamingPreset.jellyfin.policy,
                        destination: target(path))
        #expect(plan.canApply == custom)
        #expect(versionIssues(plan).isEmpty == custom)
        #expect(plan.entries.first?.destinationParentComponents == path)
    }

    @Test
    func `Reviewed missing movie folders qualify without an existing parent identity`() {
        let file = fixtures.file("source.mkv")
        let metadata = movie()
        let organization = LibraryOrganization.plan(files: [file], selections: [file.id: metadata], selectedIDs: [file.id],
            preset: .jellyfin, root: destinationRoot, rootPathComponents: ["Movies"],
            directories: [directory([], names: [])])
        #expect(organization.issues.isEmpty)
        #expect(organization.requestedPaths[file.id] == ["Film (2020)"])
        let destination = RenameDestination(rootID: destinationRootID, parentComponents: ["Film (2020)"], parentIdentity: nil)
        let created = PlannedDirectory(rootID: destinationRootID, components: ["Film (2020)"], ancestorComponents: [],
                                       ancestorIdentity: destinationRoot.identity)
        let plan = plan(file, metadata: metadata, destination: destination, directories: [created])
        #expect(plan.canApply)
        #expect(plan.issues.isEmpty)
        #expect(plan.plannedDirectories == [created])
    }

    @Test(arguments: [
        ("{title}{edition}", false),
        ("{title} ({year}){edition}", true),
        ("{title} ({year})X{edition}", false),
        ("{title} ({year}) [tmdbid-42]{edition}", false)
    ])
    func `Custom versions must reproduce the whole actual folder followed by the separator`(template: String, permitted: Bool) {
        let file = fixtures.file("source.mkv", folder: ["Film (2020)"])
        let policy = NamingPolicy(movieTemplate: .init(source: template), preset: .jellyfin)
        let plan = plan(file, metadata: movie(), policy: policy)
        #expect(plan.canApply == permitted)
        #expect(versionIssues(plan).isEmpty == permitted)
    }

    @Test(arguments: [
        ("Film", "film (2020)", false),
        ("Café", "Café (2020)", true),
        ("Cafe\u{301}", "Café (2020)", true),
        ("Café", "Cafe\u{301} (2020)", false),
        ("CAFÉ", "Café (2020)", false)
    ])
    func `Parent case and Unicode byte spelling are never silently repaired`(title: String, parent: String, permitted: Bool) {
        let file = fixtures.file("source.mkv", folder: [parent])
        let metadata = movie(title: title)
        let plan = plan(file, metadata: metadata)
        #expect(plan.canApply == permitted)
        #expect(versionIssues(plan).isEmpty == permitted)
        #expect(plan.entries.first?.source.parentComponents == [parent])
    }

    @Test(arguments: ["Film (2020)", "Film (2020) - ", "Film (2020)X - Cut"])
    func `The public validation helper requires an exact boundary and a nonempty version label`(basename: String) throws {
        let fileID = UUID()
        let issue = try #require(RenamePlanner.jellyfinMovieVersionIssue(destinationBasename: basename,
            metadata: movie(), policy: NamingPreset.jellyfin.policy, parentDirectoryName: "Film (2020)", fileID: fileID))
        #expect(issue.code == "jellyfinVersionParent")
        #expect(issue.fileID == fileID)
    }

    @Test(arguments: [NamingPreset.standard, .plex])
    func `Other profiles do not require Jellyfin parent context`(preset: NamingPreset) {
        let file = fixtures.file("source.mkv")
        let plan = plan(file, metadata: movie(), policy: preset.policy)
        #expect(plan.canApply)
        #expect(versionIssues(plan).isEmpty)
    }

    @Test(arguments: [
        MetadataSelection(kind: .episode, title: "Series", year: 2020, season: 1,
            episodes: [.init(number: 2, title: "Second")], edition: "Extra"),
        MetadataSelection(kind: .music, title: "Track", edition: "Extra", music: .init(trackNumber: 3))
    ])
    func `Episode and music filenames retain their own naming rules`(metadata: MetadataSelection) {
        let file = fixtures.file(metadata.kind == .music ? "source.flac" : "source.mkv",
                                 kind: metadata.kind == .music ? .audio : .video)
        let plan = plan(file, metadata: metadata)
        #expect(plan.canApply)
        #expect(plan.issues.isEmpty)
    }

    @Test(arguments: [nil, "", "   "] as [String?])
    func `Movies without an edition do not require version parent context`(edition: String?) {
        let file = fixtures.file("source.mkv")
        let plan = plan(file, metadata: movie(edition: edition))
        #expect(plan.canApply)
        #expect(versionIssues(plan).isEmpty)
    }

    @Test
    func `Custom omission of the optional edition token remains ordinary naming`() {
        let file = fixtures.file("source.mkv")
        let policy = NamingPolicy(movieTemplate: .init(source: "{title} ({year})"), preset: .jellyfin)
        let plan = plan(file, metadata: movie(), policy: policy)
        #expect(plan.canApply)
        #expect(plan.issues.isEmpty)
        #expect(plan.entries.first?.destinationLeaf == "Film (2020).mkv")
    }

    @Test
    func `The primary issue retains reviewed companions without changing source or destination`() {
        let video = fixtures.file("source.mkv", folder: [annotatedParent])
        let subtitle = fixtures.file("source.en.forced.SRT", folder: [annotatedParent], kind: .sidecar, inode: 101)
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2),
            generation: fixtures.generation, files: [video, subtitle], selections: [video.id: movie()],
            selectedIDs: [video.id], policy: NamingPreset.jellyfin.policy)
        #expect(!plan.canApply)
        #expect(versionIssues(plan).count == 1)
        #expect(versionIssues(plan).first?.fileID == video.id)
        #expect(plan.entries.count == 2)
        #expect(plan.entries.first { $0.source.id == subtitle.id }?.destinationLeaf == "Film (2020) - Director's Cut.en.forced.SRT")
        #expect(plan.entries.allSatisfy { $0.destination == nil })
        #expect(plan.validateDigest())
    }

    @Test
    func `Valid parent prefixes still preserve no-overwrite collisions`() {
        let file = fixtures.file("source.mkv")
        let destination = target(["Film (2020)"])
        let occupant = DestinationOccupant(destination: destination, leafName: "Film (2020) - Director's Cut.mkv")
        let plan = plan(file, metadata: movie(), destination: destination, occupants: [occupant])
        #expect(!plan.canApply)
        #expect(versionIssues(plan).isEmpty)
        #expect(plan.issues.contains { $0.code == "occupied" && $0.fileID == file.id })
    }

    @Test
    func `Unneeded root name context does not change canonical plan data or encoding`() throws {
        let file = fixtures.file("source.mkv", folder: ["Film (2020)"])
        let withoutNames = plan(file, metadata: movie())
        let withNames = plan(file, metadata: movie(), rootNames: [fixtures.rootID: "Unrelated Root"])
        let aligned = RenamePlan(id: withoutNames.id, rootID: withNames.rootID, rootIdentity: withNames.rootIdentity,
            generation: withNames.generation, entries: withNames.entries, issues: withNames.issues, policy: withNames.policy,
            createdAt: withoutNames.createdAt, additionalRoots: withNames.additionalRoots, plannedDirectories: withNames.plannedDirectories)
        #expect(aligned.digest == withoutNames.digest)
        #expect(aligned.validateDigest())
        let encoded = try JSONEncoder().encode(aligned)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["rootDirectoryNames"] == nil)
        #expect(try JSONDecoder().decode(RenamePlan.self, from: encoded).validateDigest())
    }

    private var destinationRoot: RenameRoot {
        RenameRoot(id: destinationRootID, identity: fixtures.identity(inode: 20))
    }

    private var annotatedPolicy: NamingPolicy {
        NamingPolicy(movieTemplate: .init(source: "{title} ({year}) [tmdbid-42]{edition}"), preset: .jellyfin)
    }

    private func movie(title: String = "Film", edition: String? = "Director's Cut") -> MetadataSelection {
        .init(kind: .movie, title: title, year: 2020, edition: edition,
              provenance: .catalog(identity: .init(provider: .tmdb, kind: .movie, recordID: "42"),
                                   retrievedAt: Date(timeIntervalSince1970: 1_700_000_000)))
    }

    private func target(_ components: [String]) -> RenameDestination {
        .init(rootID: destinationRootID, parentComponents: components,
              parentIdentity: components.isEmpty ? destinationRoot.identity : fixtures.identity(inode: 22))
    }

    private func directory(_ components: [String], names: [String], inode: UInt64 = 20) -> LibraryDirectorySnapshot {
        .init(destination: .init(rootID: destinationRootID, parentComponents: components,
                                parentIdentity: fixtures.identity(inode: inode)), occupantNames: names)
    }

    private func plan(_ file: FileSnapshot, metadata: MetadataSelection,
                      policy: NamingPolicy = NamingPreset.jellyfin.policy,
                      destination: RenameDestination? = nil, rootNames: [UUID: String] = [:],
                      directories: [PlannedDirectory] = [], occupants: [DestinationOccupant] = []) -> RenamePlan {
        RenamePlanner.plan(rootID: fixtures.rootID, rootIdentity: fixtures.identity(inode: 2), generation: fixtures.generation,
            files: [file], selections: [file.id: metadata], selectedIDs: [file.id], policy: policy,
            destinations: destination.map { [file.id: $0] } ?? [:],
            additionalRoots: destination == nil ? [] : [destinationRoot], destinationOccupants: occupants,
            plannedDirectories: directories, rootDirectoryNames: rootNames)
    }

    private func versionIssues(_ plan: RenamePlan) -> [PlanIssue] {
        plan.issues.filter { $0.code == "jellyfinVersionParent" }
    }
}
