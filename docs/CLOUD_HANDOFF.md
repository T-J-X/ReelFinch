# ReelFinch cloud handoff

## Catalog and artwork candidate · 26 December 2026

The private GitHub connector now sees `T-J-X/ReelFinch`. GitHub reports a valid signature for `main` at `3e333468d03ca33533112a7616e8025b44613e91`, tree `f64ca1469440f0458d27f6481fd104ba1d030de2`. Its sole parent is the preserved cloud checkpoint `6a4162c06c7a01fd39b85c2877da7b7f4dda4b9c`. The new review is isolated on `review/reelfinch-catalog-workflows`. No remote branch or pull request was created.

Use the new source-only signing patch against that signed parent. Check the candidate tree against the separately supplied handoff before owner-local signing. If the private head changes, reconcile and retest before signing. The snapshot and bundle directions below describe the earlier recovery and do not apply to this patch.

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
git rev-parse HEAD
sw_vers
xcodebuild -version
swift --version
diskutil info "$apfsScratch"
REELFINCH_TEST_ROOT="$apfsScratch" swift test --package-path Packages/ReelFinchKit
./scripts/build.sh -configuration Debug -jobs 1
python3 -I scripts/sync_localization.py
git diff -- ReelFinch/Resources/Localizable.xcstrings
```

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
| `ReelFinchUITests/testLoadFilesRescanAndLibraryEditReviewOnlySelectedMovieAndSubtitle` | Load Files, grant the parent, add another sibling, rescan, use Library → Edit Metadata, inspect both paths and back out without any change. |
| `ReelFinchUITests/testHistoryUndoKeepsAnotherActiveFolderAndItsExplicitExclusions` | Exercise ⌥⌘E and Apply with a companion. Switch folders, exclude a sibling and undo the first operation. Confirm the active source and exclusions survive. |
| `AcceptanceCompletionUITests/testDualRailKeepsDuplicateSourcesPairedThroughNavigationEditsAndReview` | Check duplicate leaves from different paths, selected row pairing, edits and frozen review. |
| `DestinationHierarchyUITests/testThreeMediaKindsCreateReviewedHierarchyAndUndo` | Verify reviewed movie, series and music directories, exact output paths, unchanged fixture bytes and retained directories after Undo. |
| `ReelFinchUITests/testManualRenameSidecarHistoryAndUndo` | Verify the original in-place manual rename, subtitle, History and Undo path. |

For the synthetic interruption case, use `-configuration Debug`, `-derivedDataPath "$run/DebugTests"` and a fresh `build-for-testing`. Select only `AdditionalUITests/testInterruptedSyntheticRenameRecoversAfterRelaunch`. The interruption hook is Debug-only. Also inspect the actual normal Release through the menu and ⌥⌘E using synthetic data in an isolated session. Check the split layout, duplicate-name selection, Light and Dark appearance, keyboard focus, accessibility and window reopen behavior.

Capture native evidence before claiming acceptance. Minimum macOS 15.7, Intel runtime, live provider behavior, installed upgrades, DMG/PKG verification, distribution signing and notarization are separate open gates. No native delivery is included in this source review.
