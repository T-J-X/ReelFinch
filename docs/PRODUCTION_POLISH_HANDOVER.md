# ReelFinch production polish handover — 30 September 2026

> **26 December 2026.** See the [cloud handoff](CLOUD_HANDOFF.md) for the reviewed source and current verification. The recovered `Info.plist` declares 0.1.14 (15). The earlier Mac results below apply only to their recorded inputs. No current Mac build or installer has been verified.

## Mission and starting point

The 10 October 2026 update recorded **ReelFinch 0.1.14 (15)**. Fresh 278-function package checks, actual offline model checks, normal production Release, separate Release test compilation, matched Debug and complete DMG/PKG verification passed. Three isolated production startup sessions and all eleven production Naming/Providers Settings routes passed their bounded checks. The Settings images rendered Dark; a requested Light argument does not establish Light acceptance. This update wraps complete match-review paths, explains filename templates and Append Token, names the inclusion action, adds Library Edit Metadata (⌥⌘E), and strengthens History identity and directory-capture checks. See [current results](../docs/COMPLETION_RESULTS.md), [candidate](../.build/finish-20261010/delivery/candidate.json) and [implementation status](../docs/IMPLEMENTATION_STATUS.md). Music Apply/History/Undo, matched Debug Light/Dark Settings and controlled Debug-to-Release recovery passed bounded checks. The direct Library Edit/video workflow remains unqualified; actual failures and remaining gates are separate in the current results. Current iTunes search passed; Jikan timed out in one bounded attempt. Full GUI, VoiceOver/audits/Instruments, native hierarchy, configured live providers, installed upgrade, older macOS/physical Intel and public release remain open.

**Historical 1 October checkpoint: ReelFinch 0.1.11 (12)** with pinned workflow controls and explicit catalog-error presentation. Separate Release test compilation, normal production Release and complete DMG/PKG payload verification passed. Fresh production startup, combined video/subtitle/music Apply/History/Undo and first-row batch-review subsets, minimum-window geometry/named Settings routes and five 500-file search/reset cycles passed in bounded scopes. [Continued GUI results](CONTINUED_GUI_RESULTS.md), [current gates](../.build/gui-continuation-20261001/delivery-0111/gates-final.json), [implementation status](IMPLEMENTATION_STATUS.md) and [ownership board](POLISH_WORK_BOARD.md) hold exact outcomes and open gates. Earlier 0.1.9/0.1.10 apps, installers and all evidence remain preserved. All 23 selected XCTest methods remain unqualified after runner initialization timed out before methods/app. Current Release recovery and one Destination Escape passed; scrolling/reachability remains open; complete GUI, audits/VoiceOver, Instruments, hierarchy, live configured providers, older systems/physical Intel, installed upgrade and public release remain open.

Polish the existing native app into a dependable, coherent movie, TV/anime and music renamer. Continue implementation autonomously with a coordinator and workers; do not stop at another audit or request routine planning approval. Reuse `ReelFinch.xcodeproj`, `ReelFinch/` and `Packages/ReelFinchKit/`. The app already implements the requested workflows. This handover identifies concrete improvements and the evidence still needed to assess the production-quality goal.

**Historical 30 September frozen source and production Release were ReelFinch 0.1.7 (8)**. Separate [Release test compilation](../.build/final-native-20260930/release-build-for-testing-final.log) and [normal production Release compilation](../.build/final-native-20260930/production-release-build-final.log) passed; complete current DMG/PKG payload verification **passed** in the [actual report](../.build/final-native-20260930/delivery-verification-final.json). See [native acceptance](FINAL_NATIVE_ACCEPTANCE_RESULTS.md), [current status](IMPLEMENTATION_STATUS.md) and [the ownership board](POLISH_WORK_BOARD.md) for actual September 30 outcomes and open gates. [Continued results](CONTINUED_POLISH_RESULTS.md) is the historical 0.1.6 record. **The starting delivery for this pass was ReelFinch 0.1.1 (2).** Version 0.1.0 crashed after installation because its SwiftUI split-view content repeatedly changed native window constraints. Version 0.1.1 fixed that layout boundary and passed bounded startup checks. A successful build, package verification and four-second isolated startup do not establish complete runtime acceptance.

