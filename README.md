<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Navy-Dark.png">
    <img src="assets/brand/variants/Navy-Light.png" width="132" height="132" alt="ReelFinch’s folded film swift">
  </picture>
  <h1>ReelFinch</h1>
  <p><strong>Give every file its proper name.</strong></p>
  <p>Rename films, TV shows and music.<br>Check each path before you apply.</p>
  <p>
    <a href="#one-episode-two-files">Example</a> ·
    <a href="#matches-and-posters">Posters</a> ·
    <a href="#history-and-undo">Undo</a> ·
    <a href="#build-on-a-mac">Build</a>
  </p>
</div>

> **Source preview · 0.1.14 (15)**<br>
> Swift 6 · SwiftUI · macOS 15.7+<br>
> No qualified Mac installer. [Status](docs/IMPLEMENTATION_STATUS.md)

<picture>
  <source media="(max-width: 820px)" srcset="docs/assets/workflow-narrow.svg">
  <img src="docs/assets/workflow-wide.svg" width="100%" alt="Select files, confirm their identities, review both paths and apply the reviewed changes. History supports a checked Undo.">
</picture>
<p align="center"><sub>Illustrated workflow · <a href="docs/ORGANIZATION.md">Folder rules</a></sub></p>

## One episode, two files

Name the episode once. Its matching subtitle follows. This [offline example](Packages/ReelFinchKit/Tests/ReelFinchDomainTests/ImportOrganizationWorkflowTests.swift)
works with both Plex and Jellyfin naming.

**Original names**

`Paper.Cranes.S02E03.mp4`<br>
`Paper.Cranes.S02E03.en.forced.SRT`

**Proposed names**

`Paper Cranes (2022) - S02E03 - New Wings.mp4`<br>
`Paper Cranes (2022) - S02E03 - New Wings.en.forced.SRT`

Both files go to `TV/Paper Cranes (2022)/Season 2`. The subtitle keeps its
language, forced flag and uppercase extension. If another video could own it,
ReelFinch blocks the change and points you back to the video.

<details>
<summary><strong>Walk through the example without a catalog search</strong></summary>

1. Drop the episode into ReelFinch and grant access to its folder so it can find the subtitle.
2. In **Edit Metadata…**, confirm *Paper Cranes* (2022) and the episode title *New Wings*.
3. Choose Plex or Jellyfin. In **Destination**, select the library root and **Organize Library Folders**. The example reuses the existing season folder.
4. Open **Review Changes…** and check both complete paths. If only these two files change names and folders, the action reads **Rename and Move 2 Files**.

Use disposable copies for testing. You can stop at the preview without changing either file. [Quick start](docs/QUICK_START.md)

</details>

## History and Undo

**Preview Names…** leaves files alone. **Review Changes…** freezes the exact
paths, companions and proposed folders for your approval. After applying a plan,
open **History** to see what finished, including any partial result.

