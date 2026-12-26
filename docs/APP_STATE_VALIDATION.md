# Application state integration notes

This records the app-model implementation and a source audit on 26 September 2026. It does not replace the central build and UI-test results in `IMPLEMENTATION_STATUS.md` and `BUILD_RESULTS.md`.

The 27 September [polish results](POLISH_RESULTS.md) supersede the original manual-edit and candidate-presentation details below. That pass adds pure validated drafts, per-episode titles, qualifier/disc-count clearing, preserved music storefront, stale-candidate and late-cancellation guards, and pending imported leaves across rescans. A non-GUI probe verifies Settings model persistence and template behavior. Native GUI verification remains paused; see [current status](IMPLEMENTATION_STATUS.md) for precise evidence.

## Implemented state boundaries

- `LibraryModel` and `SettingsModel` use main-actor Observation. Filesystem calls and app-support reads/writes run through bounded dedicated workers; provider requests use their asynchronous adapters.
- Model-owned tasks survive individual sheet/view lifetimes. Apply consumes the exact frozen coordinator-issued plan. Inclusion, metadata, provider, language, order, template and scan changes invalidate its generation. Settings lock while Apply runs.
- Row IDs are carried across scans using volume/inode/birth identity. Scanning publishes batched results, ignores callbacks after the scan finishes, and coalesces row derivation so only one pending full snapshot is processed. Display filtering and sorting are cached outside view bodies.
- Selection and inclusion are independent. Matching never runs on folder selection. Provider candidates require explicit selection; manually corrected kind and episode numbers feed later catalog resolution. Original catalog provenance, requested/actual language, URLs and explicit overrides are retained.
- Folder grants store security-scoped bookmarks and verified root identity. Stale bookmark replacement waits for matching root identity. Every complete I/O job holds a balanced scope lease. Apply and history operations separately revalidate filesystem identity through the engine.
- Credentials and TVDB session tokens use Keychain; only presence/status reaches observable presentation state. Credential removal cancels active catalog work and invalidates provider sessions. Connection tests are explicit actions using a fixed public movie or music query; they do not inspect a media library.
- Cancellation during mutation signals the filesystem cancellation token and waits for a durable group boundary. Application termination can await the same model task.

## Music, naming profiles and file imports

The subsequently authorized extension adds audio files without changing their bytes or embedded tags. Manual music review records title, artist, album, album artist, release year, track, disc and total disc count. Provider selections preserve release-specific identity and track position; candidate identities include release/track/disc information so two editions of the same recording remain distinct choices.

Video and music provider preferences are separate and visible. New installations select TMDb for video and iTunes for music. MusicBrainz is an explicit alternative requiring an in-app contact email or URL for its User-Agent policy; the contact is ordinary preferences data, disclosed as sent to MusicBrainz. A request failure never changes providers. Contact edits invalidate the previous MusicBrainz client and cached responses. Matching checks the selected provider's supported media kinds before searching.

Standard, Plex and Jellyfin profiles populate movie, episode and music filename templates. Custom template edits change the profile label to Custom while retaining the selected base convention for range and disc numbering. Every change invalidates the frozen preview. Examples render on a bounded worker, and profile/template preferences persist across launches. These are filename conventions; the app does not reorganize folders or write audio tags.

Finder drops and Choose Files use the same import validator. One folder or regular supported media files sharing a containing folder are accepted. Symbolic links, aliases, package paths, hard links, dataless cloud placeholders and unsupported files are rejected. The validator balances temporary scopes for the dropped URLs; a file URL is never treated as permission to enumerate its parent. An exact active folder grant can be reused, otherwise the native folder panel confirms access to the containing folder.

For file imports, scanning still discovers siblings for collision and sidecar review, but only the explicitly imported primary filenames become included. Newly discovered siblings remain excluded on later rescans. Associated video sidecars enter only through the domain planner's reviewed group closure. Cancelling the import dismisses its panel, and stale request generations cannot install a later result. The validator canonicalizes only macOS's verified `/var` and `/tmp` system aliases; it does not resolve arbitrary dropped symbolic links.

## Recovery audit

`installPreview` preserves the exact value returned by the coordinator, including its digest; it does not reconstruct recovery plans. Preflight findings remain separately visible and block confirmation.

An interrupted operation can require journal reconciliation after every filename already reached its destination. `canApplyPreview` permits an issue-free, digest-valid, nonempty recovery plan containing only unchanged entries. Its action reads **Confirm Reconciliation**. Ordinary all-unchanged rename plans remain disabled. The review sheet uses this model gate, and the filesystem executor can record completion and resolve the related journal without moving files.

Corrupt history records with no usable entries expose diagnostic text and disable automatic Undo/Recovery. Evidence is retained by the filesystem layer.

History projects each entry's durable journal outcome into Completed, Unchanged, Not Started, Failed or Needs Recovery. An original interrupted record that was resolved by a later recovery operation retains its historical outcome with an **Interrupted** label. Planned names are separate from the last recorded filename. That recorded filename is evidence at the journal boundary, not proof of the file's current location; recovery and Undo still revalidate actual filesystem identity.

## Synthetic app-host crash qualification hook

Debug builds accept `--ui-testing --ui-test-session <UUID> --ui-fixture --ui-interrupt-after-first-rename`. All three mode flags must be present, and the execution plan must belong to the newly registered synthetic fixture grant. Only then does the first filesystem `afterRename` event terminate the process with exit code 87, after the durable intent and before the outcome record. Release builds contain no interruption gate.

The fixture manifest preserves its grant ID across launches and prevents recreation of original filenames after renaming. Relaunching the same test session without the interruption flag exposes the interrupted history for normal reviewed recovery. The test session has separate app-support storage, UserDefaults and Keychain service. This hook never auto-confirms metadata or bypasses the final review.

## Verification and remaining limits

A separate integration build completed successfully with:

```sh
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -configuration Debug \
  -derivedDataPath /tmp/ReelFinch-AppModelCheck CODE_SIGNING_ALLOWED=NO build
```

That build preceded the final recovery-gate, Settings and crash-test additions. Consult the central results for the final signed app build and app-host tests; this document does not claim those later changes passed from the earlier build alone.

- No live provider credential or network success is established by source integration. Credentials must be configured in the app, never in chat or source.
- Candidate search supports an edited title; year, media kind and episode mapping can be corrected through Manual Metadata before a catalog lookup. Separate refinement controls in the candidate sheet are not implemented.
- Reviewed row metadata lives in the current workspace session. Journals persist the exact applied metadata; uncommitted row edits are not restored after relaunch.
- Keychain, sandbox bookmarks, minimum-OS execution and UI behavior require actual app-host evidence. A no-signing build or package-test pass alone does not establish them.
