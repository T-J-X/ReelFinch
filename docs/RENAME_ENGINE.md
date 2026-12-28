# ReelFinch rename engine

> Current scope: movies, TV/anime and music support in-place renaming or reviewed same-volume destinations, including explicitly planned missing library folders. [SCOPE_UPDATES.md](SCOPE_UPDATES.md) supersedes the original in-place-only contract below. Actual implementation evidence is recorded in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

## Comparing names and reviewing changes

**Preview Names** and **Review Changes** share the same association, naming and conflict checks. The preview can render unconfirmed hints. It returns display rows only. Review binds the generation, paths, directory evidence and canonical digest to the confirmed plan. Only that frozen plan can proceed to Apply. Cancelling during planning discards the partial work before preflight.

For a verified volume, each comparison rereads the immediate contents of every included primary file’s parent once, including entries omitted by the media scanner. An extra file, a directory named like a movie or a newly ambiguous subtitle can block the proposal. A listing never adds files to the selection. A changed source parent requires a rescan. On a volume without a stable identifier, Preview Names labels its scan-only result.

The planner checks for another video that matches a moving subtitle’s **current** name as well as its proposed name. Keep each IDX/SUB pair in one group with the same output folder and exact stem. A third half at either location blocks a move, even if the video stays put. Live preflight and the execution checkpoints repeat the association checks.

The worker builds one immutable view of the plan, including row positions, counts, paths and blockers. Changing the selection reuses it. A duplicate entry ID or invalid digest prevents Apply. Apply rechecks the generation, digest and exact reviewed root paths before handing the plan to the coordinator for live checks. Only recovery can reconcile a nonempty plan with no remaining file changes.

For new library folders, preflight indexes each missing destination by root and path components. A planned directory must be a prefix of a requested missing parent. This index answers only whether the folder is used. Live ancestor identity, destination, collision and volume checks still run.

## Companion ownership · 27 December 2026

Review and fresh preflight compare the original and projected owners of untouched, recognized companions in affected source and destination folders. Losing a unique owner, reassigning a subtitle or making its ownership ambiguous blocks the plan. An existing orphan or an already ambiguous suffix cannot establish a unique owner. Exact destination collisions still block Apply.

**Stop After Current Group** respects both complete filename dependencies and subtitle ownership. For a mixed-extension swap, an incoming track and any departing owner share one staging group. An arriving video also waits for all related outgoing tracks. Owner matching uses the same physical directory and exact stem bytes as the planner.

During Apply, a directory revision change triggers a fresh inventory. The check accounts for staged and published group members, prior completed moves and remaining sources. The executor checks both the full pending plan and the active group before deferring a later ownership conflict. Each exact grant, path spelling and directory identity can share one held directory handle inside the group. Every source still has its own handle.

Directory stamps help detect changes. They cannot lock out another writer. The executor rechecks the journal and named and open source after potentially slow listings. Exclusive publication still guards the last system call against replacement. A failure after a durable intent can require recovery. Prepared Undo and recovery keep their separate journal-based checks.

Validate each included subtitle independently. A long suffix blocks the group and keeps valid sibling proposals visible. The issue retains the source subtitle path. **Show in Workspace** selects its owning video. History and recovery continue to use journaled identities and paths.

## Cloud source changes — 26 December 2026

A fresh Apply rechecks companion ownership in existing target folders. Before staging a component, the executor checks all known target occupants. After each durable move intent it rechecks the named and held source, both parent directories and the journal binding. A rename still requires `RENAME_EXCL` and verified observations. Other processes can act between the last check and the syscall.

A new history header is flushed in a private `.pending` file and published exclusively as `.rflog` before media operations. An unpublished file never authorizes a move. Interrupted intents can be resolved by a later child operation. Observed file moves must match the preceding intent in schemas 1–3. Before executing a recovery preview, the coordinator rechecks the related journal family and operations on the same physical files. Undo needs the exact recorded final location. A completed recovery resolves its ancestors even when writing a compatibility marker was interrupted.

See the [cloud handoff](CLOUD_HANDOFF.md) for tested scope, native gates and retained evidence.

## Destination extension — 27 September 2026

Optional destination roots, exact parent addresses and planned-directory descriptors extend the original plan. Absent additions remain omitted from JSON so historical canonical digests are preserved. An existing destination has its actual parent identity; a missing destination may have no identity only when its exact path has a validated planned-directory descriptor anchored to an existing verified ancestor.

Read-only targeted discovery resolves requested paths and complete occupant names without scanning the whole library or creating folders. The app derives paths from confirmed metadata and the selected profile, reuses verified matching existing components, and freezes paths, grants, identities and new-folder lists in review. All relevant grants stay leased across planning/execution. Source and destination remain on the same qualified local writable APFS volume; cross-volume copying is unsupported.

