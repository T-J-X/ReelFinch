# Movie, TV and music naming: cleanup acceptance brief

Prepared 27 September 2026 for the next ReelFinch cleanup and polish chat. Read this alongside [POLISH_HANDOFF.md](POLISH_HANDOFF.md), [SCOPE_UPDATES.md](SCOPE_UPDATES.md), [MEDIA_SERVER_NAMING.md](MEDIA_SERVER_NAMING.md) and the current [implementation evidence](IMPLEMENTATION_STATUS.md).

This document describes the existing implementation and the work needed to make it coherent and polished. It does not claim that the full extension passed UI validation. The user last requested **“Finish without remaining UI tests.”** This handover was prepared by reading source and recorded evidence; no new UI tests, app changes, live catalog calls or server scans were performed. Preserve that instruction in the next chat unless the user explicitly changes it.

## 1. Product outcome and exact boundaries

The intended experience is straightforward: add movie, TV episode or music files; confirm their identity through the appropriate catalog or manual metadata; choose Standard, Plex or Jellyfin filename conventions; inspect the current and proposed filenames together; and apply the frozen, reviewed rename with useful history and validated Undo.

“Add a TV series” means importing its existing episode files, including an existing series folder with recursive scanning when selected. There is no independent series-library object, empty series creation or managed collection database. “Add music” means importing supported audio files and reviewing track/release information. There is no audio decoding, fingerprinting or automatic album tagging.

The polish request includes making these existing capabilities understandable, consistent and reliable. It does not authorise folder moves, directory creation/renaming, media-tag edits, additional providers, server configuration, server login, server API calls, downloading artwork, downloading lyrics or media uploads. Keep those boundaries visible without overwhelming the main workflow.

Filename compatibility and complete server-library organisation are different claims. Plex/Jellyfin matching also depends on existing folder names, library types, metadata agents and ordering; music relies heavily on embedded tags. ReelFinch's filename presets cannot establish or repair all those prerequisites.

## 2. Current import and media-kind contract

| Area | Implemented contract | Acceptance for the polished app |
| --- | --- | --- |
| Folder import | Choose Folder or drop one folder; include-subfolders preference defaults on. | The empty state identifies Movies, TV and Music and makes folder selection/drop discoverable. Explain the current scan boundary and recursive setting. |
| File import | Choose Files or drop supported primary files from one parent folder; native folder access is needed for scanning/history/Undo. | Explain the grant in plain language, preserve cancellation, and include exactly the imported primary files plus reviewed video sidecars. Do not silently include siblings after rescan. |
| Mixed media | Audio and video are supported in the same scan; audio has separate metadata and provider choices. | Media kinds are distinguishable without implying a mixed folder is an ideal Plex/Jellyfin library. |
| Video extensions | `mkv`, `mp4`, `m4v`, `mov`, `avi`, `webm`, `mpg`, `mpeg`, `ts`, `m2ts`, `wmv`. | Keep scanner, import validation, parser and help aligned. `.m4v` remains video. |
| Audio extensions | `mp3`, `flac`, `m4a`, `aac`, `alac`, `aiff`, `aif`, `wav`, `ogg`, `opus`. | Preserve the exact original extension spelling on rename; supported extension does not prove a valid media payload. |
| Video sidecars | Recognised `.srt`, `.ass`, `.ssa`, `.vtt`, `.sub`, `.idx`, `.nfo` with explicit safe association. | Show each affected sidecar and preserve language/flag suffixes. Keep `.sub`/`.idx` groups intact. |
| Audio companions | Audio is an independent primary; lyrics, cover art, album artwork and shared album files are not associated automatically. | Do not suggest that renaming an audio track updates lyrics or tags. A nearby `.lrc`, `.jpg` or album `.cue` stays untouched. |
| Eligibility | Regular supported files beneath the granted root, subject to existing symlink, package, hard-link, hidden-file and cloud-availability checks. | Surface why imports/rows are ineligible and the meaningful next action. Do not weaken the safety checks for convenience. |

