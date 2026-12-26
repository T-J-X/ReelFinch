# ReelFinch validation plan

Status: acceptance criteria for implementation. No app build or test result is asserted by this planning document.

## Test environment

Use Swift Testing for domain and filesystem tests and XCTest only where UI automation requires it. Keep the initial app and test targets dependency-free. Run local SwiftPM library tests and build the checked-in Xcode application host, both in Swift 6 language mode with complete concurrency checking and a macOS 15.7 deployment target. Record Xcode/SDK/Swift versions so beta-SDK success is not mistaken for testing on the deployment OS.

All write tests use disposable temporary directories containing tiny synthetic media and sidecar files, never a user's real library. Unit tests require no accounts, network access, paid providers, generated API credentials, or full-length media. Provider behavior comes from versioned, sanitized fixtures and injected transport/clock interfaces. Live provider smoke tests are optional, explicit, and not release gates for offline logic.

Separate pure domain tests, real local APFS syscall integration tests, fake-filesystem fault tests, and UI workflows. A fake filesystem cannot qualify atomic no-replace behavior or real durability. Keep filesystem integration tests on a known local APFS volume and mark unsupported environments as skipped with a reason; a skipped safety gate cannot count as a release pass.

## Parsing and naming acceptance

Use table-driven tests to cover movies with and without years, remakes, punctuation, non-Latin text, accented/decomposed Unicode, emoji, specials, single/multiple episodes, multipart films, editions, and multiple encodes. Include ambiguous dates/numbers and unknown formats. Preserve ambiguity instead of silently choosing metadata.

| Case | Required outcome |
| --- | --- |
| Same input, provider selection, and policy version repeated | Identical final leaf names and canonical plan digest for the same plan fields. Operation UUIDs/timestamps are controlled when comparing full plan digests. |
| Missing required metadata or unknown template token | Blocking row issue; no partial or guessed destination. |
| Template contains `{ext}` | Reject the unsupported extension token; the engine alone appends the original extension, preserving spelling exactly once. |
| Complete manual movie/episode values with no provider identity | Produce a reviewable plan carrying manual provenance; no fabricated catalog IDs and no network calls. |
| Title contains `/`, `:`, controls, traversal text, or a staging prefix | Deterministic sanitation or explicit rejection; output remains one valid leaf. |
| Maximum component length with multi-byte text and sidecar suffix | Correct byte-aware rejection; no invalid UTF-8 or silent suffix loss. |
| Case-only change and NFC/NFD-equivalent names | Correct preview classification and staging requirement. |
| Multiple episodes or absolute episode number | Explicit ordering/mapping; unsupported ambiguity blocks. |
| Sidecar `.en.forced.srt`, stem-matched `.nfo`, or paired `.sub`/`.idx` | Correct shared stem and preserved recognized suffix; each sidecar keeps its own original extension exactly once. |
| Generic `poster.jpg` or stem-matched `Movie-poster.jpg` | Skip as images; artwork sidecars are outside version 1. |
| Competing primary stems | No automatic ambiguous attachment. |
| Extension case, Part 1/Part 2, edition and version | Preserved as specified; duplicate destination becomes a collision. |

Property tests can generate bounded filename components and assert: no path separators or NUL; stable normalization; extension preservation; byte-limit compliance; and repeatable output. Use a seeded generator so failures reproduce. Do not add a third-party property-test dependency for this.

## Planner acceptance

- Every directory entry is considered for occupancy, including excluded media, hidden files, directories, and symlinks.
- An unselected source that occupies a destination blocks that destination.
- `A → B`, `B → A` and three-way cycles form connected components and use unique temporary leaves.
- Sidecar relationships remain within one execution component; no-op rows do not cause accidental staging.
- Scan errors are visible; an incomplete scan cannot imply that an unseen destination is absent.
- Changing candidate, template, manual title, selection, or scan invalidates the reviewed revision. A late provider response cannot alter an executing plan.
- Selected unresolved rows block Apply; explicit deselection creates a new reviewable plan.
- Sorting and candidate ties are deterministic under different process locales and dictionary insertion orders.