Selected app-only acceptance resumed after clear preflight. r13 minimum-window layout, r15 movie/subtitle Apply/History/Undo and r18 interrupted recovery passed at their bound revisions. Import crashes led to removing only the newly added source-path accessibility-label override; r19 music avoided the crash and reached review, but did not pass Apply. r20 failed before Apply after a query timeout with a test-runner Documents permission request, left untouched. The [unchanged staged runtime](../.build/final-native-20260930/runtime-stage-r21.json) prepares resumption outside Documents; staging is not native acceptance. After manual clearance and freed storage, music-r22 Apply/Undo and hierarchy-recovery-r22 interrupted recovery passed on their bound current source. A new Runner Documents prompt later canceled the hierarchy case before Apply; it was left untouched. Exact native menu/text test corrections and verified temporary source/build preparation are in progress under root ownership. Affected final-source reruns, production startup, audits and performance remain open; no prior recovery or full-GUI pass transfers automatically to the frozen source.

Read [AGENTS.md](../AGENTS.md), this document, [implementation status](IMPLEMENTATION_STATUS.md), [scope updates](SCOPE_UPDATES.md), [native acceptance](FINAL_NATIVE_ACCEPTANCE_RESULTS.md), [parallel work rules](PARALLEL_WORK.md) and [skill routes](SKILLS.md) first. Then load the project development skill and task-specific guidance. The prepared [orchestrator prompt](ORCHESTRATOR_CHAT_PROMPT.md) and [worker prompt](WORKER_CHAT_PROMPT.md) describe the two roles. Creating these files or spawning agents does not create separate user-owned chats.

Use **GPT-6.1 Sol, ultra reasoning, Fast mode** for every project chat and delegated worker/reviewer, as the user requested. Project defaults and role definitions record this choice. The [work board](POLISH_WORK_BOARD.md) records assignments, shared locks and candidate gates; no production implementation packet was dispatched by writing the handover.

The September 30 read-only baseline still reports macOS **27.2 (`26B5091g`)**, Xcode **27.0 (`27A5252f`)**, Swift **6.4 (`swiftlang-6.4.0.33.1`)**, arm64, and `/Applications/Xcode-beta 2.app/Contents/Developer`. Deployment remains **macOS 15.7**, Swift 6 mode and complete concurrency checking. Recheck the host before new implementation validation; historical results qualify only their recorded source and environment.

Git remains an **unborn `master` with the project untracked**. Those files are the implementation, not disposable scaffolding. Preserve source, accepted artwork, validation evidence and current artifacts. Do not clean/reset, regenerate the project, install another toolchain, change global Xcode settings, commit/push or publish as part of this handover.

## Starting artifacts and historical evidence

| Starting artifact | Retained historical path |
| --- | --- |
| Starting 0.1.1 Release app | `.build/production-polish-20260930/baseline-0.1.1.app` |
| Recommended self-contained installation | `.build/Installers/ReelFinch-0.1.1-Local.dmg` |
| Alternative native Installer | `.build/Installers/ReelFinch-0.1.1-Local.pkg` |

Recorded SHA-256 values from the verified September 27 delivery:

```text
DMG  5b102eedcfa86f4a9f811345561b51dd76acedb53c501c8da1b62c0bd0af5863
PKG  737cd8bbc3591de6f4153f446e99ad2212a5b140a2e778999ae836d549ea9726
```

Both installers contain the complete same Release app and accepted light/dark icon. The app needs no background helper, additional software, server component or startup service. The optional menu-bar item belongs to the running app. The app is locally ad-hoc signed; the PKG is unsigned and unnotarized. See [installation and update instructions](INSTALLING.md).

The obsolete 0.1.0 installers and earlier rebuildable outputs were moved to recoverable Trash at the user's request. Keep their failure/cleanup records as history; do not recommend their filenames or reuse old Debug paths as current artifacts. Development work did not replace the user's installed app; dated read-only inspection recorded installed 0.1.1 (2), while existing-state GUI startup and its replacement remain unverified.

