# ReelFinch polish handover: validation and evidence

Prepared on 27 September 2026 for the next cleanup and product-polish chat. This document is a validation handover, not a new test result. The handover author inspected source, scripts, Git state, the current toolchain, existing logs and the existence of named result bundles. No build, package test, GUI test, app launch, media mutation or live-provider request was performed while writing it.

Read this with [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md), [EXTENSION_VALIDATION.md](EXTENSION_VALIDATION.md), [TEST_PLAN.md](TEST_PLAN.md), [MEDIA_SERVER_NAMING.md](MEDIA_SERVER_NAMING.md), and [POLISH_HANDOFF.md](POLISH_HANDOFF.md). Historical architecture documents describe requirements; their earlier “no application code yet” language is not the current implementation state.

## The current testing boundary

The user's latest testing instruction was **“Finish without remaining UI tests”** after unrelated system password dialogs repeatedly interrupted automation. That instruction persists into the next chat. General permission to clean up or polish the app is not an instruction to resume those paused GUI tests.

Continue authorized implementation, source review, package tests, actual app builds and noninteractive bundle checks. Do not start XCUITest, scripted Finder drags, desktop automation, screenshot-driven UI exercises or the combined test script unless the user explicitly resumes UI testing. If later UI verification is wanted, explain that resumption needs confirmation because the user explicitly stopped it; continue useful work that does not depend on it. Do not make the whole polish effort wait for UI testing permission.

In particular, **do not run `./scripts/test.sh` under the current instruction**. It first runs package tests and then unconditionally invokes `xcodebuild ... test`. It is not a package-only shortcut. Use the separate commands below.

## A new environment was observed during handover

The operating system has changed since the recorded implementation runs. The fresh read-only commands returned:

| Item | Existing build/test evidence | Handover inspection, 27 September 2026 |
| --- | --- | --- |
| macOS | 27.0 beta, build `26A428` | **27.2, build `26B5091g`** |
| Xcode | 27.0, build `27A5252f` | 27.0, build `27A5252f` |
| Selected developer directory | `/Applications/Xcode-beta 2.app/Contents/Developer` | Same |
| Swift compiler | 6.4, `swiftlang-6.4.0.33.1` | Same; driver `1.168.6`, Clang `2100.3.33.1` |
| Swift reported target | Earlier development host | `arm64-apple-macosx27.2.0` |
| Product baseline | macOS 15.7, Swift 6, complete concurrency | Still configured in the Xcode project |

Recheck at the start of implementation. Preserve older evidence with its real environment; do not relabel it as a pass on macOS 27.2. The existing app artifact and test logs were present during this inspection, but their existence does not establish operation on the new OS. Rebuild and rerun the relevant non-UI checks on the current system after implementation. Runtime GUI behavior on this newer host remains unverified while the user's UI pause is in effect.

Do not install another Xcode or change the user's global selected developer directory to work around an unexplained failure. Establish the actual environment and the failing command first. The project remains a native Xcode app plus local Swift package; a toolchain change is not grounds to replace its build system.

## Git and artifact preservation

Fresh `git status --short --branch` reports **“No commits yet on master”**. `.agents/`, `AGENTS.md`, `Packages/`, `ReelFinch.xcodeproj/`, `ReelFinch/`, `ReelFinchUITests/`, `assets/`, `docs/`, `scripts/`, the README and convenience skill are untracked. `git log -1 --oneline` fails because the branch has no commits. This is an existing workspace with substantial implemented work, not an empty project.

- Preserve all existing source, assets, tests, skills and handover documents. Do not run `git clean`, hard resets, destructive checkout commands or generic cleanup scripts.
- Ordinary `git diff` and `git diff --check` do not review untracked file contents. An empty diff here is not evidence that the project has no changes or whitespace issues.
- Reuse this checkout unless isolation is actually needed. An unborn repository cannot be treated like a normal committed base for worktrees or diff reviews.
- `.build/` is ignored. It contains the actual local app, logs, temporary probes and `.xcresult` bundles. A Git snapshot alone will not preserve those artifacts. Keep the evidence needed for the next chat before discarding any build output.
- Do not remove failed/interrupted result bundles simply to make the workspace appear clean. They explain the startup and layout fixes and distinguish environmental interruption from completed validation.
- No remote push, release, notarization or publication is authorized by the polish request.