Importing and scanning are read-only and do not start a catalog search. Parsing supplies hints; it never confirms a match. The parser intentionally treats `201 - Track.flac` as a possible track number 201, not proof of disc 2, track 1. Do not infer album, album artist or total discs from a filename alone.

## 3. Exact existing preset definitions

The following strings are current source, not suggested replacements. Source extensions are appended automatically.

| Media | Standard | Plex | Jellyfin |
| --- | --- | --- | --- |
| Movie | `{title} ({year}){edition}{part}` | `{title} ({year}){edition}{part}` | `{title} ({year}){edition}{part}` |
| TV episode | `{series} - S{season:02}E{episode:02} - {episodeTitle}` | `{series} ({year}) - S{season:02}E{episode:02} - {episodeTitle}` | `{series} ({year}) - S{season:02}E{episode:02} - {episodeTitle}` |
| Music track | `{artist} - {title}` | `{discPrefix}{track:02} - {title}` | `{discPrefix}{track:02} - {title}` |

Identical template text does not mean identical output: the selected preset also controls edition/part rendering and server-compatible character sanitisation. Plex and Jellyfin deliberately share ordinary title/year and track-number formats. Do not invent differences merely to make the choices appear different.

Settings currently provides one naming profile affecting all three templates. Editing a template switches the label to **Custom** while retaining the last base preset's conventions, including edition rendering, sanitisation and contiguous-episode restriction. The base is persisted separately as `namingPresetBase`. Polish should make this inheritance understandable. Do not silently convert Custom to Standard or erase the user's template changes while improving labels.

There is an existing episode template without the title: `{series} - S{season:02}E{episode:02}`. This is an alternative when the user deliberately does not want episode titles; it is not an automatic missing-title fallback. A server-oriented custom variant can include the series year while omitting `{episodeTitle}`.

Changing profile, template or confirmed metadata must invalidate an existing review generation. The destination shown in the final review must be the exact filename that the executor receives.

## 4. Nine basic acceptance examples

These are synthetic metadata examples, not a claim of live provider matching. Assume confirmed metadata, eligible files, no destination collisions and writable qualified APFS. Input filenames are only illustrative; the confirmed facts determine output.

| Content and confirmed facts | Profile | Exact proposed filename |
| --- | --- | --- |
| Movie title `Example Film`, release year 2020; no edition/part; source extension `.mkv`. | Standard | `Example Film (2020).mkv` |
| Same movie. | Plex | `Example Film (2020).mkv` |
| Same movie. | Jellyfin | `Example Film (2020).mkv` |
| Series title `Example Series`, series premiere year 2022, season 1, episode 2, title `Second Steps`; `.mkv`. | Standard | `Example Series - S01E02 - Second Steps.mkv` |
| Same episode and series year. | Plex | `Example Series (2022) - S01E02 - Second Steps.mkv` |
| Same episode and series year. | Jellyfin | `Example Series (2022) - S01E02 - Second Steps.mkv` |
| Track title `Blue Hour`, artist `Example Artist`, track 3, disc 1 of 1; `.flac`. | Standard | `Example Artist - Blue Hour.flac` |
| Same track and release position. | Plex | `03 - Blue Hour.flac` |
| Same track and release position. | Jellyfin | `03 - Blue Hour.flac` |

For each row, the polished experience must make the selected profile, metadata source and required fields clear; show a readable current/new comparison; preserve the containing directory and file contents; and prevent Apply until the exact plan is eligible. Completing the nine examples in domain tests alone does not establish complete UI or real-server validation.

## 5. Required fields, optional fields and failure presentation

