# ReelFinch local build results

> Current extension: music providers/audio naming, drag-and-drop files, Plex/Jellyfin presets, and side-by-side comparisons are implemented. See [EXTENSION_VALIDATION.md](EXTENSION_VALIDATION.md) for 124 package tests, the live iTunes probe, and the user-requested stop before remaining GUI verification. The eight passing movie/TV UI scenarios below describe the original delivery.

Build session: 26 September 2026. This is a local development delivery; no publication, remote push, notarisation, paid account, or real-media mutation was performed.

## Application and reproduction

Application: `.build/Xcode/Build/Products/Debug/ReelFinch.app` in this repository.

```sh
./scripts/build.sh
./scripts/run.sh
swift test --package-path Packages/ReelFinchKit
./scripts/test.sh
```

The checked-in `ReelFinch.xcodeproj` contains the `ReelFinch` app and `ReelFinchUITests` targets and shared scheme. Three local package libraries implement Domain, Providers, and FileSystem. Build/run scripts use the selected developer directory; they do not switch Xcode, install tools, or download runtime dependencies.

## Actual environment

| Item | Observed value |
| --- | --- |
| Machine | Mac16,8, arm64, 24 GiB RAM |
| macOS | 27.0, build 26A428 |
| Xcode | 27.0, build 27A5252f |
| Selected developer directory | `/Applications/Xcode-beta 2.app/Contents/Developer` |
| Swift | Apple Swift 6.4, swiftlang-6.4.0.33.1 |
| SDK | macOS 27.0 |
| App/package deployment target | macOS 15.7 |
| Language/isolation | Swift 6; complete concurrency checking; explicit MainActor UI state |
| Signing | Local ad-hoc; no valid signing identities installed |

The signed debug bundle retains App Sandbox, user-selected read/write, app-scoped bookmark and outgoing-network entitlements, plus debug `get-task-allow`. Xcode explicitly disables hardened runtime with ad-hoc signing despite its enabled project setting; this is not a distribution-hardening claim. The final AppIcon is compiled into `AppIcon.icns`/`Assets.car`; bundle identifier is `local.reelfinch.app`, version 0.1.0 (1).

## Commands and results

- `xcodebuild -version`, `xcode-select -p`, `swift --version`, `sw_vers`, `xcrun --sdk macosx --show-sdk-version`: environment above.
- `xcodebuild -project ReelFinch.xcodeproj -list`: app and UI-test targets and local package resolved.
- `xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -destination 'platform=macOS' -derivedDataPath .build/Xcode build`: **PASS**. Log: `.build/app-build.log`.
- `swift test --package-path Packages/ReelFinchKit`: **PASS**, final run **90 test functions**: 39 Domain, 18 Providers, 33 FileSystem. Parameterized cases are additional executions. Log: `.build/package-tests-final.log`.
- Actual APFS integration passed on the default local case-insensitive volume and disposable case-sensitive APFS image. Each qualification run exercised 55 crash/recovery matrix cases plus a before-header-flush process exit. Subsequent Finder-hidden and durable History-projection regressions passed on default APFS. Logs: `.build/filesystem-tests-default.log`, `.build/filesystem-tests-case-sensitive.log`, `.build/package-tests-final.log`.
- App-host UI scenarios: **8/8 scenarios passed across the final run and focused recovery rerun**. The seven other scenarios passed in `.build/UITests-Final.xcresult`; its recovery case failed an incorrect composed accessibility-label selector. After fixing the test selector to inspect the visible History detail, recovery passed in `.build/UITests-Recovery.xcresult`. No production-code change was needed for this last rerun. Logs: `.build/ui-tests-final.log`, `.build/ui-tests-recovery.log`.
- Final `./scripts/build.sh` also **PASS**; log `.build/app-build-final.log`. The built app was opened normally with `open .build/Xcode/Build/Products/Debug/ReelFinch.app` after UI testing.
- `codesign --verify --strict .build/Xcode/Build/Products/Debug/ReelFinch.app`: **PASS**. `plutil -lint` passed for the project, Info.plist, and entitlements.

The UI commands used the same project/scheme/destination/derived-data options as the build above, with `test -resultBundlePath .build/UITests-Final.xcresult`. The final focused command added `-only-testing:ReelFinchUITests/AdditionalUITests/testInterruptedSyntheticRenameRecoversAfterRelaunch` and used `.build/UITests-Recovery.xcresult`.

