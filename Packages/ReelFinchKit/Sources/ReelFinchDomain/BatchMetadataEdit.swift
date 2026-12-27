import Foundation

/// A shared field that can be edited without assigning per-file episode or track numbers.
public enum BatchMetadataField: String, CaseIterable, Sendable, Hashable {
    case title, year, season, edition, artist, album, albumArtist, disc, discCount
}

/// Keeping a value is distinct from explicitly replacing it or clearing it.
public enum BatchMetadataValueChange: Sendable, Equatable {
    case keep
    case set(String)
    case clear
}

/// Immutable input for one file in a batch metadata review.
public struct BatchMetadataSource: Identifiable, Sendable {
    public let id: UUID
    /// Current reviewed values, or unconfirmed filename hints when no selection exists.
    public let draft: ManualMetadataDraft
    public let previous: MetadataSelection?

    public init(id: UUID, draft: ManualMetadataDraft, previous: MetadataSelection?) {
        self.id = id
        self.draft = draft
        self.previous = previous
    }
}

/// The proposed metadata and validation issues for one explicitly selected file.
public struct BatchMetadataReviewRow: Identifiable, Sendable {
    public let id: UUID
    public let draft: ManualMetadataDraft
    /// A valid proposal remains unconfirmed until the entire review is accepted.
    public let selection: MetadataSelection?
    public let issues: [String]
}

/// A value snapshot that never changes the original metadata or media files.
public struct BatchMetadataReview: Sendable {
    public let rows: [BatchMetadataReviewRow]
    public let issues: [String]

    /// Every selected row must be valid; invalid rows are never silently omitted.
    public var canConfirm: Bool {
        issues.isEmpty && !rows.isEmpty && rows.allSatisfy { $0.issues.isEmpty && $0.selection != nil }
    }

    /// Promotes the reviewed proposals together, only after an explicit user confirmation.
    /// The app must also recheck its generation and immutable source snapshot before saving.
    public func confirmedSelections(userReviewed: Bool) throws -> [UUID: MetadataSelection] {
        guard userReviewed else { throw BatchMetadataEditError.reviewRequired }
        guard canConfirm else { throw BatchMetadataEditError.invalidReview }
        var selections: [UUID: MetadataSelection] = [:]
        for row in rows {
            guard let selection = row.selection else { throw BatchMetadataEditError.invalidReview }
            selections[row.id] = selection.withBatchConfirmation(true)
        }
        return selections
    }
}

/// Explicit shared edits for one homogeneous movie, TV episode, or music selection.
public struct BatchMetadataEdit: Sendable, Equatable {
    public let kind: MediaKind
    /// Missing entries have the same meaning as `.keep`.
    public var changes: [BatchMetadataField: BatchMetadataValueChange]

    public init(kind: MediaKind, changes: [BatchMetadataField: BatchMetadataValueChange] = [:]) {
        self.kind = kind
        self.changes = changes
    }

    public var hasChanges: Bool { changes.values.contains { $0 != .keep } }

    /// Fields that have shared meaning for the given media kind.
    public static func availableFields(for kind: MediaKind) -> [BatchMetadataField] {
        switch kind {
        case .movie: [.title, .year, .edition]
        case .episode: [.title, .year, .season]
        case .music: [.title, .year, .artist, .album, .albumArtist, .disc, .discCount]
        default: []
        }
    }

    /// Validates every draft and previews the same explicitly chosen edits for each file.
    public func review(sources: [BatchMetadataSource], language: String, order: EpisodeOrder,
                       requiresSharedChange: Bool = true) -> BatchMetadataReview {
        review(sources: sources, language: language, order: order,
               requiresSharedChange: requiresSharedChange, checkCancellation: {})
    }

