import Foundation

/// Editable, unconfirmed text that becomes immutable metadata only after validation.
public struct ManualMetadataDraft: Sendable, Equatable {
    /// The user's explicit choice; missing TV numbering never changes this to a movie.
    public var kind: MediaKind
    /// A movie, series, or track title, depending on `kind`.
    public var title = ""
    /// Release year for movies/music, or series premiere year for TV.
    public var year = ""
    /// TV season, including zero for specials.
    public var season = ""
    /// Distinct episode numbers separated by commas or whitespace.
    public var episodes = ""
    /// Individual titles keyed by episode number; punctuation is always literal.
    public var episodeTitles: [Int: String] = [:]
    /// Optional movie edition, cleared by empty text.
    public var edition = ""
    /// Optional movie part number, cleared by empty text.
    public var part = ""
    /// Optional performing artist.
    public var artist = ""
    /// Optional release title.
    public var album = ""
    /// Optional album artist; it is never inferred from the performing artist.
    public var albumArtist = ""
    /// Optional position within the release disc.
    public var track = ""
    /// Optional release disc number.
    public var disc = ""
    /// Optional total number of release discs, cleared by empty text.
    public var discCount = ""

    /// Begins empty input for a known media kind.
    public init(kind: MediaKind) { self.kind = kind }

    /// Loads reviewed values when present, otherwise using unconfirmed filename hints.
    public init(parsed: ParsedMediaName, selection: MetadataSelection?) {
        let sourceKind = selection?.kind ?? parsed.kind
        kind = sourceKind == .series ? .episode : (sourceKind == .unknown ? .movie : sourceKind)
        title = selection?.title ?? parsed.title
        year = (selection == nil ? parsed.year : selection?.year).map(String.init) ?? ""
        season = (selection == nil ? parsed.season : selection?.season).map(String.init) ?? ""
        episodes = (selection?.episodes.map(\.number) ?? parsed.episodes).map(String.init).joined(separator: ", ")
        if let selectionEpisodes = selection?.episodes {
            for episode in selectionEpisodes { episodeTitles[episode.number] = episode.title ?? "" }
        } else if parsed.kind == .episode, parsed.episodes.count == 1, let number = parsed.episodes.first,
                  let hint = Self.optionalText(parsed.episodeTitleHint ?? "") {
            episodeTitles[number] = hint
        }
        if kind == .movie { edition = (selection == nil ? parsed.edition : selection?.edition) ?? "" }
        part = (selection == nil ? parsed.part : selection?.part).map(String.init) ?? ""
        let music = selection == nil ? parsed.music : selection?.music
        artist = music?.artist ?? ""
        album = music?.album ?? ""
        albumArtist = music?.albumArtist ?? ""
        track = music?.trackNumber.map(String.init) ?? ""
        disc = music?.discNumber.map(String.init) ?? ""
        discCount = music?.discCount.map(String.init) ?? ""
    }

    /// Validates and sorts numbering without moving titles between episodes.
    public func episodeNumbers() throws -> [Int] {
        guard !episodes.allSatisfy(\.isWhitespace) else { throw ManualMetadataError.missingEpisodeNumbers }
        var numbers: Set<Int> = []
        // Whitespace can separate numbers. An explicit comma must still have
        // a value on both sides, including during individual batch repairs.
        for field in episodes.split(separator: ",", omittingEmptySubsequences: false) {
            let tokens = field.split(whereSeparator: \.isWhitespace)
            guard !tokens.isEmpty else { throw ManualMetadataError.invalidEpisodeNumbers }
            for token in tokens {
                guard token.utf8.allSatisfy({ (48...57).contains($0) }),
                      let number = Int(token), (1...9999).contains(number),
                      numbers.insert(number).inserted else { throw ManualMetadataError.invalidEpisodeNumbers }
            }
        }
        return numbers.sorted()
    }