| Native app scenario | Result |
| --- | --- |
| Empty launch and native folder-panel cancellation | PASS |
| Native folder grant, read-only scan and bookmark relaunch | PASS |
| Manual movie → exact movie/subtitle preview → rename → History → Undo, bytes preserved | PASS |
| Missing credentials → manual episode preview → Settings invalidates old review → revised exact preview | PASS |
| Isolated Keychain save, relaunch, remove and second relaunch | PASS |
| Light appearance, folder/inspector keyboard commands and labelled controls | PASS; screenshot visually inspected |
| Dark appearance, native resize toward minimum 900×600 and reachable primary controls | PASS |
| Abrupt app exit after a real synthetic rename but before outcome, relaunch, reviewed recovery and completion | PASS |

The UI fixtures reside in unique test folders; test credentials are synthetic and stored in unique test-only Keychain services. Initial failures included the missing launch window (fixed with explicit macOS 15+ scene launch behavior), truncated filename accessibility values (fixed with complete labels), and native Touch Bar/Outline test-query assumptions (corrected from recorded UI hierarchies). Those failing result bundles remain under `.build` for diagnosis and are not counted as passing runs. Source build warnings are limited to unused App Intents metadata extraction; Xcode's UI runner also emits beta-host display/debugger/QoS diagnostics.

The filesystem suite uses `renameatx_np(..., RENAME_EXCL)` on generated files, verifies bytes and identities, and covers existing/concurrent destinations, swaps/cycles, case/Unicode spelling, stale sources, root/parent replacement, multiple writers, cancellation, journal framing/corruption, lost outcomes, inverse Undo, and physical-root recovery gating. Final History-projection assertions prove a pending intent does not imply completion, even if the syscall actually happened.

The case-sensitive image was created using `hdiutil create -size 256m -fs 'Case-sensitive APFS' -volname ReelFinchCaseSensitive .build/ReelFinchCaseSensitive.dmg`, attached with `hdiutil attach -nobrowse`, and tested with `REELFINCH_TEST_ROOT=/Volumes/ReelFinchCaseSensitive REELFINCH_SKIP_SCAN_MEASUREMENT=1`. It was detached after qualification. An initial 128 MB creation attempt failed with `Invalid argument`; no existing disk was reformatted or remounted. Newer macOS prints hdiutil deprecation guidance, but the successful commands above completed.

## Implemented behavior

- Native workspace, file table, inclusion/selection, inspector, menus, Settings, custom basename templates, candidate search, manual corrections, and provider provenance.
- Both TMDb and TheTVDB adapters, bounded HTTPS transport/cache, cancellation, token invalidation, typed errors and fixture validation. Only aired episode order is offered. Matching is explicit, and there is no hidden cross-provider fallback.
- Sandboxed folder selection and root-identity-bound bookmarks, read-only incremental scanning, safe subtitle association, frozen exact previews, exclusive staged renames, durable framed journal, recovery and validated Undo.
- History distinguishes intended names, last durably recorded names, and each entry's verified outcome; recovery observes current file identities before proposing further changes.
- Keychain-only provider credentials; provider attribution and approved TMDb logo; no uploads of media, subtitles, local paths or bookmarks.

See [domain validation](DOMAIN_VALIDATION.md), [filesystem qualification](FILESYSTEM_VALIDATION.md), [provider verification](PROVIDER_VERIFICATION.md), [app-state details](APP_STATE_VALIDATION.md), and [UI scenarios](UI_VALIDATION.md).

## Measurements and limitations

Final default-APFS test run measured a 10,000-file scan and a 10,000-entry mixed video/sidecar preview. Domain parsing of 5,000 video names took 0.417 seconds; planning 10,000 entries including integrity digest took 0.562 seconds. The final scan took 1.407 seconds, with cancellation observed after 0.203 ms and whole test-process peak RSS about 118 MiB; earlier scan runs were about 1.1 seconds. These are synthetic worker/test-process measurements, not Instruments evidence of UI frame latency or main-thread stalls.

Not verified: live authenticated provider calls, macOS 15.7 execution, Intel execution, comprehensive VoiceOver/Full Keyboard Access audit, increased contrast/reduced-motion/RTL combinations, production signing/notarisation, or power-loss/storage-failure durability. Package fixture success does not imply any of these passed. APFS process-crash behavior is tested; other filesystems remain preview-only.

Current limits: provider cache is bounded and in-memory, with no persistent stale-result browser; candidate results use bounded initial search pages; precise TVDB episode retrieval does paginate. Uncommitted manual review state is session-local; applied selections remain in journals. Candidate year/kind/episode refinements use manual metadata rather than separate candidate-sheet controls. There is no automatic completed-history deletion or diagnostic export interface. These do not weaken exclusive rename, recovery, or offline manual naming.