## Filesystem safety acceptance

Test actual `renameatx_np(..., RENAME_EXCL)` behavior on local APFS before calling the engine safe to apply. Validate that bytes and identity remain associated with the intended item, using fixture hashes for assertions rather than routine full-media hashing in production.

| Scenario | Pass condition |
| --- | --- |
| Destination exists before Apply | Nothing replaces it; blocked row explains occupancy. |
| Destination is created after validation and before syscall | Exclusive rename fails; destination bytes and identity remain unchanged. |
| Two app operations start concurrently | Second operation is rejected/queued; actor reentrancy never interleaves mutations. |
| A second process opens the same journal store | Exclusive ownership prevents competing recovery/execution. |
| Source changes after preview | Precheck blocks; user must rescan/review. |
| Source is substituted between immediate check and rename | Postcheck detects mismatch, stops further work, preserves all available files, and reports recovery. The test must not falsely assert that Darwin can prevent this source race. |
| Parent renamed or replaced with a symlink | Descriptor anchoring prevents following the replacement; detectable parent/containment changes stop work. |
| Selected file is a symlink, alias, hard link, package member, or placeholder | Excluded or blocked under the v1 scope; no implicit dereference or download. |
| Two-way/three-way cycle, case-only rename, normalization-only rename | All final spellings correct; contents remain unchanged; no temporary leaves after success. |
| Sidecar step fails after primary stages | Exact partial state reported and retained for recovery. |
| Volume disconnected, permission revoked, disk full, or exclusive flag unsupported | Stop without an overwriting/copy-delete fallback; journal reflects verified actual state. |
| Unsupported filesystem/network share | Preview remains useful; Apply visibly unavailable. |
| Cancellation between components | No subsequent component begins; current component completes or has explicit recovery state. |

Qualify case-sensitive APFS as well as the default case-insensitive form before advertising both. Use an explicitly disposable test volume/image or an existing qualified CI environment; never reformat or remount user volumes. Until a platform configuration is qualified, report that gap rather than disguising a simulated result as filesystem evidence.

## Crash recovery and durability acceptance

Add injectable failure points around each journal write, flush, exclusive rename, verification, and completion write. Kill a helper test process at every boundary for a single rename, a cycle, and a primary-plus-sidecar component. Launch a fresh recovery process using the persisted journal; an in-memory fake restart is insufficient for the central recovery path.

Required kill points include: before header flush; after durable intent but before rename; after rename but before outcome; after outcome write but before flush; between staging members; between final members; after the final rename but before component/operation completion. Run both injected I/O errors and abrupt process termination.

At every restart, each original fixture's identity/content must be accounted for at an original, recorded staging, or final location, unless the test explicitly injected an external deletion. Existing foreign files must remain unchanged. Recovery must recognize completed syscalls with missing completion records, tolerate a torn final journal record, reject earlier journal corruption, and avoid duplicate execution. Repeat recovery to prove idempotent reconciliation.

Further cases:

- Journal header cannot be durably written: no media mutations occur.
- Journal becomes unwritable after a successful syscall: stop and recover from last durable intent plus observed state.
- Crash during recovery or Undo: the subsequent launch reconciles those steps too.
- Expected identity is missing, replaced, present at multiple locations, or on a disconnected volume: show ambiguous/reconnect state, make no guessed changes.
- A reconnected APFS volume has a different `st_dev`: use validated volume/file identity rather than treating device-number reuse as identity proof or automatic failure.
- Unknown journal schema or migration failure: retain evidence and block affected Apply; never delete history to recover startup.
- Attempt to delete history with an unresolved operation: refuse removal of the unresolved journal and staging evidence.

Process-crash tests establish only their tested failure model. Record actual journal and directory synchronization behavior; do not claim power-loss atomicity without separate destructive storage qualification. The product contract does not require that claim.

## Undo acceptance

