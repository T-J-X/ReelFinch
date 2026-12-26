# ReelFinch

**Give every file its proper name.** A native macOS movie, TV/anime and music renamer with individual and batch metadata editing, explicit catalog matching, side-by-side comparisons, reviewed library organization, durable history, recovery, and validated Undo.

## Cloud source review — 26 December 2026

The branch `cloud/reliable-rename-organize` improves explicit file selection, companion ownership, folder reuse, direct editing, reviewed moves and History. See the [cloud handoff](docs/CLOUD_HANDOFF.md) for verification, remaining risks and Mac checks. The checked-in app declares **0.1.14 (15)**. A later report refers to 1.0 (16), but the recovered source does not establish that build.

Run the offline Linux checks with `./scripts/check_portable.sh debug` and `./scripts/check_portable.sh release`. A real Mac is required for native compilation, APFS execution and UI acceptance. This checkout includes source only.

## Previous Mac work

The 10 October 2026 report for **ReelFinch 0.1.14 (15)** recorded these results. The 278-function package checks, actual offline model checks, normal production Release, separate Release test compilation, matched Debug and complete DMG/PKG verification passed. Three isolated production startup sessions and all eleven production Naming/Providers Settings routes passed their bounded checks. The Settings images rendered Dark; a requested Light argument does not establish Light acceptance. This update wraps complete match-review paths, explains filename templates and Append Token, names the inclusion action, adds Library Edit Metadata (⌥⌘E), and strengthens History identity and directory-capture checks. See [historical results](docs/COMPLETION_RESULTS.md), [candidate](.build/finish-20261010/delivery/candidate.json) and [implementation status](docs/IMPLEMENTATION_STATUS.md). Music Apply/History/Undo, matched Debug Light/Dark Settings and controlled Debug-to-Release recovery passed bounded checks. The direct Library Edit/video workflow remains unqualified; actual failures and remaining gates are separate in the current results. The recorded iTunes search passed; Jikan timed out in one bounded attempt. Full GUI, VoiceOver/audits/Instruments, native hierarchy, configured live providers, installed upgrade, older macOS/physical Intel and public release remain open.

The previous verified local delivery, **0.1.10 (11)**, passed separate Release test compilation, the normal production Release build, 120 offline provider-error model checks and [complete DMG/PKG payload verification](.build/gui-continuation-20261001/delivery-0110/delivery-verification.json). Its [candidate](.build/gui-continuation-20261001/delivery-0110/candidate.json), [DMG](.build/Installers/ReelFinch-0.1.10-Local.dmg) and [PKG](.build/Installers/ReelFinch-0.1.10-Local.pkg) remain dated evidence. The [0.1.9 GUI/UX results](docs/GUI_UX_POLISH_RESULTS.md) remain historical.

ReelFinch uses SwiftUI and Apple frameworks, a checked-in Xcode application project, and three independently testable local Swift package modules. The deployment target is macOS 15.7. Development validation uses macOS/Xcode 27 beta on Apple silicon; minimum-version and Intel runtime compatibility remain unverified.

## Earlier cleanup and polish

The 0.1.14 update made complete match-review paths available, explained direct filename templates, labeled token appending accurately and added **Library → Edit Metadata…** (⌥⌘E). It also checked original physical identities before History access replacement and captured newly created directory identity before test interposition. The inherited update adds a pinned **Catalogs…** sheet and direct sections for Naming and Providers Settings. Individual and batch editors now explain that saving metadata changes the workspace; the later reviewed plan controls filesystem changes. The detailed paired birds and native Mac interface remain.

The inherited 0.1.11 update pins Naming/order and metadata Edit/Batch/Templates/Anime Mapping actions below a separate catalog scroll area, with the title and Provider Setup route above it. The full disabled-batch explanation stays with those actions; narrow action rows can use two rows. The existing header allocation, table/footer and 190-point comparison host remain. Historical minimum-window geometry passed its recorded subset; the recorded production Naming/Providers Settings routes passed all eleven sections in Dark. Catalog scrolling, all intrinsic-height variants and full accessibility remain open.

