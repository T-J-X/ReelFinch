# ReelFinch quick start

This guide covers the current [source review](CLOUD_HANDOFF.md). Earlier Mac builds and installer checks apply only to their recorded versions. Use disposable media to evaluate changes until this revision passes [Mac acceptance](CLOUD_HANDOFF.md#required-mac-acceptance).

ReelFinch renames movie, TV/anime episode and music files in their current folders, or organizes them beneath a chosen destination on the same local APFS volume. You review metadata, exact filenames, destination paths and any missing folders to create before anything changes.

## Workspace, menus and appearance

ReelFinch is a normal Dock/window app. Its **Library** menu includes **Edit Metadata…** (⌥⌘E), **Preview Names…** (⇧⌘P), **Batch Edit Metadata…** (⇧⌘E), matching and frozen review. A menu-bar icon also remains available while the app runs; use **Show Workspace** there, or **Window → Show Workspace** (⌘0), to return to the main window. The menu-bar shortcuts open the workspace for review instead of applying changes directly.

Follow the workspace from **Source** on the left to **Metadata & Naming** above the central file comparison, then **Destination** in the footer. The bottom **Preview…** button compares names without applying changes. The prominent **Review Changes…** button opens the final review; it does not immediately rename or move files.

The inherited workflow layout keeps the title and **Provider Setup…** route above a separate scroll area for catalog choices, search and guidance. **Naming**, episode order and **Edit Metadata… / Batch Edit… / Templates…**, with **Anime Mapping…** when applicable, stay below that scroll area with the full batch explanation. Narrow action rows can use two rows. The existing table/footer allocation and 190-point comparison host remain; historical minimum-window geometry passed in the recorded scope; catalog/lower-Settings scrolling remains unverified.

Use **Catalogs…** beside the Metadata & Naming title to open catalog choices, search scope, readiness and setup guidance in a dedicated sheet. The sheet keeps the chosen video and music catalogs explicit. **Done** returns to the workspace; search, match review and Provider Setup close the sheet before opening the next step.

**Settings → Naming** has **Profile / Movies / TV / Music / Help** sections. **Settings → Providers** has **Catalogs / TMDb / TheTVDB / Anime / Music / Status** sections. Choose the relevant section directly; changing sections does not test connections or alter catalog choices. A sidebar hidden by the native window layout can be restored with **View → Show Sidebar**.

In **Settings → Appearance**, choose **System Default**, **Navy**, **Midnight**, **Copper**, **Forest**, **Plum**, **Graphite** or **Classic**. The saved choice changes the Dock icon and follows your Mac's light/dark appearance. Finder continues to use the bundled app icon. The separate **Show ReelFinch in the menu bar** toggle shows or hides the persistent menu-bar icon; the Dock app and normal menus remain available.

## Add and identify files

1. In the left **Source** panel, use **Load Files…**, **Load Folder…**, or drop supported media into the workspace. File selections must share one containing folder. Grant that folder access when prompted; only the selected primary files and their reviewed video companions enter the plan. Folder scans follow **Include Subfolders**; rescan after changing that option.
2. Select a row to inspect it. Use its inclusion checkbox to control whether it enters the rename plan. Media, inclusion and status filters combine with search across filenames, proposed names, titles, artists, albums and paths. Show All clears filters. Filtering and selecting rows do not change inclusion; the header explains hidden included files. A folder reopened at launch starts with no files included—select files and choose **Library → Include Selected Files**.
3. In **Metadata & Naming**, use **Edit Metadata…** for offline naming, or choose a video/music catalog and explicitly search it. Nothing searches a catalog automatically on import. **Search Catalogs** searches supported selected files, or included files when nothing is selected; filters do not reduce that included set. Setup messages apply only to the catalogs needed for those targets. **Provider Setup…** opens Providers, and **Templates…** opens Naming directly.
4. Confirm the exact identity. Movies need the intended title and release year. TV uses the series title, **series premiere year**, season and actual episode numbers; season 0 is for specials. Enter each episode's title separately for multi-episode files. Music results should match the artist, album/release and track/disc position you intend.

If you rename a file outside ReelFinch, rescan before continuing. When the scan still identifies the same file and content, it keeps confirmed metadata, chosen posters and inclusion. Search results for the old name are cleared. Check the new name before searching again. A changed file needs a fresh review.

Select one file and click **Edit Metadata…** in **Metadata & Naming** to start there, with other eligible included files available through **Save & Previous/Next**. The Library command (⌥⌘E) is implemented; its current native dispatch check remains open in the delivery results. The queue can retain files hidden by filters; editing an excluded selected file does not include it for renaming. Save updates workspace metadata only; files change later through Review Changes. Each Save & Previous/Next action validates and saves the current file before navigating; Cancel does not save the current draft. **Review Matches…** opens the catalog results for those files in a review queue. Previous/Next changes the file without confirming it; choosing an exact match advances only after a successful resolution. Anime episode results first open their separate mapping review. Music searches let you refine title, artist, album and year without changing confirmed metadata. Blank optional search fields remove that search constraint.

Check the selectable **Source Path** in the metadata editor before editing. It follows the active file when you use Save & Previous/Next, so files with the same filename in different folders remain distinguishable. Long paths wrap and can be scrolled. Match review also shows the complete selectable Source Path in its bounded scrollable header; check the active path before choosing a catalog match.

Movie edition and split-part fields are optional and editable. Clear a field to remove an incorrect filename hint. Unknown music fields may stay blank; clearing Total Discs removes that fact. Editing an existing catalog selection retains its source and records your changes. Switching a video's media kind starts manual metadata for the new kind.

| Media | Metadata choices | Setup |
| --- | --- | --- |
| Movies and TV | TMDb or TheTVDB | Enter the selected provider's credentials in Settings → Providers; credentials stay in Keychain. |
| Anime movies and episodes | Jikan (MyAnimeList) | No account, API key or contact address. Episode matches require explicit entry-number and target-season mapping review. |
| Music | iTunes Search | Ready without an API key; check the displayed release and storefront. |
| Music | MusicBrainz | Enter a real contact URL/email in Settings. It is sent only to MusicBrainz in its request identification. |
| All three | Manual metadata | Works offline without credentials. |

Provider choices identify the content; naming profiles format its filename. Selecting Plex or Jellyfin never switches providers or connects to a server.

When TMDb or TheTVDB is selected, the workspace and **Settings → Providers** show the saved TV order, including **DVD** or **Absolute**. Their title searches remain available, but resolving an episode match requires **Aired**. Choose **Use Aired** explicitly, then search again for a new aired match. Existing matches retain their catalog and numbering. Other numbering can be entered manually; it is never silently converted to aired order.

## Review movie and TV artwork

In this source candidate, **Choose Match…** opens the current file without starting a search. Check the folder and filename, choose **Movie** or **TV Series**, then select a search method. A title search can use a year. Leave the year blank to remove that constraint. A record lookup sends the selected identifier without the guessed title. A numeric ID belongs to the selected service and media type.

**Unverified filename ID** can appear for a movie with its own year and one supported label, such as `North Pier (1999) {tmdb-42}.mkv`. Choose **Fill TMDb ID 42** to copy it into the search field. Check it before choosing **Search**. Switch back to **Title** to see your earlier edits. The label alone never confirms a match.

After a workspace search, the counts describe the files you submitted. Select the same group and choose **Review Matches…** to inspect results, empty searches and errors. For a single file use **Choose Match…**. A failed confirmation leaves your reviewed metadata intact.

| Selected catalog | Movie | TV series |
| --- | --- | --- |
| TMDb | Title, TMDb ID, IMDb ID | Title, TMDb ID, IMDb ID, TheTVDB series ID |
| TheTVDB | Title, TheTVDB ID, IMDb ID | Title, TheTVDB ID, IMDb ID |

Turn on **Show posters** here or **Show movie and TV posters** in **Settings → Providers** to allow online artwork. Select a result to inspect its catalog record. Click its thumbnail for a larger preview and source credit. If a poster is missing, compare the record ID, title, release year and description. An image alone never confirms a match.

You can confirm a match with posters off. If you enable them later in this workspace, ReelFinch can show the same record’s artwork without repeating the search. After a cache reset or catalog change, search again if you need a fresh reference.

For a series, check **Aired Season** and **Episodes** against the selected provider. Use season 0 for specials and a comma-separated list for a multi-episode file. **Use This Match** resolves the episodes and updates only the current file. Check the proposed filename and destination, then inspect **Review Changes** before applying anything.

For an offline image, select a video in the file table and click **Choose Local Poster…** in the inspector. Select one downloaded JPEG, PNG or WebP, review it and choose **Use Poster**. A local image takes precedence. **Remove Local Poster** releases the selection and reveals an eligible online poster if enabled. These display choices last for the workspace session. They do not add image files, edit tags or enter the rename plan.

You can keep 16 local posters at a time. To make room, remove a poster from its video. If you stopped scanning subfolders, select a video without local artwork and check **Remove Unlisted Poster** for the relative path of a video outside the completed scan. Removing a choice leaves both files untouched. Filtering the table never makes a video unlisted.

The verified image follows the file between **Table** and **Dual Rail**. If **Review Changes…** flags a subtitle, read its path and choose **Show in Workspace** to correct its video. Rescan if a subtitle appeared since your last review. A blocked review never applies part of the plan. Correcting a name, excluding a file or changing the destination clears the old plan’s conflict markers. Choose **Review Changes…** again to check all included files together.

If a movie’s IMDb ID conflicts with its TMDb detail, recheck the ID and search again. If a season or episode is missing, verify the aired numbers and retry **Use This Match**. ReelFinch can refresh the affected catalog responses without clearing unrelated records. It never tries another provider on its own.

## Identify anime with Jikan

**Service notice, 30 September 2026:** Jikan has announced public-host retirement. [Dates and source](research/2026-09-30/JIKAN_SERVICE_NOTICE.md). The current adapter is unchanged; use **Edit Metadata…** for manual anime naming when lookup is unavailable. No catalog switches automatically.

Jikan announced **1 October 2026** as its public API discontinuation date. An unavailable or timed-out request now shows that announcement alongside the actual failure and manual metadata/naming route; it does not claim an observed shutdown. Access-denied messages for Jikan and iTunes also explain that those catalogs need no user account or API key. Your reviewed metadata and selected catalog remain intact.

Choose **Jikan (MyAnimeList)** as the video catalog. It is an unofficial, read-only MyAnimeList service that needs no account. Search for the intended anime movie or series entry and check the result's identity; sequels, seasons, parts and specials can be separate entries.

For an episode file, enter its exact **MyAnimeList Entry Episodes** as positive numbers separated by commas, for example `1, 2`. Prefilled filename numbers are hints, not a verified mapping. Those numbers identify episodes within the selected entry; they are not automatically franchise-wide or Plex/Jellyfin season numbers.

After choosing the match, **Map Anime Episodes** asks for **Target Series**, **Series Premiere Year**, **Target Season**, and **Target Episodes**, with one target number for each source episode. Check the table against the episode order configured in your library, tick the review checkbox, and choose **Confirm Episode Mapping**. The entry's year may be a sequel's release year rather than the complete series' premiere year; verify it before naming. Use **Anime Mapping…** to revisit the mapping with current reviewed targets prefilled. You must review again. Edit each target episode number in the source/target table; missing, duplicate or descending values block confirmation. Explicit manual episode-title edits and clears remain attached to their raw source episode even when a target number changes; raw catalog titles remain visible separately.

Source entry and episode IDs, numbers, and available filler/recap facts remain attached to the selection. Confirming target numbering does not turn it into verified TMDb/TheTVDB aired/DVD ordering. Changing mapped identity or numbering requires a renewed mapping review. Missing episode titles remain unknown; supply verified text or deliberately choose a title-free filename template. Nothing in this step renames files, configures a server, or installs an anime plugin.

## Edit shared metadata together

Select at least two movies, two TV episode files, or two music files, then choose **Batch Edit…** in the middle panel or **Library → Batch Edit Metadata…** (⇧⌘E). If no rows are selected, the action uses the included files when they form a compatible group. Mixed media types cannot be edited as one batch, and sidecars are not independent metadata targets.

Each shared field starts at **Keep**. Choose **Set** and enter a value to replace that field across the group, or **Clear** to remove an optional fact. Movies offer title, release year and edition; TV offers series title, premiere year and season; music offers title, year, artist, album, album artist, disc and total discs. A music track's title stays individual unless you explicitly Set a shared title. Required title/TV numbering must remain valid for every row; an empty Set value is an error.

Review the per-file Current/Proposed metadata and filename examples, including rows seeded from unconfirmed filename hints. Episode numbers and their individual titles, music track numbers, and movie part numbers are retained; no sequence is assigned automatically. Existing catalog provenance and music release/storefront evidence remain visible with explicit overrides. Changing a TV season drops the old per-episode IDs because that mapping is no longer verified.

**Per File** lets you correct the selected row’s episode numbers/titles, music title/track/disc values or movie part without assigning a sequence to the group. Shared Set/Clear values apply afterwards, and Keep retains your individual correction. Reset This File restores that file’s draft. Any shared or individual change resets acknowledgment. One invalid row blocks the entire save. Enter episode numbers as `1, 2, 3` or `1 2 3`. Correct a gap such as `1,,3` before confirming.

Check **Source Path** in both Per File and the selected file's original metadata comparison. Both show the selected file's exact path, including its containing folders; changing selection updates both. The paths are selectable and remain available by scrolling.

Resolve every row's issues, tick **I reviewed the metadata for every selected file**, then choose **Confirm Batch Metadata**. An invalid row blocks the whole metadata save. Changing shared fields resets the review checkbox. This confirms metadata only; the later **Review Changes…** step still controls filesystem changes.

## Choose the filename format

Enter a filename without an extension or folder path. ReelFinch adds the original extension automatically. **Append Token** adds a token at the end of the template.

For a read-only comparison before identifying every file, choose **Preview…** in the footer or **Library → Preview Names…** (⇧⌘P). The sheet shows included files across all workspace filters and their eligible video companions, using the current destination configuration. Select a row to read its complete current/new names and paths, destination changes and missing-metadata messages.

Use **Preview Format → TV Numbers Only** for filenames that already contain a series title and `S03E01`-style numbering. For example, `Silo S03E01 .mp4` previews as `Silo - S03E01.mp4`. This deliberately omits the series year and episode title. Movie/music formats retain the saved style. You can also compare Standard, Plex, Jellyfin or the current naming settings.

The preview leaves saved settings and metadata unchanged and offers only **Done**. Names based on filenames are labelled **Filename Hints**; they do not confirm catalog identity or authorise a rename. Default presets display missing fields rather than guessing them. Afterwards, confirm metadata and use the normal frozen **Review Changes…** workflow if you want to rename files. Editing the workspace closes an outdated preview.

Choose **Standard**, **Plex**, **Jellyfin** or **Custom** in the middle panel's **Naming** control. **Settings → Naming** provides template editing and examples for all three media types. Opening this tab or leaving a template unchanged preserves the selected profile. Switching to a preset replaces all three templates. If any template differs from its base, the workspace and Settings ask before replacement; Cancel keeps the existing templates. Changing a template selects Custom, retaining the displayed base profile's punctuation, sanitization and edition conventions. Source extensions retain their original spelling and are appended automatically.

| Confirmed metadata | Standard | Plex | Jellyfin |
| --- | --- | --- | --- |
| Movie: Example Film, 2020 | `Example Film (2020).mkv` | `Example Film (2020).mkv` | `Example Film (2020).mkv` |
| TV: Example Series, premiered 2022, season 1 episode 2, Second Steps | `Example Series - S01E02 - Second Steps.mkv` | `Example Series (2022) - S01E02 - Second Steps.mkv` | `Example Series (2022) - S01E02 - Second Steps.mkv` |
| Music: Blue Hour, Example Artist, track 3, disc 1 of 1 | `Example Artist - Blue Hour.flac` | `03 - Blue Hour.flac` | `03 - Blue Hour.flac` |

For disc 2 of 2, the Plex/Jellyfin music example becomes `203 - Blue Hour.flac`. The `{discPrefix}` token supplies the disc prefix only when applicable; using this token for a known multidisc release needs its actual disc number. Standard requires a track artist and title; the numbered server defaults require a title and exact track number. Album and album artist may stay unknown for default filenames; a template using their tokens requires those fields. **Organize Library Folders** always requires both album and album artist, regardless of the filename template. Missing required facts block the proposal and are never guessed.

TV title fields may be left unknown when you explicitly choose a template without `{episodeTitle}`. Server defaults also need the series premiere year. A multi-episode range such as `S01E01-E03` means all three consecutive episodes; Plex/Jellyfin presets block sparse ranges rather than claiming a missing episode is present.

Plex and Jellyfin need the right library layout and episode order. Music also needs correct embedded tags, including disc tags. ReelFinch can propose missing destination folders in the separately selected organization mode; naming presets alone do not create them. It does not move existing folders, repair tags or update lyrics/artwork. See [library organization](ORGANIZATION.md) for reviewed folder creation and the [server setup guide](MEDIA_SERVER_NAMING.md) for official conventions. No real server scan is claimed by these examples.

## Choose where renamed files go

The default is **Rename in Place**, retaining each file's current folder. Use **Choose Folder…** in the bottom **Destination** panel, then **Choose…** in the destination sheet, to grant an existing root on the source's local APFS volume. The **Library → Choose Destination…** command opens the same flow.

Search existing folder names or full paths in the destination browser. Choose which media route to configure; all route summaries remain visible. A chosen folder hidden by search stays pinned, and a search does not resolve an ambiguous route. The browser shows the granted root and its checked immediate children.

Choose the **Destination Layout** that matches your intent:

- **Selected Folder** sends included files directly to the exact folder you granted.
- **Existing Category Folders** uses an explicitly selected existing destination for each media type. A unique matching Movies/Films, TV/Series/TV Shows or Music child can be suggested; resolve ambiguous choices yourself.
- **Organize Library Folders** uses a Plex or Jellyfin base profile and confirmed metadata to propose movie, series/season and artist/album folders. It reuses matching existing structure and lists missing descendants for creation in the frozen review.

For example, an organized TV target may be `TV Shows/Example Series (2022)/Season 01/Example Series (2022) - S01E02 - Second Steps.mkv`. If you selected that series' existing `Season 01` folder, the matching hierarchy is retained instead of nested again. A conflicting series/year, ambiguous category, incompatible catalog ID, or different season blocks the proposal. An ID in an imported filename remains an unverified hint; files previously named with TheTVDB still need their identity and episode order checked.

Movie/series folders require confirmed title and year. TV organization also requires aired episode metadata or an explicitly reviewed MyAnimeList season mapping; choosing Use Aired alone leaves an existing match's stored order unchanged. Music folders require album artist and album, including when reusing existing folders; ReelFinch does not assume the track artist is the album artist. Unknown required facts must be supplied before organization. See [the full organization guide](ORGANIZATION.md) for recognition rules and examples.

**Use Destination** saves the routing for this workspace and changes no files or folders. Every included media type must have a valid route. Newly included or reclassified files can require choosing destinations again. The sheet's **Keep Current Folders** button or **Destination Options → Rename in Place** removes the optional destination.

Only qualified local writable APFS is eligible, with source and destination on the same volume. Cross-volume copies and NAS/SMB writes are unsupported. Reviewed eligible video companions follow their video; unrelated siblings, artwork and music lyrics are not silently added. Missing directories are created only by the approved operation, beneath the granted destination.

## Compare and rename

The workspace shows **Current Name** and **New Name** together, with source and destination paths when a move is configured. Select a file to read the complete values, including long names. Check the exact companions before proceeding; music artwork and lyrics are not automatically included.

If the comparison says **No Proposal** beside a filename, read the reason under **Target Path** or **Estimated Target Path**. A saved **Organize Library Folders** destination needs Plex or Jellyfin. Restore that preset or choose another destination layout.

Click **Review Changes…** in the footer or Library menu to freeze the exact plan. Inspect the paired filenames and full paths, companions, and **Folders to Create on Apply** list. A file can move even when its leaf filename stays the same. Resolve blockers or explicitly exclude affected rows, then review again. **Rename N Files**, **Move N Files**, or **Rename and Move N Files** applies only that reviewed plan. Changed naming settings, metadata, routing or source files require a fresh review.

Select a file in the frozen review or an operation's History, then choose **Metadata Source…** in the comparison header. Read its retained manual/catalog identity, effective facts and reviewed edits without changing the plan. A companion displays its primary video's naming metadata. Missing evidence in an older record remains unknown. Anime source numbering and reviewed target-season mapping are shown separately. Current workspace edits or provider preferences do not replace these retained facts. Use **Close** or Escape to leave metadata details and return to the review. **Back** or another Escape then leaves the review without applying it.

Apply rechecks identities, access and collisions before exclusive filesystem operations. It records each folder creation in the journal and checks the new identity. Uncertain ownership blocks recovery. Keep other apps from changing these folders during a rename.

**Stop After Current Group** lets related moves finish together. For example, swapping two videos can also move a subtitle in the same group, even when their video extensions differ. A new file or another conflict can interrupt a group. Check **History** before retrying. A partially completed batch may leave created folders.

If refreshing files fails or stops after an operation, its completed/stopped result remains visible. Read **History** for recorded outcomes and available recovery/Undo, then **Rescan** before reviewing further changes. Completed changes can remain even when a scan is incomplete; stopping is not rollback.

**Review Undo…** creates a new checked inverse operation that restores eligible files to their original paths and **leaves created directories in place**. It can be blocked by changed files, unavailable grants, replaced directories or occupied original names. Unrelated files and folders are never deleted to make it succeed.

## Local build and verification

From the workspace, run `./scripts/build.sh -configuration Release`. Open `.build/Xcode/Build/Products/Release/ReelFinch.app` or use `./scripts/run.sh` when you want to use the app. For the native PKG installer or recommended drag-to-Applications DMG, follow [installation and updates](INSTALLING.md). Neither format requires background helpers or extra software. The packaging scripts do not install or launch anything. Run package checks separately with `swift test --package-path Packages/ReelFinchKit`.

The local app is sandboxed and ad-hoc signed, without public notarisation or release. Current verification and remaining limitations are recorded in [continued GUI results](CONTINUED_GUI_RESULTS.md) and [implementation status](IMPLEMENTATION_STATUS.md). Native, layout and performance outcomes qualify only their recorded candidate and scope. The 0.1.9 startup and core-workflow subsets are historical. Full GUI, broader keyboard/VoiceOver/audits and import/frame-time/Instruments performance, live-provider, installation/upgrade, minimum-macOS and Intel runtime acceptance remain open.

Historical native checks are retained in [earlier native acceptance](FINAL_NATIVE_ACCEPTANCE_RESULTS.md). Named r13 layout, r15 movie/subtitle Apply/History/Undo and r18 recovery passes belong to their recorded revisions; later source edits require affected reruns. Music Apply/Undo and recovery passed at r22 with unchanged methods and product inputs; later system interruptions and pending scenarios are recorded individually. Finder automation and mutation tests on real media remain excluded. `scripts/test.sh` starts the wider XCUITest suite; use only the explicitly selected acceptance scenarios and coordinator-controlled desktop lock. Follow current authorization in AGENTS.md for system interruptions.

Blocked frozen reviews show the affected file and path. **Show in Workspace** returns to that file without applying the plan; correct it and open a new review. If a granted folder changes location after review, Apply blocks before execution and asks for fresh paths.