| Evidence | Actual scope |
| --- | --- |
| Full package suite | **258 functions passed** September 27: 147 Domain, 40 Providers, 71 FileSystem. `.build/package-tests-organization-anime-20260927-r3.log`. Package source was unchanged by the later startup repair. |
| Workflow model probe | Actual models, isolated preferences and synthetic files passed destination, batch, mapping and stale-state cases. `.build/library-workflow-probe-20260927.log`. No GUI acceptance implied. |
| Icon model/resources | Persistence/defaults and fourteen compiled light/dark images passed. `.build/app-icon-preferences-probe-20260927.log`. Actual Dock switching remains unverified. |
| 0.1.1 Release build | Passed, including both architecture slices and signature checks. `.build/app-build-startup-fix-20260927.log`. |
| 0.1.1 direct and Launch Services startup | Empty/synthetic isolated launches displayed a workspace and survived at least four seconds without a new crash report. `.build/startup-smoke-20260927.log`, `.build/finder-launch-smoke-20260927.log`. |
| Starting 0.1.1 installer verification | Complete payload identity, signatures/entitlements, fixed install location, no scripts, native closure requirement and DMG checksum passed. `.build/native-installer-verification-20260927-011.log`, `.build/startup-fix-delivery-verification-20260927.log`. No actual installation/upgrade acceptance. |
| Focused destination GUI attempt | Interrupted after loading synthetic source files; did not reach confirmed metadata, Apply or Undo. `.build/ui-organization-20260927.log`. |
| Live Jikan sample | No successful qualification; actual adapter reported unavailable and one diagnostic request returned HTTP 504. Mocked adapter tests pass. |

Use [implementation status](IMPLEMENTATION_STATUS.md) as the evidence index and [workflow validation](WORKFLOW_VALIDATION.md) for exact earlier commands. The handover's documentation checks are not a new app test run.

## Product contracts to preserve

- Movies, TV episodes, anime and music remain usable through native file/folder import, explicit catalog selection, manual/offline metadata, naming choice and comparison. Treat a provider and a naming profile as separate decisions.
- TMDb and TheTVDB remain video catalogs. Jikan/MyAnimeList is the selected account-free anime catalog. iTunes and MusicBrainz remain music catalogs; iTunes needs no setup and MusicBrainz needs a real user-configured contact URL/email.
- Preserve exact provider identity, source episode numbers, release/recording/track/disc distinctions, nullable facts and user-reviewed mappings. Missing metadata remains unknown. Never silently fall back to another catalog or convert anime numbering to aired/DVD order.
- Default to renaming in place. The user authorized same-volume file moves and reviewed missing movie, show/season and artist/album directories beneath a granted destination. Existing directory moves and cross-volume copy/delete are not included.
- Standard/Plex/Jellyfin/custom filename rules and documented folder/tag requirements remain visible. Recognizing an existing hierarchy or provider annotation does not prove a server will identify the media correctly.
- Preserve exact imported-file inclusion, eligible reviewed video companions, stable row identities and the difference between selection and inclusion. Filtering must not silently change the frozen review's file set.
- Scanning, previews, searching and metadata/template edits do not mutate media. Apply consumes a frozen reviewed plan, revalidates access/identity/collisions and uses exclusive no-overwrite primitives on qualified writable local APFS.
- Keep durable journals, honest partial progress, recovery before further execution and validated inverse Undo. Created directories remain after Undo. Preserve old JSON/digests and journal schemas 1, 2 and 3.
- Balance sandbox grants and scoped access. Never erase real preferences, Keychain, history, grants or app-container data for testing. Mutations use generated disposable fixtures; the real Silo folder remains read-only.
- Server connections, tag editing, uploads, fingerprinting, transcoding, duplicate deletion, watch folders, telemetry and automatic public release remain outside the authorized work.

## Existing source map

Paths below are relative to the repository root. Inspect the actual source before assigning an edit; the table identifies responsibilities, not permission for overlapping writers.