The inherited 0.1.10 update clarifies Jikan unavailable and timeout errors with its announced discontinuation date and the manual naming route. Access-denied messages for Jikan and iTunes explain that those catalogs need no user account or API key. ReelFinch keeps the selected catalog and reviewed metadata; it never switches catalogs automatically. See the [changelog](docs/CHANGELOG.md).

Earlier polish added exact source paths to manual and batch editors, honest saved episode-order presentation with explicit **Use Aired**, clearer preview/organization guidance and cancellation of obsolete connection feedback. Opening Naming Settings also preserves a named profile when its template text is unchanged. The native app, paired artwork, frozen plans, durable recovery and all three startup safeguards remain.

The 10 October package suite passed **278 functions** (166 Domain, 40 Providers, 72 FileSystem). Historical package evidence remains bound to its own inputs. The 0.1.10 presentation changes received independent review and 120 offline actual-model checks; its Release builds passed separately. Earlier native/layout/performance outcomes are recorded individually in [continued GUI results](docs/CONTINUED_GUI_RESULTS.md). Full GUI, keyboard/VoiceOver/audits, broader performance/Instruments, live catalogs, installed upgrade and older-macOS/Intel runtime acceptance remain open. Historical five repeated 500-file control cycles and Debug Light/Dark selected-movie/five-Settings observations passed separately at their recorded inputs.

The 0.1.9 Release passed three-session startup and native Accessibility movie/TV/subtitle and duplicate-name music Apply/History/Undo, named Settings routes and a first-row batch correction with review reset. Music-field readback/revisits, 500-file Rescan/search/Show All Files/read-only preview controls and actual delivered Release recovery from a controlled Debug-interrupted journal also passed bounded subsets. Those results qualify their recorded candidate and scope. Historical workflow/storage evidence remains in [earlier native results](docs/FINAL_NATIVE_ACCEPTANCE_RESULTS.md) and [authorized resumption results](docs/AUTHORIZED_NATIVE_RESUMPTION_RESULTS.md).

The [30 September market research](docs/MARKET_RESEARCH.md) compares relevant products, catalog/server requirements and native Mac quality against current source. Its [prioritized roadmap](docs/PRODUCT_ROADMAP.md) records implemented usability packets, remaining opportunities and measurable acceptance. The [1 October source-backed market/UX report](.build/gui-continuation-20261001/market-ux-research.md) adds official workflow comparisons and optional presentation proposals. Research is not a market-leadership or production-qualification claim.

**Anime service notice:** Jikan announced **1 October 2026** as its public API discontinuation date. See the [dated source and continuity options](docs/research/2026-09-30/ANIME_CATALOG_CONTINUITY.md). This notice does not establish whether a shutdown occurred or explain an individual failed request. Manual anime naming remains available; the current app has no replacement service or automatic fallback.

The [30 September production-polish handover](docs/PRODUCTION_POLISH_HANDOVER.md) records the earlier development scope. It contains source-backed priorities and open acceptance gates. Use the [orchestrator starter](docs/ORCHESTRATOR_CHAT_PROMPT.md), [worker starter](docs/WORKER_CHAT_PROMPT.md) and [ownership board](docs/POLISH_WORK_BOARD.md) for parallel implementation. That handover records the model preferences in force at the time.

The refreshed [ReelFinch identity](docs/BRAND.md) uses a layered native macOS icon and a matching welcome-screen mark. **Settings → Appearance** offers eight Dock icon choices: System Default, Navy, Midnight, Copper, Forest, Plum, Graphite and Classic. Choices follow light/dark appearance; Finder retains the bundled app icon. Original artwork is preserved.

ReelFinch remains a normal Dock/window app with its usual application menus. It also has a persistent menu-bar icon while running, providing access to the workspace, import, matching, batch editing, previews, review and Settings. **Show ReelFinch in the menu bar** in Appearance controls that icon independently of the Dock icon choice.

