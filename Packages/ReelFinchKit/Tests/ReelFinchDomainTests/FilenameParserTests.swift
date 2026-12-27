import Testing
import ReelFinchDomain

@Suite("Filename parsing")
struct FilenameParserTests {
    @Test func simultaneousScansKeepTheirOwnLeafAndMatchRanges() async {
        let leaves = [
            "🌊 North Pier.2020 {tmdb-123}.mkv", "North Pier.2020 {tvdb-456}.mkv",
            "Cafe\u{301}.S02E01E03E05.2160p.mkv", "夜.第１話.S01E02-E04.m4v",
            "Port S01E01 S02E04.mkv", "Part 2 (2010) - pt1.mp4",
            "F1.2024.Round03.Bahrain.Practice.1.WEB-DL.mkv", "03 - Shore - Twilight.flac",
            "Broken {tmdb-2024].mkv", "S12345E1.mkv", "😶.mkv", ""
        ]
        let expected = leaves.map { (FilenameParser.parse($0), FilenameParser.movieLabel(in: $0)) }
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<8 {
                for (index, leaf) in leaves.enumerated() {
                    let (parsed, label) = expected[index]
                    group.addTask {
                        let actual = FilenameParser.movieLabel(in: leaf)
                        return actual?.namespace == label?.namespace && actual?.value == label?.value &&
                            FilenameParser.parse(leaf) == parsed
                    }
                }
            }
            for await matched in group { #expect(matched) }
        }
    }