| Area | Source and implemented behavior |
| --- | --- |
| App lifecycle and menus | `ReelFinch/App/ReelFinchApp.swift`, `ReelFinchLibraryCommands.swift`, `ReelFinchMenuBarView.swift`: explicit workspace presentation/reopen, commands, menu-bar item, termination handling. |
| Workspace layout | `ReelFinch/Features/Library/LibraryView.swift`, `WorkflowPanels.swift`, `LibraryTable.swift`, `LibraryInspector.swift`: source sidebar, metadata/naming controls, destination/footer, filters, table and inspector. |
| Workspace coordination | `ReelFinch/Features/Library/LibraryModel.swift`: scanning, matching, generations, sheet state, frozen review, execution, history and recovery coordination. |
| Import and access | `ReelFinch/Services/MediaImport.swift`, `FolderAccessStore.swift`: one-folder/same-parent file import and sandbox grants. |
| Metadata and batch | `ManualMetadataSheet.swift`, `BatchMetadataSheet.swift` under Library; `ReelFinch/Services/BatchMetadataModel.swift`; domain `ManualMetadata.swift`, `BatchMetadataEdit.swift`: offline editing and shared Keep/Set/Clear edits with per-file facts retained. |
| Candidate/anime selection | Library `CandidateSheet.swift`, `AnimeMappingSheet.swift`; services `AnimeMappingModel.swift`; domain `AnimeEpisodeMapping.swift`: exact entry lookup and explicit reviewed target numbering. |
| Catalog adapters | `Packages/ReelFinchKit/Sources/ReelFinchProviders/`: TMDb, TVDB, Jikan, iTunes, MusicBrainz, pacing, cancellation and HTTP error handling. |
| Naming and organization | `Packages/ReelFinchKit/Sources/ReelFinchDomain/`: `FilenameParser.swift`, `NamingEngine.swift`, `NamingPreset.swift`, `RenamePlanner.swift`, `LibraryOrganization.swift`, `ReadOnlyNamePreview.swift`. |
| Destination and review | Library `DestinationSheet.swift`, `RenameReviewSheet.swift`, `FilenameChangeView.swift`, `NamePreviewSheet.swift`; services `DestinationModel.swift`, `NamePreviewModel.swift`: existing/organized destinations, full paths/new folders and display-only previews. |
| Safe filesystem | `Packages/ReelFinchKit/Sources/ReelFinchFileSystem/`: `Scanner.swift`, `DestinationDiscovery.swift`, `PlannedDirectories.swift`, `Preflight.swift`, `Executor.swift`, `Journal.swift`, `Recovery.swift`, `RenameCoordinator.swift`. |
| History presentation | `ReelFinch/Features/History/HistoryDetailView.swift`, services `LibraryPresentation.swift`, filesystem `HistoryProjection.swift`. |
| Settings and appearance | `ReelFinch/Features/Settings/SettingsView.swift`, `IconSettingsView.swift`; services `SettingsModel.swift`, `AppIconPreferences.swift`, `CredentialStore.swift`. |
| Packaging and assets | `scripts/package_local.sh`, `package_installer.sh`, `verify_installer.py`; `assets/installer/`; `ReelFinch/Resources/ReelFinchIcon.icon/`; [brand reference](BRAND.md). |
| Tests | `Packages/ReelFinchKit/Tests/` has Domain/Providers/FileSystem Swift Testing targets; `ReelFinchUITests/` contains separate native UI scenarios. No third-party runtime dependencies. |

## Original prioritized implementation packets

These were the starting proposals. Source-backed Settings/action/catalog/destination/history work and current-candidate checks were completed September 30; current ownership and unresolved runtime gates are in the board. Inspect current source/results before assigning further work.

Complete useful packets incrementally, with file ownership and acceptance evidence recorded in [parallel work](PARALLEL_WORK.md). Do not turn every proposal into a simultaneous refactor. Stabilize shared contracts before dispatching dependent work.

### P0 — Startup stability and trustworthy candidate evidence

Preserve `LibraryView`'s stable `GeometryReader` detail boundary, the fixed 190-point comparison host, table height allocation, explicit app launch/reopen behavior and safe Observation initialization. Read the recorded installed-app exception before changing these areas. Do not assume deleting the inspector, hiding controls or resetting preferences resolves the underlying defect.

Record the exact source/artifact candidate and distinguish build, isolated startup, installed launch, workflow and release acceptance. Keep a reproducible bounded startup check available for any later authorized runtime work. A regression should block packaging a replacement as the recommended app.

Acceptance: relevant source changes build in Debug and Release; retained model/package checks pass where affected; no broader startup claim appears without actual evidence. Existing-state/installed-launch acceptance remains explicitly open until exercised within authorization.

### P1 — Direct Settings routing and accurate copy

