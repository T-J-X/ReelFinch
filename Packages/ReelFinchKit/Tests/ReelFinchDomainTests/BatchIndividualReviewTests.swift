import Foundation
import Testing
@testable import ReelFinchDomain

struct BatchIndividualReviewTests {
    @Test func cancellingSharedValidationNeverProducesAPartialConfirmation() throws {
        let originals = (1...40).map { n -> BatchMetadataSource in
            let existing = MetadataSelection(kind: .movie, title: "Old", year: 2022, part: n)
            let draft = ManualMetadataDraft(parsed: .init(title: "Unreviewed"), selection: existing)
            return .init(id: UUID(), draft: draft, previous: existing)
        }
        let edit = BatchMetadataEdit(kind: .movie, changes: [.title: .set("New"), .year: .clear])
        var attempts = 0
        #expect(throws: CancellationError.self) {
            try edit.review(sources: originals, language: "en", order: .aired) {
                attempts += 1
                if attempts == 7 { throw CancellationError() }
            }
        }
        #expect(attempts == 7)
        #expect(originals.allSatisfy { $0.previous?.title == "Old" && $0.previous?.year == 2022 })
        let retry = edit.review(sources: originals, language: "en", order: .aired)
        #expect(retry.rows.map(\.id) == originals.map(\.id))
        #expect(retry.rows.allSatisfy { $0.selection?.confirmed == false })
        let saved = try retry.confirmedSelections(userReviewed: true)
        #expect(saved.count == originals.count)
        #expect(originals.allSatisfy { saved[$0.id]?.part == $0.previous?.part })
        #expect(saved.values.allSatisfy { $0.title == "New" && $0.year == nil && $0.confirmed })
    }

    @Test func `Per file review is explicit and still requires acknowledgment`() throws {
        let metadata = MetadataSelection(kind: .episode, title: "Example", year: 2020, season: 2,
            episodes: [EpisodeMetadata(number: 13, title: "Reviewed title", id: "entry:1")], confirmed: true)
        let source = BatchMetadataSource(id: UUID(),
            draft: ManualMetadataDraft(parsed: ParsedMediaName(title: "Example", kind: .episode), selection: metadata),
            previous: metadata)
        let edit = BatchMetadataEdit(kind: .episode)
        #expect(!edit.review(sources: [source], language: "en", order: .aired).canConfirm)
        let review = edit.review(sources: [source], language: "en", order: .aired, requiresSharedChange: false)
        #expect(review.canConfirm)
        #expect(throws: BatchMetadataEditError.reviewRequired) { try review.confirmedSelections(userReviewed: false) }
        let selection = try #require(review.confirmedSelections(userReviewed: true)[source.id])
        #expect(selection.episodes == metadata.episodes)
        #expect(selection.provenance == metadata.provenance)
        #expect(selection.confirmed)
    }

    @Test func `Per file opt in never permits invalid or missing rows`() {
        var validDraft = ManualMetadataDraft(kind: .movie)
        validDraft.title = "Valid"
        let valid = BatchMetadataSource(id: UUID(), draft: validDraft, previous: nil)
        let invalid = BatchMetadataSource(id: UUID(), draft: ManualMetadataDraft(kind: .movie), previous: nil)
        let review = BatchMetadataEdit(kind: .movie).review(sources: [valid, invalid], language: "en",
            order: .aired, requiresSharedChange: false)
        #expect(review.rows.count == 2)
        #expect(!review.canConfirm)
        #expect(!review.rows[1].issues.isEmpty)
        #expect(throws: BatchMetadataEditError.invalidReview) { try review.confirmedSelections(userReviewed: true) }
        let empty = BatchMetadataEdit(kind: .movie).review(sources: [], language: "en", order: .aired,
            requiresSharedChange: false)
        #expect(!empty.canConfirm)
    }
}
