# ReelFinch cloud handoff

## Current signed source · 28 December 2026

Use the latest verified owner-signed `main` for Mac acceptance. [PR #4](https://github.com/T-J-X/ReelFinch/pull/4) merged product commit `f3d004a4aa8ce22895d0153b17662125a741b211` (tree `e773c7a11d086b8949844a8884409b820ea91f44`) and the Jikan provenance clarification. The product sources covered by the [450 portable tests](IMPLEMENTATION_STATUS.md) were unchanged at `edd7087c0f6c35bee39065fd3d3914f6fa4ecb44`. Check for later product changes before relying on those results.

At the 28 December review, `source-preview-20261228` was a draft with no installer assets. Check the current repository visibility and release target on GitHub. Native qualification remains open.

Use the [work board](POLISH_WORK_BOARD.md) and [required Mac acceptance](#required-mac-acceptance) as the current queue. Keep older review targets and the earlier signed-parent directions below as historical provenance, not instructions to reapply old patches.

## Historical workspace and subtitle review handoff · 28 December 2026

The signed parent is private `main` at `c91ebe6bdcd1261d8d024bacff0511e12d025fca`, tree `b620640b27a3be36486f9a1f2eb72cf39a16dbc4`. [PR #3](https://github.com/T-J-X/ReelFinch/pull/3) was merged. At inspection GitHub showed one branch and no open pull requests. The local branch is `work/reelfinch-workspace-eligibility`. The proposed owner signing target is `refs/heads/review/reelfinch-workspace-eligibility`. Check for a newer signed head and pending documentation changes before signing.

The earlier [PR #1](https://github.com/T-J-X/ReelFinch/pull/1) review and the Drive bundle below are historical.

1. Read the [work board](POLISH_WORK_BOARD.md), compare the actual GitHub head, signature, PR base and reviews, then run `git status --short --branch` and `git rev-parse HEAD HEAD^{tree}`. Keep concurrent edits intact. Use the verified signed parent as the patch parent. Never use a synthetic PR merge ref.
2. Run the [portable checks](#portable-verification). Record exact commands and failures with the candidate. Linux has Swift 6.4.4, Git, Python 3, plutil, pkg-config and libcrypto. The available GitHub connector supplies private ref and review information. Library stores the private patch and checksum. Drive is only needed for recovery. There is no Apple SDK, Xcode MCP, native Mac desktop or live catalog session in this workflow.
3. Give Dot the exact parent, candidate tree, branch, binary-safe source diff, SHA-256, private Library IDs and checks. Replay the patch on a clean index at its parent, run `git diff --cached --check` and compare `git write-tree` to the handoff. Keep the candidate tree hash in the external handoff to avoid self-reference.
4. Only the owner signs locally with GPG. Verify the signed commit’s parent, tree and signature. A remote update requires separate authorization. If the parent or target moves, reconcile the source and repeat the affected tests.

See [movie and TV matching](CATALOG_ARTWORK.md), [current test evidence](IMPLEMENTATION_STATUS.md) and [quick start](QUICK_START.md#review-movie-and-tv-artwork). The release remains gated on Mac validation.

## Earlier cloud recovery · 26 December 2026 · `cloud/reliable-rename-organize`

**Release decision**

Keep this revision in review until a real Mac verifies the production app, APFS operations and UI. The recovered [Info.plist](../ReelFinch/Info.plist) declares **0.1.14 (15)**. The [17 October report](COMPLETION_RESULTS.md) names 1.0 (16). That build, its signing evidence and its installer payloads were absent from the recovered tree. The source version, Xcode project, application icons and branding remain unchanged. Reconcile the build number and the intended upgrade path before any packaging.

## Baseline and review

- The supplied private Drive folder yielded 546 files totaling 46,929,678 bytes. Every file matched Drive's MD5, and all 545 nonempty files matched its SHA-256. The local inventory SHA-256 is `655c9cd40e67fd430712fb91b75d536678b3ea0426cb6ae2802ce09ee145c6f2`. The original files were retained separately. The newest recovered project record was modified on 17 October 2026 UTC. The version plist was last modified on 10 October.
- The recovered Git directory had an unborn `master`, zero objects, no refs and no remote. The connected GitHub search did not reveal a matching repository. An existing private upstream could still exist outside that access. No remote was created and no push was attempted.
- Local snapshot `snapshot/drive-20261017` is commit `30e8e66e26e49dd4524cbb85ce7261be734d1a7d` and tree `0296adca5faf19295c04e6597c2e9483b3e94b90`. It contains 526 tracked files, excluding the empty repository's metadata and ignored Python bytecode. Script execute permissions were restored in the isolated checkout. The snapshot is a new local commit with the original file bytes.
- The tested app, package and test sources are at `b57d53e836dc47717fe8ade06a9a37c966c893b4`. Subsequent handoff changes document the work and add the Linux check script. The private delivery's verification record binds the final branch tip, patch and source archive.
- No user media, credentials, live providers or Mac desktop were used. No installation, external upload or deployment was performed.

To inspect the complete branch in a fresh directory, set `bundle` to the absolute path of the supplied Git bundle. This creates no configured remote.

```sh
set -eu
: "${bundle:?Set bundle to the supplied absolute Git bundle path}"
test -f "$bundle"
mkdir ReelFinch-review
cd ReelFinch-review
git init -q
git bundle verify "$bundle"
git fetch --no-tags "$bundle" 'refs/heads/*:refs/heads/*'
git switch cloud/reliable-rename-organize
git log --oneline --reverse snapshot/drive-20261017..HEAD
git diff --check snapshot/drive-20261017 HEAD
git diff --stat snapshot/drive-20261017 HEAD
```

The source ZIP contains the updated files. The separate patch applies once to the snapshot. Do not apply it to the updated ZIP or the branch tip.

## User workflows to review

| Workflow | Behavior and primary source |
| --- | --- |
| Load Files and Rescan | The selection is bound to exact path bytes and physical file evidence. Unselected siblings remain excluded. A partial scan retains explicit choices. Changes in file identity or content evidence discard stale reviews. See [SelectedMediaFiles](../Packages/ReelFinchKit/Sources/ReelFinchDomain/SelectedMediaFiles.swift), [ScanMembership](../Packages/ReelFinchKit/Sources/ReelFinchDomain/ScanMembership.swift) and [LibraryModel](../ReelFinch/Features/Library/LibraryModel.swift). |
| Identify and edit | Explicit episode numbering wins over ambiguous session text. Unknown rounds and titles stay unknown. Movie edition and part corrections stay separate from the provider values used by Reset. [CatalogReview](../Packages/ReelFinchKit/Sources/ReelFinchDomain/CatalogReview.swift) and [FilenameParser](../Packages/ReelFinchKit/Sources/ReelFinchDomain/FilenameParser.swift) contain these rules. |
| Compare and preview | [Dual Rail](../ReelFinch/Features/Library/MagneticMatchBridge.swift) follows the selected row through navigation and editing, including duplicate names. The workspace distinguishes estimated paths from resolved folders. Preview remains read-only. The frozen review is the authority for Apply. |
| Organize | [LibraryOrganization](../Packages/ReelFinchKit/Sources/ReelFinchDomain/LibraryOrganization.swift) reuses existing movie, series, season, artist and album hierarchy and rejects ambiguous matches. [RenamePlanner](../Packages/ReelFinchKit/Sources/ReelFinchDomain/RenamePlanner.swift) checks projected companion ownership, VobSub pairs and competing videos. A fresh Apply checks existing destination folders again. |
| Apply | [Executor](../Packages/ReelFinchKit/Sources/ReelFinchFileSystem/Executor.swift) checks the group before staging and rechecks held and named files and parents after writing the intent. It retains exclusive no-overwrite moves. Only reviewed missing descendants may be created on eligible same-volume local APFS. |
| History and Undo | [Journal](../Packages/ReelFinchKit/Sources/ReelFinchFileSystem/Journal.swift) publishes a durable header before any media mutation. [JournalRecords](../Packages/ReelFinchKit/Sources/ReelFinchFileSystem/JournalRecords.swift) checks exact ordered observations for schemas 1–3. [OperationHistory](../Packages/ReelFinchKit/Sources/ReelFinchFileSystem/OperationHistory.swift) rechecks related operations, newer changes and exact Undo destinations. Undoing a different source preserves the active folder and its inclusion choices. |

**Remaining filesystem limits**

An external writer can still change an object between the last check and a syscall, or add another possible companion owner after a folder inventory. A directly occupied target must stop an exclusive move. An interrupted group can require History recovery. No multi-file atomicity is promised. Undo leaves created directories in place. A failure before header publication can leave a private `.pending` file which cannot authorize recovery. Retain uncertain records for investigation. File checks use identity, birth time, size, modification time and link count, without reading or fingerprinting media payloads.

## Portable verification

The cloud host was Debian 13 x86_64 with Swift 6.4.4 in Swift 6 language mode. The unmodified package failed on Linux at the Apple-only CryptoKit import. The isolated portability change passed the existing 170 Domain and 40 Providers tests. Linux uses system `libcrypto` for the existing SHA-256 evidence format and an offline provider transport. The Apple branch retains CryptoKit, the native URLSession transport and all filesystem targets. No remote Swift dependencies were added.

From the repository root on Linux with Swift, `plutil`, Python 3, `pkg-config` and the OpenSSL development headers installed, run the following.

```sh
swift test --package-path Packages/ReelFinchKit
./scripts/check_portable.sh debug
./scripts/check_portable.sh release
```

The check script accepts an optional `REELFINCH_SWIFT_SCRATCH` directory for clean SwiftPM outputs. It lints the application plist, entitlements and Xcode project, checks the shared scheme, English catalog and image references, parses the Swift files and runs the available package tests with compiler warnings treated as errors. See the [implementation status](IMPLEMENTATION_STATUS.md) for observed results.

Linux exercises the production in-memory journal codec, grouping, history and recovery location logic. The [Linux manifest](../Packages/ReelFinchKit/Package.swift) excludes the Darwin scanner, destination discovery, file operations, locking, journal I/O, coordinator and APFS execution. Syntax parsing cannot check Apple framework types or prove native behavior. Synthetic 10,000-file measurements exercise planning and recovery indexes in memory. They do not measure native scanning, UI latency or disk durability.

## Required Mac acceptance

These are future checks for a separately authorized, disposable Mac test account. Use a fresh checkout, synthetic media, isolated sessions, and fresh writable APFS scratch space. Keep real preferences, media, Keychain items, grants and history untouched. Do not run the entire `scripts/test.sh` UI suite or use `scripts/run.sh` for this validation. The latter can open an older Release build with ordinary app state.

### Native package and Release

Record the commit, host, OS, Xcode and Swift versions. Confirm each scratch directory is actually local APFS. Repeat the package tests on both case-sensitive and case-insensitive volumes. Set `apfsScratch` to a fresh, empty, existing directory on the volume under test.

```sh
set -eu
: "${apfsScratch:?Set apfsScratch to an existing disposable APFS directory}"
test -d "$apfsScratch"
git rev-parse HEAD 'HEAD^{tree}'
git status --short --branch
sw_vers
xcodebuild -version
swift --version
diskutil info "$apfsScratch"
REELFINCH_TEST_ROOT="$apfsScratch" swift test --package-path Packages/ReelFinchKit
./scripts/build.sh -configuration Debug -jobs 1
python3 -I scripts/sync_localization.py
git diff -- ReelFinch/Resources/Localizable.xcstrings
```

On the disposable APFS volume also run `REELFINCH_TEST_ROOT="$apfsScratch" swift test --package-path Packages/ReelFinchKit --filter lateDestinationSubtitleAfterReview`. The test adds a subtitle after a clean preflight. Confirm Apply refuses to start a journal or change either video. A skipped test leaves this gate open.

Run `--filter PreviewSourceFolderTests` and `--filter competingVideoAfterReview` with the same package and disposable root. Check late arrivals, a replaced parent and a competing video at either end. Verify that preview and a blocked review leave every file intact. Record actual method counts and skips on both APFS variants.

Also run `REELFINCH_TEST_ROOT="$apfsScratch" swift test --package-path Packages/ReelFinchKit --filter selectedCategoryMustSurviveResolution`. Check both the missing and replacement cases. A new title may be proposed inside the original category. Neither case may adopt or create a replacement category or start a journal.

The localization helper writes the catalog from Debug extraction. Review any diff in the disposable checkout. If source changes, capture a new candidate and repeat the relevant checks. Inspect skips and crash-helper invocations. Confirm execution of `ExclusiveRenameQualificationTests`, `RenameExecutionTests`, `DestinationExecutionTests`, `HistoryLineageTests`, `JournalSafetyTests`, `FolderCreationRecoveryTests` and `RecoveryProcessTests`. The standalone crash helper is intentionally conditional. Its parent tests must launch the child and verify recovery.

```sh
./scripts/build.sh -configuration Release -jobs 1
app="$PWD/.build/Xcode/Build/Products/Release/ReelFinch.app"
run=$(mktemp -d "$apfsScratch/ReelFinch-acceptance.XXXXXXXX")
codesign --verify --deep --strict --verbose=2 "$app"
codesign -d --entitlements :- "$app"
plutil -p "$app/Contents/Info.plist"
lipo -archs "$app/Contents/MacOS/ReelFinch"
shasum -a 256 "$app/Contents/MacOS/ReelFinch"
python3 -I scripts/smoke_startup.py "$app" "$run/startup"
```

Inspect actual version, minimum OS, signing, sandbox entitlements and icon payloads. The startup check covers an empty workspace, a synthetic workspace and a Launch Services launch for at least four seconds each. Confirm owned processes exit. These checks cover startup only. Keep the production Release and test builds in separate derived-data directories.

### User entry points

Use these additional checks with a fresh workspace and synthetic media.

- **Review Changes…** — With 2,000 videos and matching subtitles, time opening the sheet and moving between the first and last rows separately. Verify original and destination paths, counts and metadata. Correct one conflict, reopen, then cancel. Compare file bytes. Exercise Apply, Undo and a recovery with no remaining moves separately on disposable APFS.
- **Choose Local Poster…** — Use the existing icon fixture for 16 nested videos. Move a fixture, rescan recursively, then scan just the top level with another video present. On that video, check the updated path in **Remove Unlisted Poster**. Remove one choice, add one and rescan recursively. The other 15 choices must survive. Check the menu in a narrow inspector with VoiceOver. Repeat with a filter and a partial scan, which must offer no removal of indexed or unverified choices.
- **Show posters** — With an approved test catalog and genuine artwork, confirm a match while disabled. Check that no image request precedes opt-in. Enable during a second search and confirm its current record. Repeat with opt-out and a cache reset while the request is pending. A revoked response must never restore its image.
- **Stop After Current Group** — On each APFS case mode, check `RenameExecutionTests.stopDuringMixedExtensionSwap`, `lateSubtitleOwner` and `lateOwnerDuringGroup`. Also run the real menu action during a synthetic 60-title rotation with alternating MKV and MP4 files and 60 subtitles. Verify exact bytes and owner pairings, handle headroom, journal status, restart recovery and Undo. Check that an extra subtitle arriving between groups leaves its owner in place. Verify an unrelated subtitle permits normal completion. A directory stamp can miss concurrent changes in the final syscall window.
- **Provider retries** — In the offline package tests, check both a corrected TMDb IMDb lookup and corrected details. For TheTVDB, check a corrected season list, a missing aired episode that appears on an earlier page, a refreshed final page and placeholder dates. Separately verify real account permissions, attribution and service limits before any live test.

Run one bounded UI selector at a time. Stop on an unexpected dialog or wrong app, inspect the result bundle and leave unrelated windows untouched. The following commands use the `run` directory from the native checks in a Bash or Zsh session.

```sh
set -eu
: "${run:?Use the fresh acceptance directory from the native checks}"
native=(xcrun xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch
        -destination 'platform=macOS' -jobs 1)
release=("${native[@]}" -configuration Release -derivedDataPath "$run/ReleaseTests")
"${release[@]}" build-for-testing
selector=ReelFinchUITests/testLoadFilesRescanAndLibraryEditReviewOnlySelectedMovieAndSubtitle
"${release[@]}" -parallel-testing-enabled NO -test-timeouts-enabled YES \
    -only-testing:"ReelFinchUITests/$selector" \
    -resultBundlePath "$run/${selector#*/}.xcresult" test-without-building
```

Repeat the last invocation with each Release selector below. Use a fresh result path for each attempt.

| Selector | Verify |
| --- | --- |
| `ReelFinchUITests/testExcludingOneMovieClearsBothWorkspaceConflictsWithoutReopeningReview` | Give two movies the same target. Confirm both are blocked. Exclude one, check the Conflicts and Ready filters immediately and verify the original bytes. |
| `ReelFinchUITests/testOccupiedSubtitleReturnsToItsVideoForCorrectionWithoutWriting` | Confirm the attached subtitle path, disabled Apply and Show in Workspace. Edit the returned video, inspect the corrected pair and verify both fixtures remain unchanged. |
| `ReelFinchUITests/testFilenameIDFillsOnlyTheMovieSearchDraft` | Fill the tagged movie ID without a key or request. Return to the edited title and year. Confirm a TV episode offers no movie ID and neither fixture changed. |
| `ReelFinchUITests/testChooseMatchCatalogIDsAndAiredDraftsLeaveReviewedMovieUntouched` | Change media type, ID namespace and aired numbers. Back out and confirm the reviewed name is intact. |
| `ReelFinchUITests/testPosterOptInAndLocalPickerCancellationPreserveReviewedMovie` | Verify the default, explicit opt-in, cancel and opt-out without a search. |
| `ReelFinchUITests/testLocalArtworkPreviewAndRemovalKeepTheReviewedPlanAndFiles` | Pick the existing icon fixture, follow its file through Table and Dual Rail, preview and remove it, then compare both reviewed paths and bytes. Inspect the decorative thumbnail visually in both layouts. |
| `ReelFinchUITests/testCredentialFreeMatchReadinessWithoutSubmittingSearch` | Check setup guidance and search readiness without contacting a provider. |
| `ReelFinchUITests/testRetiredJikanKeepsManualReviewWithoutSubmittingSearch` | Keep a saved Jikan choice, check the disabled search and move directly to the right manual draft. |
| `AcceptanceCompletionUITests/testManualQueueKeyboardNavigationRetainsSavedEpisodeFacts` | Save and move between files by keyboard, then verify the saved episode details. |
| `AcceptanceCompletionUITests/testDuplicateBasenameManualQueueKeepsExactSourcePathsAndReviewBindings` | Confirm that duplicate filenames retain their distinct paths in the editor and review. |
| `AdditionalUITests/testIsolatedKeychainSaveRelaunchAndRemove` | Use only the fixture’s synthetic token and unique Keychain service. Confirm save, relaunch and removal. |
| `ReelFinchUITests/testLoadFilesRescanAndLibraryEditReviewOnlySelectedMovieAndSubtitle` | Load Files, grant the parent, add another sibling, rescan, use Library → Edit Metadata, inspect both paths and back out without any change. |
| `ReelFinchUITests/testHistoryUndoKeepsAnotherActiveFolderAndItsExplicitExclusions` | Exercise ⌥⌘E and Apply with a companion. Switch folders, exclude a sibling and undo the first operation. Confirm the active source and exclusions survive. |
| `AcceptanceCompletionUITests/testDualRailKeepsDuplicateSourcesPairedThroughNavigationEditsAndReview` | Check duplicate leaves from different paths, selected row pairing, edits and frozen review. |
| `DestinationHierarchyUITests/testThreeMediaKindsCreateReviewedHierarchyAndUndo` | Keep the same track selected while switching Plex → Standard → Plex. Check Rename & Move → No Proposal → Rename & Move. Verify the three media hierarchies, exact output paths, unchanged bytes and retained directories after Undo. |
| `ReelFinchUITests/testManualRenameSidecarHistoryAndUndo` | Verify the original in-place manual rename, subtitle, History and Undo path. |

For the synthetic interruption case, use `-configuration Debug`, `-derivedDataPath "$run/DebugTests"` and a fresh `build-for-testing`. Select only `AdditionalUITests/testInterruptedSyntheticRenameRecoversAfterRelaunch`. The interruption hook is Debug-only. Also inspect the actual normal Release through the menu and ⌥⌘E using synthetic data in an isolated session. Check the split layout, duplicate-name selection, Light and Dark appearance, keyboard focus, accessibility and window reopen behavior.

Capture native evidence before claiming acceptance. Minimum macOS 15.7, Intel runtime, live provider behavior, installed upgrades, DMG/PKG verification, distribution signing and notarization are separate open gates. No native delivery is included in this source review.
