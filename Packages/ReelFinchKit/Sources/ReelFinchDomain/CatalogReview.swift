import Foundation

/// Constructed only after the user chooses a resolved catalog match. A reset
/// must restore the provider's facts without copying back previous corrections.
public struct CatalogReview: Sendable {
    public let selection: MetadataSelection
    public let provider: MetadataSelection

    public init(confirmed resolved: MetadataSelection, parsed: ParsedMediaName, previous: MetadataSelection?) {
        let isMovie = resolved.kind == .movie
        func confirmed(edition: String?, part: Int?, overrides: [String: String]) -> MetadataSelection {
            MetadataSelection(kind: resolved.kind, title: resolved.title, year: resolved.year,
                season: resolved.season, episodes: resolved.episodes,
                edition: isMovie ? edition : nil, part: isMovie ? part : nil,
                language: resolved.language, order: resolved.order,
                provenance: resolved.provenance, confirmed: true, overrides: overrides,
                actualTitleLanguage: resolved.actualTitleLanguage, catalogURL: resolved.catalogURL,
                music: resolved.music, anime: resolved.anime)
        }
        provider = confirmed(edition: resolved.edition, part: resolved.part, overrides: [:])
        var overrides = resolved.overrides
        var edition = resolved.edition
        var part = resolved.part
        if isMovie, let previous, previous.kind == .movie, previous.confirmed {
            let manual: Bool
            if case .manual = previous.provenance { manual = true } else { manual = false }
            if edition == nil {
                edition = previous.edition
                if manual || previous.overrides["edition"] != nil { overrides["edition"] = edition ?? "" }
            }
            if part == nil {
                part = previous.part
                if manual || previous.overrides["part"] != nil { overrides["part"] = part.map(String.init) ?? "" }
            }
        } else if isMovie, previous == nil, parsed.kind == .movie {
            edition = edition ?? parsed.edition
            part = part ?? parsed.part
        }
        selection = confirmed(edition: edition, part: part, overrides: overrides)
    }
}