The workspace puts **Source** on the left, **Metadata & Naming** above the file comparison in the middle, and **Destination** beside the bottom **Preview… / Review Changes…** actions. The [quick start](docs/QUICK_START.md) explains the workflow; [library organization](docs/ORGANIZATION.md) describes existing-layout recognition and reviewed missing-folder creation. [Implementation status](docs/IMPLEMENTATION_STATUS.md) records current evidence. The [original polish handover](docs/POLISH_HANDOFF.md), [naming acceptance brief](docs/POLISH_NAMING_BRIEF.md) and [validation brief](docs/POLISH_VALIDATION_BRIEF.md) preserve the starting scope and known pitfalls.

The latest **“Complete all”** instruction resumed selected isolated app-only GUI/keyboard/accessibility/performance checks after clear preflight. The earlier dialog interruption is historical. New system permission interruptions and their manual clearances are recorded individually. Remaining checks require clear preflight and a serialized desktop; no complete GUI pass is inferred. Finder automation and real-media mutation remain excluded. Current work uses macOS 27.2; historical or changed-source GUI results qualify only their recorded revisions. [Native results](docs/FINAL_NATIVE_ACCEPTANCE_RESULTS.md) and status record the actual outcomes and remaining limits.

## Build and run

Use Xcode with Swift 6 support and the macOS SDK. No third-party runtime packages or provider credentials are required to build or use manual naming.

```sh
./scripts/build.sh -configuration Release
./scripts/run.sh
```

The local build produces `.build/Xcode/Build/Products/Release/ReelFinch.app`. It is ad-hoc signed, sandboxed, and not notarised. No signing team or account is required for this local build. `scripts/run.sh` opens Release and builds it if missing. Debug remains available explicitly through `./scripts/build.sh -configuration Debug`. Open `ReelFinch.xcodeproj` to build or inspect it in Xcode.

For the local native PKG, build with `./scripts/build.sh -configuration Release`, then run [scripts/package_installer.sh](scripts/package_installer.sh). A drag-to-Applications DMG is also available through [scripts/package_local.sh](scripts/package_local.sh). Both install only ReelFinch, with no helpers or extra software. See [installation and updates](docs/INSTALLING.md) for exact commands, current artifacts and icon behavior. Packaging does not install, launch, notarise, or publish the app.

```sh
# On macOS, run Domain, Providers and disposable APFS fixtures
swift test --package-path Packages/ReelFinchKit
```

`scripts/test.sh` also starts the native UI suite. The bounded resumption does not authorize running the whole suite; use only the specifically selected acceptance scenarios. UI checks use isolated preferences, Keychain services, journals, and generated fixtures. Filesystem tests never mutate an existing media library. Test scripts return the command's actual exit status.

## Use ReelFinch

1. In **Source** on the left, use **Load Folder…**, **Load Files…**, or drop media files from one folder. Confirm folder access when prompted. File imports include the chosen primary files and their reviewed eligible video companions; scanning stays local and preserves filenames and contents.
   **Preview…** in the footer, or **Library → Preview Names…** (⇧⌘P), gives a read-only Current/New comparison before catalog setup, including the configured destination. Choose **TV Numbers Only** for series/episode filenames without known titles or years. Preview formats leave saved settings and metadata unchanged; the preview has no Apply action.
