# Historical 0.1.4 acceptance completion — 30 September 2026

Current verified delivery is **ReelFinch 0.1.7 (8)**; use [current status](IMPLEMENTATION_STATUS.md) and [final native results](FINAL_NATIVE_ACCEPTANCE_RESULTS.md). The candidate-specific evidence below is historical.

Historical local candidate is **ReelFinch 0.1.4 (5)**; the current delivery is [0.1.5 responsiveness results](RESPONSIVENESS_RESULTS.md). That checkpoint used the [verified DMG](../.build/Installers/ReelFinch-0.1.4-Local.dmg) or [alternative PKG](../.build/Installers/ReelFinch-0.1.4-Local.pkg). Both contain that [preserved Release app](../.build/responsiveness-20260930/baseline-0.1.4.app). This phase completes available source, headless, live-adapter, build and packaging work. Remaining external and desktop gates are explicit; production acceptance has not passed.

## Usability fixes

- Selecting one primary file now opens an individual editing queue containing that file and other eligible included files. Save & Previous/Next saves only the displayed file. Hidden included files can remain in the queue; editing an excluded file does not include it for renaming. Stale single selections fail closed, and navigation reloads freshly saved metadata.
- Bulk Include/Exclude validates primary IDs once and performs one set update, preview invalidation and row rebuild. Context-menu and Library-menu actions share the same implementation. Sidecars and stale IDs remain excluded; selection is unchanged. Repeating an unchanged action does not invalidate the generation.
- Three existing test files were corrected for current provider readiness, template menus, recovery wording and identifiers. Eight isolated scenarios were added for keyboard queue navigation, per-file music batch editing, combined filters, custom-template confirmation, destination search, two accessibility audit flows and a 500-file clock/CPU/memory measurement. Teardown registers before launch assertions; batch selection waits for regeneration.

The native paired bird, split-column GeometryReader allocation, stable 190-point comparison host, initial open/reopen callback, explicit providers, offline naming, frozen plans, grants, journals, filesystem engine and legacy encodings remain intact. All provider and filesystem source hashes match the preserved 0.1.3 source manifest.

## Observed checks

| Gate | Actual result |
| --- | --- |
| Full package suite | **PASS**, 277 functions: 166 Domain, 40 Providers, 71 FileSystem. Legacy JSON/digests, recovery and synthetic APFS tests passed; [log](../.build/acceptance-completion-20260930/package-tests-r1.log). |
| Actual UI models | **PASS**, [model r2](../.build/acceptance-completion-20260930/model-probe-r2.log), compiled against current actual app models. Queue freshness/inclusion, batch/anime/destination/issue contracts and 10,000-primary bulk Include/Exclude passed. One headless synchronous inclusion action measured about 4.5 ms; it is not native rendering/frame/stall qualification. |
| Real stored-state read-only decode | **PASS within decode scope**, [probe](../.build/acceptance-completion-20260930/state-compatibility-r1.log): nine noncontact preference keys initialized in a volatile UUID domain, one stored grant decoded, two synthetic legacy grant cases passed. Before/after state hash matched. Zero stored journals existed, so this does not prove existing journal migration; package fixtures cover old schemas. No bookmarks resolved, media I/O, Keychain calls or persistent writes. |
| iTunes live adapter | **PASS**, GB public-example search HTTP200 with 50 candidates and exact track lookup HTTP200. Release/track/storefront and nullable artist/album/track/disc facts matched raw lookup. Metadata remained unconfirmed. [Public run](../.build/acceptance-completion-20260930/live-public-r2.log), [configured run](../.build/acceptance-completion-20260930/live-configured-r1.log). This does not qualify sandbox GUI search or every storefront/locale. |
| Jikan live adapter | **FAIL / OPEN**, explicit anime search returned HTTP504 in both bounded one-attempt probes. No successful resolution, inferred shutdown, replacement or fallback. Offline manual anime naming remains available. |
| TMDb / TheTVDB / MusicBrainz live adapters | **BLOCKED**, configured helper could not obtain a usable TMDb token/TheTVDB API key, and no valid real configured MusicBrainz contact was available. No values logged, contact invented, credentials changed or access dialog permitted. Helper access does not determine sandbox-app access. No live TV pagination qualification. |
| Debug / Release builds and localization | **PASS**. Final Release build r2 restores the exact four production entitlements. Localization has 793 extracted / 934 retained English keys. Debug test build r2 passes; Release test build r1 also compiled. |
| Independent source review | **PASS within assigned scope**, editor queue, bulk inclusion, live helper, read-only state helper and final test repairs accepted. Runtime qualification remains separate. |
| Native GUI / keyboard / accessibility audits / performance | **BLOCKED / UNRUN**, first empty-window test reached the native Cancel button, then an unrelated UserNotificationCenter dialog interfered. Guard invoked, dialog left untouched, owned test invocation stopped. Xcode reports one canceled failed test and zero passes; remaining 19 app-only scenarios unrun. [Log](../.build/acceptance-completion-20260930/debug-empty-r1.log), [summary](../.build/acceptance-completion-20260930/debug-empty-r1-summary.json), [blocker](../.build/acceptance-completion-20260930/desktop-blocker.json). No audit, GUI performance, manual VoiceOver, Instruments or Finder pass claimed. |
| Current 0.1.4 bounded startup / Rosetta app runtime | **UNRUN due desktop blocker**. Preserved startup safeguards/source and historical 0.1.3 startup evidence are not current runtime results. An x86_64 uname command succeeded under Rosetta; this qualifies neither ReelFinch nor physical Intel. |
| Current bundle / installers | **PASS**, universal arm64/x86_64, declared macOS15.7 minimum, strict per-slice ad-hoc/runtime signature, exactly four entitlements, accepted assets and full inventory. PKG payload/update requirements/resources/no-script policy and unsigned status; DMG checksum and complete mounted payload/permissions; read-only Installer queries and no-overwrite refusal passed. No installation or app launch; image detached. |
| Installed upgrade / older macOS / physical Intel / server ingestion | **OPEN / UNRUN**. Installed /Applications app remains 0.1.1 (2). Read-only decode is not a replacement or bookmark-relocation test. No supported older-OS/Intel/server environment was exercised. |
| Public distribution | **OPEN / BLOCKED**, zero valid local signing identities found. Ad-hoc app and unsigned/unnotarized PKG remain local artifacts. No install, developer signing, notarization, upload, publish or push. |

