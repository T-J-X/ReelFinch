import Foundation

/// Keeps MyAnimeList entry numbering separate from the user's reviewed library numbering.
public enum AnimeEpisodeMapping {
    /// Confirms a one-to-one mapping without changing the catalog identity or asserting aired order.
    public static func confirm(_ source: MetadataSelection, seriesTitle: String, seriesYear: Int?,
                               season: Int, episodeNumbers: [Int], userReviewed: Bool) throws -> MetadataSelection {
        guard userReviewed else { throw AnimeMappingError.reviewRequired }
        guard source.kind == .episode, source.order == .absolute,
              case .catalog(let identity, _) = source.provenance,
              identity.provider == .jikan, identity.kind == .episode, identity.order == .absolute,
              identity.orderRawValue == "myanimelist-entry", let anime = source.anime,
              !anime.sourceEpisodeNumbers.isEmpty, anime.sourceEpisodeNumbers.count <= 100,
              anime.sourceEpisodeNumbers.allSatisfy({ (1...99999).contains($0) }),
              Set(anime.sourceEpisodeNumbers).count == anime.sourceEpisodeNumbers.count,
              source.episodes.count == anime.sourceEpisodeNumbers.count,
              source.episodes.compactMap(\.id) == identity.episodeIDs,
              identity.episodeIDs.count == source.episodes.count,
              Set(identity.episodeIDs).count == source.episodes.count else {
            throw AnimeMappingError.invalidSource
        }
        let title = seriesTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw AnimeMappingError.missingTitle
        }
        if let seriesYear, !(1...9999).contains(seriesYear) { throw AnimeMappingError.invalidYear }
        guard (0...999).contains(season) else { throw AnimeMappingError.invalidSeason }
        guard episodeNumbers.count == source.episodes.count,
              episodeNumbers.allSatisfy({ (1...9999).contains($0) }),
              episodeNumbers == episodeNumbers.sorted(),
              Set(episodeNumbers).count == episodeNumbers.count else { throw AnimeMappingError.invalidEpisodes }
        let episodes = zip(source.episodes, episodeNumbers).map { original, number in
            EpisodeMetadata(number: number, title: original.title, id: original.id,
                            actualTitleLanguage: original.actualTitleLanguage)
        }
        var overrides = source.overrides
        overrides["title"] = title
        overrides["year"] = seriesYear.map(String.init) ?? ""
        overrides["season"] = String(season)
        overrides["episodes"] = episodeNumbers.map(String.init).joined(separator: ", ")
        overrides["animeSeasonMapping"] = "user-reviewed"
        return MetadataSelection(kind: .episode, title: title, year: seriesYear, season: season,
            episodes: episodes, edition: source.edition, part: source.part, language: source.language,
            order: source.order, provenance: source.provenance, confirmed: true, overrides: overrides,
            actualTitleLanguage: source.actualTitleLanguage, catalogURL: source.catalogURL, music: source.music,
            anime: AnimeMetadata(sourceEpisodeNumbers: anime.sourceEpisodeNumbers, seasonMappingConfirmed: true,
                                 episodeFacts: anime.episodeFacts))
    }
}

/// Correctable mapping errors; no fallback or automatic season conversion is performed.
public enum AnimeMappingError: Error, LocalizedError, Sendable, Equatable {
    case reviewRequired, invalidSource, missingTitle, invalidYear, invalidSeason, invalidEpisodes

    public var errorDescription: String? {
        switch self {
        case .reviewRequired: "Review and confirm the anime episode mapping first."
        case .invalidSource: "Choose exact MyAnimeList episodes again; the catalog identity is incomplete."
        case .missingTitle: "Enter the target library's series title."
        case .invalidYear: "Enter a valid series premiere year, or leave it unknown."
        case .invalidSeason: "Enter a season from 0 to 999. Season 0 is for specials."
        case .invalidEpisodes: "Supply one distinct, ascending target episode number per catalog episode (1–9999)."
        }
    }
}
