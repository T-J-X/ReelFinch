# Filesystem validation evidence

Recorded 2026-09-26. These results qualify the exercised synthetic-fixture cases, not every release gate in `TEST_PLAN.md`.

## Environment

- macOS 27.0 beta, build `26A428`, Apple silicon `Mac16,8`, 24 GiB physical memory.
- Xcode 27.0, build `27A5252f`; selected developer directory `/Applications/Xcode-beta 2.app/Contents/Developer`.
- Apple Swift 6.4 (`swiftlang-6.4.0.33.1`), Swift 6 language mode. Library deployment target remains macOS 15.7.
- Default temporary fixtures: internal local APFS, the default case-insensitive configuration.
- Second qualification: coordinator-created 256 MiB disposable APFS case-sensitive disk image, mounted at `/Volumes/ReelFinchCaseSensitive` for the run and detached afterward. No user media volume was reformatted or modified.

Each test creates a unique `ReelFinch-tests-<UUID>` directory and writes tiny synthetic text payloads with media extensions. Tests check payload contents and scanned filesystem identities; no real media is used. `REELFINCH_TEST_ROOT` changes the parent of these unique disposable trees. APFS mutation suites explicitly skip unsupported filesystem types.

## Commands and observed results

```sh
swift test --package-path Packages/ReelFinchKit --filter ReelFinchFileSystemTests
```

**Passed:** runner reported 30 tests in 8 suites, 5.143 seconds. The child-helper declaration is intentionally skipped in the parent and invoked explicitly by subprocess tests. Log: `.build/filesystem-tests-default.log`.

```sh
REELFINCH_TEST_ROOT=/Volumes/ReelFinchCaseSensitive \
REELFINCH_SKIP_SCAN_MEASUREMENT=1 \
swift test --package-path Packages/ReelFinchKit --filter ReelFinchFileSystemTests
```

**Passed:** runner reported 30 tests in 8 suites, 3.435 seconds. The same crash cases ran on the case-sensitive image; only the child-helper parent declaration and the explicitly disabled 10,000-file timing test were skipped. Log: `.build/filesystem-tests-case-sensitive.log`.

The suite contains parameterized tests, so these runner counts are not counts of filesystem operations or child processes. The recovery matrix alone executed 39 general-boundary cases plus 16 additional final-member cases, each in a separate abruptly terminated subprocess, on each case mode. A separate pre-header-flush crash also ran on each mode.

After the complete runs, a final scanner hardening change added Finder `UF_HIDDEN` flag exclusions. Its targeted regression passed with the other four scanner tests:

```sh
swift test --package-path Packages/ReelFinchKit --filter ScannerTests
```

**Passed:** 5 tests in 1 suite, 0.016 seconds. Log: `.build/filesystem-scanner-final.log`. This additional test brings the filesystem declarations to 31; the earlier 30-test counts describe the runs above accurately.

The subsequent durable per-file history addition was verified in the coordinator's final full-package run. **Passed:** filesystem target reported 33 tests in 9 suites, 5.575 seconds; the new history suite passed its three interruption cases and completed/unchanged case, and cancellation history assertions passed. Log: `.build/package-tests-final.log`. This later history projection coverage ran on the default APFS volume; the earlier case-sensitive qualification covers the mutation/recovery engine and not these subsequently added projection assertions.

## Passed behavior

- The real Darwin `renameatx_np(..., RENAME_EXCL)` call returns `EEXIST` and preserves both source and pre-existing destination bytes.
- Read-only scan, recursive/nonrecursive selection, hidden names and Finder-hidden flags, packages, symlinks, multiple hard links, excluded artwork, and explicit incomplete cancellation.
- Reviewed single rename and validated Undo; two-way swaps and three-way cycles through Apply and Undo; exact case-only and NFC/NFD UTF-8 spelling changes; no staging leaves after success.
- Existing foreign destination, duplicate proposed destinations, changes after preview, destination creation after preflight, and blocked Undo when an original name becomes occupied.
- A source substituted immediately before the rename syscall is detected after the syscall. Available source and substitute bytes remain preserved, subsequent work stops, and automatic recovery is blocked. This test confirms detection; it does not claim Darwin prevents the source substitution race.
- Cancellation between components, rejection of overlapping Apply calls, and rejection of a second coordinator owning the same history store.
- Frozen root identity rejects a replacement root even when the original nested parent and media inode are transplanted into it. A new grant UUID for the same physical folder cannot bypass unresolved recovery.
- A thrown failure during Undo can be continued while preserving the reviewed inverse destination.
- Torn trailing journal bytes retain prior verified history. Earlier integrity corruption and unknown schema remain visible as manual-inspection history and block another Apply without deleting evidence. Header-flush failure does not mutate media.
- Per-file history keeps reviewed entry IDs, distinguishes unchanged/completed/not-started/recovery-required rows, and reports the last durably recorded leaf. Pending first or final rename intents never become completed rows merely because the syscall changed the actual filename. The recorded leaf is explicitly historical evidence, not a claim about the current filesystem location.

## Abrupt process recovery coverage

The parent test launches the installed SwiftPM test helper with the actual test-bundle arguments and a dedicated fixture location. The child exits with `_exit(71)` inside an injected boundary hook. The parent verifies that exact termination status, opens a fresh coordinator, prepares recovery twice, executes the recovered plan, checks all fixture payloads and final spellings, and verifies resolved/completed history.

Single renames, two-file swaps, and primary-plus-subtitle components are exercised at header durability, before and after intent, immediately before and after exclusive rename, after outcome write but before flush, after outcome flush, component completion, and before operation completion. All four namespace steps of the two-file components are covered at intent, rename, outcome-write, and outcome-flush boundaries. The pre-header-flush termination separately verifies unchanged original media.

The tested implementation calls `fsync` and requires successful `F_FULLFSYNC` for journal records; directory synchronization uses `fsync`. Those calls succeeded on these tested volumes. This is process-crash evidence, not destructive power-loss qualification.

## Scan measurement

The default-volume run generated 10,000 tiny files across 100 subfolders on a dedicated fixture worker. Observed values from `ScanPerformanceTests.tenThousandFileScan`:

| Measurement | Observed value |
| --- | --- |
| Complete 10,000-file scan | 1.098010209 seconds |
| Cancellation request at the first progress batch to incomplete result | 0.000198666 seconds |
| Peak resident memory of the test process (`getrusage`) | 122,617,856 bytes |
| Physical memory | 25,769,803,776 bytes |

The memory value includes the test runner and other filesystem tests; it is not an isolated application memory profile. This harness does not measure SwiftUI responsiveness, preview duration, or longest main-thread stall.

The later final full-package run repeated this measurement: 1.407310083 seconds for the scan, 0.000202666 seconds for cancellation, and 123,846,656 peak resident bytes. These are individual development-host observations, not a statistical performance guarantee.

## Remaining qualification

Not run here: macOS 15.7 runtime, Intel hardware, actual sandbox picker/bookmark lifecycle, Keychain, live providers, disconnected/remounted external volumes, revoked grants, File Provider placeholders, Finder alias fixtures, injected disk-full/unsupported-exclusive-flag behavior, actual process termination during Undo or during recovery itself, a distinct-process competing journal owner, and power-loss behavior. Undo interruption is covered by an injected error, and competing ownership is covered by separate coordinators in one process. App/UI validation and other package tests have separate evidence in the build results.
