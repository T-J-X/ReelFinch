import Foundation
import Observation
import ReelFinchDomain

enum BatchFieldAction: String, CaseIterable, Identifiable {
    case keep, set, clear
    var id: String { rawValue }
    var title: LocalizedStringResource {
        switch self { case .keep: "Keep"; case .set: "Set"; case .clear: "Clear" }
    }
}

struct BatchMetadataPreviewRow: Identifiable, Sendable {
    let id: UUID
    let currentName: String
    let currentMetadata: String
    let proposedMetadata: String
    let issues: [String]
    let usesFilenameHints: Bool
    let hasIndividualChanges: Bool
    let provenance: String
}

/// Editing creates unconfirmed value snapshots; only LibraryModel can install a reviewed batch.
@MainActor @Observable
final class BatchMetadataModel {
    let originalRows: [LibraryRow]
    let kind: MediaKind
    var userReviewed = false
    private(set) var rows: [BatchMetadataPreviewRow] = []
    private(set) var issues: [String] = []
    private(set) var errorMessage: String?
    private(set) var isLoading = false
    private(set) var review: BatchMetadataReview?
    private var actions: [BatchMetadataField: BatchFieldAction] = [:]
    private var values: [BatchMetadataField: String] = [:]
    private var individualDrafts: [UUID: ManualMetadataDraft] = [:]
    @ObservationIgnored private let sources: [BatchMetadataSource]
    @ObservationIgnored private let sourceOffsets: [UUID: Int]
    @ObservationIgnored private let language: String
    @ObservationIgnored private let order: EpisodeOrder
    @ObservationIgnored private let worker = AppStorageWorker()
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private var isClosed = false

    init(rows: [LibraryRow], kind: MediaKind, language: String, order: EpisodeOrder) {
        originalRows = rows
        self.kind = kind
        self.language = language
        self.order = order
        sourceOffsets = Dictionary(rows.enumerated().map { ($0.element.id, $0.offset) },
                                   uniquingKeysWith: { first, _ in first })
        sources = rows.map { row in
            var draft = ManualMetadataDraft(parsed: row.parsed, selection: row.metadata)
            if row.isMusic { draft.kind = .music }
            return BatchMetadataSource(id: row.id, draft: draft, previous: row.metadata)
        }
        regenerate()
    }

    var fields: [BatchMetadataField] { BatchMetadataEdit.availableFields(for: kind) }
    var canConfirm: Bool { !isClosed && !isLoading && userReviewed && review?.canConfirm == true && errorMessage == nil }
    var individualChangeCount: Int { individualDrafts.count }

    /// The original per-file draft plus explicit corrections; shared edits are applied afterward.
    subscript(draftFor id: UUID) -> ManualMetadataDraft {
        get { individualDrafts[id] ?? sourceOffsets[id].map { sources[$0].draft } ?? ManualMetadataDraft(kind: kind) }
        set {
            guard !isClosed, let offset = sourceOffsets[id], newValue.kind == kind,
                  self[draftFor: id] != newValue else { return }
            if newValue == sources[offset].draft { individualDrafts[id] = nil }
            else { individualDrafts[id] = newValue }
            regenerate()
        }
    }

    func resetIndividualChanges(for id: UUID) {
        guard !isClosed, individualDrafts.removeValue(forKey: id) != nil else { return }
        regenerate()
    }

    subscript(actionFor field: BatchMetadataField) -> BatchFieldAction {
        get { actions[field] ?? .keep }
        set {
            guard fields.contains(field), actions[field] != newValue else { return }
            actions[field] = newValue
            regenerate()
        }
    }

    subscript(valueFor field: BatchMetadataField) -> String {
        get { values[field] ?? "" }
        set {
            guard fields.contains(field), values[field] != newValue else { return }
            values[field] = newValue
            regenerate()
        }
    }

    func cancel() {
        isClosed = true
        revision = UUID()
        renderTask?.cancel()
        renderTask = nil
        userReviewed = false
        isLoading = false
    }