`WorkflowPanels.swift` uses plain `SettingsLink` for **Provider Setup…** and **Templates…**; `CandidateSheet.swift` does the same for **Provider Settings…**. `SettingsView.swift` has no selected-tab route. Implement a small typed Settings destination so each action opens the tab it names. Agree the shared contract with the coordinator before touching app/model integration.

Correct General Settings' obsolete claim that files always stay in their current folders. Describe in-place default and optional reviewed destinations consistently with the actual app. Preserve the distinction between files moving and directories being created.

Acceptance: Providers/Naming routes resolve deterministically at the model/command level; generic Settings still behaves naturally; copy matches destination capability; localization extraction remains synchronized. Native presentation acceptance stays separately marked if unrun.

### P1 — Clear actions, provider readiness and batch workflow

Unify the user vocabulary across **Search/Match**, **Rename…/Review Changes…**, main menus, status messages and destination guidance. The first rename action should obviously open review; the final button should describe actual renaming/moving. Preserve the frozen review boundary.

Make missing provider setup visible before a search, with a direct setup action and an accessible manual path. Keep separate video/music choices, make iTunes/Jikan's no-setup state clear, and explain what a selection or included batch will search. Align empty-target/skipped-row action gates across workspace and menus.

Make batch editing easy to discover from multi-selection and explain why mixed media kinds cannot share one edit. Retain Keep/Set/Clear, per-file episode/track facts, issue review and cancellation. Current batch editing does not number files automatically.

Acceptance: shared enablement derives from the same intent; no hidden included-file changes, catalog switch or metadata confirmation; focused model checks cover meaningful changed state transitions.

### P2 — Provider and anime polish

Improve loading, empty, unavailable, cancellation and retry guidance using actual adapter states. Keep credential replacement/cache invalidation and stale-result protection intact. Exact recording/release/track and anime entry/episode identity should be readable in candidate details and review.

Anime mapping currently works per file and explicitly requires review; reopening starts from catalog evidence. Make this behavior understandable. Any proposed bulk mapping convenience needs per-file source/target review and preservation of original MyAnimeList IDs/numbers; do not introduce implicit season offsets or claim aired-order conversion.

Acceptance: fixture coverage for altered provider behavior, clear distinction between mocked correctness and live availability, bounded public sample probes only when relevant. A Jikan outage is not permission to switch catalogs. Refer to [providers](PROVIDERS.md), [provider verification](PROVIDER_VERIFICATION.md) and [organization](ORGANIZATION.md).

### P2 — Destinations, conflicts and final review

Polish the transition from selecting a root to recognizing Movies/Films, TV/Series/TV Shows or Music and existing movie/show/season/artist/album context. Explain ambiguity, wrong years, conflicting provider annotations, unsupported volumes and missing metadata with an actionable next step.

Keep complete current/new filenames and source/target paths visible in both workspace and frozen review. New folders must be listed before Apply. Existing eligible destinations must be reused without silently creating a second hierarchy. Never expand authorization above the granted root.

Acceptance: meaningful domain/filesystem regressions for changed routing, ambiguity and collision behavior; no safety primitive replaced by a check-then-move; missing-folder previews remain read-only. Consult [media-server naming](MEDIA_SERVER_NAMING.md) and [rename engine](RENAME_ENGINE.md).

### P2 — History, interruption and recovery presentation

Clarify completed, stopped, partially completed, recovery-required and Undo-blocked outcomes. Explain that Undo is validated and leaves created directories in place. Folder reauthorization should identify the needed grant without exposing unrelated paths or silently discarding history.

Keep presentation work separate from recovery authority. Any change to journal decoding, operation identity or recovery planning requires a dedicated safety review and corresponding compatibility/interruption tests.

Acceptance: users can understand the next valid action from model state; source-only restoration and directory reconciliation cannot be mistaken for a general rollback; legacy plans and canonical digests remain unchanged.

### P3 — Native accessibility, layout and performance

Review labels, focus order, shortcuts, disabled-action explanations, contrast, text selection, long names, light/dark appearances and narrow windows. Keep native controls and the accepted navy/ivory swift artwork. Dock variants are running-app choices; Finder uses the installed bundle icon.

Use measured/source-backed performance work: stable identities, bounded workers, cancellation, cached presentation where justified and no expensive filesystem/provider work in view bodies. Existing 10,000-file worker measurements do not establish smooth scrolling or frame latency.

