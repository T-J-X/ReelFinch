import Foundation
import Observation
import ReelFinchDomain

struct AnimeMappingRow: Identifiable {
    let sourceNumber: Int
    let sourceID: String?
    let title: String?
    let targetTitle: String?
    let hasTitleOverride: Bool
    let targetNumber: Int?
    let isFiller: Bool?
    let isRecap: Bool?
    var id: Int { sourceNumber }
}

/// An explicit draft; only LibraryModel can install it after checking workspace freshness.
@MainActor @Observable
final class AnimeMappingModel {
    let rowID: UUID
    let currentName: String
    let originalSelection: MetadataSelection
    let usesCurrentTarget: Bool
    let ignoredCurrentTarget: Bool
    private let episodeTitleOverrides: [Int: String]
    var targetTitle: String { didSet { if targetTitle != oldValue { userReviewed = false } } }
    var year: String { didSet { if year != oldValue { userReviewed = false } } }
    var season: String { didSet { if season != oldValue { userReviewed = false } } }
    var episodes: String { didSet { if episodes != oldValue { userReviewed = false } } }
    var userReviewed = false
    private(set) var isClosed = false

    init(rowID: UUID, currentName: String, selection: MetadataSelection, currentTarget: MetadataSelection? = nil) {
        let reviewedTarget = currentTarget.flatMap { Self.compatibleTarget($0, source: selection) }
        let editableSelection = reviewedTarget ?? selection
        var titleOverrides: [Int: String] = [:]
        if let reviewedTarget {
            for (sourceNumber, episode) in zip(selection.anime?.sourceEpisodeNumbers ?? [], reviewedTarget.episodes) {
                if let title = reviewedTarget.overrides["episodeTitle.\(episode.number)"] {
                    titleOverrides[sourceNumber] = title
                }
            }
        }
        self.rowID = rowID
        self.currentName = currentName
        originalSelection = selection
        usesCurrentTarget = reviewedTarget != nil
        ignoredCurrentTarget = currentTarget != nil && reviewedTarget == nil
        episodeTitleOverrides = titleOverrides
        targetTitle = editableSelection.title
        year = editableSelection.year.map(String.init) ?? ""
        season = editableSelection.hasConfirmedAnimeSeasonMapping ? editableSelection.season.map(String.init) ?? "" : ""
        episodes = editableSelection.episodes.map { String($0.number) }.joined(separator: ", ")
    }

    var canConfirm: Bool { !isClosed && userReviewed && validationMessage == nil }
    var hasTargetTitleOverrides: Bool { !episodeTitleOverrides.isEmpty }

    var rows: [AnimeMappingRow] {
        let components = targetEpisodeComponents
        return (originalSelection.anime?.sourceEpisodeNumbers ?? []).enumerated().map { index, number in
            let facts = originalSelection.anime?.episodeFacts?.first { $0.number == number }
            let episode = originalSelection.episodes.indices.contains(index) ? originalSelection.episodes[index] : nil
            let titleOverride = episodeTitleOverrides[number]
            let targetEpisodeTitle: String?
            if let titleOverride { targetEpisodeTitle = Self.optionalEpisodeTitle(titleOverride) }
            else { targetEpisodeTitle = episode?.title }
            return AnimeMappingRow(sourceNumber: number,
                sourceID: episode?.id, title: episode?.title,
                targetTitle: targetEpisodeTitle,
                hasTitleOverride: titleOverride != nil,
                targetNumber: components.indices.contains(index) ? Int(components[index]) : nil,
                isFiller: facts?.isFiller, isRecap: facts?.isRecap)
        }
    }

    func targetEpisodeText(for sourceNumber: Int) -> String {
        guard let index = originalSelection.anime?.sourceEpisodeNumbers.firstIndex(of: sourceNumber) else { return "" }
        let components = targetEpisodeComponents
        return components.indices.contains(index) ? components[index] : ""
    }

    func setTargetEpisodeText(_ text: String, for sourceNumber: Int) {
        guard !isClosed, let sourceNumbers = originalSelection.anime?.sourceEpisodeNumbers,
              let index = sourceNumbers.firstIndex(of: sourceNumber) else { return }
        var components = targetEpisodeComponents
        while components.count < sourceNumbers.count { components.append("") }
        components[index] = text
        episodes = components.joined(separator: ", ")
    }

