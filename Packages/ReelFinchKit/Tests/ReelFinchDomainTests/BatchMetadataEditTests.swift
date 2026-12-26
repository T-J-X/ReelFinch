import Foundation
import Testing
import ReelFinchDomain

@Suite("Batch metadata review")
struct BatchMetadataEditTests {
    @Test
    func sharedTVYearKeepsEachEpisodeMappingAndOnlyRecordsItsOverride() throws {
        let first = episode(number: 1, title: "Pilot + Prologue", year: 2020)
        let second = MetadataSelection(kind: .episode, title: "Series", year: 2020, season: 1,
            episodes: [.init(number: 2, title: "Second", id: "ep-2"), .init(number: 3, title: nil, id: "ep-3")],
            provenance: first.provenance)
        let sources = [source(first), source(second)]
        let review = BatchMetadataEdit(kind: .episode, changes: [.year: .set("2022")])
            .review(sources: sources, language: "en", order: .aired)
        #expect(review.canConfirm)
        for (row, previous) in zip(review.rows, [first, second]) {
            let proposal = try #require(row.selection)
            #expect(proposal.year == 2022)
            #expect(proposal.episodes == previous.episodes)
            #expect(proposal.season == previous.season)
            #expect(proposal.title == previous.title)
            #expect(proposal.provenance == previous.provenance)
            #expect(proposal.overrides == ["year": "2022"])
            #expect(!proposal.confirmed)
        }
        #expect(first.year == 2020 && second.year == 2020)
    }

    @Test
    func changingSeasonRetainsPerFileNumbersAndTitlesButDropsUnverifiedEpisodeIDs() throws {
        let originals = [episode(number: 1, title: "One"), episode(number: 4, title: "Four")]
        let review = BatchMetadataEdit(kind: .episode, changes: [.season: .set("0")])
            .review(sources: originals.map(source), language: "en", order: .aired)
        let confirmed = try review.confirmedSelections(userReviewed: true)
        for (row, previous) in zip(review.rows, originals) {
            let selection = try #require(confirmed[row.id])
            #expect(selection.season == 0)
            #expect(selection.episodes.map(\.number) == previous.episodes.map(\.number))
            #expect(selection.episodes.map(\.title) == previous.episodes.map(\.title))
            #expect(selection.episodes.allSatisfy { $0.id == nil && $0.actualTitleLanguage == nil })
            #expect(selection.provenance == previous.provenance)
            #expect(selection.overrides == ["season": "0"])
        }
    }

    @Test
    func musicAlbumEditPreservesIndividualTitlesTracksDiscsAndReleaseEvidence() throws {
        let originals = [music(title: "Opening", track: 1, disc: 1), music(title: "Finale", track: 9, disc: 2)]
        let review = BatchMetadataEdit(kind: .music, changes: [.album: .set("Reviewed Album"), .albumArtist: .clear])
            .review(sources: originals.map(source), language: "en", order: .aired)
        #expect(review.canConfirm)
        for (row, previous) in zip(review.rows, originals) {
            let selection = try #require(row.selection)
            #expect(selection.title == previous.title)
            #expect(selection.music?.trackNumber == previous.music?.trackNumber)
            #expect(selection.music?.discNumber == previous.music?.discNumber)
            #expect(selection.music?.discCount == 2)
            #expect(selection.music?.album == "Reviewed Album")
            #expect(selection.music?.albumArtist == nil)
            #expect(selection.music?.artist == previous.music?.artist)
            #expect(selection.music?.storefront == "GB")
            #expect(selection.music?.releaseID == previous.music?.releaseID)
            #expect(selection.provenance == previous.provenance)
            #expect(selection.overrides == ["album": "Reviewed Album", "albumArtist": ""])
        }
    }

    @Test
    func movieClearIsDifferentFromKeepAndDoesNotEraseIndividualParts() throws {
        let first = MetadataSelection(kind: .movie, title: "First Film", year: 2020, edition: "Director's Cut", part: 1)
        let second = MetadataSelection(kind: .movie, title: "Second Film", year: nil, edition: nil, part: 3)
        let review = BatchMetadataEdit(kind: .movie, changes: [.year: .clear])
            .review(sources: [source(first), source(second)], language: "en", order: .aired)
        let proposedFirst = try #require(review.rows[0].selection)
        let proposedSecond = try #require(review.rows[1].selection)
        #expect(proposedFirst.year == nil && proposedSecond.year == nil)
        #expect(proposedFirst.edition == first.edition && proposedSecond.edition == nil)
        #expect(proposedFirst.part == 1 && proposedSecond.part == 3)
        #expect(proposedFirst.title == first.title && proposedSecond.title == second.title)
        #expect(proposedFirst.overrides == ["year": ""])
        #expect(proposedSecond.overrides.isEmpty)
    }

