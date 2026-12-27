<div align="center">
  <img src="assets/brand/v4/ReelFinch-Default-1024.png" width="128" alt="ReelFinch original navy swift and film icon">
  <h1>ReelFinch</h1>
  <p><strong>Give every file its proper name.</strong></p>
  <p>Native macOS · SwiftUI · Movies · TV & anime · Music</p>
  <p><a href="docs/QUICK_START.md">Quick start</a> · <a href="docs/ORGANIZATION.md">Library organization</a> · <a href="docs/CLOUD_HANDOFF.md">Review & validation</a></p>
</div>

> **Private development / review candidate — source 0.1.14 (15).** A later record refers to 1.0 (16), but the recovered source does not establish that build. Native execution and distribution qualification remain open.

## Your library, thoughtfully organized

ReelFinch is a native media-renaming workspace. Import explicit files, review metadata and names side by side, freeze the intended changes, and retain a local history of what happened. Your media contents remain untouched by naming and same-volume organization.

| Area | Source capabilities |
|---|---|
| Import & selection | File and folder import, rescans that preserve explicit choices, reviewed companion ownership |
| Metadata | Manual and batch editing, movie and TV searches by title or ID, anime and audio naming, catalog provenance |
| Artwork | [Opt-in movie and TV posters](docs/QUICK_START.md#review-movie-and-tv-artwork), larger previews and a local image picker |
| Naming | Standard, Plex, Jellyfin and custom templates; preserved extensions, clear previews and manual corrections |
| Organization | Existing movie, series/season and artist/album hierarchy reuse; reviewed creation of missing folders |
| Apply & History | Collision-safe same-volume moves, validated identities, durable operation records, partial recovery and Undo |
| macOS experience | SwiftUI window, menus, Settings, optional menu-bar access and original native Dock icon variants |

## A review-first workflow

<p align="center">
  <picture>
    <source media="(max-width: 820px)" srcset="docs/assets/workflow-narrow.svg">
    <img src="docs/assets/workflow-wide.svg" alt="ReelFinch review-first workflow diagram" width="100%">
  </picture>
</p>

<sub>Conceptual workflow diagram, not an application screenshot.</sub>

1. Import selected media or folders and review eligible companion files.
2. Enter metadata manually or choose a catalog. Use **Choose Match…** to check the media type, search by title or ID and inspect the exact result.
3. Choose a naming profile and destination; inspect the side-by-side Current/New names.
4. Review Changes freezes the proposed operation, file identities and folder creations.
5. Apply the reviewed plan. History checks those identities again before recovery or Undo.

Preview does not mutate files. Existing destinations are never overwritten. Same-volume local APFS is the intended execution path; cross-volume, NAS/SMB and server integration remain excluded. Partial completion is possible; ReelFinch does not claim multi-file atomicity, power-loss guarantees or protection against every concurrent external writer.

## Catalogs and privacy

| Media | Catalog options |
|---|---|
| Movies & TV | TMDb and TheTVDB (user-entered credentials) |
| Anime | Jikan / MyAnimeList (explicit mapping; no account or API key) |
| Music | iTunes or MusicBrainz (MusicBrainz requires a real contact identity) |
| Manual naming | Offline and account-free |

Online posters start off. **Show posters** allows the selected movie or TV catalog’s image service to receive requests for the returned artwork. **Choose Local Poster…** reads a single image you select. Both options keep artwork in memory and leave media and rename plans untouched.

Metadata searches send only the needed search terms and selected identifiers to the chosen service. Credentials are stored in Keychain. No media bytes, subtitles or folder bookmarks are uploaded. No tagging, transcoding, automatic rip/download, or Plex/Jellyfin account integration is included. Provider availability and applicable terms remain independent of fixture tests. See [provider rules](docs/PROVIDERS.md) and [security/privacy](docs/SECURITY_PRIVACY.md).

## Build and checks

Open [ReelFinch.xcodeproj](ReelFinch.xcodeproj/project.pbxproj) in Xcode with Swift 6 and the macOS SDK. Minimum deployment target is macOS 15.7; native minimum-OS and Intel qualification remain unverified.

On an authorized Mac, the normal source build is:

```sh
./scripts/build.sh -configuration Release
```

The resulting local app is ad-hoc signed, not a public/notarized release. Use an isolated session and synthetic media for native acceptance; do not launch a previously built app against an ordinary library during verification.

For portable Linux checks with Swift, Python 3, `plutil`, `pkg-config` and OpenSSL development headers:

```sh
./scripts/check_portable.sh debug
./scripts/check_portable.sh release
```

## Validation snapshot

| Exact reviewed candidate | Result |
|---|---|
| Portable test selection (Linux) | **353 passed** across 233 Domain, 89 Providers and 31 in-memory FileSystem tests |
| Clean Debug and Release | All 353 passed in both configurations with compiler warnings treated as errors |
| Synthetic episode searches | 10,000 filenames grouped into 100 distinct searches, preserving all 10,000 file IDs in order. No network requests. |
| Native APFS, GUI, accessibility | Not qualified by portable checks |
| Installers / distribution | Version, signing, native startup and upgrade qualification remain open |

Read the [implementation status](docs/IMPLEMENTATION_STATUS.md) and [cloud handoff](docs/CLOUD_HANDOFF.md) for exact evidence and separately authorized native test steps. Earlier Mac reports are historical, not current runtime claims.

## Repository guide

- [ReelFinch](ReelFinch/) • native application and resources.
- [ReelFinchKit](Packages/ReelFinchKit/) • Domain, Providers and FileSystem modules.
- [Scripts](scripts/) • production build, local verification and offline portable checks.
- [Quick start](docs/QUICK_START.md) and [organization](docs/ORGANIZATION.md) • workflow and naming contract.
- [Architecture](docs/ARCHITECTURE.md) and [renaming engine](docs/RENAME_ENGINE.md) • implementation contracts.
- [Brand identity](docs/BRAND.md) • original icon and artwork.
- [Import provenance](docs/IMPORT_PROVENANCE.md) • recovered source and exact reviewed Git revisions.

The private source review preserves original branding and meaningful review history. No new installer, live-provider credential, real media or native release result is included.