Acceptance: source and meaningful model checks first; Instruments, keyboard/VoiceOver and visual acceptance only when available and authorized. The latest Complete all instruction resumed selected isolated app-only scenarios under current scope; it does not authorize Finder automation or unrelated desktop interaction.

### P3 — Exact final packaging and instructions

After integration, build the existing Release target, verify bundle identity/version, universal slices, minimum OS, entitlements, assets and signature, then package the exact verified bundle. Keep installer artwork and script-free payload. Use unique versioned outputs and preserve current known-good artifacts until replacements are verified.

Acceptance: DMG checksum/read-only payload comparison and PKG full expansion verification pass for the final candidate; instructions recommend one installation path and explain Replace. Keep local ad-hoc status visible. Do not label public distribution ready while signing/notarization or runtime gates remain open.

## Verification and release gates

Run permitted checks separately, after changes that justify them:

```sh
swift test --package-path Packages/ReelFinchKit
./scripts/build.sh
./scripts/build.sh -configuration Release
```

Only the coordinator schedules builds sharing derived data. Run `scripts/sync_localization.py` according to its current interface when changed UI text requires it. Use `scripts/package_installer.sh`, `scripts/package_local.sh` and `scripts/verify_installer.py` with new output names for a completed candidate; see [INSTALLING.md](INSTALLING.md). Documentation-only work needs link/content/skill validation, not app builds.

**Do not run `scripts/test.sh`: it launches the broader XCUITest suite.** The latest Complete all instruction resumes the specifically selected isolated app-only cases, two audits and 500-file measurement under current scope and a serialized desktop lock. The earlier pause is historical; each new system interruption and required clearance is recorded in current native results. Use current read-only preflight, separate UUID preferences/journals and disposable synthetic fixtures; retain failures and rebind affected checks after edits. Finder automation, real-user-state installation and unrelated desktop interaction remain excluded. Stop on unrelated authorization/password dialogs and never approve them.

| Gate | What remains to establish |
| --- | --- |
| Current installed startup | Replacement installed successfully and opens with existing app state; current evidence uses isolated sessions. |
| Full native workflow | Final-source movie/TV/music metadata, naming, destination/folder creation, frozen Apply, recovery and Undo; r13/r15/r18 scoped passes qualify only their bound revisions. |
| Import and persistence | Exact chosen-file inclusion, selected app-only Settings persistence/relaunch and sandbox reauthorization. Finder import remains outside automated authorization. |
| Accessibility/layout | Current keyboard/VoiceOver, long names, contrast, Dock switching, two audits and 500-file measurement; r13 minimum-window layout passed at its recorded revision. |
| Live catalog behavior | Successful Jikan sample, authenticated TMDb/TheTVDB and final contact-configured MusicBrainz; respect real credentials/contact setup and no private-media uploads. |
| Platform support | Actual runtime on minimum supported macOS and Intel; linked architecture slices alone are insufficient. |
| Installation/update | Complete 0.1.7 payload/signature/native read-only Installer verification passed; actual appearance, install/upgrade and existing-state behavior remain open. Historical checks do not qualify changed artifacts. |
| Public release | Appropriate developer signing/notarization, provider licensing/attribution and release decisions. No upload/publication is implicitly authorized. |

Record each gate as passed, failed, unrun or blocked with exact evidence and candidate identity. Do all independently authorized implementation and local validation before surfacing an external blocker. “Production quality” is the goal; the final account must state which gates remain open.

## Proposed later features, not implicit commitments

Saved naming styles/presets, exporting preview/review data and reading embedded tags are possible later product discussions; they are not part of the confirmed feature implementation merely because this handover mentions them. Tag reading would also need an explicit metadata/provenance and privacy contract; it must not imply tag editing. Consult [feature ideas](FEATURE_IDEAS.md), keep proposed work separate from assigned polish packets, and avoid copying third-party code without checking its license.

## Completion handback

Deliver the updated runnable local app and verified installer, concise user instructions, current validation records and a short list of material limitations. Identify the exact version/artifacts, actual checks and any remaining user-run or externally dependent gates. Preserve source and evidence, keep real media untouched, and make the coordinator/worker ownership state clear for the next session.
