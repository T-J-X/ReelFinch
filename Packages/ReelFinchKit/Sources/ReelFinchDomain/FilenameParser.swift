import Foundation

/// Extracts conservative local hints without selecting metadata or contacting a provider.
public enum FilenameParser {
    private static let editionPattern = #"(?i)\{edition-([^{}]*)\}"#
    // Even a malformed ID can contain a plausible year or episode number.
    private static let catalogPrefix = #"(?:tmdb|tvdb|imdb)(?:id)?-"#
    private static let catalogStart = #"(?i)[{(\[]\#(catalogPrefix)"#
    private static let catalogIDPattern = #"(?i)(?:\{\#(catalogPrefix)[^{}]*\}|\[\#(catalogPrefix)[^\[\]]*\]|\(\#(catalogPrefix)[^()]*\))"#

    /// Local evidence for filling a movie draft. A label on an episode may
    /// refer to the episode itself and must never become a series lookup.
    package static func movieLabel(in leafName: String) -> (namespace: String, value: String)? {
        guard leafName.utf8.count <= 1024, !leafName.contains("/"), !leafName.contains("\\"),
              leafName.rangeOfCharacter(from: .controlCharacters) == nil,
              SidecarAssociator.videoExtensions.contains((leafName as NSString).pathExtension.lowercased())
        else { return nil }
        let stem = Patterns.edition.replacing(in: (leafName as NSString).deletingPathExtension)
        guard stem.range(of: "{edition-", options: .caseInsensitive) == nil,
              let match = Patterns.catalogID.first(in: stem),
              Patterns.catalogOpening.matches(in: stem).count == 1,
              parse(leafName).kind == .movie else { return nil }
        let label = substring(match, group: 0, in: stem).dropFirst().dropLast()
        let parts = label.lowercased().split(separator: "-", maxSplits: 1)
        guard parts.count == 2, label.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let namespace = parts[0].hasSuffix("id") ? parts[0].dropLast(2) : parts[0]
        return (String(namespace), String(parts[1]))
    }

    public static func parse(_ leafName: String) -> ParsedMediaName {
        var stem = (leafName as NSString).deletingPathExtension
        let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "alac", "aiff", "aif", "wav", "ogg", "opus"]
        if audioExtensions.contains((leafName as NSString).pathExtension.lowercased()) { return parseMusic(stem) }
        var warnings: [String] = []
        var season: Int?
        var malformedEpisodeToken = false
        var episodes: [Int] = []
        var year: Int?
        var edition: String?
        var part: Int?

        // Plex's explicit marker can hold arbitrary labels, including years or text that
        // resembles episode/part numbering. Keep those labels out of identity inference.
        let explicitEditions = Patterns.edition.matches(in: stem)
        if let match = explicitEditions.first, explicitEditions.count == 1 {
            let label = substring(match, group: 1, in: stem)
                .trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
            if label.isEmpty { warnings.append("The edition label is empty; review it manually.") }
            else { edition = label }
        } else if explicitEditions.count > 1 {
            warnings.append("Multiple edition labels require a manual choice.")
        }
        if !explicitEditions.isEmpty {
            stem = Patterns.edition.replacing(in: stem)
        }

        // Server ID annotations are not title/year evidence. Importing a filename does
        // not verify its catalog identity, numbering order, or ownership of that ID.
        if Patterns.catalogOpening.first(in: stem) != nil {
            // For a missing or mismatched closer, discard only the marker and its
            // adjacent token. Preserve independent evidence elsewhere in the filename.
            stem = Patterns.catalogID.replacing(in: stem)
            stem = Patterns.damagedCatalogID.replacing(in: stem)
            warnings.append("A catalog ID label was excluded from title and year hints. Confirm its identity and episode order; the label has not been verified.")
        }
        var titleEnd = stem.endIndex

