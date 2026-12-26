import Foundation
import Testing
import ReelFinchDomain

@Suite("Synthetic naming measurement")
struct DomainPerformanceTests {
    @Test
    func `10,000 file mixed media and sidecar preview remains complete`() {
        let fixtures = DomainFixtures()
        var files: [FileSnapshot] = []
        var selections: [UUID: MetadataSelection] = [:]
        var selectedIDs: Set<UUID> = []
        files.reserveCapacity(10_000)
        for index in 0..<5_000 {
            let original = "Fixture.\(index).2020.1080p"
            let video = fixtures.file(original + ".mkv", inode: UInt64(100 + index * 2))
            let sidecar = fixtures.file(original + ".en.forced.srt", kind: .sidecar, inode: UInt64(101 + index * 2))
            files.append(contentsOf: [video, sidecar])
            selections[video.id] = MetadataSelection(kind: .movie, title: "Fixture \(index)", year: 2020)
            selectedIDs.insert(video.id)
        }
        let parseStart = ContinuousClock.now
        let parsed = files.filter { $0.kind == .video }.map { FilenameParser.parse($0.leafName) }
        let parseDuration = parseStart.duration(to: .now)
        let planStart = ContinuousClock.now
        let plan = RenamePlanner.plan(rootID: fixtures.rootID, generation: fixtures.generation,
                                      files: files, selections: selections, selectedIDs: selectedIDs)
        let planDuration = planStart.duration(to: .now)
        #expect(parsed.count == 5_000)
        #expect(parsed.allSatisfy { $0.year == 2020 && $0.kind == .movie })
        #expect(plan.entries.count == 10_000)
        #expect(plan.issues.isEmpty)
        #expect(plan.validateDigest())
        #expect(plan.entries.filter { $0.source.kind == .sidecar }.allSatisfy { $0.destinationLeaf.hasSuffix(".en.forced.srt") })
        print("REELFINCH_DOMAIN_MEASUREMENT files=10000 videos=5000 sidecars=5000 parse=\(parseDuration) planIncludingDigest=\(planDuration)")
    }
}