    @Test(arguments: [
        ("Arrival.2016.1080p.BluRay.mkv", "Arrival", 2016),
        ("Dune (1984).mkv", "Dune", 1984),
        ("Dune.2021.2160p.WEB-DL.mkv", "Dune", 2021),
        ("千と千尋の神隠し.2001.mkv", "千と千尋の神隠し", 2001),
        ("Movie.2016.1080p.WEB-DL.2024.mkv", "Movie", 2016),
        ("Film.1968.Remastered.2020.1080p.mkv", "Film", 1968),
        ("Film (2020) 1080p 2024.mkv", "Film", 2020),
        ("1917.2019.1080p.2024.mkv", "1917", 2019)
    ])
    func `Movie title and year remain independent evidence`(leaf: String, title: String, year: Int) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.title == title)
        #expect(parsed.year == year)
        #expect(parsed.kind == .movie)
        #expect(parsed.season == nil)
        #expect(parsed.episodes.isEmpty)
    }

    @Test(arguments: [
        ("Severance.S01E02.1080p.mkv", 1, [2]),
        ("Severance.S01E02E03.mkv", 1, [2, 3]),
        ("Severance.S01E02-E03.mkv", 1, [2, 3]),
        ("Severance.S01E02-E04.mkv", 1, [2, 3, 4]),
        ("Severance.1x02.mkv", 1, [2]),
        ("Severance.S00E01.mkv", 0, [1])
    ])
    func `Explicit episode patterns preserve numbering`(leaf: String, season: Int, episodes: [Int]) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.title == "Severance")
        #expect(parsed.kind == .episode)
        #expect(parsed.season == season)
        #expect(parsed.episodes == episodes)
    }

    @Test
    func `Absolute numbering never invents a season mapping`() {
        let parsed = FilenameParser.parse("Example Anime - 012.mkv")
        #expect(parsed.season == nil)
        #expect(parsed.episodes.isEmpty)
        #expect(!parsed.warnings.isEmpty)
    }

    @Test(arguments: ["{tvdb-2001}", "{tmdb-2001}", "{imdb-tt2001}",
                      "[tvdbid-2001]", "[tmdbid-2001]", "[imdbid-tt2001]",
                      "(TVDBID-2001)", "(tmdb-2001)", "(imdb-tt2001)",
                      "{tmdbid-2001}", "[tvdb-2001]", "[imdbid-2001]"])
    func `Unverified catalog labels cannot become title or year hints`(annotation: String) {
        let parsed = FilenameParser.parse("Example Show \(annotation) - S02E03.mkv")
        #expect(parsed.title == "Example Show")
        #expect(parsed.year == nil)
        #expect(parsed.kind == .episode)
        #expect(parsed.season == 2)
        #expect(parsed.episodes == [3])
        #expect(parsed.warnings.contains { $0.contains("has not been verified") })
    }

    @Test
    func `A real year and edition remain independent of catalog annotations`() {
        let parsed = FilenameParser.parse("Film (1984) {tmdb-2024} {edition-S02E03} - pt2.mkv")
        #expect(parsed.title == "Film")
        #expect(parsed.year == 1984)
        #expect(parsed.kind == .movie)
        #expect(parsed.edition == "S02E03")
        #expect(parsed.part == 2)
        #expect(parsed.season == nil)
        #expect(parsed.episodes.isEmpty)
    }

    @Test
    func `Unknown bracket labels are not silently discarded`() {
        let parsed = FilenameParser.parse("Example [Fan Edit] Show - S01E02.mkv")
        #expect(parsed.title == "Example [Fan Edit] Show")
        #expect(parsed.warnings.allSatisfy { !$0.contains("catalog ID") })
    }

    @Test(arguments: [
        ("Example [Fan Edit] [tvdbid-2001] - S01E02.mkv", "Example [Fan Edit]"),
        ("Film (Cut) (1984) {tmdb-42}.mkv", "Film (Cut)"),
        ("(500) Days [2009].mkv", "(500) Days"),
        ("[Rec] (2007) (imdb-tt0000001).mkv", "[Rec]")
    ])
    func balancedTitlePunctuationSurvivesYearAndLabelRemoval(leaf: String, title: String) {
        #expect(FilenameParser.parse(leaf).title == title)
    }

    @Test(arguments: ["[tmdbid-2024x]", "{tvdb-S01E02}", "(imdb-tt2024x)", "[tmdbid-2024}",
                      "{tmdb-2024", "(tvdb-S02E04]", "[imdbid-tt2024", "{TMDB- 2024)"])
    func malformedCatalogMarkersCannotReplaceRealMovieFacts(marker: String) {
        let parsed = FilenameParser.parse("Harbor (1984) \(marker).mkv")
        #expect(parsed.title == "Harbor" && parsed.year == 1984)
        #expect(parsed.kind == .movie && parsed.episodes.isEmpty)
    }

    @Test func damagedCatalogLabelDoesNotHideIndependentEpisodeNumbering() {
        let parsed = FilenameParser.parse("Harbor (1984) [tmdb-2024} S01E02.mkv")
        #expect(parsed.title == "Harbor" && parsed.year == 1984)
        #expect(parsed.kind == .episode && parsed.season == 1 && parsed.episodes == [2])
    }

    @Test
    func `Anime absolute numbering remains unresolved beside a catalog label`() {
        let parsed = FilenameParser.parse("Example Anime [tvdbid-2001] - 012.mkv")
        #expect(parsed.kind == .unknown)
        #expect(parsed.year == nil)
        #expect(parsed.season == nil)
        #expect(parsed.episodes.isEmpty)
        #expect(parsed.warnings.contains { $0.contains("bare number") })
    }

    @Test(arguments: ["Show.S01E00.mkv", "Show.S00E00.mkv", "Show.S01E00-E03.mkv",
                      "Show.S01E00E01.mkv", "Show.1x00.mkv"])
    func `Episode zero never enters an otherwise valid numbering hint`(leaf: String) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.kind == .episode)
        #expect(parsed.season != nil)
        #expect(parsed.episodes.isEmpty)
        #expect(parsed.warnings.contains { $0.contains("Episode zero") })
    }

    @Test
    func `A missing year remains unresolved`() {
        let parsed = FilenameParser.parse("A Quiet Title.mkv")
        #expect(parsed.title == "A Quiet Title")
        #expect(parsed.year == nil)
        #expect(parsed.season == nil)
        #expect(parsed.episodes.isEmpty)
    }

    @Test
    func `Reversed episode ranges remain ambiguous`() {
        let parsed = FilenameParser.parse("Severance.S01E04-E02.mkv")
        #expect(!parsed.warnings.isEmpty)
        #expect(parsed.episodes != [4, 3, 2])
    }

    @Test(arguments: [
        "Show.1x02-03.mkv", "Show.S01E02-03.mkv", "Show.S01E02-E03-E04.mkv",
        "Show.S01E02-S01E03.mkv", "Show.S01E02 - E04.mkv", "Show.S01E02.E04.mkv",
        "Show.S01E02.S02E01.mkv", "Show.1x02 1x03.mkv", "Show.1x02-S02E03.mkv",
        "Show.S01E02 - 04.mkv", "Show.S01E02 [tvdbid-42] - S01E04.mkv",
        "Show.S01E02–E04.mkv", "Show.S01E02,03.mkv"
    ])
    func `Malformed ranges cannot silently rename only the first episode`(leaf: String) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.title == "Show")
        #expect(parsed.kind == .episode)
        #expect(parsed.episodes.isEmpty)
        #expect(!parsed.warnings.isEmpty)
    }

    @Test(arguments: [
        "Show.S01E02, 03, 04.mkv", "Show.S01E02, 03.1080p.mkv",
        "Show.1x02 + 03 + 04 [tvdbid-42].mkv", "Show.S01E02 - 04.WEB-DL.mkv",
        "Show.S01E02 & 03 & 04.720p.mkv", "Show.S01E02-E03, 04.2160p.mkv",
        "Show.S01E02, 03, 04 - Finale.mkv", "Show.1x02 + 03 + 04: Finale.mkv",
        "Show.S01E02 & 03 – Finale [720p].mkv", "Show.S01E02, 03 [1080p].mkv",
        "Show.S01E02, 03[1080p].mkv", "Show.1x02 + 03(720p).mkv",
        "Show.S01E02-E03 & 04{WEB-DL}.mkv"
    ])
    func spacedEpisodeListsRequireReview(leaf: String) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.kind == .episode && parsed.title == "Show" && parsed.season == 1)
        #expect(parsed.episodes.isEmpty)
        #expect(parsed.warnings.contains { $0.contains("episode range") })
        #expect(ManualMetadataDraft(parsed: parsed, selection: nil).episodes.isEmpty)
    }

    @Test(arguments: ["S01E02 - 1080p", "S01E02 - Episode 5", "1x02.1920x1080",
                      "S01E02 - 24 Hours", "S01E02 - 5.1 AAC", "S01E02 - Earth",
                      "S01E02 - 24 Hours.1080p", "S01E02 - 2001 A New Era", "S01E02 - 5.1 AAC.720p",
                      "1x02 - 24-7 [1080p]", "S01E02 - 24 Hours[720p]", "S01E02 - 5.1 [AAC]",
                      "S01E02 - 12:30", "S01E02 - 24: The Long Day", "S01E02 - 24 [Fan Edit]",
                      "S01E02 {edition-S02E03} [tvdbid-4]"])
    func releaseAndEditionLabelsDoNotInventExtraEpisodes(token: String) {
        let parsed = FilenameParser.parse("Show.\(token).mkv")
        #expect(parsed.season == 1 && parsed.episodes == [2])
    }

    @Test func cleanedMotorsportMarkersLeaveNoEmptyWrappers() {
        let parsed = FilenameParser.parse("F1 (2024) R04 Bahrain Race [1080p].mkv")
        #expect(parsed.episodeTitleHint == "Bahrain Grand Prix - Race")
    }

    @Test(arguments: ["Film.2020.CD1.mkv", "Film.2020.Part.1.mkv", "Film.Part.1.2020.mkv",
                      "Film (2020) - pt1.mkv", "Film (2020) - PT.1.mkv"])
    func `Multipart films retain the part`(leaf: String) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.part == 1)
        #expect(parsed.title == "Film")
        #expect(parsed.year == 2020)
    }

    @Test(arguments: [1, 105, 2024])
    func `Split parts do not become the release year`(part: Int) {
        let parsed = FilenameParser.parse("Film (2020) - pt\(part).mkv")
        #expect(parsed.title == "Film")
        #expect(parsed.year == 2020)
        #expect(parsed.part == part)
    }

    @Test func sequelNumbersAreDistinctFromSplitMarkers() {
        let ordinary = FilenameParser.parse("North Pier Part 2 (2020).mkv")
        #expect(ordinary.title == "North Pier Part 2" && ordinary.year == 2020 && ordinary.part == nil)
        let split = FilenameParser.parse("North Pier Part 2 (2020) - pt2024.mkv")
        #expect(split.title == "North Pier Part 2" && split.year == 2020 && split.part == 2024)
        let conflicting = FilenameParser.parse("North Pier Part 2 (2020) - pt1 - pt2.mkv")
        #expect(conflicting.title == "North Pier Part 2" && conflicting.year == 2020)
        #expect(conflicting.part == nil && !conflicting.warnings.isEmpty)
    }

    @Test(arguments: ["Film (2020) - pt0.mkv", "Film (2020) - pt999999999999999999999.mkv"])
    func `Invalid part hints require a manual decision`(leaf: String) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.title == "Film")
        #expect(parsed.year == 2020)
        #expect(parsed.part == nil)
        #expect(!parsed.warnings.isEmpty)
    }

    @Test(arguments: ["Restored.4K_2024", "S02E03 CD1", "Collector's Cut"])
    func `Explicit Plex edition labels cannot supply identity hints`(edition: String) {
        let parsed = FilenameParser.parse("Film (2020) {edition-\(edition)} - pt2.mkv")
        #expect(parsed.title == "Film")
        #expect(parsed.kind == .movie)
        #expect(parsed.year == 2020)
        #expect(parsed.edition == edition)
        #expect(parsed.part == 2)
        #expect(parsed.season == nil)
        #expect(parsed.episodes.isEmpty)
    }

    @Test(arguments: ["{edition- }", "{edition-First} {edition-Second}"])
    func `Empty or conflicting explicit editions stay unresolved`(annotations: String) {
        let parsed = FilenameParser.parse("Film (2020) \(annotations).mkv")
        #expect(parsed.title == "Film")
        #expect(parsed.year == 2020)
        #expect(parsed.edition == nil)
        #expect(!parsed.warnings.isEmpty)
    }

    @Test
    func `An arbitrary unlabelled suffix does not invent an edition`() {
        let parsed = FilenameParser.parse("Film (2020) - Festival Version.mkv")
        #expect(parsed.title == "Film")
        #expect(parsed.edition == nil)
    }

    @Test(arguments: ["F1 (2025).mkv", "F1.2025.1080p.HDR10.x264.mkv",
                      "F1 (2025) {tmdb-2024} {edition-Round01 Race}.mkv"])
    func `A racing prefix and year alone do not change a movie into an episode`(leaf: String) {
        let parsed = FilenameParser.parse(leaf)
        #expect(parsed.title == "F1")
        #expect(parsed.kind == .movie)
        #expect(parsed.year == 2025)
        #expect(parsed.season == nil && parsed.episodes.isEmpty && parsed.episodeTitleHint == nil)
        if leaf.contains("{edition-") { #expect(parsed.edition == "Round01 Race") }
    }

    @Test(arguments: ["{tvdb-2024}", "[tmdbid-2024]", "(imdb-tt2024)"])
    func `A catalog annotation cannot provide the motorsport season`(label: String) {
        let parsed = FilenameParser.parse("F1 \(label) Round01 Bahrain Race.mkv")
        #expect(parsed.year == nil && parsed.season == nil && parsed.episodes.isEmpty)
        #expect(parsed.episodeTitleHint == nil)
        #expect(parsed.warnings.contains { $0.contains("has not been verified") })
    }

    @Test
    func `A racing session retains real numbering and the warning for an unverified label`() {
        let parsed = FilenameParser.parse("F1 {tvdb-2001} 2024.R04.Bahrain.Race {edition-S02E03}.mkv")
        #expect(parsed.title == "Formula 1")
        #expect(parsed.year == 2024 && parsed.season == 2024 && parsed.episodes == [4])
        #expect(parsed.edition == "S02E03")
        #expect(parsed.episodeTitleHint == "Bahrain Grand Prix - Race")
        #expect(parsed.warnings.contains { $0.contains("has not been verified") })
    }

    @Test(arguments: [
        ("S2024E05-E07", [5, 6, 7]), ("S2024E05E07", [5, 7]),
        ("S2024E00", []), ("S2024E07-E05", []), ("S2024E05-07", []),
        ("S2024E05-E07-E08", []), ("S2024E05-E", []), ("S2024E10000", []), ("S2024E", [])
    ])
    func `Explicit TV ranges outrank racing labels even when invalid`(token: String, numbers: [Int]) {
        let parsed = FilenameParser.parse("Formula.1.1999.\(token).Round02.Race.mkv")
        #expect(parsed.title == "Formula 1")
        #expect(parsed.kind == .episode && parsed.year == 1999 && parsed.season == 2024)
        #expect(parsed.episodes == numbers)
        #expect(parsed.episodeTitleHint == nil)
        if numbers.isEmpty { #expect(!parsed.warnings.isEmpty) }
    }

    @Test
    func `An out-of-range explicit season cannot fall back to a racing round`() {
        let parsed = FilenameParser.parse("F1.2024.S10000E01.Round03.Race.mkv")
        #expect(parsed.kind == .episode && parsed.year == 2024)
        #expect(parsed.season == nil && parsed.episodes.isEmpty)
        #expect(parsed.episodeTitleHint == nil && !parsed.warnings.isEmpty)
    }

    @Test(arguments: ["Round00", "R01.R02", "R05-06", "HDR10", "x264", "Race02"])
    func `Zero conflicting and incidental numbers cannot supply a round`(token: String) {
        let parsed = FilenameParser.parse("F1.2024.\(token).Bahrain.Qualifying.mkv")
        #expect(parsed.kind == .episode && parsed.season == 2024)
        #expect(parsed.episodes.isEmpty)
        #expect(parsed.episodeTitleHint == nil)
        #expect(parsed.warnings.contains { $0.contains("round number") })
    }

    @Test(arguments: ["GP", "Grand.Prix"])
    func `An event name does not imply a race session`(event: String) {
        let parsed = FilenameParser.parse("F1.2024.Round03.Bahrain.\(event).mkv")
        #expect(parsed.episodes == [3])
        #expect(parsed.edition == "Bahrain Grand Prix")
        #expect(parsed.episodeTitleHint == nil)
    }

    @Test(arguments: ["NASCAR", "DTM", "WEC", "IndyCar", "Supercars", "Formula.E"])
    func `Other racing series retain event names without invented Grand Prix labels`(series: String) {
        let parsed = FilenameParser.parse("\(series).2024.Round02.Harbor.Run.Race.mkv")
        #expect(parsed.episodes == [2])
        #expect(parsed.episodeTitleHint == "Harbor Run - Race")
        #expect(parsed.edition == parsed.episodeTitleHint)
    }

    @Test
    func `Only one distinct session suggests an episode title`() {
        let double = FilenameParser.parse("F1.2024.Round01.Bahrain.Qualifying.Race.mkv")
        #expect(double.episodes == [1] && double.episodeTitleHint == nil)
        let single = FilenameParser.parse("F1.2024.Round01.Bahrain.Post.Race.mkv")
        #expect(single.episodeTitleHint == "Bahrain Grand Prix - Post Race")
    }

    @Test
    func `Motorsport scene filenames parse into year seasons and session editions`() {
        let fp1 = FilenameParser.parse("F1.2024.Round01.Bahrain.Practice.1.1080p.SkyF1.mkv")
        #expect(fp1.title == "Formula 1")
        #expect(fp1.kind == .episode)
        #expect(fp1.year == 2024)
        #expect(fp1.season == 2024)
        #expect(fp1.episodes == [1])
        #expect(fp1.edition == "Bahrain Grand Prix - Free Practice 1")
        #expect(fp1.episodeTitleHint == fp1.edition)

        let sprint = FilenameParser.parse("Formula.1.2024.R05.Chinese.Grand.Prix.Sprint.1080p.mkv")
        #expect(sprint.title == "Formula 1")
        #expect(sprint.kind == .episode)
        #expect(sprint.year == 2024)
        #expect(sprint.season == 2024)
        #expect(sprint.episodes == [5])
        #expect(sprint.edition == "Chinese Grand Prix - Sprint")

        let race = FilenameParser.parse("Formula.1.2024.Round21.Sao.Paulo.Grand.Prix.Race.1080p.SkyF1.mkv")
        #expect(race.title == "Formula 1")
        #expect(race.kind == .episode)
        #expect(race.year == 2024)
        #expect(race.season == 2024)
        #expect(race.episodes == [21])
        #expect(race.edition == "Sao Paulo Grand Prix - Race")

        let motogp = FilenameParser.parse("MotoGP.2024.Round01.Qatar.Race.1080p.mkv")
        #expect(motogp.title == "MotoGP")
        #expect(motogp.kind == .episode)
        #expect(motogp.year == 2024)
        #expect(motogp.season == 2024)
        #expect(motogp.episodes == [1])
        #expect(motogp.edition == "Qatar Grand Prix - Race")
    }

    @Test
    func `Explicit four-digit seasons are preserved in standard episode patterns`() {
        let parsed = FilenameParser.parse("Formula.1.S2024E05.mkv")
        #expect(parsed.title == "Formula 1")
        #expect(parsed.kind == .episode)
        #expect(parsed.season == 2024)
        #expect(parsed.episodes == [5])

        let general = FilenameParser.parse("Great.Show.S2024E05.mkv")
        #expect(general.title == "Great Show")
        #expect(general.kind == .episode)
        #expect(general.season == 2024)
        #expect(general.episodes == [5])
    }

    @Test
    func `Broadcaster prefixes and diverse motorsport categories parse accurately`() {
        let skyF1 = FilenameParser.parse("Sky.Sports.F1.2024.Round.01.Bahrain.GP.Race.1080p.mkv")
        #expect(skyF1.title == "Formula 1")
        #expect(skyF1.year == 2024)
        #expect(skyF1.season == 2024)
        #expect(skyF1.episodes == [1])
        #expect(skyF1.edition == "Bahrain Grand Prix - Race")

        let bracket = FilenameParser.parse("[SMCGILL1969] Formula 1 2024x01 Bahrain Qualifying SkyF1HD 1080p.mkv")
        #expect(bracket.title == "Formula 1")
        #expect(bracket.year == 2024)
        #expect(bracket.season == 2024)
        #expect(bracket.episodes == [1])
        #expect(bracket.edition == "Bahrain Grand Prix - Qualifying")

        let f2 = FilenameParser.parse("Formula.2.2024.Round01.Bahrain.Feature.Race.1080p.mkv")
        #expect(f2.title == "Formula 2")
        #expect(f2.year == 2024)
        #expect(f2.season == 2024)
        #expect(f2.episodes == [1])
        #expect(f2.edition == "Bahrain Grand Prix - Feature Race")

        let fe = FilenameParser.parse("Formula.E.2024.Round.01.Mexico.City.E-Prix.Race.1080p.mkv")
        #expect(fe.title == "Formula E")
        #expect(fe.year == 2024)
        #expect(fe.season == 2024)
        #expect(fe.episodes == [1])
        #expect(fe.edition == "Mexico City E-Prix - Race")

        let wec = FilenameParser.parse("WEC.2024.Round.04.24.Hours.of.Le.Mans.Race.1080p.mkv")
        #expect(wec.title == "WEC")
        #expect(wec.year == 2024)
        #expect(wec.season == 2024)
        #expect(wec.episodes == [4])
        #expect(wec.edition == "24 Hours of Le Mans - Race")

        let nascar = FilenameParser.parse("NASCAR.Cup.Series.2024.Round01.Daytona.500.Race.720p.mkv")
        #expect(nascar.title == "NASCAR")
        #expect(nascar.year == 2024)
        #expect(nascar.season == 2024)
        #expect(nascar.episodes == [1])
        #expect(nascar.edition == "Daytona 500 - Race")
        #expect(nascar.episodeTitleHint == "Daytona 500 - Race")

        let unnumbered = FilenameParser.parse("NASCAR.Cup.Series.2024.Daytona.500.Race.720p.mkv")
        #expect(unnumbered.title == "NASCAR" && unnumbered.year == 2024 && unnumbered.season == 2024)
        #expect(unnumbered.episodes.isEmpty)
        #expect(unnumbered.edition == "Daytona 500 - Race" && unnumbered.episodeTitleHint == nil)
        #expect(unnumbered.warnings.contains { $0.contains("round number") })

        let teds = FilenameParser.parse("Formula.1.2024.Round01.Bahrain.Grand.Prix.Ted's.Notebook.1080p.mkv")
        #expect(teds.title == "Formula 1")
        #expect(teds.edition == "Bahrain Grand Prix - Ted's Notebook")
    }
}

