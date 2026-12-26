import Foundation

/// Extracts conservative local hints without selecting metadata or contacting a provider.
public enum FilenameParser {
    public static func parse(_ leafName: String) -> ParsedMediaName {
        var stem = (leafName as NSString).deletingPathExtension
        let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "alac", "aiff", "aif", "wav", "ogg", "opus"]
        if audioExtensions.contains((leafName as NSString).pathExtension.lowercased()) { return parseMusic(stem) }
        if let motorsport = parseMotorsport(stem) { return motorsport }
        var warnings: [String] = []
        var season: Int?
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
            if remainder.range(of: #"^[-]([0-9]|[Ee][0-9])"#, options: .regularExpression) != nil {
                warnings.append("Unrecognized episode range; use explicit S01E02-E03 numbering.")
                episodes = []
            }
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
        let kind: MediaKind = season != nil ? .episode : (year != nil ? .movie : .unknown)
        if kind == .unknown {
            warnings.append("Media kind and metadata require review.")
            if stem.range(of: #"(?:^|[ ._-])[0-9]{2,4}(?:$|[ ._-])"#, options: .regularExpression) != nil {
                warnings.append("A bare number is not interpreted as episode numbering.")
            }
        }
        return ParsedMediaName(title: title, year: year, kind: kind, season: season,
                               episodes: episodes, edition: edition, part: part, warnings: warnings)
    }

    private static func parseMotorsport(_ stem: String) -> ParsedMediaName? {
        var working = stem
        if let bracketMatch = firstMatch(#"^\[[^\]]+\]\s*"#, in: working) {
            working = String(working[Range(bracketMatch.range, in: working)!.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        let broadcasterPattern = #"(?i)^(?:Sky[ ._-]?(?:Sports[ ._-]?(?:F1[ ._-]?)?|F1[ ._-]?)|F1TV[ ._-]?|TNT[ ._-]?Sports[ ._-]?|Canal[ ._-]?\+?[ ._-]?|Viaplay[ ._-]?|BBC[ ._-]?|ESPN[ ._-]?)\s*"#
        if let broadcasterMatch = firstMatch(broadcasterPattern, in: working) {
            let matchedStr = substring(broadcasterMatch, group: 0, in: working)
            let remainder = String(working[Range(broadcasterMatch.range, in: working)!.upperBound...]).trimmingCharacters(in: .whitespaces)
            if matchedStr.lowercased().contains("f1") && firstMatch(#"^(?:19|20)[0-9]{2}"#, in: remainder) != nil {
                working = "Formula 1 " + remainder
            } else {
                working = remainder
            }
        }

        let seriesPattern = #"(?i)^(?<series>Formula[ ._-]?[1-3]|F[1-3]|Formula[ ._-]?E|FE|MotoGP|Moto[ ._-]?[23]|IndyCar|WEC|World[ ._-]?Endurance[ ._-]?Championship|NASCAR(?:[ ._-]?(?:Cup|Xfinity|Truck)(?:[ ._-]?Series)?)?|Supercars(?:[ ._-]?Championship)?|V8[ ._-]?Supercars|DTM)(?![A-Za-z0-9])"#
        guard let seriesMatch = firstMatch(seriesPattern, in: working) else { return nil }
        let seriesRaw = substring(seriesMatch, group: 1, in: working)
        let seriesLower = seriesRaw.lowercased()
        let seriesTitle: String
        if seriesLower.hasPrefix("formula 1") || seriesLower.hasPrefix("formula.1") || seriesLower.hasPrefix("formula_1") || seriesLower == "f1" {
            seriesTitle = "Formula 1"
        } else if seriesLower.hasPrefix("formula 2") || seriesLower.hasPrefix("formula.2") || seriesLower.hasPrefix("formula_2") || seriesLower == "f2" {
            seriesTitle = "Formula 2"
        } else if seriesLower.hasPrefix("formula 3") || seriesLower.hasPrefix("formula.3") || seriesLower.hasPrefix("formula_3") || seriesLower == "f3" {
            seriesTitle = "Formula 3"
        } else if seriesLower.hasPrefix("formula e") || seriesLower.hasPrefix("formula.e") || seriesLower == "fe" {
            seriesTitle = "Formula E"
        } else if seriesLower.hasPrefix("motogp") {
            seriesTitle = "MotoGP"
        } else if seriesLower.hasPrefix("moto2") || seriesLower.hasPrefix("moto 2") {
            seriesTitle = "Moto2"
        } else if seriesLower.hasPrefix("moto3") || seriesLower.hasPrefix("moto 3") {
            seriesTitle = "Moto3"
        } else if seriesLower.hasPrefix("indycar") {
            seriesTitle = "IndyCar"
        } else if seriesLower.hasPrefix("wec") || seriesLower.contains("endurance") {
            seriesTitle = "WEC"
        } else if seriesLower.hasPrefix("nascar") {
            seriesTitle = "NASCAR"
        } else if seriesLower.contains("supercar") {
            seriesTitle = "Supercars"
        } else if seriesLower == "dtm" {
            seriesTitle = "DTM"
        } else {
            seriesTitle = cleanTitle(seriesRaw)
        }

        guard let yearMatch = firstMatch(#"(?<![0-9])((?:19|20)[0-9]{2})(?![0-9])"#, in: working),
              let year = integer(yearMatch, group: 1, in: working) else {
            return nil
        }

        var round: Int?
        if let episodeMatch = firstMatch(#"(?i)E([0-9]{1,4})(?![0-9])"#, in: working) {
            round = integer(episodeMatch, group: 1, in: working)
        } else if let roundMatch = firstMatch(#"(?i)(?:Round[ ._-]*|R|x)([0-9]{1,2})(?![0-9])"#, in: working) {
            round = integer(roundMatch, group: 1, in: working)
        }

        var sessionName: String?
        if firstMatch(#"(?i)\b(Sprint[ ._-]?(?:Qualifying|Shootout)|SQ)\b"#, in: working) != nil {
            sessionName = "Sprint Qualifying"
        } else if firstMatch(#"(?i)\b(Sprint[ ._-]?Race|Sprint)\b"#, in: working) != nil {
            sessionName = "Sprint"
        } else if firstMatch(#"(?i)\b(Practice[ ._-]?1|FP1|Free[ ._-]?Practice[ ._-]?1)\b"#, in: working) != nil {
            sessionName = "Free Practice 1"
        } else if firstMatch(#"(?i)\b(Practice[ ._-]?2|FP2|Free[ ._-]?Practice[ ._-]?2)\b"#, in: working) != nil {
            sessionName = "Free Practice 2"
        } else if firstMatch(#"(?i)\b(Practice[ ._-]?3|FP3|Free[ ._-]?Practice[ ._-]?3)\b"#, in: working) != nil {
            sessionName = "Free Practice 3"
        } else if firstMatch(#"(?i)\b(Feature[ ._-]?Race)\b"#, in: working) != nil {
            sessionName = "Feature Race"
        } else if firstMatch(#"(?i)\b(Qualifying|Quali|Q[1-3])\b"#, in: working) != nil {
            sessionName = "Qualifying"
        } else if firstMatch(#"(?i)\b(Warm[ ._-]?up|Warmup)\b"#, in: working) != nil {
            sessionName = "Warmup"
        } else if firstMatch(#"(?i)\b(Main[ ._-]?Race|Race)\b"#, in: working) != nil {
            sessionName = "Race"
        }

        if let extraMatch = firstMatch(#"(?i)\b(Ted'?s[ ._-]?(?:Notebook|Qualifying[ ._-]?Notebook|Race[ ._-]?Notebook)|Chequered[ ._-]?Flag|Pre[ ._-]?Race|Post[ ._-]?Race|Press[ ._-]?Conference|Paddock[ ._-]?Uncut|Weekend[ ._-]?Warm[ ._-]?Up)\b"#, in: working) {
            let label = cleanTitle(substring(extraMatch, group: 1, in: working))
            sessionName = sessionName != nil ? "\(sessionName!) - \(label)" : label
        } else if sessionName == nil && firstMatch(#"(?i)\b(Grand[ ._-]?Prix|GP)\b"#, in: working) != nil {
            sessionName = "Race"
        }

        var cleaned = working
        let stripPatterns = [
            seriesPattern,
            #"(?<![0-9])(?:19|20)[0-9]{2}(?![0-9])"#,
            #"(?i)(?:Round[ ._-]*|R|x)[0-9]{1,2}(?![0-9])"#,
            #"(?i)\b(Sprint[ ._-]?(?:Qualifying|Shootout)|SQ|Sprint[ ._-]?Race|Sprint|Practice[ ._-]?[1-3]|FP[1-3]|Free[ ._-]?Practice[ ._-]?[1-3]|Feature[ ._-]?Race|Qualifying|Quali|Q[1-3]|Warm[ ._-]?up|Warmup|Main[ ._-]?Race|Race)\b"#,
            #"(?i)\b(Ted'?s[ ._-]?(?:Notebook|Qualifying[ ._-]?Notebook|Race[ ._-]?Notebook)|Chequered[ ._-]?Flag|Pre[ ._-]?Race|Post[ ._-]?Race|Press[ ._-]?Conference|Paddock[ ._-]?Uncut|Weekend[ ._-]?Warm[ ._-]?Up)\b"#,
            #"(?i)\b(1080[pi]|720p|2160p|4k|HDTV|WEB[ ._-]?DL|WEBRip|BluRay|F1TV|SkyF1(?:HD)?|C4F1|x26[45]|h26[45]|HEVC|AAC[0-9.]*|DTS|SMCGILL(?:1969)?|VERUM|C4|MULTi|ENGLISH)\b"#
        ]
        for pattern in stripPatterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        let gpCandidate = cleanTitle(cleaned)

        var fullTitle = ""
        if !gpCandidate.isEmpty {
            let gpFormatted: String
            let lower = gpCandidate.lowercased()
            if lower.hasSuffix("gp") {
                gpFormatted = gpCandidate.dropLast(2).trimmingCharacters(in: .whitespaces) + " Grand Prix"
            } else if lower.contains("grand prix") || lower.contains("e-prix") || lower.contains("500") || lower.contains("24 hours") {
                gpFormatted = gpCandidate
            } else {
                gpFormatted = gpCandidate + " Grand Prix"
            }
            fullTitle = cleanTitle(gpFormatted)
        }

        if let sessionName {
            if !fullTitle.isEmpty {
                fullTitle += " - \(sessionName)"
            } else {
                fullTitle = sessionName
            }
        }

        let episodeNumber = round ?? 1
        let editionLabel = fullTitle.isEmpty ? sessionName : fullTitle
        let warnings = [
            "Motorsport release identified. Season mapped to \(year), Round \(episodeNumber). Check chronological TVDB order for your media server."
        ]

        return ParsedMediaName(
            title: seriesTitle,
            year: year,
            kind: .episode,
            season: year,
            episodes: [episodeNumber],
            edition: editionLabel,
            part: nil,
            warnings: warnings
        )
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