| Case | Current rule | Required presentation |
| --- | --- | --- |
| Unconfirmed match | Naming fails before rendering. | Distinguish “suggested” from “confirmed”; offer selection/manual editing rather than a rename. |
| Movie year absent | Default movie template requires `{year}` in all profiles. | Identify year as missing; allow an explicit custom template without it if the user chooses. Do not fabricate a year. |
| TV series year absent | Standard does not use year; Plex/Jellyfin defaults do. | State **series premiere year**, not this episode's air year. |
| Episode title absent | Default templates require a title for every selected episode. | Identify missing title(s); support deliberate template choice without titles. |
| Music artist absent | Standard requires `{artist}`. Server defaults do not. | Do not claim all profiles require artist, or silently copy album artist into track artist. |
| Music track number absent | Plex/Jellyfin music defaults require `{track:02}`. Standard does not. | Keep a recording-only match usable under Standard when title/artist are known; explain why the numbered template is blocked. |
| Album or album artist absent | Only required when the selected template uses the corresponding token. | Keep unknown distinct from empty/fabricated values; compilation performer and album artist are not interchangeable. |
| Known multidisc release without disc number | `{discPrefix}` requires the actual disc when `discCount > 1`. | Ask for the disc/release mapping; do not assume disc 1. |
| Invalid numbering | Supplied music track/disc/count must be 1...9999, and disc cannot exceed count. Episode season/order checks also apply. | Attach a concise actionable error to the relevant field or row. |
| Excessive filename length | Final UTF-8 byte count, including extension, must satisfy the policy limit, normally 255 bytes. | Ask for a shorter title/template; do not silently truncate identity-bearing text. |
| Destination conflict or stale file | Existing planner/preflight/executor blocks. | Preserve the current filename and show the specific reason before Apply. |

Missing fields are not automatically dropped. Optional `{edition}`, `{part}` and a nonapplicable `{discPrefix}` can render an empty string by design. Literal text adjacent to tokens is otherwise not conditionally removed: the template language has no optional-group or expression syntax.

## 6. Movie editions, split parts and identity

Given title `Example Film`, year 2020, edition `Director's Cut`, part 2 and extension `.MkV`:

| Profile | Exact output |
| --- | --- |
| Standard | `Example Film (2020) [Director's Cut] - Part 2.MkV` |
| Plex | `Example Film (2020) {edition-Director's Cut} - pt2.MkV` |
| Jellyfin | `Example Film (2020) - Director's Cut - pt2.MkV` |

These examples describe rendering, not a claim that every combination has been imported into both servers. Split parts are separate from multiple encodes/versions and from distinct editions. Plex edition labels are limited by the current engine to 32 characters and cannot contain braces. Part numbers must be positive.

Plex's editions feature has server/account requirements, including Plex Pass for the administrator and the current movie agent, as documented in the official guide. Jellyfin multiple-version grouping requires filenames to begin with the **exact parent folder name** followed by its version separator and label. The existing Jellyfin preset does not inspect or repair that folder-name relationship. It cannot guarantee version grouping just by appending an edition label.

Current movie metadata can carry `edition` and `part`, but the manual form has no editable fields for them. `LibraryModel.confirmManual` copies parser hints instead. This deserves polish within existing metadata-edit scope: expose the relevant facts clearly and make correcting/removing an inferred qualifier possible. Preserve provenance and review invalidation if doing so.

Current parser recognises `CD1` and `Part 1` style parts but does not recognise the server renderer's `pt1` spelling. The generated split-part filename's re-import roundtrip therefore needs a focused source/test review. This is a code-inspection finding, not a newly executed failing test. Check edition parsing around server braces too; do not assume all rendered annotation forms are a complete roundtrip grammar.

Provider identifiers are optional and are absent from the defaults. The generic `{providerID}` token renders only the selected catalog's `recordID`; it does not add a server/provider wrapper. It is not a universal cross-catalog server identifier. In particular, the current episode identities use the series record as `recordID` and carry episode IDs separately. Do not append that value as an episode identifier. A MusicBrainz recording identifier is not a release identifier, and an iTunes track identifier is not a movie identifier.

Plex documents forms such as `{tmdb-123}` and Jellyfin forms such as `[tmdbid-123]`. The current grammar does not support escaped literal braces, so do not advertise a custom Plex ID template like `{tmdb-{providerID}}` as valid. Typed optional server ID output would require a deliberate naming feature with correct entity/provider validation; it is not needed to deliver the current basic filename goals.

## 7. TV series, episodes, specials and multi-episode files