    private func regenerate() {
        guard !isClosed else { return }
        renderTask?.cancel()
        let requestRevision = UUID()
        revision = requestRevision
        userReviewed = false
        isLoading = true
        errorMessage = nil
        review = nil
        issues = []
        var changes: [BatchMetadataField: BatchMetadataValueChange] = [:]
        for field in fields {
            switch actions[field] ?? .keep {
            case .keep: break
            case .set: changes[field] = .set(values[field] ?? "")
            case .clear: changes[field] = .clear
            }
        }
        let edit = BatchMetadataEdit(kind: kind, changes: changes)
        let sources = sources, originalRows = originalRows, language = language, order = order, worker = worker
        let individualDrafts = individualDrafts
        renderTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await worker.runCancellable { flag in
                    func checkCancellation() throws {
                        if flag.isCancelled { throw CancellationError() }
                    }
                    let correctedSources = individualDrafts.isEmpty ? sources : try sources.map { source -> BatchMetadataSource in
                        try checkCancellation()
                        guard let draft = individualDrafts[source.id] else { return source }
                        // Validate the complete proposal so shared repairs cannot lose individual corrections.
                        // The domain review keeps individual episode/track/part facts from `previous`.
                        var layeredDraft = draft
                        for (field, change) in edit.changes {
                            switch change {
                            case .keep: break
                            case .set(let value): layeredDraft[keyPath: Self.keyPath(for: field)] = value
                            case .clear: layeredDraft[keyPath: Self.keyPath(for: field)] = ""
                            }
                        }
                        let validated = try? layeredDraft.selection(previous: source.previous, language: language, order: order)
                        let corrected = validated.map {
                            Self.preservingUneditedValues($0, original: source, proposed: layeredDraft)
                        }
                        return BatchMetadataSource(id: source.id, draft: draft, previous: corrected ?? source.previous)
                    }
                    let review = try edit.review(sources: correctedSources, language: language, order: order,
                        requiresSharedChange: individualDrafts.isEmpty, checkCancellation: checkCancellation)
                    // Review returns one proposal per source in input order. Never
                    // silently omit a missing row or display it against another file.
                    guard review.rows.count == sources.count else { throw BatchMetadataEditError.invalidReview }
                    let rows = try review.rows.enumerated().map { offset, proposed -> BatchMetadataPreviewRow in
                        try checkCancellation()
                        let original = originalRows[offset]
                        guard original.id == proposed.id else { throw BatchMetadataEditError.invalidReview }
                        let draft = sources[offset].draft
                        return BatchMetadataPreviewRow(id: proposed.id, currentName: original.currentName,
                            currentMetadata: Self.summary(draft), proposedMetadata: Self.summary(proposed.draft),
                            issues: proposed.issues, usesFilenameHints: original.metadata == nil,
                            hasIndividualChanges: individualDrafts[proposed.id] != nil, provenance: original.provenanceLabel)
                    }
                    return (review, rows)
                }
                try Task.checkCancellation()
                guard let self, !self.isClosed, self.revision == requestRevision else { return }
                self.review = result.0
                self.rows = result.1
                self.issues = result.0.issues
                self.isLoading = false
                self.renderTask = nil
            } catch {
                guard let self, !self.isClosed, self.revision == requestRevision else { return }
                self.isLoading = false
                self.renderTask = nil
                if !(error is CancellationError) { self.errorMessage = error.localizedDescription }
            }
        }
    }

    private nonisolated static func preservingUneditedValues(_ validated: MetadataSelection,
        original: BatchMetadataSource, proposed: ManualMetadataDraft) -> MetadataSelection {
        guard let previous = original.previous else { return validated }
        var overrides = previous.overrides
        var edited: Set<String> = []
        for field in BatchMetadataEdit.availableFields(for: proposed.kind) {
            let keyPath = keyPath(for: field)
            if original.draft[keyPath: keyPath] != proposed[keyPath: keyPath] {
                edited.insert(field.rawValue)
                overrides[field.rawValue] = validated.overrides[field.rawValue]
            }
        }
        if original.draft.part != proposed.part {
            edited.insert("part")
            overrides["part"] = validated.overrides["part"]
        }
        if original.draft.track != proposed.track {
            edited.insert("track")
            overrides["track"] = validated.overrides["track"]
        }
        if original.draft.episodes != proposed.episodes {
            edited.insert("episodes")
            overrides["episodes"] = validated.overrides["episodes"]
        }
        for number in (try? proposed.episodeNumbers()) ?? [] {
            if original.draft.episodeTitles[number] != proposed.episodeTitles[number] {
                edited.insert("episodeTitles")
                overrides["episodeTitle.\(number)"] = validated.overrides["episodeTitle.\(number)"]
            }
        }
        let music: MusicMetadata?
        if proposed.kind == .music && !edited.isDisjoint(with: ["artist", "album", "albumArtist", "track", "disc", "discCount"]) {
            music = MusicMetadata(artist: edited.contains("artist") ? validated.music?.artist : previous.music?.artist,
                album: edited.contains("album") ? validated.music?.album : previous.music?.album,
                albumArtist: edited.contains("albumArtist") ? validated.music?.albumArtist : previous.music?.albumArtist,
                trackNumber: edited.contains("track") ? validated.music?.trackNumber : previous.music?.trackNumber,
                discNumber: edited.contains("disc") ? validated.music?.discNumber : previous.music?.discNumber,
                discCount: edited.contains("discCount") ? validated.music?.discCount : previous.music?.discCount,
                releaseID: previous.music?.releaseID, storefront: previous.music?.storefront)
        } else { music = previous.music }
        let episodes = edited.isDisjoint(with: ["season", "episodes", "episodeTitles"]) ? previous.episodes : validated.episodes
        return MetadataSelection(kind: validated.kind,
            title: edited.contains("title") ? validated.title : previous.title,
            year: edited.contains("year") ? validated.year : previous.year,
            season: edited.contains("season") ? validated.season : previous.season,
            episodes: episodes, edition: edited.contains("edition") ? validated.edition : previous.edition,
            part: edited.contains("part") ? validated.part : previous.part,
            language: validated.language, order: validated.order, provenance: validated.provenance,
            confirmed: false, overrides: overrides, actualTitleLanguage: validated.actualTitleLanguage,
            catalogURL: validated.catalogURL, music: music, anime: validated.anime)
    }

    private nonisolated static func keyPath(for field: BatchMetadataField) -> WritableKeyPath<ManualMetadataDraft, String> {
        switch field {
        case .title: \.title
        case .year: \.year
        case .season: \.season
        case .edition: \.edition
        case .artist: \.artist
        case .album: \.album
        case .albumArtist: \.albumArtist
        case .disc: \.disc
        case .discCount: \.discCount
        }
    }

    private nonisolated static func summary(_ draft: ManualMetadataDraft) -> String {
        func value(_ text: String) -> String { text.isEmpty ? String(localized: "Unknown") : text }
        var lines = [String(localized: "Title: \(value(draft.title))"), String(localized: "Year: \(value(draft.year))")]
        switch draft.kind {
        case .episode:
            lines.append(String(localized: "Season: \(value(draft.season))"))
            lines.append(String(localized: "Episodes: \(value(draft.episodes))"))
            for number in (try? draft.episodeNumbers()) ?? [] {
                lines.append(String(localized: "Episode \(number): \(value(draft.episodeTitles[number] ?? ""))"))
            }
        case .music:
            lines += [String(localized: "Artist: \(value(draft.artist))"), String(localized: "Album: \(value(draft.album))"),
                      String(localized: "Album Artist: \(value(draft.albumArtist))"), String(localized: "Track: \(value(draft.track))"),
                      String(localized: "Disc: \(value(draft.disc))"), String(localized: "Total Discs: \(value(draft.discCount))")]
        default:
            lines += [String(localized: "Edition: \(value(draft.edition))"), String(localized: "Part: \(value(draft.part))")]
        }
        return lines.joined(separator: "\n")
    }
}
