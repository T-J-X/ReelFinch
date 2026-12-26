# Responsiveness and resumed native checks — 30 September 2026

Current verified delivery is **ReelFinch 0.1.7 (8)**; use [current status](IMPLEMENTATION_STATUS.md) and [final native results](FINAL_NATIVE_ACCEPTANCE_RESULTS.md). The candidate-specific evidence below is historical.

Historical 0.1.5 checkpoint. [Current continued results](CONTINUED_POLISH_RESULTS.md) and [implementation status](IMPLEMENTATION_STATUS.md) supersede this delivery and prerequisite record. All original outcomes below remain dated evidence.

Latest follow-up: [continued coordinated polish](CONTINUED_POLISH_RESULTS.md). Current local Release/DMG/PKG is 0.1.6 (7), with preserved operation feedback, frozen metadata details and a final source sizing repair. Package/model/build/payload checks passed; final native layout/startup/audits/performance remain blocked/unrun after new UserNotificationCenter interference.

At this checkpoint the local candidate was **ReelFinch 0.1.5 (6)**. The recommended [DMG](../.build/Installers/ReelFinch-0.1.5-Local.dmg) and alternative [PKG](../.build/Installers/ReelFinch-0.1.5-Local.pkg) contain the exact [preserved 0.1.5 app](../.build/continued-polish-20260930/baseline-0.1.5.app). [Implementation status](IMPLEMENTATION_STATUS.md) is the current gate record; [installation](INSTALLING.md) and [quick start](QUICK_START.md) describe use. The complete 0.1.4 app is preserved in `.build/responsiveness-20260930/baseline-0.1.4.app`, and its installers remain unchanged.

## Changes and limits

- Obsolete pure-CPU search/facet jobs skip queued work and cooperate with cancellation while filtering. Canceled results cannot publish or produce a cancellation alert. Sorting once underway remains a bounded, non-interruptible operation; native latency is unmeasured.
- Row publication prepares a file-snapshot index and status counts on the dedicated worker. An observed file revision invalidates the index immediately when the scan inventory changes. Exact snapshot and live metadata equality remain required; metadata-only saves retain immediate Save & Previous/Next access to unaffected rows. Visible inclusion counts are prepared with filter results.
- Scan progress updates inclusion/pending imports from each new batch. Final reconciliation, selected-import boundaries, stable IDs and incomplete/missing-import guards remain intact.
- A real 0.1.4 native run revealed clipped metadata controls and a Review button below the window: the recorded click was 49.5 points beyond its bottom. The first table-only boundary was insufficient. The final source bounds controls, facets, rows and destination independently, retains the 190-point comparison, and leaves Review/Cancel actions outside the destination scroller. **Final runtime correction is unverified:** new unrelated dialogs stopped the next test before resizing completed.
- The native test now targets the actual TMDb setup guidance, checks a selectable row when resized, checks width/height reduction and records actual dimensions. Its name alone does not prove an exact 900×600 content viewport.

The split-column GeometryReader, explicit initial workspace/reopen callback, detailed bird artwork and all provider/naming/Apply/recovery/Undo/persistence contracts remain. Actual app storage/grant I/O retains the original worker completion semantics and balanced lease lifetime; cancellation is opt-in for pure snapshot work.

## Actual evidence

Host: macOS **27.2 (`26B5091g`)**, Xcode **27.0 (`27A5252f`)**, Swift 6.4, selected `/Applications/Xcode-beta 2.app/Contents/Developer`. Git remains unborn master with all user source preserved. Evidence is under `.build/responsiveness-20260930/`.

