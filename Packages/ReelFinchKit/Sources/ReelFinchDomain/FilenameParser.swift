import Foundation

/// Extracts conservative local hints without selecting metadata or contacting a provider.
public enum FilenameParser {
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
        let editionPattern = #"(?i)\{edition-([^{}]*)\}"#
        let explicitEditions = allMatches(editionPattern, in: stem)
        if let match = explicitEditions.first, explicitEditions.count == 1 {
            let label = substring(match, group: 1, in: stem)
                .trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
            if label.isEmpty { warnings.append("The edition label is empty; review it manually.") }
            else { edition = label }
        } else if explicitEditions.count > 1 {
            warnings.append("Multiple edition labels require a manual choice.")
        }
        if !explicitEditions.isEmpty {
            stem = stem.replacingOccurrences(of: editionPattern, with: " ", options: .regularExpression)
        }

        // Server ID annotations are not title/year evidence. Importing a filename does
        // not verify its catalog identity, numbering order, or ownership of that ID.
        let catalogID = #"(?:(?:tmdb|tvdb)(?:id)?-[0-9]+|imdb(?:id)?-(?:tt)?[0-9]+)"#
        let catalogIDPattern = #"(?i)(?:\{\#(catalogID)\}|\[\#(catalogID)\]|\(\#(catalogID)\))"#
        if firstMatch(catalogIDPattern, in: stem) != nil {
            stem = stem.replacingOccurrences(of: catalogIDPattern, with: " ", options: .regularExpression)
            warnings.append("A catalog ID label was excluded from title and year hints. Confirm its identity and episode order; the label has not been verified.")
        }
        var titleEnd = stem.endIndex