The confirmed series title is stored as the episode selection's `title`; `{series}` uses that value. `{year}` should be the series premiere year. Current TMDb and TheTVDB resolution preserves that distinction rather than taking the selected episode's air year.

Current provider capability is **aired order**. TheTVDB checks its official season type and records raw order `official`; it does not equate `default` with aired. The domain enum also contains DVD/absolute, but enum cases are not evidence of adapter support. Keep unsupported orders unavailable and do not promise anime absolute-number conversion. The server must be configured to interpret the same numbering scheme as the chosen metadata.

| Confirmed episode facts | Standard episode portion | Plex/Jellyfin episode portion |
| --- | --- | --- |
| Season 1, episode 2. | `S01E02` | `S01E02` |
| Season 0, episode 1 special. | `S00E01` | `S00E01` |
| Season 1, episodes 1, 2 and 3. | `S01E01-E03` | `S01E01-E03` |
| Season 1, episodes 1 and 3 only. | `S01E01E03` | Blocked: server ranges require consecutive episodes. |

For episodes 1, 2 and 3 with titles `First`, `Second`, `Third`, a server preset renders `Example Series (2022) - S01E01-E03 - First + Second + Third.mkv`. It must not turn a sparse set `[1, 3]` into the same range, which would falsely include episode 2. Source/parser tests cover this distinction.

The file remains one physical file; ReelFinch does not split episodes. The servers may display/play multi-episode files differently. Associated subtitles retain their suffixes, for example `Example Series (2022) - S01E02 - Second Steps.en.forced.srt`.

The manual form currently has one episode-title field. The model maps titles positionally after splitting on the literal delimiter ` + `; it does not use one title for every episode automatically. Make multiple-episode editing understandable and avoid accidental loss when titles themselves contain a plus sign. A dedicated per-episode editor is a reasonable scoped polish option if it can remain simple.

Review the selected-kind contract: the view offers Movie/TV Episode, but the model currently infers the kind from nonempty season/episode strings. Selecting TV while leaving both blank can lead to Movie metadata instead of an explicit missing-numbering error. Reproduce with focused model reasoning/verification and fix without introducing guessed episode numbers. The domain also accepts episode zero whereas the manual form requires numbers greater than zero; decide and document a consistent supported user-facing rule rather than silently changing catalog numbering.

## 8. Music: release identity, track numbers and tags

Existing music catalogs are **Apple iTunes Search** and **MusicBrainz**. iTunes is the initial preference and needs no setup. MusicBrainz needs a real, deliberately supplied contact URL/email in Settings for its identifying User-Agent. The contact is not an API key and is sent to MusicBrainz; never invent one or silently send a personal address. No fallback between music catalogs occurs.

The selected recording/release matters. A song title can appear on an original album, remaster, compilation, deluxe edition or repeated track within one release. The same title/performer is not enough to assign the local track number. Candidate presentation should emphasise artist, album/release, year, disc and track and keep release editions distinguishable.

- MusicBrainz uses separate recording, release and release-track identifiers. Resolve verifies the chosen complete release mapping and blocks ambiguous repeated appearances. A recording without a selected release may supply title/artist while album/disc/track remain unknown.
- iTunes resolves the exact track and retains collection/release identity and selected storefront. `artistName` and `collectionArtistName` are separate; missing album artist stays unknown.
- Manual metadata exposes title, year, artist, album, album artist, track, disc and total discs. Editing a selected catalog match retains catalog provenance and records overrides; it does not turn edited facts into verified catalog facts.

For a title `Blue Hour`, track 3 and `.flac`, current Plex/Jellyfin numbering is:

| Known release facts | Exact output / result |
| --- | --- |
| Disc 1 of 1. | `03 - Blue Hour.flac` |
| Disc 1 of 2. | `103 - Blue Hour.flac` |
| Disc 2 of 2. | `203 - Blue Hour.flac` |
| Disc 2, total count unknown. | `203 - Blue Hour.flac` |
| Disc 1, total count unknown. | `03 - Blue Hour.flac` |
| Neither disc nor total count known. | `03 - Blue Hour.flac`; no multidisc fact was inferred. |
| Total count 2, disc unknown. | Blocked: actual disc number required. |
| Disc 3, total count 2. | Blocked: inconsistent numbering. |