    /// Confirms validated input, retaining catalog evidence only when the media kind is unchanged.
    public func selection(previous: MetadataSelection?, language: String, order: EpisodeOrder) throws -> MetadataSelection {
        guard [.movie, .episode, .music].contains(kind) else { throw ManualMetadataError.unsupportedKind }
        guard let title = Self.optionalText(title) else { throw ManualMetadataError.missingTitle }
        let year = try Self.number(year, error: .invalidYear)
        let source = previous?.kind == kind ? previous : nil
        var overrides = source?.overrides ?? [:]
        if source != nil { overrides.merge(["title": title, "year": self.year]) { _, new in new } }
        var season: Int?
        var resolvedEpisodes: [EpisodeMetadata] = []
        var edition: String?
        var part: Int?
        var music: MusicMetadata?
        switch kind {
        case .movie:
            edition = Self.optionalText(self.edition)
            part = try Self.number(self.part, range: 1...Int.max, error: .invalidPart)
            if source != nil { overrides.merge(["edition": self.edition, "part": self.part]) { _, new in new } }
        case .episode:
            season = try Self.number(self.season, range: 0...9999, error: .invalidSeason)
            guard season != nil else { throw ManualMetadataError.missingSeason }
            let numbers = try episodeNumbers()
            resolvedEpisodes = numbers.map { number in
                let original = source?.season == season ? source?.episodes.first { $0.number == number } : nil
                return EpisodeMetadata(number: number, title: Self.optionalText(episodeTitles[number] ?? ""),
                    id: original?.id, actualTitleLanguage: original?.actualTitleLanguage)
            }
            if source != nil {
                overrides.merge(["season": self.season, "episodes": numbers.map(String.init).joined(separator: ", ")]) { _, new in new }
                for number in numbers { overrides["episodeTitle.\(number)"] = episodeTitles[number] ?? "" }
            }
        case .music:
            let track = try Self.number(self.track, error: .invalidTrack)
            let disc = try Self.number(self.disc, error: .invalidDisc)
            let count = try Self.number(discCount, error: .invalidDiscCount)
            if let disc, let count, disc > count { throw ManualMetadataError.discExceedsTotal }
            music = MusicMetadata(artist: Self.optionalText(artist), album: Self.optionalText(album),
                albumArtist: Self.optionalText(albumArtist), trackNumber: track, discNumber: disc, discCount: count,
                releaseID: source?.music?.releaseID, storefront: source?.music?.storefront)
            if source != nil {
                overrides.merge(["artist": artist, "album": album, "albumArtist": albumArtist,
                    "track": self.track, "disc": self.disc, "discCount": discCount]) { _, new in new }
            }
        default: break
        }
        let provenance: MetadataProvenance
        switch source?.provenance {
        case .catalog(let identity, let date): provenance = .catalog(identity: identity, retrievedAt: date)
        case .manual(let id, let revision): provenance = .manual(selectionID: id, revision: revision + 1)
        case nil: provenance = .manual(selectionID: UUID(), revision: 1)
        }
        let anime = source?.anime.map { original in
            AnimeMetadata(sourceEpisodeNumbers: original.sourceEpisodeNumbers,
                seasonMappingConfirmed: original.seasonMappingConfirmed && source?.title == title && source?.year == year &&
                    source?.season == season && source?.episodes.map(\.number) == resolvedEpisodes.map(\.number),
                episodeFacts: original.episodeFacts)
        }
        return MetadataSelection(kind: kind, title: title, year: year, season: season, episodes: resolvedEpisodes,
            edition: edition, part: part, language: source?.language ?? language, order: source?.order ?? order,
            provenance: provenance, confirmed: true, overrides: overrides,
            actualTitleLanguage: source?.actualTitleLanguage, catalogURL: source?.catalogURL, music: music, anime: anime)
    }

    private static func optionalText(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func number(_ value: String, range: ClosedRange<Int> = 1...9999,
                               error: ManualMetadataError) throws -> Int? {
        guard let text = optionalText(value) else { return nil }
        guard let number = Int(text), range.contains(number) else { throw error }
        return number
    }
}

/// Recoverable input errors that leave the draft and reviewed metadata unchanged.
public enum ManualMetadataError: Error, LocalizedError, Sendable, Equatable {
    case unsupportedKind, missingTitle, invalidYear, missingSeason, invalidSeason
    case missingEpisodeNumbers, invalidEpisodeNumbers, invalidPart, invalidTrack, invalidDisc, invalidDiscCount, discExceedsTotal

    public var errorDescription: String? {
        switch self {
        case .unsupportedKind: "Choose Movie, TV Episode, or Music."
        case .missingTitle: "Enter a title."
        case .invalidYear: "Enter a year from 1 to 9999, or leave it unknown."
        case .missingSeason: "TV episodes need a season number. Use 0 for specials."
        case .invalidSeason: "Enter a season number from 0 to 9999. Use 0 for specials."
        case .missingEpisodeNumbers: "TV episodes need at least one episode number."
        case .invalidEpisodeNumbers: "Enter distinct episode numbers from 1 to 9999, separated by commas."
        case .invalidPart: "Enter a positive whole part number, or leave it empty."
        case .invalidTrack: "Enter a track number from 1 to 9999, or leave it unknown."
        case .invalidDisc: "Enter a disc number from 1 to 9999, or leave it unknown."
        case .invalidDiscCount: "Enter a total disc count from 1 to 9999, or leave it unknown."
        case .discExceedsTotal: "The disc number cannot exceed the total disc count."
        }
    }
}
