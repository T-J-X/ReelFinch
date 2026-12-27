# Reviewed library organization

ReelFinch can organize movies, TV/anime episodes and music beneath a chosen local destination while renaming files. Folder creation and moves are explicit extensions authorized on 27 September 2026. The earlier filename-only and existing-destination-only scope notes are historical. Existing folders are reused when their identity and meaning match; they are not renamed, moved or deleted.

Current **0.1.14 (15)** retains the reviewed APFS organization engine with stronger directory-capture and History identity checks. [Current results](COMPLETION_RESULTS.md) distinguish source/package support from the still-open native hierarchy acceptance. The destination chooser asks for an explicitly selected existing folder; it does not assume the current source folder is selected. Review that grant before confirming a layout.

## Choose the layout

1. Add the source folder or files. Confirm each movie, episode or music record using the chosen catalog or offline manual metadata.
2. Choose a **Plex** or **Jellyfin** naming profile. A custom filename template can use either as its base profile.
3. Choose **Library → Choose Destination…** and grant the intended media root or an existing nested library folder.
4. Select **Organize Library Folders**. Review any category choices and resolve ambiguous matches.
5. Use **Preview Names…** (⇧⌘P) for a read-only comparison. Then open **Review Changes…** and inspect full old/new paths, companion files and every folder proposed for creation.
6. Apply the frozen plan. No folder or media mutation occurs while choosing metadata, destination or template, or while previewing.

**Keep Current Folders** performs in-place filename changes. **Selected Folder** moves included files directly to the exact folder you chose. **Existing Category Folders** uses explicitly chosen existing destinations per media kind. These modes do not generate the hierarchy below. Standard naming remains available for current/exact folders; generated library hierarchies require a Plex or Jellyfin base.

## Generated hierarchy

| Media | Example relative to a shared root | Facts that must be confirmed |
| --- | --- | --- |
| Movie | `Movies/Arrival (2016)/Arrival (2016).mkv` | Movie title and release year |
| TV episode | `TV Shows/Severance (2022)/Season 01/Severance (2022) - S01E02 - Half Loop.mkv` | Series title, series premiere year, season and exact episode mapping |
| Special | `TV Shows/Example Series (2020)/Season 00/Example Series (2020) - S00E01 - Special.mkv` | The catalog's season-zero special number; episode zero is not inferred |
| Music | `Music/Example Album Artist/Example Album/01 - Opening Song.flac` | Album artist and album for folders; track title, artist and numbering required by the filename template |

Movie and series years are required for generated title folders. Do not substitute an episode's air year for its series premiere year. Music requires a reviewed album artist; a track performer is not automatically the album artist. Missing required values block the affected proposal. Shared metadata can be supplied with **Batch Edit Metadata…** (⇧⌘E), retaining per-file numbers and titles unless explicitly edited.

Titles are sanitized into individual components. Provider text cannot insert a path separator, `..`, an absolute path or another destination. Collision and filesystem checks still apply after sanitization.

## Reuse the existing layout

ReelFinch recognizes a selected category root such as `Movies`, `Films`, `TV Shows`, `TV`, `Series` or `Music`. A shared root with one matching immediate child reuses that child. Two plausible category children require your explicit selection; no catalog or directory is chosen silently.

When the chosen root is already the matching movie folder, series folder, season folder, album artist or album, the existing portion is retained. Selecting `TV Shows/Example Series (2020)/Season 02` for that confirmed series and season does not create another `TV Shows/Example Series (2020)/Season 02` beneath it. A selected season belonging to another series or season, a mismatched year, or a conflicting catalog-ID annotation blocks organization. Choose the correct root or folder to resolve it. ReelFinch never traverses above the granted root to repair the choice.

Existing title/year folders annotated with the matching confirmed TMDb or TheTVDB identity can be reused. An ID in the imported filename is only an unverified hint; it does not establish provenance. MyAnimeList IDs are not TMDb/TVDB IDs and are never written into their identifier namespaces. Jellyfin editions need special care because their filename prefix must match the exact parent folder name; an incompatible existing annotated folder can block the proposal.