Padding is a minimum width of two, not a two-digit maximum. Track 103 stays `103`; the renderer does not convert it into disc 1, track 3. Numbering outside ordinary albums can remain ambiguous to a server even when syntactically legal. Preserve facts and surface limits instead of guessing.

The same numbered scheme is used for Jellyfin as a sensible filename convention; it does not replace Jellyfin's reliance on embedded music metadata. One album per existing folder and correct disc-number/total-disc tags still matter. Compilation folders/tags conventionally use `Various Artists` as album artist while each track retains its actual performer. The naming engine must never invent `Various Artists`, copy a performer into album artist, or change embedded tags to make the filename appear valid.

Review two current manual-edit details during cleanup: blank Total Discs falls back to the previous stored count, so clearing that fact is not clearly possible; reconstructing `MusicMetadata` preserves `releaseID` but currently omits `storefront`. Confirm desired clearing/provenance behaviour and preserve catalog identity information that remains relevant. These are source-inspection targets, not newly run UI failures.

## 9. Exact template vocabulary and sanitisation

| Token | Current meaning |
| --- | --- |
| `{title}` | Movie/track title; for episode selections, stored series title. |
| `{series}` | The same stored title, intended for episode templates. |
| `{year}` | Explicit year; on an episode selection, series premiere year. |
| `{season}`, `{season:02}` | Season number, optionally padded to a minimum of two digits. |
| `{episode}`, `{episode:02}` | One episode, a contiguous range, or an explicit Standard sparse list. |
| `{episodeTitle}` | Every selected episode title joined with ` + `; all required when used. |
| `{edition}` | Optional, with profile-specific wrapper and leading separator. |
| `{part}` | Optional, with profile-specific wording and leading separator. |
| `{providerID}` | Raw selected catalog `recordID`; manual selections have no such value. |
| `{artist}` | Track artist. |
| `{album}` | Album/release title. |
| `{albumArtist}` | Album artist, separate from track artist. |
| `{track}`, `{track:02}` | Track position, optionally padded to two digits. |
| `{disc}`, `{disc:02}` | Explicit disc position, optionally padded to two digits. |
| `{discPrefix}` | Unpadded disc only when count is known above one or disc number is above one; otherwise empty. |

There is no `{ext}`, `{releaseID}`, `{trackID}`, `{discCount}`, arbitrary formatting expression or directory token. Only `:02` on season/episode/track/disc is accepted. Literal `/`, `\`, `:`, control characters or unmatched braces are invalid in templates. The extension is appended with its original case.

Generated text is normalised to NFC; whitespace is collapsed. Unsafe path/control characters are replaced rather than interpreted as directories. Plex/Jellyfin additionally replace `< > " | ? *`; the resulting filename and original are shown before Apply. Do not call Standard universally server-compatible, since its character policy is intentionally less restrictive.

Settings currently omits `{discPrefix}` from the visible token list and Insert Token menu even though server presets use it. Add concise help/menu coverage as polish. Avoid showing irrelevant edition/part/provider-ID shortcuts in ways that imply all combinations are useful or safe for each media kind. Keep token validation in the shared domain rather than reimplementing a divergent UI renderer.

## 10. Existing folder setup guidance to retain

Display a compact example in help/settings, explaining that these folders already exist and ReelFinch renames only the files inside them:

```text
Media/
  Movies/
    Example Film (2020)/
      Example Film (2020).mkv
  TV Shows/
    Example Series (2022)/
      Season 01/
        Example Series (2022) - S01E02 - Second Steps.mkv
      Season 00/
        Example Series (2022) - S00E01 - Special.mkv
  Music/
    Example Artist/
      Example Album/
        01 - Opening Song.flac
        02 - Second Song.flac
```

The user sets up separate Movies, TV/Shows and Music libraries in their server, using the corresponding existing folders. Selecting a mixed top-level Media folder in ReelFinch does not create those server libraries or move the files into the illustration. Avoid a “Plex ready” or “Jellyfin verified” badge unless the claim is tightly limited to the checked filename rules; no actual server scan has been performed.