2. In **Metadata & Naming**, select a row and **Edit Metadata…** for offline naming, or choose a catalog and explicitly search. TMDb and TheTVDB handle movies/TV with credentials in **Settings → Providers**. **Jikan (MyAnimeList)** handles anime without an account or API key. Music has its own iTunes/MusicBrainz preference: iTunes needs no setup; MusicBrainz needs a real contact URL/email disclosed in its requests.
3. Review candidate identities and episode numbering. Jikan episode numbers belong to the selected MyAnimeList entry: enter those source numbers, then explicitly review target series/year, season, and episode numbers before confirming the mapping. It does not convert to TMDb/TheTVDB or server numbering. For two or more files of the same type, **Batch Edit Metadata…** (⇧⌘E) offers shared Keep/Set/Clear changes and explicit Per File corrections while retaining individual numbering by default. Metadata confirmation does not rename files.
4. Choose Standard, Plex, Jellyfin or Custom using **Naming** in the middle panel. **Settings → Naming** provides template editing and examples. The profile formats confirmed metadata independently of the catalog. Include the rows you want; filtering does not change inclusion.
5. Use the **Destination** footer to keep current folders or choose a destination on the same local APFS volume. **Organize Library Folders** requires a Plex/Jellyfin base and proposes movie, series/season or artist/album folders from confirmed metadata. Matching existing folders are reused without duplicate nesting; ambiguous choices block the proposal. Missing descendants are listed for review before creation. Exact-folder and existing-category modes remain available.
6. Compare full current/new names and paths. Use **Metadata Source…** in frozen review or History to inspect the selected entry’s retained identity, facts and reviewed edits without changing the plan. The prominent **Review Changes…** button opens **Review Changes**, freezing file identities, destinations, eligible companions and every proposed new folder. Apply only after resolving its blockers. Merely selecting a destination or previewing names never creates or moves anything.
7. Select an operation in **History** to review Undo or interrupted-operation recovery. Every action validates identities, granted folders and collisions again. Undo restores eligible files to their original paths and leaves created directories in place.

Templates generate basenames; ReelFinch preserves each original extension. Existing destinations are never overwritten. Case-only changes, swaps and cycles use exclusive staged renames. A batch can partially complete; stopping finishes the current connected group. Recovery retains evidence, and Undo can be blocked by later edits or foreign occupants. This is not a filesystem transaction or a power-loss guarantee.

Audio support includes MP3, FLAC, M4A, AAC, ALAC, AIFF/AIF, WAV, OGG and OPUS. Music candidates retain recording, release and track provenance where available; unknown album/track facts remain unknown. Required missing facts block proposals. Filename changes, reviewed directory creation and same-volume moves preserve media contents: embedded tags, artwork and lyrics stay unchanged. Plex/Jellyfin music matching still depends on correct tags. Folder creation is journaled and may remain after a partial operation or Undo. Cross-volume transfers, NAS/SMB writes, moving/deleting existing folders and server integration remain excluded.

TMDb/TheTVDB credentials are entered in the app and saved in Keychain. Matching sends search terms and selected catalog/episode identifiers only to the selected service. Jikan is an unofficial MyAnimeList API; its source entry identity and explicit user mapping remain distinct from other catalogs. Media bytes, subtitles, folder paths and bookmarks are not uploaded. There is no telemetry or automatic catalog fallback. Live access depends on service availability and applicable terms; fixture tests do not establish live coverage.

## Evidence and design

- [Build results](docs/BUILD_RESULTS.md), [ongoing implementation status](docs/IMPLEMENTATION_STATUS.md), and [UI validation](docs/UI_VALIDATION.md).
- [User-authorised music/import extension](docs/SCOPE_UPDATES.md), [extension validation](docs/EXTENSION_VALIDATION.md), and [Plex/Jellyfin naming and setup](docs/MEDIA_SERVER_NAMING.md).
- [Domain contracts and tests](docs/DOMAIN_VALIDATION.md), [filesystem qualification](docs/FILESYSTEM_VALIDATION.md), and [provider verification](docs/PROVIDER_VERIFICATION.md).
- [Architecture](docs/ARCHITECTURE.md), [product scope](docs/PRODUCT.md), [native interface](docs/UX_SPEC.md), [rename engine](docs/RENAME_ENGINE.md), and [provider specification](docs/PROVIDERS.md).
- [Build plan](docs/BUILD_PLAN.md), [test plan](docs/TEST_PLAN.md), [security/privacy](docs/SECURITY_PRIVACY.md), and [decisions](docs/DECISIONS.md).
- [Agent instructions](AGENTS.md), [skill entry point](SKILL.md), [bundled skills](docs/SKILLS.md), and [original architecture handoff](docs/BUILD_HANDOFF.md).
- [Brand/icon sources](docs/BRAND.md) and [provider-logo provenance](assets/providers/README.md).

Architecture documents preserve the original implementation contract. Validation documents distinguish implemented, tested, and unverified behavior. Public distribution, licensing qualification, notarisation, and publication are separate work; no external release has been performed.