    @Test
    func filenameHintsRemainUnconfirmedUntilTheWholeReviewIsExplicitlyAccepted() throws {
        let hints = [
            ParsedMediaName(title: "First Song", kind: .music, music: .init(trackNumber: 2)),
            ParsedMediaName(title: "Second Song", kind: .music, music: .init(trackNumber: 7))
        ]
        let sources = hints.map { BatchMetadataSource(id: UUID(), draft: .init(parsed: $0, selection: nil), previous: nil) }
        let review = BatchMetadataEdit(kind: .music, changes: [.artist: .set("Reviewed Artist")])
            .review(sources: sources, language: "en", order: .aired)
        #expect(review.canConfirm)
        #expect(review.rows.allSatisfy { $0.selection?.confirmed == false })
        #expect(throws: BatchMetadataEditError.reviewRequired) { try review.confirmedSelections(userReviewed: false) }
        let selections = try review.confirmedSelections(userReviewed: true)
        #expect(selections.count == 2)
        for (input, parsed) in zip(sources, hints) {
            let selected = try #require(selections[input.id])
            #expect(selected.confirmed)
            #expect(selected.title == parsed.title)
            #expect(selected.music?.trackNumber == parsed.music?.trackNumber)
            #expect(selected.music?.artist == "Reviewed Artist")
            #expect(selected.music?.album == nil && selected.music?.discNumber == nil && selected.year == nil)
            guard case .manual(_, let revision) = selected.provenance else {
                Issue.record("Confirmed filename hints must have manual provenance")
                continue
            }
            #expect(revision == 1)
        }
    }

    @Test
    func oneMissingTVMappingBlocksTheEntireBatch() throws {
        let complete = source(episode(number: 1, title: "Pilot"))
        var missing = ManualMetadataDraft(kind: .episode)
        missing.title = "Series"
        missing.season = "1"
        let incomplete = BatchMetadataSource(id: UUID(), draft: missing, previous: nil)
        let review = BatchMetadataEdit(kind: .episode, changes: [.year: .set("2022")])
            .review(sources: [complete, incomplete], language: "en", order: .aired)
        #expect(!review.canConfirm)
        #expect(review.rows[0].selection != nil)
        #expect(review.rows[1].selection == nil)
        #expect(review.rows[1].issues.contains(ManualMetadataError.missingEpisodeNumbers.localizedDescription))
        #expect(throws: BatchMetadataEditError.invalidReview) { try review.confirmedSelections(userReviewed: true) }
    }

    @Test
    func mixedKindsAndIncompatibleSharedFieldsCannotBeApplied() {
        let movie = source(MetadataSelection(kind: .movie, title: "Film"))
        let track = source(music(title: "Song", track: 1, disc: 1))
        let mixed = BatchMetadataEdit(kind: .movie, changes: [.year: .set("2021")])
            .review(sources: [movie, track], language: "en", order: .aired)
        #expect(!mixed.canConfirm)
        #expect(!mixed.rows[1].issues.isEmpty)
        let incompatible = BatchMetadataEdit(kind: .movie, changes: [.album: .set("Album")])
            .review(sources: [movie], language: "en", order: .aired)
        #expect(!incompatible.canConfirm && !incompatible.issues.isEmpty)
        var changedKind = track.draft
        changedKind.kind = .movie
        let recast = BatchMetadataEdit(kind: .movie, changes: [.year: .set("2021")])
            .review(sources: [.init(id: track.id, draft: changedKind, previous: track.previous)], language: "en", order: .aired)
        #expect(!recast.canConfirm && recast.rows[0].selection == nil)
    }

    @Test
    func emptyKeepOnlyAndDuplicateFileReviewsAreBlocked() {
        let row = source(MetadataSelection(kind: .movie, title: "Film"))
        let edit = BatchMetadataEdit(kind: .movie, changes: [.year: .set("2021")])
        let empty = edit.review(sources: [], language: "en", order: .aired)
        let duplicate = edit.review(sources: [row, row], language: "en", order: .aired)
        let allKeep = BatchMetadataEdit(kind: .movie, changes: [.title: .keep])
            .review(sources: [row], language: "en", order: .aired)
        for review in [empty, duplicate, allKeep] {
            #expect(!review.canConfirm)
            #expect(throws: BatchMetadataEditError.invalidReview) { try review.confirmedSelections(userReviewed: true) }
        }
    }