## 11. Prioritised polish work for the next chat

| Priority | Work | Completion condition |
| --- | --- | --- |
| P0 | Preserve naming safety and truthful feature claims. | Existing no-overwrite/frozen-plan/journal/Undo boundaries remain intact; documents and UI do not imply folder/tag/server features. |
| P1 | Make all three media kinds visible in import and manual flows. | Movie, TV Episode and Music are understandable, metadata fields match the kind, and existing import inclusion behaviour is retained. |
| P1 | Improve profile selection and prerequisites. | Standard/Plex/Jellyfin/Custom effects and current base profile are clear; missing fields are actionable; three live examples agree with the shared engine. |
| P1 | Make paired review excellent. | Current/new names remain legible for long and Unicode names; exact extensions, sidecars, unchanged rows and blocked rows are clear; selection does not destabilise layout. |
| P1 | Close existing metadata-edit gaps. | Review TV-kind inference, explicit multiple-episode titles, movie edition/part corrections, clearing music facts and retained release/storefront provenance. Add focused tests where behaviour changes warrant them. |
| P1 | Check rendered-name re-import semantics. | Review server `ptN`, edition annotations and exact episode ranges; do not replace conservative ambiguity with automatic confirmation. |
| P2 | Clarify template affordances. | `{discPrefix}` is discoverable, unavailable tokens are not advertised, Custom inheritance is explicit, error copy points to the required change. |
| P2 | Consolidate setup/help. | Official movie/TV/music links and folder/tag caveats are concise, current and consistent across UI, README and docs. |

Do not expand this into an album organiser, tagger or server control panel. Optional future features such as typed server-ID annotations, folder-layout diagnosis, per-album batch matching or broader episode orders require deliberate scope/contract work and are not prerequisites for the current polish pass.

## 12. Validation ownership and evidence limits

Existing package evidence comprises 123 tests in the full extension run plus a subsequent filtered music-provider run adding the contact-rejection case: **124 distinct passing test functions**, not one recorded 124-test full run. Domain tests already cover the preset matrix, missing fields, sanitisation, music numbering, sparse/contiguous episodes, legacy plan encoding and audio/video kind separation. Filesystem tests separately cover byte-preserving audio Apply/Undo and selected-subset boundaries.

The final app build and strict signature verification passed. Native extension evidence is partial: workspace launch/reopen/relaunch passed; the final music form and exact Standard preview were exercised after the comparison layout fix. Final music Apply/Undo through the GUI, final Finder drop, preset persistence and the complete extension regression suite remain unverified. Earlier light/dark/minimum-window results predate the final layout adjustment. See [EXTENSION_VALIDATION.md](EXTENSION_VALIDATION.md).

There has been no actual Plex/Jellyfin library import. iTunes has one recorded live adapter search/resolve success; final contact-configured MusicBrainz and authenticated TMDb/TheTVDB remain unverified. Do not run live requests just to prepare this handover. Respect the user's stopped-UI-testing instruction during polish; noninteractive package/build checks can supply relevant evidence, and remaining UI limits must remain explicit.

When behaviour changes, prefer focused tests for actual risks: preset generation invalidation, metadata clearing/provenance, roundtrip parsing where supported, exact import inclusion or filename collisions. Do not add dozens of tests that merely restate static labels. Keep the existing stable comparison host and the explicit application-launch window action unless new evidence justifies a change.

## 13. Source map for implementers

All paths below are relative to `/Users/terry/Documents/ChatGPT/Renaming media`.