    /// Let a superseded draft stop without publishing a partial review or
    /// treating cancellation as a metadata validation error on one row.
    public func review(sources: [BatchMetadataSource], language: String, order: EpisodeOrder,
                       requiresSharedChange: Bool = true,
                       checkCancellation: () throws -> Void) rethrows -> BatchMetadataReview {
        try checkCancellation()
        var issues: [String] = []
        if sources.isEmpty { issues.append("Select at least one media file to edit.") }
        if requiresSharedChange && !hasChanges { issues.append("Choose Set or Clear for at least one shared field.") }
        if Set(sources.map(\.id)).count != sources.count {
            issues.append("Each file can appear only once in a batch metadata edit.")
        }
        let allowed = Self.availableFields(for: kind)
        if allowed.isEmpty { issues.append("Choose a group of movies, TV episodes, or music files.") }
        if changes.contains(where: { $0.value != .keep && !allowed.contains($0.key) }) {
            issues.append("A chosen field does not apply to this media type. Keep it unchanged or edit a compatible group.")
        }
        let rows = try sources.map { source -> BatchMetadataReviewRow in
            try checkCancellation()
            guard source.draft.kind == kind, source.previous == nil || source.previous?.kind == kind else {
                return BatchMetadataReviewRow(id: source.id, draft: source.draft, selection: nil,
                    issues: ["Select files of one media type. Batch editing cannot change a file's media type."])
            }
            var draft = source.draft
            do {
                for field in allowed {
                    switch changes[field] ?? .keep {
                    case .keep: continue
                    case .clear: draft[keyPath: field.draftKeyPath] = ""
                    case .set(let value):
                        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw BatchMetadataEditError.emptySetValue
                        }
                        draft[keyPath: field.draftKeyPath] = value
                    }
                }
                let validated = try draft.selection(previous: source.previous, language: language, order: order)
                let selection = preservingUnchangedFields(validated, previous: source.previous)
                return BatchMetadataReviewRow(id: source.id, draft: draft, selection: selection, issues: [])
            } catch {
                return BatchMetadataReviewRow(id: source.id, draft: draft, selection: nil,
                                              issues: [error.localizedDescription])
            }
        }
        return BatchMetadataReview(rows: rows, issues: issues)
    }

    private func isEdited(_ field: BatchMetadataField) -> Bool { (changes[field] ?? .keep) != .keep }

    private func preservingUnchangedFields(_ validated: MetadataSelection, previous: MetadataSelection?) -> MetadataSelection {
        guard let previous else { return validated.withBatchConfirmation(false) }
        let season = isEdited(.season) ? validated.season : previous.season
        let episodes = season == previous.season ? previous.episodes : previous.episodes.map {
            EpisodeMetadata(number: $0.number, title: $0.title)
        }
        let music: MusicMetadata?
        if kind == .music && [.artist, .album, .albumArtist, .disc, .discCount].contains(where: isEdited) {
            let editedMusic = MusicMetadata(
                artist: isEdited(.artist) ? validated.music?.artist : previous.music?.artist,
                album: isEdited(.album) ? validated.music?.album : previous.music?.album,
                albumArtist: isEdited(.albumArtist) ? validated.music?.albumArtist : previous.music?.albumArtist,
                trackNumber: previous.music?.trackNumber,
                discNumber: isEdited(.disc) ? validated.music?.discNumber : previous.music?.discNumber,
                discCount: isEdited(.discCount) ? validated.music?.discCount : previous.music?.discCount,
                releaseID: previous.music?.releaseID, storefront: previous.music?.storefront)
            music = previous.music == nil && editedMusic == MusicMetadata() ? nil : editedMusic
        } else {
            music = previous.music
        }
        let anime = previous.anime.map { original in
            let mappingChanged = (isEdited(.title) && validated.title != previous.title) ||
                (isEdited(.year) && validated.year != previous.year) || season != previous.season
            return AnimeMetadata(sourceEpisodeNumbers: original.sourceEpisodeNumbers,
                seasonMappingConfirmed: original.seasonMappingConfirmed && !mappingChanged, episodeFacts: original.episodeFacts)
        }
        let proposed = MetadataSelection(kind: kind,
            title: isEdited(.title) ? validated.title : previous.title,
            year: isEdited(.year) ? validated.year : previous.year,
            season: season, episodes: episodes,
            edition: isEdited(.edition) ? validated.edition : previous.edition, part: previous.part,
            language: previous.language, order: previous.order, provenance: previous.provenance,
            confirmed: false, overrides: previous.overrides, actualTitleLanguage: previous.actualTitleLanguage,
            catalogURL: previous.catalogURL, music: music, anime: anime)
        var overrides = previous.overrides
        var changed = false
        for field in Self.availableFields(for: kind) where isEdited(field) {
            let value = field.value(in: proposed)
            if value != field.value(in: previous) {
                overrides[field.rawValue] = value
                changed = true
            }
        }
        return MetadataSelection(kind: proposed.kind, title: proposed.title, year: proposed.year,
            season: proposed.season, episodes: proposed.episodes, edition: proposed.edition, part: proposed.part,
            language: proposed.language, order: proposed.order,
            provenance: changed ? validated.provenance : previous.provenance,
            confirmed: false, overrides: overrides, actualTitleLanguage: proposed.actualTitleLanguage,
            catalogURL: proposed.catalogURL, music: proposed.music, anime: proposed.anime)
    }
}

/// Recoverable review failures; no rows are saved when one is thrown.
public enum BatchMetadataEditError: Error, LocalizedError, Sendable, Equatable {
    case reviewRequired, invalidReview, emptySetValue

    public var errorDescription: String? {
        switch self {
        case .reviewRequired: "Review every selected file and confirm its metadata before saving the batch."
        case .invalidReview: "Resolve every batch and file issue before saving. No metadata has been changed."
        case .emptySetValue: "Enter a value for each field set to Set, or choose Clear to remove an optional value."
        }
    }
}

private extension BatchMetadataField {
    var draftKeyPath: WritableKeyPath<ManualMetadataDraft, String> {
        switch self {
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

    func value(in selection: MetadataSelection) -> String {
        switch self {
        case .title: selection.title
        case .year: selection.year.map(String.init) ?? ""
        case .season: selection.season.map(String.init) ?? ""
        case .edition: selection.edition ?? ""
        case .artist: selection.music?.artist ?? ""
        case .album: selection.music?.album ?? ""
        case .albumArtist: selection.music?.albumArtist ?? ""
        case .disc: selection.music?.discNumber.map(String.init) ?? ""
        case .discCount: selection.music?.discCount.map(String.init) ?? ""
        }
    }
}

private extension MetadataSelection {
    func withBatchConfirmation(_ confirmed: Bool) -> MetadataSelection {
        MetadataSelection(kind: kind, title: title, year: year, season: season, episodes: episodes,
            edition: edition, part: part, language: language, order: order, provenance: provenance,
            confirmed: confirmed, overrides: overrides, actualTitleLanguage: actualTitleLanguage,
            catalogURL: catalogURL, music: music, anime: anime)
    }
}