Schema-3 journals retain the original reviewed plan/digest and record directory-creation intents and resulting identities separately. Exclusive `mkdirat` creates planned components before media staging; a directory appearing after review is not adopted. Verified directory outcomes must be durable before file moves start. Source staging and destination publication use exclusive descriptor-relative operations and synchronize affected directories. Schema-1/2 journals remain readable.

If creation succeeds but no identity outcome becomes durable, Continue cannot claim the folder by name. Before any media intent, source-only Restore can validate untouched original files and resolve the operation while leaving unknown folders untouched. Once media intents exist, recovery needs the durable directory identities. Validated Undo restores media paths and retains created directories. A batch is not a filesystem transaction; it may leave empty folders or partial media progress, and external source-replacement races retain the limitations documented below.

The sections below preserve the first implementation's architecture. Claims limited to one parent or forbidding directory creation are superseded only by the extension above.

Status: architecture contract for the first implementation. This document specifies behavior; it does not claim that the engine exists or has been tested.

## Scope and guarantees

The first release renames movie and television files and explicitly associated sidecars **within their existing parent directories**, with TMDb and TheTVDB as the first metadata catalogs. It preserves folder structure and does not move media into a new library tree, rename directories, transcode media, edit embedded tags, delete files, or rewrite file contents. Recursion is an explicit scan option. The selected root itself never changes.

Local, writable APFS volumes are the initial apply target. Other filesystems, network shares, File Provider placeholders, and unsupported volume capabilities can be inspected and previewed but remain unavailable for Apply until separately qualified. An external APFS disk is eligible while mounted and authorized. This deliberate scope avoids cross-volume copy/delete behavior and unknown server rename semantics.

The engine guarantees that its rename syscall will not replace an existing destination. It records each intended namespace mutation before attempting it, verifies the resulting identity, and reports partial work accurately. A batch is **not a filesystem transaction**: completed components stay completed when a later component fails, and restoration can itself fail. “Undo” is a new, validated batch, never a promise of atomic rollback.

Concurrent external writers remain a real boundary. Darwin's path-based rename API cannot atomically assert that the source still refers to a specified inode. Descriptor-relative access, immediate prechecks, and postchecks reduce and detect races; they do not provide a lock against arbitrary other applications. The UI should advise pausing downloads or library managers for the chosen files, and must never claim universal race-free source identity. Do not mutate a file detected as changing.

## Domain contracts

Use value types conforming to `Sendable` across isolation boundaries. IDs are persisted UUIDs, not array indexes. These are conceptual contracts, not a requirement to create one protocol per type.

| Contract | Required data and invariant |
| --- | --- |
| `FolderGrant` | Persisted security-scoped bookmark, opaque grant ID, display name, last verified root identity. A bookmark is permission, not proof of file identity. |
| `ScanRequest` | Grant ID, recursion setting, extension policy, and cancellation ID. It never supplies arbitrary destination paths. |
| `FileSnapshot` | Opaque item ID; root-relative components; original leaf spelling; parent identity; volume ID; device/inode; birth time where available; size; nanosecond modification time; link count; resource type. Original filesystem spelling must round-trip. |
| `ParsedMedia` | Movie/episode/unknown, extracted title/year, ordered episode numbers, season, part, edition, retained suffixes, parse warnings. Parsing is a hypothesis. |
| `MetadataSelection` | Media kind, selected title/year/order/language, episode values, normalized metadata revision, match-decision state, explicit overrides, and typed `MetadataProvenance`. A reviewed manual selection requires no catalog record. |
| `MetadataProvenance` | Enum `catalog(...)` carries provider ID, typed catalog record IDs, retrieved episode identities/order and retrieval evidence; `manual(...)` carries a local selection UUID, explicitly supplied values and their local revision. Manual provenance has no fabricated provider or catalog ID. Catalog-based edits retain original catalog provenance alongside explicit overrides. |
| `MediaGroup` | Primary file IDs and explicitly associated sidecar IDs. Group membership is visible and frozen when the plan is reviewed. |
| `NamingPolicy` | Version, typed token template, locale-independent sanitation rules, provider title language, optional edition/part behavior. |
| `RenamePlan` | Plan UUID and revision, scan identity, frozen selections/policy, source snapshots, exact destination leaf names, no-op rows, blocking issues, linked execution components, creation instant, canonical digest. |
| `RenameEntry` | Entry UUID, source item identity, parent identity, original leaf, destination leaf, group ID, and reason. Destination is one leaf component, never an absolute or relative path. |
| `ExecutionReport` | Per-entry verified outcome: unchanged, completed, not started, failed, or recovery required; operation ID; last durable journal sequence; user-actionable errors. |
| `JournalEvent` | Schema version, operation ID, monotonically increasing sequence, event kind, step ID, expected identity, parent/root identity, from/to leaves, timestamp, and integrity framing. |