## Current package evidence: 124 distinct tests, not one 124-test run

The following logs were present and their result summaries were checked during handover:

| Evidence | Actual result | Correct interpretation |
| --- | --- | --- |
| `.build/package-tests-extension-final.log` | Domain 57 tests in 7 suites; Providers 28 in 2; FileSystem 38 in 11; all passed | **123 distinct test functions** in the coordinated full extension run |
| `.build/music-provider-tests-final.log` | 11 tests in `MusicProviderTests` passed | Ten overlap the full run; the added contact-policy test is additional |
| Combined coverage | 57 Domain + 29 Providers + 38 FileSystem | **124 distinct test functions** covered across those runs |

Swift Testing parameterized invocations are additional executions, not additional declared test functions. The Xcode-backed package output also contains XCTest “Executed 0 tests” wrapper summaries; those are not the Swift Testing result. Read the `✔ Test run with ...` summaries for each module.

These are prior-environment results. A fresh full package run is appropriate after actual polish changes and for the newly observed OS. Record its own counts and result instead of assuming they must still equal 124.

Relevant extension coverage includes:

| Suite/file | What the existing tests establish |
| --- | --- |
| `Tests/ReelFinchDomainTests/MusicAndPresetTests.swift` | Movie/TV/music preset output; required metadata; audio/video compatibility; exact extension spelling; server character sanitation; single/multidisc numbering; episode range correctness; audio as an independent primary |
| `Tests/ReelFinchDomainTests/LegacyPlanCompatibilityTests.swift` | Fixed pre-music manual/catalog JSON and canonical digests still decode and verify; absent optional music identity fields remain omitted |
| `Tests/ReelFinchFileSystemTests/AudioFileSystemTests.swift` | Ten supported audio extensions; mixed audio/video scanning; excluded file types; selected-audio subset; byte-preserving Apply and Undo with no album-sidecar attachment |
| `Tests/ReelFinchProvidersTests/MusicProviderTests.swift` | Release/track distinctions; optional facts; exact music lookup; storefront retention; allowed links; provider/media-kind isolation; privacy validation; shared pacing; waiting cancellation; missing/invalid MusicBrainz contact rejected before networking |

The test paths above are relative to `Packages/ReelFinchKit`. Their existence and content are not a reason to claim a final app-host workflow passed.

## Existing app-build and signing evidence

`.build/app-build-extension-final.log` contains `** BUILD SUCCEEDED **`. The corresponding app exists at:

```text
/Users/terry/Documents/ChatGPT/Renaming media/.build/Xcode/Build/Products/Debug/ReelFinch.app
```

The implementation report records successful strict signature verification and plist/project validation after that build. The signed debug bundle retained App Sandbox, user-selected read/write access, app-scoped bookmarks and outgoing network access. These checks were not rerun during this documentation task.

The project uses the ad-hoc identity `-` with manual signing for both app configurations and the test target. It requests hardened runtime in the project, but the existing build record notes that Xcode disables hardened runtime for this local ad-hoc signing mode. Do not claim Developer ID signing, notarization, or distribution-ready hardening from the current artifact.

The project has `PBXFileSystemSynchronizedRootGroup` entries for app and UI-test source. Adding an ordinary Swift file under those groups generally does not require manually enumerating it in the project. Keep one coordinator responsible for any Xcode-project mutation.

## Native UI evidence: keep historical and final states separate

| Scenario/evidence | Status and limits |
| --- | --- |
| Original movie/TV eight scenarios | Each has a passing run across `.build/UITests-Final.xcresult` (seven passes; recovery selector failed) and `.build/UITests-Recovery.xcresult` (corrected recovery scenario passed). The first bundle itself remains a failed overall invocation. These are historical original-build passes. |
| Strict workspace launch/close/reopen/relaunch | Passed in `.build/UITests-Window-Launch-Explicit.xcresult`; 14.493 seconds, one test, zero failures. This verifies the explicit launch fix on the prior OS. |
| Light/dark/minimum window size | Passed in `.build/UITests-Extension-Validated.xcresult` before the final comparison-host adjustment. The whole run did not pass. |
| Final stable comparison implementation during music editing | `.build/UITests-Music-Stable-Layout.xcresult` reached selection, all manual music fields and exact Standard preview `Harbor Lights - Blue Hour.FLAC` without the previous layout crash. |
| That focused music test's overall result | Failed/interrupted by an unrelated authorization dialog; the log records one failure from `UIInterruptionGuard`. Do not describe the test as passing. The reached prefix is partial behavioral evidence only. |
| Final music Plex preset → paired review → Apply → Undo | Not completed on the final extension UI. Package naming and filesystem tests cover their own layers, not this whole UI path. |
| Final Jellyfin preset persistence | Test exists; no final passing run claimed. |
| Final Finder file drop with subset inclusion | Corrected test exists; final complete path was not successfully rerun. |
| Full twelve-scenario extension suite | No clean passing final run. |
| Any GUI flow on the newly observed macOS 27.2 | Not performed in this handover; do not transfer prior OS qualification automatically. |

