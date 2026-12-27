import Foundation
import ReelFinchDomain

/// A change signal from an already held directory. A stamp never grants access.
struct CompanionRevision: Equatable {
    let identity: FileIdentity
    let changeSeconds: Int64
    let changeNanoseconds: Int64
}

/// Owned synchronously by one Apply operation. Undo and recovery use the
/// original journaled locations, including layouts predating these rules.
final class CompanionCheckpoints {
    typealias Listing = (leaves: [String], directories: Set<Data>)
    private var participants: [String: [RenameEntry]] = [:]
    private enum Position { case staged, published, finished }
    private var positions: [UUID: Position] = [:]
    private var active: Set<UUID> = []
    private var verified: [String: CompanionRevision] = [:]
    private var recheckAfterGroup: Set<String> = []
    private var otherNames: [String: OtherMedia] = [:]

    init(entries: [RenameEntry]) {
        let trackGroups = Set(entries.lazy.filter { $0.source.kind == .sidecar && !$0.isUnchanged }.map(\.groupID))
        for entry in entries where entry.source.kind == .video || entry.source.kind == .sidecar {
            // A stationary movie can still be the reviewed owner of a renamed track.
            guard !entry.isUnchanged || (entry.source.kind == .video && trackGroups.contains(entry.groupID)) else { continue }
            let source = parentKey(entry.source)
            participants[source, default: []].append(entry)
            if let identity = entry.destinationParentIdentity {
                let destination = directoryKey(identity)
                if source != destination { participants[destination, default: []].append(entry) }
            }
        }
    }

    func check(_ folder: RenameDestination, revision: () throws -> CompanionRevision,
               listing: () throws -> Listing) throws {
        guard let expected = folder.parentIdentity else { throw FileSystemError.failure("Missing folder identity.") }
        let key = directoryKey(expected)
        guard let entries = participants[key] else { return }
        let before = try revision()
        guard expected.matchesObject(before.identity, allowDeviceChange: true) else {
            throw FileSystemError.failure("A folder changed before its rename group.")
        }
        guard verified[key] != before else { return }
        verified[key] = nil
        let names = try listing()
        guard try revision() == before else {
            throw FileSystemError.failure("A folder changed while checking subtitles. Rescan before renaming.")
        }
        // Separate exact file presence from association rules. The scanner
        // can accept a custom movie extension outside the default list.
        var unclaimed = Set(names.leaves.map { Data($0.utf8) }).subtracting(names.directories)
        var pending: [RenameEntry] = []
        var hidden: Set<Data> = []
        var installed: Set<Data> = []
        for entry in entries {
            let position = positions[entry.id]
            if position != .finished { pending.append(entry) }
            if position == .staged || position == .published {
                if parentKey(entry.source) == key { hidden.insert(Data(entry.source.leafName.utf8)) }
                if position == .staged { continue }
            }
            let moved = position != nil
            let parent = moved ? entry.destinationParentIdentity : entry.source.parentIdentity
            guard let parent, directoryKey(parent) == key else { continue }
            // A vanished participant must not act as a phantom owner.
            let leaf = Data((moved ? entry.destinationLeaf : entry.source.leafName).utf8)
            guard unclaimed.remove(leaf) != nil else {
                throw FileSystemError.failure("A reviewed media file disappeared or changed name. Rescan before renaming.")
            }
            if position == .published { installed.insert(leaf) }
        }
        guard hidden.isDisjoint(with: unclaimed) else {
            throw FileSystemError.failure("Another item appeared under a staged filename. Check the group in History.")
        }
        let other = OtherMedia(unclaimed)
        if otherNames[key] != other {
            // The planner projects all pending sources through their reviewed
            // moves. Omit this group's already-published destinations so that
            // a partial publication cannot count its own video twice.
            let occupants = other.occupants(in: folder, replacing: otherNames[key], names: names, installed: installed)
            let issues = RenamePlanner.liveCompanionIssues(for: pending, destinationOccupants: occupants)
            if let issue = issues.first(where: { active.isEmpty || ($0.fileID.map(active.contains) ?? true) }) {
                throw FileSystemError.failure(issue.message)
            }
            if issues.isEmpty {
                otherNames[key] = other
            } else {
                // A replacement owner can be reported only against the incoming
                // movie. Check the active group alone for abandonment before
                // allowing a genuinely unrelated later conflict to wait.
                let movingNow = pending.filter { active.contains($0.source.id) || active.contains($0.groupID) }
                if let issue = RenamePlanner.liveCompanionIssues(for: movingNow, destinationOccupants: occupants).first {
                    throw FileSystemError.failure(issue.message)
                }
                recheckAfterGroup.insert(key)
            }
        }
        verified[key] = before
    }

    private struct OtherMedia: Equatable {
        private var videos: Set<Data> = []
        private var tracks: Set<Data> = []

        init(_ names: Set<Data>) {
            for name in names {
                let ext = (String(decoding: name, as: UTF8.self) as NSString).pathExtension.lowercased()
                if SidecarAssociator.videoExtensions.contains(ext) { videos.insert(name) }
                if SidecarAssociator.sidecarExtensions.contains(ext) { tracks.insert(name) }
            }
        }

        func occupants(in folder: RenameDestination, replacing previous: Self?,
                       names: Listing, installed: Set<Data>) -> [DestinationOccupant] {
            // A new, unrelated track must not reinterpret a previously
            // ambiguous subtitle at a point between independent groups.
            let onlyTracks = previous?.videos == videos
            var changedPairs: Set<Data> = []
            if let previous, onlyTracks {
                for bytes in previous.tracks.symmetricDifference(tracks) {
                    let name = String(decoding: bytes, as: UTF8.self) as NSString
                    if ["idx", "sub"].contains(name.pathExtension.lowercased()) {
                        changedPairs.insert(Data(name.deletingPathExtension.utf8))
                    }
                }
            }
            return names.leaves.compactMap { name in
                let bytes = Data(name.utf8)
                guard !names.directories.contains(bytes), !installed.contains(bytes) else { return nil }
                if onlyTracks, previous?.tracks.contains(bytes) == true,
                   !changedPairs.contains(Data((name as NSString).deletingPathExtension.utf8)) { return nil }
                return DestinationOccupant(destination: folder, leafName: name)
            }
        }
    }

    /// Sample immediately after the exclusive move. A failed sample or
    /// unverified directory forces a new listing at the next check.
    func didMove(in key: String, revision: () throws -> CompanionRevision) {
        guard verified[key] != nil else { return }
        verified[key] = try? revision()
    }

    func staged(_ entry: RenameEntry, in component: [RenameEntry]) {
        if active.isEmpty {
            for member in component {
                active.insert(member.source.id)
                active.insert(member.groupID)
            }
        }
        positions[entry.id] = .staged
    }

    func published(_ entry: RenameEntry) { positions[entry.id] = .published }

    func finish(_ component: [RenameEntry]) {
        for entry in component { positions[entry.id] = .finished }
        for key in recheckAfterGroup { verified[key] = nil }
        recheckAfterGroup.removeAll(keepingCapacity: true)
        active.removeAll(keepingCapacity: true)
    }
}