| Gate | Recorded result |
|---|---|
| Package suite | **PASS**, 277 functions: 166 Domain, 40 Providers, 71 FileSystem; [log](../.build/responsiveness-20260930/package-tests-r1.log). Includes legacy encoding/digests and disposable filesystem/recovery coverage. |
| Actual worker cancellation | **PASS**, seven scenarios in [probe](../.build/responsiveness-20260930/cancellable-work-probe-r1.log): pre-cancel, pending work, cooperative running work, discarded noncooperative success, 10,000-item off-main work, ordinary errors and unchanged storage completion. Pending work does not prove exact enqueue timing; the lease sentinel does not qualify sandbox grants. |
| Actual UI models | **PASS**, [model r3](../.build/responsiveness-20260930/model-probe-r3.log): actual index publication/invalidation, immediate next-row access after manual save, 100 superseded filters without alerts, published counts, all retained batch/anime/destination/review checks and 10,000-primary bulk inclusion. Initial fixture rows/index are seeded together; new cases exercise production publication. About 6.9 ms for one headless synchronous bulk action is not a GUI/rendering measurement. |
| Actual scan/rescan | **PASS**, [scan r2](../.build/responsiveness-20260930/scan-progress-probe-r2.log): 301 generated files, three exact imports, new unrelated sibling exclusion, stable IDs/metadata, removed source and missing-import rejection, surviving bytes unchanged and both fixture/support cleanup verified. Scanner emits multiple 128-file batches; assertions verify final states, not every intermediate callback. Timing is headless and varies between retained runs; no responsiveness threshold claimed. |
| Final Debug/Release/localization | **PASS**, [Debug](../.build/responsiveness-20260930/debug-build-r2.log), [Release](../.build/responsiveness-20260930/release-build-r1.log), [localization](../.build/responsiveness-20260930/localization-sync.log). 793 extracted / 934 retained English keys. Runs are separate from package checks. |
| Final native test compilation | **PASS**, [Debug](../.build/responsiveness-20260930/build-for-testing-debug-r3.log) and [Release](../.build/responsiveness-20260930/build-for-testing-release-r1.log). Twenty selected app-only methods compile; Finder case remains excluded. Compilation does not qualify execution. |
| Current app / DMG / PKG | Complete identity, universal slices, production signature/entitlements, payload/permissions and native installer/disk-image checks are recorded in [candidate](../.build/responsiveness-20260930/candidate.json) and [final binding](../.build/responsiveness-20260930/final-binding.json). No installation. |
| Resumed baseline GUI | **0.1.4 empty-state PASS** after explicit user clearance; [log](../.build/responsiveness-20260930/debug-empty-r2.log). Baseline workflow run exposed clipped controls and was stopped after timeout; [log](../.build/responsiveness-20260930/debug-workflows-r1.log). The table-only 0.1.5 attempt still failed reachability; [log](../.build/responsiveness-20260930/debug-workflow-r2.log). None qualifies final source. |
| Final native GUI / startup / accessibility / profiling | **BLOCKED/UNRUN**. [Latest log](../.build/responsiveness-20260930/debug-layout-r3.log) detected UserNotificationCenter and SecurityAgent before resize at 5.89s; both left untouched, owned processes stopped. [Blocker](../.build/responsiveness-20260930/desktop-blocker.json). Zero final-source GUI passes; no current startup, VoiceOver, Instruments, 500-file native metrics or Rosetta-app claim. |
| Providers / existing state / older systems / public release | Prior 0.1.4 adapter/state observations remain dated evidence for unchanged source: iTunes public GB lookup passed; Jikan HTTP 504; genuine TMDb/TheTVDB credentials and MusicBrainz contact unavailable to the qualification helper. Installed app remains read-only verified 0.1.1 (2); no replacement/upgrade. No minimum-OS/physical-Intel runtime, server ingestion, public signing/notarization or distribution acceptance. |

First model-helper attempts had wrong Settings helper names and failed compilation before execution; corrected r3 passed. Scan helper r1 initially overclaimed cleanup; r2 explicitly verifies it. Original failed/canceled GUI outcomes are retained. Test-enabled Release is preserved separately; a normal Release build restored exactly four production entitlements before packaging. No credentials/contact were invented; no unrelated dialog, real media/state, installed app or global toolchain setting was changed.

## Reproduction and next permitted step

Run package checks separately from `./scripts/build.sh -configuration Release`. Evidence helpers are `run-cancellable-work-probe.sh`, `run-native-probe.sh` and `run-scan-progress-probe.sh` under the evidence directory; root serializes their compilation. All use actual current source and disposable/in-memory fixtures. The 0.1.4 starting manifest and worker-before copy identify preserved baselines.

The user explicitly cleared the original interruption, then new dialogs appeared. The fresh clearance question remains pending: leave them untouched and do not resume desktop activity until the user clears them. After clearance, root can run explicitly selected app-only methods with `xcodebuild test-without-building`, first default/narrow action and row reachability, then complete synthetic workflows/audits/performance. Keep exact binary/source/configuration/result binding and stop on new unrelated dialogs. **Do not run `scripts/test.sh` or the Finder drop case.** Release test bundles have different signing/entitlement evidence from the packaged production app.

Local app is ad-hoc signed; PKG is unsigned/unnotarized. Installation, public signing/notarization, upload/publication/push and real-media mutation remain separate actions. Research, source review and headless passes do not establish market leadership or production acceptance.

## Candidate identity

```text
Version: 0.1.5 (6)
Executable: 16facb1395f23dff82ec0fdc3b69496bf480951f39c9bba2cbd0fdcd6abe8284
Source manifest: 6b147df03808815078cd3637db0148bd5d4c608eea8b5254c1ed6d6fbff60fbf
ReelFinch-0.1.5-Local.dmg: c7bcb800def633040d0e9ca62e1abb09535138f8ce6acd3e7866a692038284aa
ReelFinch-0.1.5-Local.pkg: 6abd74b541b5547c92c472f6f13edc71d15cfb5c96f2ceb6dcdb07b2fda54a4a
```