        // A second independent token may start another season or an unsupported
        // range. Never prefill just one end of it, even across notation styles.
        let tokens = Patterns.episodeTokens.matches(in: stem)
        var episodeEnd: String.Index?
        if tokens.count > 1, let first = tokens.first, let range = Range(first.range, in: stem) {
            titleEnd = range.lowerBound
            malformedEpisodeToken = true
            warnings.append("Several episode markers need review. Enter the season and all episode numbers manually.")
        } else if let match = Patterns.episode.first(in: stem),
           let range = Range(match.range, in: stem) {
            titleEnd = min(titleEnd, range.lowerBound)
            season = integer(match, group: 1, in: stem)
            let first = integer(match, group: 2, in: stem) ?? 0
            let tail = substring(match, group: 3, in: stem)
            if tail.hasPrefix("-") {
                let last = Int(tail.dropFirst(2)) ?? -1
                if last >= first && last - first <= 99 { episodes = Array(first...last) }
                else { warnings.append("Episode range is reversed or too large; choose episode numbers manually.") }
            } else {
                episodes = [first] + Patterns.episodeSuffix.matches(in: tail).compactMap { integer($0, group: 1, in: tail) }
                if Set(episodes).count != episodes.count || episodes != episodes.sorted() {
                    warnings.append("Episode numbers are duplicated or out of order; review the mapping.")
                    episodes = []
                }
            }
            episodeEnd = range.upperBound
        } else if let match = Patterns.partialEpisode.first(in: stem),
                  let range = Range(match.range, in: stem) {
            titleEnd = min(titleEnd, range.lowerBound)
            malformedEpisodeToken = true
            if let number = integer(match, group: 1, in: stem), number <= 9999 { season = number }
            warnings.append("Unrecognized episode numbering. Choose episode numbers manually.")
        } else if let match = Patterns.shortEpisode.first(in: stem),
                  let range = Range(match.range, in: stem) {
            titleEnd = min(titleEnd, range.lowerBound)
            season = integer(match, group: 1, in: stem)
            episodes = [integer(match, group: 2, in: stem) ?? 0]
            episodeEnd = range.upperBound
        }
        let release = Patterns.releaseInfo.first(in: stem).flatMap { Range($0.range, in: stem) }
        if let episodeEnd {
            let end = release.flatMap { $0.lowerBound >= episodeEnd ? $0.lowerBound : nil } ?? stem.endIndex
            if hasEpisodeContinuation(stem[episodeEnd..<end], beforeRelease: end < stem.endIndex) {
                warnings.append("Unrecognized episode range. Use explicit S01E02-E03 numbering.")
                episodes = []
            }
        }

        if episodes.contains(0) {
            warnings.append("Episode zero requires a manual numbering decision. Season zero is supported for specials with positive episode numbers.")
            episodes = []
        }

        // Explicit TV numbering, even an invalid range, takes precedence over racing hints.
        if season == nil, !malformedEpisodeToken, let motorsport = parseMotorsport(stem, edition: edition, warnings: warnings) {
            return motorsport
        }

        if explicitEditions.isEmpty,
           let match = Patterns.editionName.first(in: stem),
           let range = Range(match.range, in: stem) {
            edition = cleanTitle(String(stem[range]))
            titleEnd = min(titleEnd, range.lowerBound)
        }
        if let release { titleEnd = min(titleEnd, release.lowerBound) }