**Review Undo…** checks whether the files can return to their original paths.
A changed file or an occupied path can block the return. Folders created during
the move stay in place. [How recovery works](docs/RENAME_ENGINE.md#journaling-recovery-and-undo)

## Matches and posters

**Choose Match…** brings the file, search controls and candidate details together. Check the year, catalog ID and overview before choosing between two releases with the same title. For a tagged movie, fill a supported ID from the filename and check it before pressing **Search**. For TV, verify the series and its aired episode numbers, including season zero for specials.

- **Show posters** is off by default. Enable it for TMDb or TheTVDB thumbnails in search results and alongside reviewed files in **Table** and **Dual Rail**. Inspect a larger preview and its catalog credit before choosing a match. If artwork is missing, the text stays readable.
- **Choose Local Poster…** previews one image you select. Choose **Use Poster** to give it priority for that file. Removing the choice leaves the original image and media untouched. If a search returns no matches, **Current File** keeps your chosen artwork in view and **Edit Metadata…** opens the saved details offline.
- **Use This Match** confirms metadata for one file. Choosing a poster never confirms a match. Images stay in memory and out of rename plans and history.

[Artwork walkthrough](docs/QUICK_START.md#review-movie-and-tv-artwork) · [Image sources and cache limits](docs/CATALOG_ARTWORK.md)

## Choose how to name your library

| Media | What to review |
| --- | --- |
| Movies | Match a title or ID, keep the right release year and distinguish editions and split parts. |
| TV and anime | Review specials and multi-episode files. Map anime numbering explicitly before naming it for a server. |
| Music | Check artist, album, release and track order. Rename the file without rewriting embedded tags. |

**Edit Metadata…** works offline. **Batch Edit Metadata…** lets you keep, set or clear shared values. Compare current and proposed paths side by side with **Standard**, **Plex**, **Jellyfin** or a custom template. [Naming examples](docs/MEDIA_SERVER_NAMING.md)

<details>
<summary><strong>Catalog setup and privacy</strong></summary>

In **Settings → Providers**, choose TMDb or TheTVDB for video. Credentials stay in Keychain. For music, choose iTunes or supply a real contact for MusicBrainz. Public Jikan searches are [disabled](docs/PROVIDERS.md). You can still review saved MyAnimeList mappings and edit any title offline.

Importing files starts no search. Explicit searches send the needed text or ID and request options to the selected service. Enabling posters allows requests to its image host. Media, subtitles and folder grants stay on your Mac. Switching catalogs is always your choice. Plex and Jellyfin profiles work without server access.

[Provider contracts](docs/PROVIDERS.md) · [Privacy and permissions](docs/SECURITY_PRIVACY.md)

</details>

<details>
<summary><strong>What changes on disk</strong></summary>

Rename in place or organize files on the same writable local APFS volume.
Cross-volume transfers and NAS writes are outside this workflow.
Apply rechecks file identities and collisions, uses exclusive writes and
records progress locally. Keep a backup.

[Rename engine](docs/RENAME_ENGINE.md) · [Destination rules](docs/ORGANIZATION.md)

</details>

## Build on a Mac

Open [ReelFinch.xcodeproj](ReelFinch.xcodeproj/) in Xcode with a Swift 6 toolchain and the macOS SDK. Select the **ReelFinch** scheme. To check the package and build locally, run these commands from the repository root.

```sh
swift test --package-path Packages/ReelFinchKit
./scripts/build.sh -configuration Release -jobs 1
```

The script targets `.build/Xcode/Build/Products/Release/ReelFinch.app` with local ad-hoc signing. Use an isolated account and disposable media for [native acceptance](docs/CLOUD_HANDOFF.md#required-mac-acceptance). A historical reference to 1.0 (16) does not establish a release for this checkout.

### What has been checked

On Linux, **450 portable tests** passed in both Debug and Release. The [recorded runs](docs/IMPLEMENTATION_STATUS.md) cover filename parsing, offline catalog responses, poster consent, subtitle ownership, rename planning and in-memory recovery. A 10,000-file fixture pairs 5,000 videos with 5,000 subtitles.

<details>
<summary><strong>What did the earlier Mac test show?</strong></summary>

On [30 September 2026](docs/FINAL_NATIVE_ACCEPTANCE_RESULTS.md#actual-evidence),
an earlier build renamed a synthetic movie and its subtitle together.
The test checked the reviewed paths, file contents and metadata in History,
then verified that Undo restored the original names. That result belongs to
the tested build. The current source still needs Mac acceptance.

</details>

<details>
<summary><strong>Run the portable checks</strong></summary>

Use Swift 6, Python 3, `plutil`, `pkg-config` and OpenSSL development headers. The scripts check the project files, scheme, strings, assets and Swift syntax before running the portable tests with warnings as errors.

```sh
./scripts/check_portable.sh debug
./scripts/check_portable.sh release
```

[Exact test evidence](docs/IMPLEMENTATION_STATUS.md) · [Check script](scripts/check_portable.sh) · [Xcode project settings](ReelFinch.xcodeproj/project.pbxproj)

</details>

**Next on Apple silicon** · [Mac checklist](docs/CLOUD_HANDOFF.md)

Build the app and UI tests, inspect the poster picker with keyboard navigation and VoiceOver, then verify Keychain and APFS recovery on disposable volumes. Live catalog terms and artwork attribution, minimum-OS and Intel compatibility, upgrades, signing and distribution each need separate qualification.

---

<div align="center">
  <p><strong>Seven Dock palettes</strong></p>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Navy-Dark.png"><img src="assets/brand/variants/Navy-Light.png" width="11%" alt="Navy"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Midnight-Dark.png"><img src="assets/brand/variants/Midnight-Light.png" width="11%" alt="Midnight"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Copper-Dark.png"><img src="assets/brand/variants/Copper-Light.png" width="11%" alt="Copper"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Forest-Dark.png"><img src="assets/brand/variants/Forest-Light.png" width="11%" alt="Forest"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Plum-Dark.png"><img src="assets/brand/variants/Plum-Light.png" width="11%" alt="Plum"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Graphite-Dark.png"><img src="assets/brand/variants/Graphite-Light.png" width="11%" alt="Graphite"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Classic-Dark.png"><img src="assets/brand/variants/Classic-Light.png" width="11%" alt="Classic"></picture>
  <p><sub>Navy · Midnight · Copper · Forest · Plum&nbsp;·&nbsp;Graphite&nbsp;·&nbsp;Classic</sub></p>
  <p><sub><a href="docs/BRAND.md#dock-options-and-menu-bar-mark">Settings → Appearance</a> changes the running app’s Dock icon.<br>Finder keeps the <a href="assets/brand/v4/ReelFinch-Default-1024.png">bundled icon</a>.</sub></p>
  <p>
    <a href="ReelFinch/">Mac app</a> ·
    <a href="Packages/ReelFinchKit/">ReelFinchKit</a> ·
    <a href="docs/ARCHITECTURE.md">Architecture</a> ·
    <a href="scripts/">Scripts</a> ·
    <a href="docs/IMPORT_PROVENANCE.md">Source history</a>
  </p>
</div>