| Responsibility | Source / evidence |
| --- | --- |
| Media kinds, catalog/release identities, metadata and default templates | `Packages/ReelFinchKit/Sources/ReelFinchDomain/Models.swift` |
| Standard/Plex/Jellyfin preset policies | `Packages/ReelFinchKit/Sources/ReelFinchDomain/NamingPreset.swift` |
| Token grammar, field validation, rendering and sanitisation | `Packages/ReelFinchKit/Sources/ReelFinchDomain/NamingEngine.swift` |
| Conservative filename hints, video parts/editions and music numbering | `Packages/ReelFinchKit/Sources/ReelFinchDomain/FilenameParser.swift` |
| Frozen plans, sidecar association, inclusion and collision rules | `Packages/ReelFinchKit/Sources/ReelFinchDomain/RenamePlanner.swift` |
| Supported extensions and read-only scanning | `Packages/ReelFinchKit/Sources/ReelFinchFileSystem/Contracts.swift`, `Scanner.swift` |
| Preset persistence, Custom base, provider defaults and live examples | `ReelFinch/Services/SettingsModel.swift` |
| File/folder drop validation and selected-import scope | `ReelFinch/Services/MediaImport.swift`, `ReelFinch/Features/Library/LibraryModel.swift` |
| Metadata confirmation, overrides and review invalidation | `ReelFinch/Features/Library/LibraryModel.swift` |
| Candidate facts and artist/album/release presentation | `ReelFinch/Services/LibraryPresentation.swift`, `ReelFinch/Features/Library/CandidateSheet.swift` |
| Manual movie/episode/music form | `ReelFinch/Features/Library/ManualMetadataSheet.swift` |
| Workspace and frozen review comparisons | `ReelFinch/Features/Library/FilenameChangeView.swift`, `LibraryTable.swift`, `RenameReviewSheet.swift` |
| Naming settings, token menus and setup links | `ReelFinch/Features/Settings/SettingsView.swift` |
| Series year/order and music release adapters | `Packages/ReelFinchKit/Sources/ReelFinchProviders/TMDbProvider.swift`, `TVDBProvider.swift`, `MusicBrainzProvider.swift`, `ITunesProvider.swift` |
| Naming and compatibility regression evidence | `Packages/ReelFinchKit/Tests/ReelFinchDomainTests/MusicAndPresetTests.swift`, `LegacyPlanCompatibilityTests.swift`, `FilenameParserTests.swift`, `NamingEngineTests.swift` |
| Provider and filesystem music fixtures | `Packages/ReelFinchKit/Tests/ReelFinchProvidersTests/MusicProviderTests.swift`, `Packages/ReelFinchKit/Tests/ReelFinchFileSystemTests/AudioFileSystemTests.swift` |
| Deferred native extension scenarios | `ReelFinchUITests/MusicAndImportUITests.swift`, `docs/UI_VALIDATION.md` |

Load the project `reelfinch-development` skill and `swift-development` for Swift changes. Use `swiftui-specialist` and the relevant `swiftui-view-refactor`/`swiftui-ui-patterns` guidance for the form, settings and comparison work. Use `swift-concurrency-expert` when touching cancellation, generation invalidation or provider ownership. Product contracts take precedence over generic skill preferences. The full handover owns agent file allocation and integration responsibility.

## 14. Official references already recorded

These links were researched for the previous implementation on 26 September 2026. This document reuses that research; it does not claim a new live check.

- [Plex movie naming, identifiers, editions and split parts](https://support.plex.tv/articles/naming-and-organizing-your-movie-media-files/)
- [Plex television naming, ranges and episode ordering](https://support.plex.tv/articles/naming-and-organizing-your-tv-show-files/)
- [Plex music folders, numbering, tags and compilations](https://support.plex.tv/articles/200265296-adding-music-media-from-folders/)
- [Jellyfin movie folders, versions and sidecars](https://jellyfin.org/docs/general/server/media/movies/)
- [Jellyfin television folders and episode naming](https://jellyfin.org/docs/general/server/media/shows/)
- [Jellyfin provider identifiers](https://jellyfin.org/docs/general/server/metadata/identifiers)
- [Jellyfin music folders, tags, discs and lyrics](https://jellyfin.org/docs/general/server/media/music/)
- [MusicBrainz API request pacing and User-Agent policy](https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting)
- [Apple iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/index.html)

Use official documentation to resolve a concrete naming question if implementation changes require it. Do not substitute a successful HTTP response or matching-looking filename for evidence that a complete server library has accepted the media.