When two included movies have the same title and year but different IDs in the same catalog, check their matches. ReelFinch blocks placing them in one title folder. The same check applies to series across seasons. Choose distinct matching tagged folders or review the titles separately. Loose video and subtitle files are still checked for collisions. They cannot identify a folder.

Only categories used by included files participate in the review. If an explicitly chosen category disappears or is replaced while ReelFinch checks its descendants, choose the destination again. A missing title inside the original category can still be proposed for creation.

Filesystem discovery verifies existing components and proposes only the missing descendants. A folder that appears or changes after review is not silently adopted. Review again when the destination has changed.

## Episode order and anime

Folders do not correct episode numbering. TMDb and TheTVDB may disagree even about aired order. ReelFinch's video adapters resolve TMDb standard season records and TheTVDB's explicit `official` order. If files were previously numbered by TheTVDB, verify them against that catalog and use Plex's **TheTVDB (Aired)** order when that is the mapping you retain. Choosing a Plex naming profile does not switch a catalog or renumber episodes. See [server naming and order examples](MEDIA_SERVER_NAMING.md).

**Jikan (MyAnimeList)** is a separate no-account anime provider. Choose **Series / Episodes** or **Movie** in the match sheet, then resolve the exact source episodes you enter for a series. A filename year does not force a movie lookup. MyAnimeList can split seasons, parts and specials into separate entries. Source numbering is scoped to that entry; a bare `012`, a sequel title or a release year never determines the destination season.

For anime episodes, the app requires explicit review of target series title/year, season and episode numbers against the server's configured order. The original entry ID, source episode numbers, episode identities and available filler/recap facts are retained. The resulting filename mapping is user-confirmed; it is not relabelled as a TMDb/TheTVDB aired mapping. Changing the mapped identity or numbering requires renewed review. Missing episode titles remain unknown and block templates that require them; use a suitable title-free template or supply verified manual text.

Jikan is an unofficial MyAnimeList service. It needs no credentials, receives title searches and selected catalog/episode identifiers, and receives no local paths or media bytes. Requests share a conservative 1.05-second interval across provider instances, below its documented limits of 3 requests/second and 60/minute. Bounded caching and retry handling remain in effect. The service may still return upstream rate limits or unavailable records; there is no automatic fallback.

The [Jikan API documentation](https://docs.api.jikan.moe/) links to `https://jikan.moe/terms`, which returned HTTP 404 during documentation research on 27 September 2026. Its API implementation's MIT license does not establish permission to redistribute underlying MyAnimeList data. Attribution/terms review remains a public-distribution task; this local integration does not claim legal qualification or verified live catalog coverage.

## Apply, recovery and Undo

Source and destination must be on the same qualified local writable APFS volume. Network shares, cross-volume copies and remote server operations are not enabled by the destination chooser. Symlinks, unavailable files and destinations outside the granted boundaries remain ineligible.

Apply uses frozen reviewed paths and no-overwrite filesystem operations. Missing directory creation is journaled before creation and its verified identity recorded afterward. An interrupted creation whose ownership cannot be established is blocked for inspection rather than silently adopted. Media operations remain individually journaled; a batch is not a filesystem transaction.

Recovery uses the recorded file and directory identities. Validated Undo restores eligible media to their original paths and retains created directories. It can be blocked by changed files, occupied original names, replaced folders or expired access. Unrelated files and folders are not deleted to make Undo succeed.

Music tags, artwork, unreviewed lyrics and other unlisted companions remain untouched. ReelFinch does not connect to Plex/Jellyfin, install anime plugins, upload media, fingerprint content, transcode or edit tags. Actual server identification depends on the configured catalog/order, folder layout and embedded music tags.

Implementation and current check results are recorded in [implementation status](IMPLEMENTATION_STATUS.md). GUI acceptance and real server scans must not be inferred from package tests or documentation research.