The four new test functions are in `ReelFinchUITests/MusicAndImportUITests.swift`:

1. `testManualMusicPresetApplyAndUndoPreserveAudioBytes`
2. `testNamingPresetPersistsAcrossRelaunch`
3. `testWorkspaceReopensFromMenuAndAfterRelaunch`
4. `testFinderFileDropIncludesOnlyDroppedAudio`

They use unique `--ui-testing --ui-test-session <UUID>` sessions, synthetic fixtures, isolated preferences/app-support/history and an isolated Keychain service. Test existence is intended coverage, not executed coverage. The DEBUG crash hook is separately constrained to its registered disposable fixture grant; preserve that boundary.

## Fixes a polish pass must understand before simplifying

### Startup and workspace lifetime

`ReelFinch/App/ReelFinchApp.swift` observes `ReelFinchAppDelegate.hasLaunched` and explicitly invokes `openWindow(id: "workspace")` once after application launch. It also retains `.defaultLaunchBehavior(.presented)`, disabled SwiftUI scene restoration and a Window → Show Workspace command on Command-0. Application folder/bookmark restoration is a separate model responsibility.

The initial extension launch had a running app and menus but no window. Disabling restoration alone failed; relying on scene activation also failed because no initial scene became active. A diagnostic open-window command proved the action worked, and the final launch callback passed the strict normal-startup lifecycle test. Do not remove the callback merely because the declarative launch setting appears redundant. If replacing it, preserve ordinary launch, reopen after last-window close and relaunch behavior; leave new runtime qualification explicitly pending while GUI testing is paused.

The temporary diagnostic test that manually forced the first window open was removed. Do not weaken normal launch assertions or add a test-only launch workaround that would hide the user-facing failure.

### Comparison layout and split-view constraints

`FilenameComparisonPanel` in `ReelFinch/Features/Library/FilenameChangeView.swift` has a stable **190-point outer height**, a bounded `GeometryReader`, vertical scrolling and explicitly sized paired panes. The nonempty workspace keeps its comparison host present even before a row is selected, using placeholders. `RenameReviewSheet` also keeps the host stable.

Previously inserting the whole panel only after selection triggered AppKit's constraint-update exception: “more Update Constraints in Window passes than views,” with split-view minimum/maximum-size updates in the stack. Bounding the panel alone did not resolve the conditional-insertion problem. The stable host allowed the later music-editing/Standard-preview prefix to complete without that crash.

A more polished presentation can be designed, but preserve stable view identity and bounded geometry unless there is a justified replacement. Do not reintroduce a selection-dependent minimum-size jump. Full filenames remain selectable and wrapped; both workspace and frozen review expose current and new names. Useful accessibility IDs are `workspaceComparison`, `reviewComparison`, `currentComparisonName`, and `newComparisonName`.

### Finder drag automation and grants

An early real-Finder test activated Finder and raised a pre-existing Documents window over ReelFinch. The drag copied one generated fixture (`01 - Blue Hour.flac`) into Documents. The prior agent verified its exact unique synthetic bytes and removed only that file; no real media was used or renamed.

The final test now activates ReelFinch immediately before the drag, checks that both source and actual destination element are hittable, and verifies that the fixture Finder window does not overlap the drop target. It drags to the center of `emptyChooseFolder`, not an unverified global coordinate. This correction has not passed a full rerun. Preserve the safeguards; do not close/minimize the user's unrelated Finder windows to force a test to work.

