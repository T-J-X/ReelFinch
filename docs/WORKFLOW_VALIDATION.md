# Workflow validation — 27 September 2026

This records the completed implementation pass and its verification limits on macOS 27.2 (`26B5091g`), Xcode 27.0 (`27A5252f`) and Swift 6.4, arm64. The deployment target remains 15.7. Earlier OS results are historical. [Implementation status](IMPLEMENTATION_STATUS.md) is the current delivery index.

## Passed checks

`swift test --package-path Packages/ReelFinchKit` passed **258 test functions** in one command: **147 Domain, 40 Providers, 71 FileSystem**. Evidence: `.build/package-tests-organization-anime-20260927-r3.log`. The existing crash-child helper keeps its intentional top-level skip and is invoked by its parent test. New directory interruption tests use injected durable boundaries; they are not a claim of cross-root power-loss or remount qualification.

The domain cases cover movie/TV/music hierarchy paths, selected category/show/season/artist/album roots, matching provider annotations, ambiguity, wrong years, missing metadata, package-like directory rejection, planned prefix completeness/collisions, old JSON/digests and explicit anime mapping. Parser cases prevent catalog-ID wrappers from becoming years, retain season-zero specials and refuse invented absolute-to-season conversion. Batch/manual clones retain anime evidence and invalidate changed mappings. Jikan fixtures cover scoped entry/episode identity, unknown titles/flags, missing episodes, changed detail identity, pacing and Retry-After; they make no live-service availability claim.

Filesystem cases cover targeted read-only destination resolution, exclusive directory creation, occupants and symlink/race rejection, qualified roots, same-volume moves, durable directory identity binding before media staging, Continue/Restore boundaries, partial ancestry, validated Undo and schema-1/2/3 recovery. Unknown creation outcomes cannot be adopted by name. Source-only Restore is restricted to operations without media intent. Created directories remain after Undo. All mutation fixtures are generated disposable files.

Additional actual-code probes passed:

- `zsh .build/run-library-workflow-probe.sh`: compiles a retained copy of the current LibraryModel plus a test-only extension, with actual domain/filesystem/provider and UI model sources. It checks targeted existing `Season 1` and album reuse, planned missing folders without creating them, frozen review paths, modal gates, batch revisions, anime review/reset/stale/cancel/provenance and explicit search-kind filtering. Evidence: `.build/library-workflow-probe-20260927.log`; source/script retained under `.build`. It does not start the app, load Keychain credentials, request a catalog or execute media operations.
- `zsh .build/run-app-icon-preferences-probe.sh`: uses an isolated UUID preference suite and the built bundle to verify defaults, style/menu persistence, invalid-style fallback, native-default/missing-resource resolution, fourteen distinct light/dark renderings and appearance-cache restoration. Evidence: `.build/app-icon-preferences-probe-20260927.log`. No NSApplication instance or Dock mutation is involved.

`./scripts/build.sh` passed for the final source and synchronized catalog (`.build/app-build-delivery-20260927.log`). `python3 .build/verify-workflow-artifact-20260927.py` passed strict signature, signed sandbox/access/network entitlements, bundle identity, 15.7 minimum, native appearance stacks, seven Dock palettes, template marks, unchanged detailed foreground, project/plist syntax and all 558 extracted localization keys in 655 retained entries. Evidence and a source/artifact hash manifest are retained under `.build`.

## Bounded GUI attempt

The user explicitly requested testing the new source/provider/profile/destination workflow. Only this focused scenario was launched, using a fresh `--ui-test-session` UUID and synthetic movie, TV, music, subtitle and sentinel files:

```sh
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch \
  -destination 'platform=macOS' -derivedDataPath .build/Xcode \
  -resultBundlePath .build/UITests-Organization-20260927.xcresult \
  -only-testing:ReelFinchUITests/DestinationHierarchyUITests/testThreeMediaKindsCreateReviewedHierarchyAndUndo \
  -parallel-testing-enabled NO -test-timeouts-enabled YES \
  -maximum-test-execution-time-allowance 360 test
```

**Interrupted, not passed.** The test launched the app and loaded its disposable source folder. It could not find the requested catalog menu item after clicking the video picker, then stalled while collecting its accessibility snapshot. Read-only process sampling showed ReelFinch idle in its ordinary event loop. `lsappinfo` reported the system `UserNotificationCenter` as frontmost. No system dialog was approved, dismissed or typed into. The test was stopped with SIGINT (exit 75); its app and runner exited. Evidence: `.build/ui-organization-20260927.log`, partial `.build/UITests-Organization-20260927.xcresult`, `.build/ui-workspace-menu-sample-20260927.txt`.

An app-window-only screenshot, captured with already-granted Screen Recording permission, is retained as `.build/workspace-before-layout-fix-20260927.png`. It exposed a native table minimum-size problem pushing the metadata header and destination/Rename footer outside the window. The table now yields height to those controls while preserving the stable 190-point comparison panel. That source fix compiled in the final build; no subsequent desktop run is claimed.

The test did not reach metadata confirmation, destination creation, Apply or Undo. Those paths have package/model evidence, not current GUI acceptance. The remaining historical UI backlog, Finder automation, real-library mutation, full accessibility/keyboard coverage, final Dock/Finder icon switching and older-OS runtime checks remain unrun.

## Public Jikan sample

`zsh .build/run-jikan-live-probe.sh` was prepared to permit at most three GETs for the public **Cowboy Bebop** search, MyAnimeList entry `1` and episode `1`, with retries disabled. The first attempt could not compile against stale package products and sent nothing. After the package rebuild, the actual adapter stopped after one request with catalog-unavailable handling (`.build/jikan-live-probe-20260927-final.log`). One diagnostic GET of the same public search returned **HTTP 504**. No further live retry was run. No private filename, path, media byte or account credential was sent.

The adapter is implemented and fixture-tested; this attempt does not qualify current live service behavior. It reports failure without switching providers or fabricating metadata. Official endpoint/order/rate research and attribution limits are recorded in [PROVIDERS.md](PROVIDERS.md) and [ORGANIZATION.md](ORGANIZATION.md).

## Local package

`./scripts/package_local.sh .build/Xcode/Build/Products/Debug/ReelFinch.app .build/Installers/ReelFinch-Local-20260927.dmg` passed. `hdiutil verify` reported a valid checksum. A read-only, non-browsing mount verified the packaged signature and byte identity of the final executable, debug library, Info.plist, Assets.car and bundled icon, plus the Applications shortcut and instructions. The image was detached afterward. macOS 27 printed deprecation notices for the still-working hdiutil attach/detach verification commands; no system setting was changed.

Evidence: `.build/local-package-20260927.log`, `.build/local-package-verification-20260927.log`. Image SHA-256: `fe52df82cc6cf8844026c4dda6d70c812a565e3f59b5b4f71020ed0d6d3e7173`. This is an ad-hoc-signed local development package. It was not installed, uploaded, notarized or published. [Installation instructions](INSTALLING.md) explain how replacing the complete bundle updates its icon while keeping app data.