    var validationMessage: String? {
        do { _ = try selection(userReviewed: true); return nil }
        catch { return error.localizedDescription }
    }

    func validatedSelection() throws -> MetadataSelection {
        guard !isClosed else { throw AnimeMappingError.reviewRequired }
        return try selection(userReviewed: userReviewed)
    }

    func cancel() { isClosed = true; userReviewed = false }

    private func selection(userReviewed: Bool) throws -> MetadataSelection {
        let yearText = year.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedYear = Int(yearText)
        guard yearText.isEmpty || parsedYear != nil else { throw AnimeMappingError.invalidYear }
        guard let parsedSeason = Int(season.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AnimeMappingError.invalidSeason
        }
        let mapped = try AnimeEpisodeMapping.confirm(originalSelection, seriesTitle: targetTitle, seriesYear: parsedYear,
            season: parsedSeason, episodeNumbers: targetEpisodeNumbers(), userReviewed: userReviewed)
        return preservingEpisodeTitles(in: mapped)
    }

    private func preservingEpisodeTitles(in mapped: MetadataSelection) -> MetadataSelection {
        guard !episodeTitleOverrides.isEmpty else { return mapped }
        var overrides = mapped.overrides
        let episodes = zip(originalSelection.anime?.sourceEpisodeNumbers ?? [], mapped.episodes).map { sourceNumber, episode in
            guard let title = episodeTitleOverrides[sourceNumber] else { return episode }
            overrides["episodeTitle.\(episode.number)"] = title
            return EpisodeMetadata(number: episode.number, title: Self.optionalEpisodeTitle(title), id: episode.id,
                                   actualTitleLanguage: episode.actualTitleLanguage)
        }
        return MetadataSelection(kind: mapped.kind, title: mapped.title, year: mapped.year, season: mapped.season,
            episodes: episodes, edition: mapped.edition, part: mapped.part, language: mapped.language,
            order: mapped.order, provenance: mapped.provenance, confirmed: mapped.confirmed, overrides: overrides,
            actualTitleLanguage: mapped.actualTitleLanguage, catalogURL: mapped.catalogURL, music: mapped.music,
            anime: mapped.anime)
    }

    private func targetEpisodeNumbers() throws -> [Int] {
        let components = targetEpisodeComponents
        let numbers = components.compactMap { Int($0) }
        guard let sourceCount = originalSelection.anime?.sourceEpisodeNumbers.count, components.count == sourceCount,
              components.count == numbers.count else { throw AnimeMappingError.invalidEpisodes }
        return numbers
    }

    private var targetEpisodeComponents: [String] {
        if episodes.contains(",") {
            return episodes.components(separatedBy: ",").flatMap { component in
                let values = component.split(whereSeparator: \.isWhitespace).map(String.init)
                return values.isEmpty ? [""] : values
            }
        }
        return episodes.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func compatibleTarget(_ target: MetadataSelection, source: MetadataSelection) -> MetadataSelection? {
        guard target.hasConfirmedAnimeSeasonMapping, let season = target.season,
              let mapped = try? AnimeEpisodeMapping.confirm(source, seriesTitle: target.title, seriesYear: target.year,
                season: season, episodeNumbers: target.episodes.map(\.number), userReviewed: true),
              target.kind == mapped.kind, target.title == mapped.title, target.year == mapped.year,
              target.order == mapped.order, target.provenance == mapped.provenance,
              target.catalogURL == mapped.catalogURL, target.language == mapped.language,
              target.actualTitleLanguage == mapped.actualTitleLanguage,
              target.anime == mapped.anime,
              target.edition == mapped.edition, target.part == mapped.part, target.music == mapped.music else { return nil }
        for (targetEpisode, sourceEpisode) in zip(target.episodes, mapped.episodes) {
            guard targetEpisode.number == sourceEpisode.number, targetEpisode.id == sourceEpisode.id,
                  targetEpisode.actualTitleLanguage == sourceEpisode.actualTitleLanguage else { return nil }
            if let title = target.overrides["episodeTitle.\(targetEpisode.number)"] {
                guard targetEpisode.title == optionalEpisodeTitle(title) else { return nil }
            } else if targetEpisode.title != sourceEpisode.title { return nil }
        }
        return target
    }

    private static func optionalEpisodeTitle(_ value: String) -> String? {
        let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }
}