Production import uses `Services/MediaImport.swift` and `LibraryModel` to validate one folder or supported same-parent media files. A file grant is not permission to scan its parent: the native parent-folder grant is required unless an exact valid active root is already held. The access panel is activated and cancellation is tracked. Imported primary files become included; discovered siblings remain excluded, including after rescan. Video sidecars are included only through explicit planner group closure. Music lyrics/artwork remain separate and untouched.

### Unexpected system dialogs

The observed interruptions belonged to TernDrive's disk-format authorization and codesign's request for the unrelated `MacNTFS-Personal` keychain. No password or approval was supplied by this work. `ReelFinchUITests/UIInterruptionGuard.swift` registers a failure monitor and stops continuation on unexpected dialogs, so XCTest does not automatically handle unrelated prompts.

If the user later authorizes GUI testing, keep that guard, use a clear desktop, and stop when another unrelated prompt appears. Do not supply passwords, click through authorizations, kill unrelated applications or assume a dialog is ReelFinch's because it appears during a test. The prior UI pause is not a product failure; the old startup/layout crashes were actual product failures with source fixes and the limited verification described above.

## Provider evidence and remaining boundaries

| Provider | Implemented/fixture evidence | Live evidence |
| --- | --- | --- |
| TMDb | Movie/TV adapter, explicit provenance, credentials in Keychain, locale/order contracts, HTTP/error/privacy tests | Authenticated live access has not been exercised |
| TheTVDB | Independent movie/TV adapter, official aired-order handling, authentication/session contracts and fixtures | Authenticated live access has not been exercised |
| Apple iTunes Search | Music search and exact track lookup, track/release/storefront identity, optional album/artist/disc facts, shared pacing | Actual Swift adapter search and lookup passed for public title `Clair de Lune` in GB; 50 candidates; resolved track 6/disc 1; remains unconfirmed |
| MusicBrainz | Recording/release/track distinctions, release expansion and exact lookup, ambiguity handling, required identifying contact, shared pacing | Preliminary public HTTP schema research preceded contact-policy enforcement. Final contact-configured adapter has not had a live run |

The live iTunes evidence is `.build/music-provider-live.log`; the temporary probe source is `.build/MusicProviderProbe.swift`. One public read-only lookup is not proof of all storefronts, outages, real user library matching or native provider UI behavior.

MusicBrainz requires a real contact URL/email in Settings for its User-Agent. Missing or invalid contact fails before networking. Do not invent a maintainer address, silently derive a personal email, or use fixture contact values for real requests. iTunes is the initial music choice and requires no credentials. There is no hidden provider fallback. Movie/TV and music provider choices are separate and visible.

Live credentials belong in the app's Keychain flow, not chat, source, logs or fixtures. Public distribution terms/attribution for all catalogs remain separate qualification; the polish brief does not authorize distributing the app.

## Filesystem evidence to preserve

The original mutation/recovery engine was exercised on default local APFS and a disposable case-sensitive APFS image. On each mode, recovery tests included 39 general crash boundaries, 16 final-member boundaries and one before-header-flush crash. The case-sensitive image was detached afterward; do not assume `/Volumes/ReelFinchCaseSensitive` still exists.

Those results establish the tested process-crash behavior. They do not establish physical power-loss guarantees. Real `renameatx_np(..., RENAME_EXCL)` behavior was tested; an overwriting `FileManager.moveItem` fallback is not acceptable. An injected source-substitution race is detected after the syscall with available bytes preserved; do not describe that as Darwin atomically preventing source substitution.

Later history projection and audio tests ran on the default APFS volume. Do not imply the final expanded suite was rerun wholesale on case-sensitive APFS. The source retains frozen plan digests, root identities, no-follow descriptor boundaries, occupancy checks, durable intent/outcome records, recovery gating, validated inverse Undo and a bounded filesystem worker. A visual cleanup should not alter these contracts casually.

Still unqualified are minimum-OS runtime, Intel runtime, real disconnected/remounted volumes, revoked grants, actual File Provider behavior, some fault-injection cases such as disk-full/unsupported exclusive flags, abrupt process termination during Undo/recovery itself, and destructive power-loss behavior. Some adjacent cases have simulated or coordinator-level coverage; consult [FILESYSTEM_VALIDATION.md](FILESYSTEM_VALIDATION.md) for the precise boundary.

## Commands for the next chat while GUI tests remain paused