A successful rename can be previewed and undone using current identity validation and original leaves. The inverse plan uses the same collision and exclusive-rename path. Test inverse two-way and three-way cycles: an original destination occupied by a verified source participating in the same inverse component is staged and restored safely. Original names occupied by foreign items, missing/replaced/modified media, dependent later operations, and revoked grants yield a clear blocked or partial result. No Undo action overwrites unrelated data or silently moves a newer item that happens to have the expected name. Successful Undo may update filesystem metadata timestamps; byte content remains unchanged.

## Providers, credentials, and offline behavior

TMDb and TheTVDB contract tests cover request construction, percent encoding, locale, media-kind filters, catalog IDs, episode ordering, pagination bounds, timeout, invalid/empty JSON, rate limiting/`Retry-After`, cancellation, expired credentials, server errors, and missing fields. Stub transport records outbound requests to assert that file contents, absolute paths, bookmarks, and secrets in logs are absent. Cache keys include provider, identifier/query, language, and relevant ordering; cache expiry uses an injected clock.

Test that one provider failure does not erase another provider's candidates or a user's chosen selection. Similar titles from different catalogs remain separate records. Manual metadata and naming work offline. Credentials are stored in Keychain through an adapter and never in preferences, plan/history JSON, analytics, or committed fixtures. A locked/unavailable Keychain has a recoverable UI state.

Verify one preferred catalog, initially TMDb, and one selected catalog per batch. A changed preference affects new searches only; existing selections retain their provenance until the user explicitly rematches selected rows. There is no hidden per-media default or automatic cross-provider request.

If AI suggestions are implemented later, fixtures must include invented identifiers, prompt-like filenames, invalid schema, excessive output, path traversal, and instruction text. All remain untrusted suggestions; only validated local selection/planning can produce a rename action. AI failure must leave manual and catalog-based matching usable.

## UI and accessibility acceptance

The first runnable build supports: choose a fixture folder, scan, inspect provider/manual matches, preview old/new names and sidecars, edit a proposal, deselect blocked rows, explicitly apply, inspect results, and preview Undo. Relaunch must expose an unresolved operation before another Apply to the same root.

Verify keyboard navigation, menu commands, focus after errors, VoiceOver row labels, multiline/truncated filename disclosure, light/dark appearance, increased contrast, reduced motion, and window resizing. Status and collisions must be conveyed in text and accessibility values, not color alone. Apply exposes the exact count of selected files including sidecars. “Done” is shown only for verified completion; incomplete scans and partial renames remain distinct.

Provider setup explains required credentials and privacy at the action that needs them. Canceling folder selection has no side effect. Canceling a match request does not erase a reviewed plan. A long operation shows useful progress and “Finishing current group” when cancellation is pending.

## Performance and release gates

Measure a synthetic 10,000-entry scan and preview, bounded provider concurrency, and large cancellation using Instruments or a reproducible timing harness. Record hardware, volume, SDK, duration, peak memory, and longest main-thread stall. Enumeration, parsing, network calls, journal writes, and rename syscalls must not run on the main actor. Virtualize the file table and batch observable updates; avoid a full directory rescan per row. Initial targets: cancellation acknowledged in the UI within 250 ms, and no engine-caused main-thread task longer than 100 ms. Tune measured targets before claiming performance.

Release requires: clean Swift 6 build; passing domain/provider fixture tests; passing APFS no-overwrite/cycle/recovery/Undo integration tests on each supported filesystem case mode; sandboxed app grant/bookmark smoke tests; and a documented manual accessibility flow. Test the minimum supported macOS and the current released macOS independently of beta development SDK checks. Live API tests, code signing/notarization, icon asset checks, and packaging are recorded separately when a distributable build is prepared.

Store concise results with exact commands and environment identity. Mark unrun gates as **not run**, unsupported environments as **blocked/skipped**, and failed gates as **failed**. Architecture review, a successful compile, and mocked syscall behavior do not substitute for mutation safety evidence.
