<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Navy-Dark.png">
    <img src="assets/brand/variants/Navy-Light.png" width="124" height="124" alt="ReelFinch’s folded film swift">
  </picture>
  <h1>ReelFinch</h1>
  <p><strong>Give every file its proper name.</strong></p>
  <p>Rename movies, TV episodes and music on your Mac.<br>See every new name, subtitle and folder before you apply a change.</p>
  <p>
    <a href="docs/QUICK_START.md">Quick start</a> ·
    <a href="#matches-and-posters">Posters</a> ·
    <a href="#build-on-a-mac">Build</a> ·
    <a href="docs/CLOUD_HANDOFF.md">Verification</a>
  </p>
</div>

> **Private source preview · 0.1.14 (15)**<br>
> Swift 6 and SwiftUI for macOS 15.7 or later. This revision has no qualified Mac installer. [Review status](docs/IMPLEMENTATION_STATUS.md)

## One episode, two files

Drop `Paper.Cranes.S02E03.mp4` into ReelFinch and grant access to its folder. ReelFinch finds `Paper.Cranes.S02E03.en.forced.SRT` beside it. In **Edit Metadata…**, confirm the series **Paper Cranes** (2022) and the episode title **New Wings**.

Choose a Plex or Jellyfin profile. In Destination, select the library root and **Organize Library Folders**. ReelFinch can reuse the existing `TV/Paper Cranes (2022)/Season 2` folder and preview both names together.

**Video**<br>
`Paper Cranes (2022) - S02E03 - New Wings.mp4`

**Subtitle**<br>
`Paper Cranes (2022) - S02E03 - New Wings.en.forced.SRT`

Open **Review Changes…** and check both destination paths. If these are the only two files changing folders and names, **Rename and Move 2 Files** applies the reviewed plan.

If another video could own that subtitle, ReelFinch blocks the change. Follow the subtitle issue back to the video, correct its name or destination and review again. The [offline workflow test](Packages/ReelFinchKit/Tests/ReelFinchDomainTests/ImportOrganizationWorkflowTests.swift) covers both outcomes.

<picture>
  <source media="(max-width: 820px)" srcset="docs/assets/workflow-narrow.svg">
  <img src="docs/assets/workflow-wide.svg" width="100%" alt="Select files, confirm their identities, review both paths and apply the reviewed changes. History supports a checked Undo.">
</picture>
<p align="center"><sub>Illustrated workflow · <a href="docs/ORGANIZATION.md">How ReelFinch chooses folders</a></sub></p>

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

**Preview Names…** is read-only. **Review Changes…** freezes the exact files, companions, paths and proposed folders. Rename in place or organize into reviewed destinations on the same writable local APFS volume. Cross-volume transfers and NAS writes are outside this workflow.

Apply rechecks file identities and collisions, uses exclusive writes and records progress locally. A batch can finish partially. History supports recovery and a fresh, validated Undo. Later file changes can block Undo, and created folders remain. Keep a backup.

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

**450 portable tests** passed in Debug and Release on Linux. They cover filename parsing, offline catalog responses, poster consent, subtitle ownership, rename planning and in-memory recovery. A 10,000-file fixture pairs 5,000 videos with 5,000 subtitles.

<details>
<summary><strong>Run the portable checks</strong></summary>

Use Swift 6, Python 3, `plutil`, `pkg-config` and OpenSSL development headers. The scripts check the project files, scheme, strings, assets and Swift syntax before running the portable tests with warnings as errors.

```sh
./scripts/check_portable.sh debug
./scripts/check_portable.sh release
```

[Exact test evidence](docs/IMPLEMENTATION_STATUS.md) · [Check script](scripts/check_portable.sh) · [Xcode project settings](ReelFinch.xcodeproj/project.pbxproj)

</details>

**Next on Apple silicon**

Build the app and UI tests, inspect the poster picker with keyboard navigation and VoiceOver, then verify Keychain and APFS recovery on disposable volumes. Live catalog terms and artwork attribution, minimum-OS and Intel compatibility, upgrades, signing and distribution each need separate qualification.

---

<div align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Midnight-Dark.png"><img src="assets/brand/variants/Midnight-Light.png" width="34" height="34" alt="Midnight"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Copper-Dark.png"><img src="assets/brand/variants/Copper-Light.png" width="34" height="34" alt="Copper"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Forest-Dark.png"><img src="assets/brand/variants/Forest-Light.png" width="34" height="34" alt="Forest"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Plum-Dark.png"><img src="assets/brand/variants/Plum-Light.png" width="34" height="34" alt="Plum"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Graphite-Dark.png"><img src="assets/brand/variants/Graphite-Light.png" width="34" height="34" alt="Graphite"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/brand/variants/Classic-Dark.png"><img src="assets/brand/variants/Classic-Light.png" width="34" height="34" alt="Classic"></picture>
  <p><sub>Dock palettes from <a href="docs/BRAND.md">Settings → Appearance</a> · <a href="assets/brand/v4/ReelFinch-Default-1024.png">Original icon</a></sub></p>
  <p>
    <a href="ReelFinch/">Mac app</a> ·
    <a href="Packages/ReelFinchKit/">ReelFinchKit</a> ·
    <a href="docs/ARCHITECTURE.md">Architecture</a> ·
    <a href="scripts/">Scripts</a> ·
    <a href="docs/IMPORT_PROVENANCE.md">Source history</a>
  </p>
</div>