Run from the workspace. These are instructions for future implementation, not commands executed as part of this documentation task. Keep build and test mutations sequential rather than racing SwiftPM and Xcode over shared derived products.

### Inspect current state

```sh
cd '/Users/terry/Documents/ChatGPT/Renaming media'
git status --short --branch
xcodebuild -version
xcode-select -p
swift --version
sw_vers
```

Inspect the actual shared scheme and changed source before choosing validation. Do not dump secrets or user library paths into logs. A fresh `git log` failure is expected until an initial commit exists.

### Package tests only

```sh
swift test --package-path Packages/ReelFinchKit
```

For a narrow relevant change, existing filters include:

```sh
swift test --package-path Packages/ReelFinchKit --filter MusicAndPresetTests
swift test --package-path Packages/ReelFinchKit --filter LegacyPlanCompatibilityTests
swift test --package-path Packages/ReelFinchKit --filter MusicProviderTests
swift test --package-path Packages/ReelFinchKit --filter AudioScannerTests
swift test --package-path Packages/ReelFinchKit --filter AudioRenameTests
```

Confirm that the filter actually executes tests; a zero-test result is not a pass for that behavior. Record generated fixture locations and environmental skips if relevant. Do not replace meaningful data-flow and safety tests with tests that merely mirror UI implementation structure.

### Build the actual app without launching GUI tests

```sh
./scripts/build.sh
```

That script invokes `xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -destination 'platform=macOS' -derivedDataPath .build/Xcode build`. It does not invoke the UI-test runner. Do not substitute `scripts/test.sh`. `scripts/run.sh` opens the actual app and is not a validation command or a substitute for building after source changes.

After a successful final build, use noninteractive artifact checks:

```sh
codesign --verify --strict '.build/Xcode/Build/Products/Debug/ReelFinch.app'
codesign -d --entitlements - '.build/Xcode/Build/Products/Debug/ReelFinch.app'
plutil -lint ReelFinch/Info.plist ReelFinch/ReelFinch.entitlements ReelFinch.xcodeproj/project.pbxproj
```

Check the actual signed entitlements; a source entitlements file alone does not prove the bundle has them. Inspect asset presence, build warnings and compiler errors as appropriate. An App Intents metadata-extraction warning due to no AppIntents dependency occurred in prior builds; do not invent an App Intents feature merely to remove that unrelated warning.

Give new logs distinct names such as `.build/package-tests-polish-<date>.log` and `.build/app-build-polish-<date>.log`; preserve older evidence. If piping through `tee`, enable the shell's pipeline-failure propagation so a successful log writer cannot conceal a failing test/build command.

### Conditional future GUI commands

Only after the user explicitly resumes GUI testing, choose the smallest relevant scenario first, using a **new** result-bundle path. Example targeted shape:

```sh
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch \
  -destination 'platform=macOS' -derivedDataPath .build/Xcode \
  -resultBundlePath .build/UITests-Polish-Launch-<unique>.xcresult \
  '-only-testing:ReelFinchUITests/MusicAndImportUITests/testWorkspaceReopensFromMenuAndAfterRelaunch' \
  test
```

Replace `<unique>` with a concrete unique label before executing. Do not run that example while the pause remains. The combined `scripts/test.sh` remains suitable only when the full package and native UI run are both intended and authorized. Avoid concurrent desktop automation from agents; designate one validation owner.

## Acceptance matrix for a polished three-media workflow

The product target is that movies, TV episodes/series and music can all enter a clear workflow, choose explicit metadata, see exact old/new names and select naming that follows Plex/Jellyfin guidance. Filename correctness is narrower than server-library recognition: folder layout and music tags remain separate requirements. No Plex or Jellyfin server was configured or scanned in the delivered build.