    @Test
    func clearingRequiredFieldsAndEmptySetValuesProduceActionableErrors() {
        let row = source(episode(number: 1, title: "Pilot"))
        let clearedTitle = BatchMetadataEdit(kind: .episode, changes: [.title: .clear])
            .review(sources: [row], language: "en", order: .aired)
        let clearedSeason = BatchMetadataEdit(kind: .episode, changes: [.season: .clear])
            .review(sources: [row], language: "en", order: .aired)
        let emptySet = BatchMetadataEdit(kind: .episode, changes: [.year: .set("  ")])
            .review(sources: [row], language: "en", order: .aired)
        #expect(clearedTitle.rows[0].issues == [ManualMetadataError.missingTitle.localizedDescription])
        #expect(clearedSeason.rows[0].issues == [ManualMetadataError.missingSeason.localizedDescription])
        #expect(emptySet.rows[0].issues == [BatchMetadataEditError.emptySetValue.localizedDescription])
        #expect(!clearedTitle.canConfirm && !clearedSeason.canConfirm && !emptySet.canConfirm)
    }

    @Test
    func oneInconsistentDiscBlocksAllRowsWithoutInventingDiscCounts() {
        let first = source(music(title: "One", track: 1, disc: 1))
        let second = source(MetadataSelection(kind: .music, title: "Two", music: .init(trackNumber: 2)))
        let review = BatchMetadataEdit(kind: .music, changes: [.disc: .set("3")])
            .review(sources: [first, second], language: "en", order: .aired)
        #expect(!review.canConfirm)
        #expect(review.rows[0].issues == [ManualMetadataError.discExceedsTotal.localizedDescription])
        #expect(review.rows[1].selection?.music?.discCount == nil)
        #expect(throws: BatchMetadataEditError.invalidReview) { try review.confirmedSelections(userReviewed: true) }
    }

    @Test
    func noOpSharedValuePreservesManualRevisionAndUnknownMusicObject() throws {
        let previous = MetadataSelection(kind: .music, title: "Song", year: 2020,
            provenance: .manual(selectionID: UUID(), revision: 4), overrides: ["note": "Earlier correction"])
        let review = BatchMetadataEdit(kind: .music, changes: [.year: .set("2020")])
            .review(sources: [source(previous)], language: "fr", order: .dvd)
        let proposed = try #require(review.rows[0].selection)
        #expect(proposed.provenance == previous.provenance)
        #expect(proposed.overrides == previous.overrides)
        #expect(proposed.music == nil)
        #expect(proposed.language == previous.language && proposed.order == previous.order)
        let clearedUnknown = BatchMetadataEdit(kind: .music, changes: [.artist: .clear])
            .review(sources: [source(previous)], language: "en", order: .aired)
        #expect(clearedUnknown.rows[0].selection?.music == nil)
        #expect(clearedUnknown.rows[0].selection?.provenance == previous.provenance)
        let edited = BatchMetadataEdit(kind: .music, changes: [.title: .set("New title")])
            .review(sources: [source(previous)], language: "en", order: .aired)
        let changed = try #require(edited.rows[0].selection)
        if case .manual(let id, let revision) = changed.provenance {
            if case .manual(let previousID, _) = previous.provenance { #expect(id == previousID) }
            #expect(revision == 5)
        } else { Issue.record("Manual edits must retain manual identity") }
        #expect(changed.overrides == ["note": "Earlier correction", "title": "New title"])
        #expect(changed.music == nil)
    }

    private func source(_ selection: MetadataSelection) -> BatchMetadataSource {
        BatchMetadataSource(id: UUID(), draft: .init(parsed: .init(title: "Filename"), selection: selection), previous: selection)
    }

    private func episode(number: Int, title: String, year: Int? = nil) -> MetadataSelection {
        MetadataSelection(kind: .episode, title: "Series", year: year, season: 1,
            episodes: [.init(number: number, title: title, id: "episode-\(number)", actualTitleLanguage: "en")],
            provenance: .catalog(identity: .init(provider: .tvdb, kind: .episode, recordID: "series-1",
                seriesID: "series-1", episodeIDs: ["episode-\(number)"], order: .aired), retrievedAt: Date(timeIntervalSince1970: 1)))
    }

    private func music(title: String, track: Int, disc: Int) -> MetadataSelection {
        MetadataSelection(kind: .music, title: title,
            provenance: .catalog(identity: .init(provider: .iTunes, kind: .music, recordID: "\(track)",
                releaseID: "release-1", trackID: "\(track)"), retrievedAt: Date(timeIntervalSince1970: 1)),
            music: .init(artist: "Performer", album: "Album", albumArtist: "Album Artist", trackNumber: track,
                discNumber: disc, discCount: 2, releaseID: "release-1", storefront: "GB"))
    }
}
