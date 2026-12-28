import Foundation
import ReelFinchDomain

/// Publish the list and its positions together. The filtered list can lag
/// behind the full list while the worker is sorting a replacement.
struct WorkspaceRows: Sendable {
    let values: [LibraryRow]
    private let positions: [UUID: Int]

    init(_ rows: [LibraryRow] = []) {
        values = rows
        positions = Dictionary(rows.indices.lazy.map { (rows[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    subscript(id: UUID) -> LibraryRow? {
        positions[id].map { values[$0] }
    }

    func index(of selection: Set<UUID>) -> Int? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return positions[id]
    }

    func adjacent(to selection: Set<UUID>, forward: Bool) -> LibraryRow? {
        let current = index(of: selection)
        let target = forward ? (current.map { $0 + 1 } ?? 0) : (current.map { $0 - 1 } ?? (values.count - 1))
        guard values.indices.contains(target) else { return nil }
        return values[target]
    }

    func orderedIndices(for ids: Set<UUID>) -> [Int] {
        guard !ids.isEmpty else { return [] }
        if ids.count == 1, let id = ids.first { return positions[id].map { [$0] } ?? [] }
        return values.indices.filter { ids.contains(values[$0].id) }
    }
}

/// Only positions and eligibility are reused. Provider configuration,
/// search outcomes and the current interaction lock are always read live.
struct WorkspaceTargets {
    enum BatchIssue { case tooFew, mixed, unknown, updating }

    let catalog: [Int]
    let batch: [Int]
    let batchIssue: BatchIssue?
    let includesMusic: Bool
    let includesVideo: Bool

    init(_ workspace: WorkspaceRows, ids: Set<UUID>, kind: (LibraryRow) -> MediaKind,
         isCurrent: (LibraryRow) -> Bool) {
        var eligible: [Int] = []
        var targets: [Int] = []
        var music = false, video = false, stale = false
        var kinds = Set<MediaKind>()
        for index in workspace.orderedIndices(for: ids) {
            let row = workspace.values[index]
            guard row.snapshot.kind != .sidecar else { continue }
            targets.append(index)
            kinds.insert(kind(row))
            // A stale row can sit out a search. Batch editing must wait for
            // the entire requested set, including every stale member.
            guard isCurrent(row) else { stale = true; continue }
            guard row.statusKind != .skipped else { continue }
            eligible.append(index)
            if row.isMusic { music = true } else { video = true }
        }
        catalog = eligible
        batch = targets
        includesMusic = music
        includesVideo = video
        if targets.count < 2 { batchIssue = .tooFew }
        else if kinds.count != 1 { batchIssue = .mixed }
        else if let kind = kinds.first, [.movie, .episode, .music].contains(kind) {
            batchIssue = stale ? .updating : nil
        } else { batchIssue = .unknown }
    }
}