Represent filesystem times as integer seconds plus nanoseconds, or another lossless integer encoding. Do not silently truncate precision through the default ISO-8601 encoder. Do not persist `hashValue`, locale-sensitive sort results, or raw credentials. A plan digest uses a defined canonical encoding and CryptoKit SHA-256; it is an integrity check, not an authorization token.

The deployment baseline is macOS 15.7+, matching `ARCHITECTURE.md`. Keep the language mode at Swift 6 and gate APIs newer than that deployment target. The inspected development toolchain is Swift 6.4 on a macOS 27 beta SDK; this does not raise the application's deployment target or establish compatibility with released macOS. The reusable engine lives in the local SwiftPM library; the checked-in Xcode application host supplies UI, sandbox entitlements, and platform integration.

Use the volume's stable UUID plus its persisted file identifier/inode and birth-time evidence for restart identity where available. `st_dev` is useful within an open session but is not stable across remounts; do not make a reconnected volume appear to contain entirely new media merely because its device number changed. Revalidate the selected root and volume together before mapping persisted identities. If reliable identity evidence is unavailable or ambiguous, block automatic recovery rather than falling back to a name-only match.

## Folder access and scanning

1. Obtain the folder through `NSOpenPanel` with directory selection. Enable App Sandbox and user-selected read/write access; bookmark support requires the app-scoped security-scoped bookmark entitlement. Read/write access applies only to the chosen scope.
2. Save the security-scoped bookmark in the app's private support directory. Resolve it on later launches, detect stale bookmarks, refresh while authorized, and verify the resolved root. A failed grant becomes a visible “Choose folder again” state.
3. Start security-scoped access before opening or enumerating the folder. Balance each successful start with a stop; hold a scope lease for the complete scan, apply, undo, or recovery operation. If access cannot be established, report the actual accessibility result and never infer permission from a stored path.
4. Open and retain directory descriptors for mutation. Traverse root-relative components with no-follow checks, verify each parent, and only pass single leaf components to rename operations. A normalized path-prefix string test is not containment validation. Never follow symlinks, aliases, or mount transitions discovered below the selected root.
5. Skip hidden files and directories, packages, symlinks, aliases, sockets, devices, and the engine's staging names. Show counts and relevant permission failures; do not silently present an incomplete scan as complete. Reject unusual filenames that cannot be round-tripped safely through the chosen Swift/POSIX bridge.
6. Enumerate regular files in bounded chunks off the main actor. Collect inexpensive filesystem properties first; do not read video content or hash entire movies during routine scans. Cancellation stops enumeration promptly and labels the result incomplete.
7. Exclude files with multiple hard links in v1 and identify duplicate resource identities. Detect cloud placeholders before operations that might download them; v1 does not download or apply changes to them. Read permission alone does not imply that a parent permits renaming.

Default scanning includes common video extensions and recognized sidecar types. The extension allowlist is configurable; a file extension does not establish that a file is safe or uniquely matched. Do not send whole paths, folder contents, or file bytes to providers as part of scanning. Provider requests begin only at the explicit match action under the provider privacy policy.

## Parsing, matching, and deterministic names

Parsing and formatting are pure functions. A metadata provider suggests records; only the local planner produces a filename. AI output cannot directly become a path, a shell command, or an execution instruction.

Default basename templates, before the engine appends an extension:

- Movie: `{title} ({year}){edition}{part}`.
- Episode: `{series} - S{season:02}E{episode:02} - {episodeTitle}`.
- Episode without a title: `{series} - S{season:02}E{episode:02}`.
- Multiple episodes: a complete output example is `Series - S01E02-E03 - First + Second.ext`, only after all listed episodes are resolved under the same provider episode ordering or explicitly supplied manual numbering. The `.ext` in this example represents the original extension appended by the engine, not a template token.
- Sidecar: reuse the new primary basename and preserve a recognized association suffix, for example `.en.forced`, then append the sidecar's own original extension to produce `New Name.en.forced.srt`.

Templates produce only a basename. There is no editable `{ext}` token: the engine appends the original file extension exactly once, preserving its spelling. Sidecar rendering appends its recognized association suffix and then its own extension exactly once; it never reuses the primary video's extension. Optional tokens own their surrounding separator, so a missing edition does not leave trailing punctuation. Missing required metadata blocks the row until the user selects metadata or supplies a manual value. Defaults do not add provider IDs to filenames; any optional provider-ID token must block for manual provenance instead of inventing an ID.