| Area | Meaningful acceptance | Verification available now | Native follow-up after explicit resumption |
| --- | --- | --- | --- |
| Mixed-media entry | Supported movie/TV video and ten audio extensions accepted; media kind visible; folders and selected files discoverable; invalid import explained | Scanner/import/model source review; focused package tests; app compilation | Choose Folder/Files and Finder drop on disposable mixed fixtures |
| Subset inclusion | File import includes only selected primaries; siblings still considered for collisions; rescan does not silently include new siblings | Audio subset tests and import/model data-flow review | Drop two selected files with an excluded sibling; verify included count and resulting review |
| Movies | Correct title/year; original extension; optional edition/part conventions; missing required facts block | Domain table tests and official convention comparison | Manual movie Standard/Plex/Jellyfin comparison and cancellation, then fixture Apply/Undo if permitted |
| TV series/episodes | Clear series identity and episode numbering; series premiere year where required; exact contiguous ranges; no false range for noncontiguous episodes | Parser/provider/domain tests | Manual/fixture episode details, specials and multi-episode comparison with explicit blocked states |
| Music | Artist/title/album identity clear; track/disc facts remain optional until required; no artist or album-artist fabrication | Music provider/domain tests | Music form; release candidate distinction; single/multidisc examples; precise setup errors |
| Plex/Jellyfin profiles | Purpose visible; movie/TV/music examples all shown; profile changes invalidate review; custom template policy remains coherent | Domain tests, Settings/model review, official guidance | Switch profiles during open review and verify fresh frozen plan; relaunch persistence |
| Server guidance | Explain appropriate separate libraries, folder examples and tag requirements; no false promise of reorganizing files or repairing music tags | Product-copy/source review against official links | Check help discoverability and readability in actual Settings |
| Side-by-side review | Current/new full names remain readable; changed/unchanged/blocked status explicit; sidecars visible; Apply count exact | View/model/source review, domain group/count contracts, app build | Minimum-size, long-name, Unicode, sidecar and multi-selection inspection; VoiceOver and keyboard focus |
| Offline usability | All three kinds can be manually confirmed and reviewed without accounts or network requests | Provider boundary review and pure/manual tests | Complete offline synthetic flow per kind |
| Provider selection | Separate video/music choice; explicit provenance; no fallback; setup instructions precise | Provider fixture tests and model review | Empty/missing credentials, MusicBrainz contact, cancellation and candidate selection |
| Apply/Undo safety | Frozen generation; no overwrite; unchanged bytes; durable partial history; inverse validation | Existing APFS integration tests, targeted regressions if safety code changes | Fixture-only reviewed Apply/Undo and recovery; no real media mutation |
| App lifetime | Ordinary launch opens workspace; last-window close and Cmd0 reopen work; settings stay usable | Preserve known fix; compile; lifecycle source review | Strict launch/close/reopen/relaunch on current host |
| Polish and accessibility | Clear labels and hierarchy; useful empty/loading/error states; no color-only warnings; native window/table behavior | Source/accessibility-label/localization review | Actual light/dark, keyboard-only, VoiceOver, contrast, reduced transparency/motion and resizing checks |

Do not add broad new tests merely to inflate counts. Add or update tests when a change affects behavior, a reproduced regression or an important invariant. A copy/spacing cleanup can be verified by source review and build while runtime visual review remains pending. A change to naming semantics, inclusion, permissions, cancellation, frozen plans or journaling requires proportionate meaningful tests.

## Performance claims

Historical measurements include a 10,000-file APFS scan and pure parsing/planning workloads. They are single development-host observations and test-process memory figures. They do not measure SwiftUI frame latency, application peak memory or main-thread stalls. Do not convert them into marketing claims such as “instant with any library.”

For a polish pass, keep expensive work outside view bodies and the main actor, retain stable row IDs and coalesced scan presentation, and inspect costly repeated derivations. If performance code changes, use a reproducible bounded fixture benchmark. Instruments/desktop profiling remains a separate runtime activity under the current UI-testing pause.

## What to record at the next handoff

Update `IMPLEMENTATION_STATUS.md` with exact new commands, source scope, current OS/compiler/Xcode identity, passed/failed/skipped results and the resulting local app path. Keep a concise evidence table that distinguishes:

- Existing implementation versus newly changed behavior.
- Prior macOS 27.0 results versus newly executed macOS 27.2 checks.
- Full runs versus targeted runs, avoiding double-counting overlapping tests.
- Final-build passes versus historical passes before later source edits.
- Product failures versus unrelated environmental interruptions.
- Package behavior versus native UI behavior versus real server recognition.
- Not run because of the user's explicit pause versus attempted and failed.

If UI testing remains paused, deliver the polished source and successfully built local app with that exact limitation. Do not keep asking the user to repeat their instruction, and do not claim that visual polish or final native workflows were verified by a package pass alone.