        // Leading numeral titles such as 1917 remain titles. The last distinct year before
        // episode/release evidence wins. No split number may supply that year.
        let markers = Patterns.splitPart.matches(in: stem)
        let titlePrefix = String(stem[..<titleEnd])
        let years = Patterns.year.matches(in: titlePrefix)
        var yearRange: Range<String.Index>?
        for match in years.reversed() {
            guard let range = Range(match.range, in: stem),
                  !markers.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }),
                  !cleanTitle(String(stem[..<range.lowerBound])).isEmpty else { continue }
            year = integer(match, group: 1, in: stem)
            yearRange = range
            titleEnd = min(titleEnd, range.lowerBound)
            break
        }
        // ReelFinch writes split markers after the year. In "Part 2 (2020) - pt1"
        // the first number belongs to the title. Retain the older Film.Part.1.2020 form.
        var splits = markers
        if let yearRange, !markers.isEmpty {
            let trailing = markers.filter { (Range($0.range, in: stem)?.lowerBound ?? stem.startIndex) >= yearRange.upperBound }
            if !trailing.isEmpty {
                splits = trailing
            } else if let first = markers.first, let range = Range(first.range, in: stem),
                      range.upperBound <= yearRange.lowerBound,
                      stem[range.lowerBound..<yearRange.lowerBound].range(of: #"(?i)^part\s+[0-9]+\s+\($"#, options: .regularExpression) != nil {
                splits = []
            }
        }
        var possibleSequelTitle: String?
        if let match = splits.first, let range = Range(match.range, in: stem) {
            titleEnd = min(titleEnd, range.lowerBound)
            if splits.count > 1 {
                warnings.append("Multiple part labels require a manual choice.")
            } else if let number = integer(match, group: 1, in: stem), number > 0 {
                part = number
                if let yearRange, range.upperBound <= yearRange.lowerBound,
                   cleanTitle(String(stem[range.upperBound..<yearRange.lowerBound])).isEmpty {
                    possibleSequelTitle = sequelTitle(cleanTitle(String(stem[..<range.upperBound])), part: number)
                }
            } else {
                warnings.append("The part number is invalid. Supply a positive number manually.")
            }
        }
        let title = cleanTitle(String(stem[..<titleEnd]))
        if title.isEmpty { warnings.append("No title could be inferred from this filename.") }
        let kind: MediaKind = season != nil || malformedEpisodeToken ? .episode : (year != nil ? .movie : .unknown)
        if kind == .unknown {
            warnings.append("Media kind and metadata require review.")
            if stem.range(of: #"(?:^|[ ._-])[0-9]{2,4}(?:$|[ ._-])"#, options: .regularExpression) != nil {
                warnings.append("A bare number is not interpreted as episode numbering.")
            }
        }
        return ParsedMediaName(title: title, year: year, kind: kind, season: season,
                               episodes: episodes, edition: edition, part: part, warnings: warnings,
                               possibleSequelTitle: kind == .movie ? possibleSequelTitle : nil)
    }

    private static func hasEpisodeContinuation(_ remainder: Substring, beforeRelease: Bool) -> Bool {
        let tail = String(remainder)
        if Patterns.episodeContinuation.first(in: tail) != nil { return true }
        guard let list = Patterns.spacedEpisodeNumbers.first(in: tail),
              let range = Range(list.range, in: tail) else { return false }
        let suffix = tail[range.upperBound...].drop(while: { " ._".contains($0) })
        if suffix.isEmpty { return true }
        // The release token itself was excluded. Only its opening bracket can remain.
        if beforeRelease, suffix == "[" || suffix == "(" || suffix == "{" { return true }
        // A dash alone can introduce "24 Hours", "24-7" or "24: The Long Day".
        guard tail[range].contains(where: { ",+&".contains($0) }) else { return false }
        return suffix.hasPrefix(": ") || suffix.hasPrefix("- ") || suffix.hasPrefix("– ") || suffix.hasPrefix("— ")
    }

    /// Normalize only a matching terminal Part/pt number. CD is always a split marker.
    static func sequelTitle(_ title: String, part: Int) -> String? {
        guard let match = Patterns.sequelPart.first(in: title),
              integer(match, group: 1, in: title) == part,
              let marker = Range(match.range, in: title) else { return nil }
        let prefix = cleanTitle(String(title[..<marker.lowerBound]))
        return prefix.isEmpty ? "Part \(part)" : "\(prefix) Part \(part)"
    }

    private static func parseMotorsport(_ stem: String, edition: String?, warnings: [String]) -> ParsedMediaName? {
        var working = stem.trimmingCharacters(in: .whitespaces)
        if let bracketMatch = Patterns.sourceLabel.first(in: working),
           let range = Range(bracketMatch.range, in: working) {
            working = String(working[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        if let broadcasterMatch = Patterns.broadcaster.first(in: working),
           let range = Range(broadcasterMatch.range, in: working) {
            let matchedStr = substring(broadcasterMatch, group: 0, in: working)
            let remainder = String(working[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if matchedStr.lowercased().contains("f1") && Patterns.leadingRaceYear.first(in: remainder) != nil {
                working = "Formula 1 " + remainder
            } else {
                working = remainder
            }
        }

        guard let seriesMatch = Patterns.series.first(in: working) else { return nil }
        let seriesRaw = substring(seriesMatch, group: 1, in: working)
        let seriesCode = seriesRaw.lowercased().filter { $0.isLetter || $0.isNumber }
        let seriesTitle: String
        switch seriesCode {
        case "formula1", "f1": seriesTitle = "Formula 1"
        case "formula2", "f2": seriesTitle = "Formula 2"
        case "formula3", "f3": seriesTitle = "Formula 3"
        case "formulae", "fe": seriesTitle = "Formula E"
        case "motogp": seriesTitle = "MotoGP"
        case "moto2": seriesTitle = "Moto2"
        case "moto3": seriesTitle = "Moto3"
        case "indycar": seriesTitle = "IndyCar"
        case "wec", "worldendurancechampionship": seriesTitle = "WEC"
        case "dtm": seriesTitle = "DTM"
        case let code where code.hasPrefix("nascar"): seriesTitle = "NASCAR"
        case let code where code.contains("supercars"): seriesTitle = "Supercars"
        default: seriesTitle = cleanTitle(seriesRaw)
        }

        guard let yearMatch = Patterns.raceYear.first(in: working),
              let year = integer(yearMatch, group: 1, in: working) else { return nil }

        // Only whole round tokens count. In particular, HDR10, Race02 and x264 are not rounds.
        let rounds = Patterns.round.matches(in: working)
        let sessions = Patterns.session.matches(in: working).map {
            sessionLabel(substring($0, group: 0, in: working))
        }
        let hasEvent = Patterns.event.first(in: working) != nil
        let hasRound = rounds.contains { !substring($0, group: 0, in: working).lowercased().hasPrefix("e") }
        // A movie can have a racing series name and a release year, for example F1 (2025).
        guard hasRound || hasEvent || !sessions.isEmpty else { return nil }

        var episodes: [Int] = []
        if rounds.count == 1, let match = rounds.first, let round = integer(match, group: 1, in: working),
           round > 0, let range = Range(match.range, in: working),
           working[range.upperBound...].range(of: #"^-[0-9]"#, options: .regularExpression) == nil {
            episodes = [round]
        }

        var cleaned = working
        for pattern in [Patterns.series, Patterns.round, Patterns.raceYear, Patterns.session, Patterns.sourceInfo] {
            cleaned = pattern.replacing(in: cleaned)
        }
        let eventText = Patterns.emptyBrackets.replacing(in: cleaned)
        var event = cleanTitle(eventText)
        let lower = event.lowercased()
        if lower == "gp" || lower.hasSuffix(" gp") {
            event = cleanTitle(String(event.dropLast(2)) + "Grand Prix")
        } else if !event.isEmpty, !hasEvent, ["Formula 1", "Formula 2", "Formula 3", "MotoGP", "Moto2", "Moto3"].contains(seriesTitle) {
            event += " Grand Prix"
        }
        let label = ([event] + sessions).filter { !$0.isEmpty }.joined(separator: " - ")
        var warnings = warnings
        if let round = episodes.first {
            warnings.append("The filename suggests season \(year), round \(round). Verify the episode mapping against the selected catalog.")
        } else {
            warnings.append("No single positive round number was identified. Confirm the episode numbering manually.")
        }
        if sessions.count > 1 { warnings.append("Multiple session labels require a manual episode title.") }

        // Retain the legacy display label, but only one numbered session can suggest a title.
        return ParsedMediaName(title: seriesTitle, year: year, kind: .episode, season: year,
            episodes: episodes, edition: edition ?? (label.isEmpty ? nil : label), warnings: warnings,
            episodeTitleHint: episodes.count == 1 && sessions.count == 1 ? label : nil)
    }

    private static func sessionLabel(_ token: String) -> String {
        switch token.lowercased().filter({ $0.isLetter || $0.isNumber }) {
        case "sprintqualifying", "sprintshootout", "sq": "Sprint Qualifying"
        case "sprint", "sprintrace": "Sprint"
        case "practice1", "freepractice1", "fp1": "Free Practice 1"
        case "practice2", "freepractice2", "fp2": "Free Practice 2"
        case "practice3", "freepractice3", "fp3": "Free Practice 3"
        case "featurerace": "Feature Race"
        case "qualifying", "quali", "q1", "q2", "q3": "Qualifying"
        case "warmup": "Warmup"
        case "mainrace", "race": "Race"
        default: cleanTitle(token)
        }
    }

    private static func parseMusic(_ stem: String) -> ParsedMediaName {
        var remainder = stem
        var track: Int?
        var artist: String?
        var warnings = ["Music filename values are suggestions. Review artist, title and release numbering before renaming."]
        if let match = Patterns.track.first(in: remainder),
           let range = Range(match.range, in: remainder) {
            track = integer(match, group: 1, in: remainder)
            remainder = String(remainder[range.upperBound...])
            if track == 0 { track = nil; warnings.append("Track zero requires a manual numbering decision.") }
        }
        let spacedParts = remainder.components(separatedBy: " - ")
        let parts = spacedParts.count == 2 ? spacedParts : remainder.components(separatedBy: "-")
        if parts.count == 2 {
            let candidate = cleanTitle(parts[0])
            if !candidate.isEmpty { artist = candidate; remainder = parts[1] }
        }
        let title = cleanTitle(remainder)
        if title.isEmpty { warnings.append("Supply a track title.") }
        return ParsedMediaName(title: title, kind: .music, warnings: warnings,
                               music: MusicMetadata(artist: artist, trackNumber: track))
    }

    private static func cleanTitle(_ value: String) -> String {
        let separated = Patterns.separators.replacing(in: value)
        let spaced = Patterns.spaces.replacing(in: separated)
        // Cutting before a year can leave an opening delimiter. A closing
        // bracket or a leading parenthesis may belong to the title itself.
        return Patterns.openBrackets.replacing(in: spaced, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-")))
            .precomposedStringWithCanonicalMapping
    }

    // Cache only fixed grammar. Every match uses the current leaf and its own
    // UTF-16 range. No user strings or results are retained between scans.
    private struct Expression: Sendable {
        private let regex: NSRegularExpression?

        init(_ pattern: String) { regex = try? NSRegularExpression(pattern: pattern) }

        func first(in text: String) -> NSTextCheckingResult? {
            regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        }

        func matches(in text: String) -> [NSTextCheckingResult] {
            regex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        }

        func replacing(in text: String, with replacement: String = " ") -> String {
            regex?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                            withTemplate: replacement) ?? text
        }
    }

    private enum Patterns {
        static let edition = Expression(editionPattern)
        static let catalogID = Expression(catalogIDPattern)
        static let catalogOpening = Expression(catalogStart)
        static let damagedCatalogID = Expression(#"\#(catalogStart)\s*[A-Za-z0-9]*[}\])]?"#)
        static let episodeTokens = Expression(#"(?i)(?<![A-Za-z0-9])(?:S[0-9]+E(?=[0-9]|[ ._-]|$)|[0-9]{1,2}x[0-9]{2,3}(?![A-Za-z0-9]))"#)
        static let episode = Expression(#"(?i)(?<![A-Za-z0-9])S([0-9]{1,4})E([0-9]{1,4})((?:-E[0-9]{1,4})|(?:E[0-9]{1,4})*)(?![A-Za-z0-9])"#)
        static let episodeSuffix = Expression(#"(?i)E([0-9]{1,4})"#)
        static let episodeContinuation = Expression(#"(?i)^(?:[ ._+,&–—-]+E(?=[0-9]|$|[ ._-])|[+,&–—-][0-9]+(?![A-Za-z0-9]))"#)
        static let spacedEpisodeNumbers = Expression(#"^[ ._]*[+,&–—-][ ._]*[0-9]+(?:[ ._]*[+,&][ ._]*[0-9]+)*"#)
        static let partialEpisode = Expression(#"(?i)(?<![A-Za-z0-9])S([0-9]+)E(?:[0-9]+|(?=$|[ ._-]))"#)
        static let shortEpisode = Expression(#"(?i)(?<![A-Za-z0-9])([0-9]{1,2})x([0-9]{2,3})(?![A-Za-z0-9])"#)
        static let editionName = Expression(#"(?i)(?<![A-Za-z0-9])(Director['’]?s[ ._-]+Cut|Extended(?:[ ._-]+Edition)?|Theatrical(?:[ ._-]+Cut)?|Unrated|Remastered|Criterion)(?![A-Za-z0-9])"#)
        static let releaseInfo = Expression(#"(?i)(?<![A-Za-z0-9])(?:480p|576p|720p|1080[pi]|2160p|4320p|BluRay|Blu-Ray|BDRip|BRRip|DVDRip|WEB[ ._-]?DL|WEBRip|HDTV|REMUX|HEVC|AV1|[xh][ ._-]?26[45]|AAC|AC3|DTS)(?![A-Za-z0-9])"#)
        static let splitPart = Expression(#"(?i)(?<![A-Za-z0-9])(?:CD|(?:Part|pt)[ ._-]*)([0-9]+)(?![A-Za-z0-9])"#)
        static let sequelPart = Expression(#"(?i)\b(?:Part|pt)[ ._-]*([0-9]+)$"#)
        static let year = Expression(#"(?<![0-9])((?:18|19|20)[0-9]{2})(?![0-9])"#)
        static let sourceLabel = Expression(#"^\[[^\]]+\]\s*"#)
        static let broadcaster = Expression(#"(?i)^(?:Sky[ ._-]?(?:Sports[ ._-]?(?:F1[ ._-]?)?|F1[ ._-]?)|F1TV[ ._-]?|TNT[ ._-]?Sports[ ._-]?|Canal[ ._-]?\+?[ ._-]?|Viaplay[ ._-]?|BBC[ ._-]?|ESPN[ ._-]?)\s*"#)
        static let leadingRaceYear = Expression(#"^(?:19|20)[0-9]{2}"#)
        static let series = Expression(#"(?i)^(?<series>Formula[ ._-]?[1-3]|F[1-3]|Formula[ ._-]?E|FE|MotoGP|Moto[ ._-]?[23]|IndyCar|WEC|World[ ._-]?Endurance[ ._-]?Championship|NASCAR(?:[ ._-]?(?:Cup|Xfinity|Truck)(?:[ ._-]?Series)?)?|Supercars(?:[ ._-]?Championship)?|V8[ ._-]?Supercars|DTM)(?![A-Za-z0-9])"#)
        static let raceYear = Expression(#"(?i)(?<![A-Za-z0-9])((?:19|20)[0-9]{2})(?=x[0-9]{1,4}(?![A-Za-z0-9])|[^A-Za-z0-9]|$)"#)
        static let round = Expression(#"(?i)(?<![A-Za-z0-9])(?:Round[ ._-]*|[RE]|(?:19|20)[0-9]{2}x)([0-9]{1,4})(?![A-Za-z0-9])"#)
        static let session = Expression(#"(?i)(?<![A-Za-z0-9])(?:"# +
            #"Ted'?s[ ._-]?(?:(?:Qualifying|Race)[ ._-]?)?Notebook|Chequered[ ._-]?Flag|(?:Pre|Post)[ ._-]?Race|"# +
            #"Press[ ._-]?Conference|Paddock[ ._-]?Uncut|Weekend[ ._-]?Warm[ ._-]?Up|"# +
            #"Sprint(?:[ ._-]?(?:Qualifying|Shootout|Race))?|SQ|(?:Free[ ._-]?)?Practice[ ._-]?[1-3]|FP[1-3]|"# +
            #"Feature[ ._-]?Race|Qualifying|Quali|Q[1-3]|Warm[ ._-]?Up|(?:Main[ ._-]?)?Race)(?![A-Za-z0-9])"#)
        static let event = Expression(#"(?i)(?<![A-Za-z0-9])(?:Grand[ ._-]?Prix|GP|E[ ._-]?Prix)(?![A-Za-z0-9])"#)
        static let sourceInfo = Expression(#"(?i)(?<![A-Za-z0-9])(?:1080[pi]|720p|2160p|4k|HDTV|WEB[ ._-]?DL|WEBRip|BluRay|F1TV|SkyF1(?:HD)?|C4F1|x26[45]|h26[45]|HEVC|HDR10|AAC[0-9.]*|DTS|SMCGILL(?:1969)?|VERUM|C4|MULTi|ENGLISH)(?![A-Za-z0-9])"#)
        static let emptyBrackets = Expression(#"\(\s*\)|\[\s*\]"#)
        static let track = Expression(#"^([0-9]{1,3})[ ._-]+"#)
        static let separators = Expression(#"[._]+"#)
        static let spaces = Expression(#"\s+"#)
        static let openBrackets = Expression(#"[ (\[-]+$"#)
    }

    private static func substring(_ match: NSTextCheckingResult, group: Int, in text: String) -> String {
        guard let range = Range(match.range(at: group), in: text) else { return "" }
        return String(text[range])
    }
    private static func integer(_ match: NSTextCheckingResult, group: Int, in text: String) -> Int? {
        Int(substring(match, group: group, in: text))
    }
}