Templates are a small typed token language, not JavaScript, Swift, regular-expression replacement code, or shell interpolation. Reject unknown tokens and traversal components. Canonicalization is versioned: NFC-normalize newly produced title text, trim unwanted edge whitespace, replace `/`, `:`, NUL and control characters with a documented separator, collapse generated whitespace, and reject `.`/`..`, an empty name, or a staging-prefix name. Remove forbidden trailing spaces/dots for portability. Preserve source names verbatim in journals.

Calculate byte length against the directory's supported component limit, with reserved space for extension and suffix. If a name is too long, show a blocking issue and an editable short-title suggestion; do not silently truncate identities or introduce random numeric suffixes. Sort preview rows stably by root-relative path with a specified comparison and item-ID tie break. Repeating the same input, selections, and naming-policy version produces the same final destination leaves.

Recognize `S01E02`, `S01E02E03`, and explicitly bounded ranges such as `S01E02-E03`; reject ambiguous interpretations. Specials are season zero. Absolute anime numbering, DVD versus aired order, remakes, title aliases, and missing years need explicit metadata selection rather than a guessed conversion. Preserve `CD1`/`Part 1`, edition, and version distinctions when selected. Separate encodes of the same title must remain distinguishable or block as collisions.

Associate sidecars only through a known exact stem and recognized suffix grammar. The version 1 allowlist is `.srt`, `.ass`, `.ssa`, `.vtt`, paired `.sub`/`.idx`, and stem-matched `.nfo`, matching `PRODUCT.md`; preserve each original extension's spelling. Display attachments in the preview. If two primaries can own a sidecar, leave it unassigned. Artwork sidecars are outside version 1: both generic `poster.jpg` and stem-matched `Movie-poster.jpg` remain skipped images. Generic `season.nfo`, folders, and unrelated files are never silently attached. Changing a group's selection invalidates its old plan revision.

## Collision analysis and review

Inspect every directory entry in an affected parent, including files excluded from media scanning. Hidden files, directories, aliases, and unrelated files can occupy a destination. Build collision groups using the actual volume case behavior plus conservative Unicode canonical equivalence. Do not assume `String.lowercased()` models a filesystem. Unknown volume behavior blocks Apply; ambiguous equivalence can conservatively overblock rather than overwrite.

Classify each destination as unchanged, free, another selected source that will be staged, occupied externally, or conflicting with another planned destination. Case-only or normalization-only changes are real planned changes if the requested spelling differs; use a temporary leaf, even when lookup resolves both names to the same item. Verify stored directory-entry spelling after the final rename.

The preview shows current name, proposed name, metadata source, sidecars, and blocking reason. Explicit Apply commits the reviewed plan revision and its selected rows. Changes to templates, candidates, manual edits, file selection, or scan data invalidate that review. Provider responses arriving later cannot alter a committed plan. Unresolved or blocked rows are not silently dropped; the user may explicitly deselect them and review the resulting plan.

## Execution algorithm

Use a single `RenameCoordinator` actor for app-level exclusivity, with an operation state machine that rejects interleaving despite actor reentrancy. Run synchronous filesystem syscalls and journal I/O on a bounded dedicated serial worker, not the main actor or an unbounded number of detached tasks. One app instance owns a locked journal store; a second instance must not execute against it. Retain no-follow source descriptors while a component is active where practical.

1. Validate the committed plan, folder lease, local APFS eligibility, free journal storage, file and parent identities, source stability, destination occupancy, and exclusive-rename support. Reject changed inputs and return them for rescan. Parent descriptors anchor access if another application renames a directory; detectable relocation or loss of containment stops subsequent work and requires recovery.
2. Persist and flush an operation header containing the exact plan, root/bookmark reference, and identities. Create the journal exclusively in private app storage. Do not mutate any media if this durable header cannot be written.
3. Partition entries into connected components: destination/source dependencies, case-equivalent leaves, and media/sidecar relationships connect entries in the same parent. Different parents never participate in a rename cycle because v1 stays within directories. No-op entries do not participate.
4. For each component, assign unique `.reelfinch-<operation>-<step>.tmp` leaves. Record and flush each intended `source → temporary` step before calling `renameatx_np` with `RENAME_EXCL`. Do not use a preflight `exists` check followed by ordinary `FileManager.moveItem` as the safety boundary. Stage all component members before publishing any final destination. This handles swaps and longer cycles without clobbering sources.
5. After each syscall, verify the resulting file against its held descriptor and expected identity, and verify its parent. Persist and flush the observed outcome. A failed call or mismatched identity stops the component and the rest of the batch; inspect actual state rather than assuming a failed API had no observable effect.
6. After staging, perform each `temporary → final` step using the same write-ahead, exclusive-rename, verification, and flush protocol. A destination appearing after preview causes an error, never replacement or an automatic suffix.
7. Persist component completion, then continue. Mark the operation complete only when every selected entry has a verified final state and the completion record is durable. Return a per-row report.