        if let match = firstMatch(#"(?i)(?<![A-Za-z0-9])S([0-9]{1,4})E([0-9]{1,4})((?:-E[0-9]{1,4})|(?:E[0-9]{1,4})*)(?![A-Za-z0-9])"#, in: stem),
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
                episodes = [first] + allMatches(#"(?i)E([0-9]{1,4})"#, in: tail).compactMap { integer($0, group: 1, in: tail) }
                if Set(episodes).count != episodes.count || episodes != episodes.sorted() {
                    warnings.append("Episode numbers are duplicated or out of order; review the mapping.")
                    episodes = []
                }
            }
            let remainder = String(stem[range.upperBound...])
            if remainder.range(of: #"^-(?:[0-9]|[Ee](?:[0-9]|$|[ ._-]))"#, options: .regularExpression) != nil {
                warnings.append("Unrecognized episode range; use explicit S01E02-E03 numbering.")
                episodes = []
            }
        } else if let match = firstMatch(#"(?i)(?<![A-Za-z0-9])S([0-9]+)E(?:[0-9]+|(?=$|[ ._-]))"#, in: stem),
                  let range = Range(match.range, in: stem) {
            titleEnd = min(titleEnd, range.lowerBound)
            malformedEpisodeToken = true
            if let number = integer(match, group: 1, in: stem), number <= 9999 { season = number }
            warnings.append("Unrecognized episode numbering. Choose episode numbers manually.")
        } else if let match = firstMatch(#"(?i)(?<![A-Za-z0-9])([0-9]{1,2})x([0-9]{2,3})(?![A-Za-z0-9])"#, in: stem),
                  let range = Range(match.range, in: stem) {
            titleEnd = min(titleEnd, range.lowerBound)
            season = integer(match, group: 1, in: stem)
            episodes = [integer(match, group: 2, in: stem) ?? 0]
            let remainder = String(stem[range.upperBound...])
            if remainder.range(of: #"^[-][0-9]"#, options: .regularExpression) != nil {
                warnings.append("Unrecognized episode range; use explicit S01E02-E03 numbering.")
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
           let match = firstMatch(#"(?i)(?<![A-Za-z0-9])(Director['’]?s[ ._-]+Cut|Extended(?:[ ._-]+Edition)?|Theatrical(?:[ ._-]+Cut)?|Unrated|Remastered|Criterion)(?![A-Za-z0-9])"#, in: stem),
           let range = Range(match.range, in: stem) {
            edition = cleanTitle(String(stem[range]))
            titleEnd = min(titleEnd, range.lowerBound)
        }
        if let match = firstMatch(#"(?i)(?<![A-Za-z0-9])(?:480p|576p|720p|1080[pi]|2160p|4320p|BluRay|Blu-Ray|BDRip|BRRip|DVDRip|WEB[ ._-]?DL|WEBRip|HDTV|REMUX|HEVC|AV1|[xh][ ._-]?26[45]|AAC|AC3|DTS)(?![A-Za-z0-9])"#, in: stem),
           let range = Range(match.range, in: stem) { titleEnd = min(titleEnd, range.lowerBound) }

        let yearSearchEnd = titleEnd
        var partRange: Range<String.Index>?
        if let match = firstMatch(#"(?i)(?<![A-Za-z0-9])(?:CD|(?:Part|pt)[ ._-]*)([0-9]+)(?![A-Za-z0-9])"#, in: stem),
           let range = Range(match.range, in: stem) {
            if let number = integer(match, group: 1, in: stem), number > 0 { part = number }
            else { warnings.append("The part number is invalid; supply a positive number manually.") }
            partRange = range
            titleEnd = min(titleEnd, range.lowerBound)
        }

        // Leading numeral titles such as 1917 remain titles. The last distinct year before
        // episode/release evidence is the least surprising local movie-year hypothesis.
        let titlePrefix = String(stem[..<yearSearchEnd])
        let years = allMatches(#"(?<![0-9])((?:18|19|20)[0-9]{2})(?![0-9])"#, in: titlePrefix)
        for match in years.reversed() {
            guard let range = Range(match.range, in: stem),
                  partRange?.overlaps(range) != true,
                  !cleanTitle(String(stem[..<range.lowerBound])).isEmpty else { continue }
            year = integer(match, group: 1, in: stem)
            titleEnd = min(titleEnd, range.lowerBound)
            break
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
                               episodes: episodes, edition: edition, part: part, warnings: warnings)
    }

    private static func parseMotorsport(_ stem: String, edition: String?, warnings: [String]) -> ParsedMediaName? {
        var working = stem.trimmingCharacters(in: .whitespaces)
        if let bracketMatch = firstMatch(#"^\[[^\]]+\]\s*"#, in: working),
           let range = Range(bracketMatch.range, in: working) {
            working = String(working[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        let broadcasterPattern = #"(?i)^(?:Sky[ ._-]?(?:Sports[ ._-]?(?:F1[ ._-]?)?|F1[ ._-]?)|F1TV[ ._-]?|TNT[ ._-]?Sports[ ._-]?|Canal[ ._-]?\+?[ ._-]?|Viaplay[ ._-]?|BBC[ ._-]?|ESPN[ ._-]?)\s*"#
        if let broadcasterMatch = firstMatch(broadcasterPattern, in: working),
           let range = Range(broadcasterMatch.range, in: working) {
            let matchedStr = substring(broadcasterMatch, group: 0, in: working)
            let remainder = String(working[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if matchedStr.lowercased().contains("f1") && firstMatch(#"^(?:19|20)[0-9]{2}"#, in: remainder) != nil {
                working = "Formula 1 " + remainder
            } else {
                working = remainder
            }
        }

        let seriesPattern = #"(?i)^(?<series>Formula[ ._-]?[1-3]|F[1-3]|Formula[ ._-]?E|FE|MotoGP|Moto[ ._-]?[23]|IndyCar|WEC|World[ ._-]?Endurance[ ._-]?Championship|NASCAR(?:[ ._-]?(?:Cup|Xfinity|Truck)(?:[ ._-]?Series)?)?|Supercars(?:[ ._-]?Championship)?|V8[ ._-]?Supercars|DTM)(?![A-Za-z0-9])"#
        guard let seriesMatch = firstMatch(seriesPattern, in: working) else { return nil }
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

        let yearPattern = #"(?i)(?<![A-Za-z0-9])((?:19|20)[0-9]{2})(?=x[0-9]{1,4}(?![A-Za-z0-9])|[^A-Za-z0-9]|$)"#
        guard let yearMatch = firstMatch(yearPattern, in: working),
              let year = integer(yearMatch, group: 1, in: working) else { return nil }

        // Only whole round tokens count. In particular, HDR10, Race02 and x264 are not rounds.
        let roundPattern = #"(?i)(?<![A-Za-z0-9])(?:Round[ ._-]*|[RE]|(?:19|20)[0-9]{2}x)([0-9]{1,4})(?![A-Za-z0-9])"#
        let rounds = allMatches(roundPattern, in: working)
        let sessionPattern = #"(?i)(?<![A-Za-z0-9])(?:"# +
            #"Ted'?s[ ._-]?(?:(?:Qualifying|Race)[ ._-]?)?Notebook|Chequered[ ._-]?Flag|(?:Pre|Post)[ ._-]?Race|"# +
            #"Press[ ._-]?Conference|Paddock[ ._-]?Uncut|Weekend[ ._-]?Warm[ ._-]?Up|"# +
            #"Sprint(?:[ ._-]?(?:Qualifying|Shootout|Race))?|SQ|(?:Free[ ._-]?)?Practice[ ._-]?[1-3]|FP[1-3]|"# +
            #"Feature[ ._-]?Race|Qualifying|Quali|Q[1-3]|Warm[ ._-]?Up|(?:Main[ ._-]?)?Race)(?![A-Za-z0-9])"#
        let sessions = allMatches(sessionPattern, in: working).map {
            sessionLabel(substring($0, group: 0, in: working))
        }
        let hasEvent = firstMatch(#"(?i)(?<![A-Za-z0-9])(?:Grand[ ._-]?Prix|GP|E[ ._-]?Prix)(?![A-Za-z0-9])"#, in: working) != nil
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
        for pattern in [seriesPattern, roundPattern, yearPattern, sessionPattern,
            #"(?i)(?<![A-Za-z0-9])(?:1080[pi]|720p|2160p|4k|HDTV|WEB[ ._-]?DL|WEBRip|BluRay|F1TV|SkyF1(?:HD)?|C4F1|x26[45]|h26[45]|HEVC|HDR10|AAC[0-9.]*|DTS|SMCGILL(?:1969)?|VERUM|C4|MULTi|ENGLISH)(?![A-Za-z0-9])"#] {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        var event = cleanTitle(cleaned)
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
        if let match = firstMatch(#"^([0-9]{1,3})[ ._-]+"#, in: remainder),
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
        value.replacingOccurrences(of: #"[._]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-()[]")))
            .precomposedStringWithCanonicalMapping
    }
    private static func firstMatch(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        allMatches(pattern, in: text).first
    }
    private static func allMatches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }
    private static func substring(_ match: NSTextCheckingResult, group: Int, in text: String) -> String {
        guard let range = Range(match.range(at: group), in: text) else { return "" }
        return String(text[range])
    }
    private static func integer(_ match: NSTextCheckingResult, group: Int, in text: String) -> Int? {
        Int(substring(match, group: group, in: text))
    }
}