## Exact candidate

```text
Version                     0.1.4 (5)
Release executable SHA-256  17f5a7daa72a940ab3bffcd1126a63d4fc307d9fd2c8175491d146386b15e754
Source manifest SHA-256     2f91c3b528e8ecb7bf0308cfdabf80389937dac51514dcb3cd5e6da3549a373f
DMG SHA-256                 fd5bc9bd2f7801ac175d8697da869095e682d00dee20677f00daf3bc7ddba34d
PKG SHA-256                 c30b9ffc0f88a1db90e75b82f02675d3a64cd013d0f7088e517d264cd1481a82
```

[Candidate](../.build/acceptance-completion-20260930/candidate.json) binds 160 source/build/resource paths and complete bundle inventory. [Final binding](../.build/acceptance-completion-20260930/final-binding.json) records current source/app/installers, document/evidence hashes and honest blocked gates. [Delivery verification](../.build/acceptance-completion-20260930/delivery-verification.log) and [PKG manifest](../.build/acceptance-completion-20260930/pkg-manifest.json) bind complete payloads. The 0.1.3 app and both original installer hashes are preserved; existing installed state remains unchanged.

## Retained attempts and test artifacts

The first live-helper compile failed on DarwinBoolean → Bool before any network request; corrected r2 passed compilation. Candidate verification r1 correctly rejected extra sandbox exceptions that Xcode injected for Release UI testing. The complete test-enabled Release app is preserved separately at `.build/acceptance-completion-20260930/testable-release-0.1.4.app`. A normal Release build restored the four-entitlement delivery app; final r2 verification passed. Test-enabled bundles differ from production signing and do not replace delivery evidence. The unrelated-dialog interruption and Xcode cancellation diagnostics remain retained.

## Reproduction and remaining prerequisites

Run package checks and Release builds separately, under coordinator locks:

```sh
swift test --package-path Packages/ReelFinchKit
./scripts/build.sh -configuration Release
zsh .build/acceptance-completion-20260930/run-native-probe.sh
zsh .build/acceptance-completion-20260930/run-state-compatibility-probe.sh --read-only-real-state
zsh .build/acceptance-completion-20260930/run-live-catalog-probe.sh --public-only
```

The model/state/live runners require current coordinator-built Debug package products and create fresh run directories. Private live probes support `--configured`, suppress Keychain interaction for that process and log typed codes only. Configure tokens/contact in the app, not chat. Live outages need independent service availability; do not invent replacement identities.

The reviewed GUI selection contains the three original ReelFinchUITests, five AdditionalUITests, three app-only MusicAndImportUITests, the DestinationHierarchyUITests method and eight AcceptanceCompletionUITests methods. Exclude `testFinderFileDropIncludesOnlyDroppedAudio`. Use explicit `xcodebuild` selection, serialized execution and a new result bundle after the user clears the unrelated dialog. Release execution also excludes the DEBUG-only interruption/recovery test. Never run `scripts/test.sh`; never approve unrelated dialogs. Running `build-for-testing` can inject testing sandbox exceptions into its app products: use a separate test artifact, then rebuild and verify production Release before packaging.

To close all remaining gates requires a clear authorized desktop, configured catalog credentials/contact, the actual installation/state check, supported older-OS/Intel environments and separately authorized public-release identities/actions. These dependencies did not stop independent authorized work. [Installation](INSTALLING.md) and [quick start](QUICK_START.md) describe the local app.