`renameatx_np` and `RENAME_EXCL` exist in the inspected SDK and are available from macOS 10.12. Newer flags such as `RENAME_NOFOLLOW_ANY` and `RENAME_RESOLVE_BENEATH` must not be assumed available on the deployment OS merely because a beta SDK defines them. The baseline implementation relies on verified directory descriptors, no-follow traversal, and one-component leaves. If the filesystem rejects exclusive rename, stop; never fall back to an overwriting primitive or copy/delete.

Cancellation is accepted immediately but normally takes effect between components. Once a component has begun, finish it or enter recovery on error; explain “Finishing current group” in the UI. Do not propagate cooperative cancellation through the middle of a journaled step. Application termination requests offer to wait for this safe boundary. A force-quit is handled by recovery.

## Journaling, recovery, and Undo

Use a versioned append-only journal with length-delimited records and per-record integrity checks. A torn final record is ignored at its last verified boundary; earlier corruption blocks automatic recovery. Each record must be fully written and `fsync`ed before the next dependent filesystem mutation. Evaluate `F_FULLFSYNC` and directory synchronization during platform qualification and report failures; an unsupported flush is not proof of durability. Log creation and journal-compaction replacement also need their containing-directory persistence considered.

The guaranteed recovery target is process termination/crash on a qualified local filesystem. Sudden power loss, storage firmware, journal/media volumes losing different writes, and external changes can produce ambiguous states. Synchronize file and relevant directory metadata where supported, reconcile actual identities at restart, and never market this as a power-loss-atomic transaction. Keep unresolved journals and staging files until resolved; never sweep files merely because their names have the staging prefix.

On launch, open unresolved journals before allowing another apply to affected roots. Reacquire the grant; a disconnected disk becomes “Reconnect volume,” not an absent-file conclusion. Resolve each pending step by inspecting its original, temporary, and final leaves and their identities:

| Observation | Recovery behavior |
| --- | --- |
| Expected identity exists only at the recorded source | Step not observed as performed; offer the next reviewed recovery action. |
| Expected identity exists only at recorded destination | Step was performed even if its completion event was lost; journal reconciliation. |
| A verified participating source occupies an intended location within the same reviewed recovery component | Keep it in the component dependency graph and stage it before publishing destinations; never overwrite it in place. |
| A foreign item occupies an intended location | Preserve it; block the affected action and explain the conflict. |
| Identity absent, duplicated, changed unexpectedly, or parent unresolved | Mark ambiguous; do not infer by filename, size, or title and do not mutate. |

Recovery shows the exact remaining actions and offers Continue or Restore original names where feasible. Both choices use the same exclusive rename engine and journal their steps. Completed components and untouched components are distinct from the interrupted component. Recovery actions may partially succeed; report each result. Never silently discard evidence after a failed restore.

Undo is available from durable history for a completed or reconciled operation. Build a new inverse plan from current verified identities and original leaves, perform collision analysis, and require a fresh preview. Original destinations may be vacant or occupied by verified participating sources in the same inverse component; stage those sources using the normal dependency algorithm so inverse swaps and cycles work without overwriting. Missing media, changed contents, replaced files, original names occupied by foreign items, unavailable volumes, or newer dependent operations block affected entries. Do not run Undo against stale paths or use `UndoManager` alone as durable history. Renaming changes some filesystem timestamps; compare expected identities and content-relevant size/mtime, while accounting explicitly for the engine's own namespace changes.

## Error and privacy model

Expose typed failures: permission expired, volume unavailable/unsupported, file changed, identity mismatch, name invalid, destination occupied, journal unavailable/corrupt, quota/storage exhausted, and recovery required. Retain the underlying error code in local diagnostics while presenting the action the user can take. A generic “Rename failed” is insufficient after any mutation.

Journals necessarily contain filenames and relative paths; store them in private app support with restrictive permissions. Keep secrets in Keychain and out of plan digests, journals, logs, and exports. Normal logs use opaque item IDs; a user-triggered diagnostic export previews any paths it includes. History deletion may remove completed history, but must not remove unresolved journals or staging files. Details of provider requests and retention belong to the provider architecture.
