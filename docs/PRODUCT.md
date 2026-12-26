# ReelFinch product specification

> Scope update: the user subsequently authorised audio/music renaming with MusicBrainz and iTunes, drag-and-drop files, and Plex/Jellyfin naming presets. See [SCOPE_UPDATES.md](SCOPE_UPDATES.md). Original exclusions of music below are superseded; tag editing, server integration and folder moves remain outside this extension. Actual implementation evidence is recorded in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

Status: the native app and subsequent movie/TV/music extension are implemented. Current evidence and limits are in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md). The next cleanup/polish pass is described in [POLISH_HANDOFF.md](POLISH_HANDOFF.md); its media/profile acceptance matrix is in [POLISH_NAMING_BRIEF.md](POLISH_NAMING_BRIEF.md). Remaining specification items are requirements, not claims that every interaction is verified.

## Outcome

Select a folder, see its eligible media files, choose a metadata provider, review proposed names, and rename the selected files with a useful recovery history. The app should be comfortable for a person organising an existing film/TV library without requiring a command line.

## Main workflow

1. Choose a folder through the system panel, or drop a folder and validate access. Recursive scanning is a visible option, on by default. Existing folder structure is preserved.
2. Show scanned files immediately with current name, relative folder, guessed kind, and status. Scanning does not contact a provider or rename anything.
3. Choose TMDb or TheTVDB and a language. Explain what search information is sent; configure credentials in Settings if needed. Start matching explicitly.
4. Review suggestions, distinguish suggested from user-confirmed matches, resolve ambiguous titles/years/seasons, and override individual rows. Provider IDs and episode ordering are retained with the match.
5. Choose a naming preset or edit a constrained token template. Preview original and proposed names, sidecars, unchanged rows, and conflicts.
6. Select ready rows and choose `Rename N Files`. The action operates only on that reviewed plan. Progress, cancellation, and partial completion have explicit states.
7. Review the result in History. Undo validates the original destinations and current file identities before acting.

## Version 1 capabilities

| Area | Required behavior |
| --- | --- |
| Media | Movies, episodic TV and music; supported video/audio extensions and safely associated video sidecars |
| Providers | TMDb/TheTVDB for video; iTunes/MusicBrainz for music; explicit independent preferences and provenance |
| Offline | Parse filenames, manually choose/edit metadata, preview/apply/undo without an account |
| Matching | Title, year, movie/series distinction, season/episode identifiers, explicit episode order |
| Naming | Standard/Plex/Jellyfin/custom movie/TV/music templates, validated tokens, Unicode, preserved extensions and video-sidecar language/flags |
| Safety | Review, no overwrite, conservative collision detection, durable journal, recoverable partial batches |
| Mac integration | Native folder panel, sandbox bookmarks, Keychain, menus, Settings, keyboard access, VoiceOver |
| History | Local operation records, result details, validated undo, interrupted-operation recovery |

Representative supported video extensions: `mkv`, `mp4`, `m4v`, `mov`, `avi`, `webm`, `mpg`, `mpeg`, `ts`, `m2ts`, and `wmv`. The allowlist is data owned by the scanner and tested. Other files remain visible as skipped when useful; do not infer that a supported filename means its payload has been validated. Video decoding is unnecessary.

Sidecars: `.srt`, `.ass`, `.ssa`, `.vtt`, `.sub`/`.idx`, and stem-matched `.nfo` may move with an explicitly reviewed media group. Preserve suffixes such as `.en.forced` and keep paired VobSub files together. Do not edit NFO contents, generic `poster.jpg` files, or shared folder artwork.

## Naming examples

| Input | Reviewed proposal |
| --- | --- |
| `Arrival.2016.1080p.BluRay.mkv` | `Arrival (2016).mkv` |
| `Severance.S01E02.1080p.mkv` | `Severance - S01E02 - Half Loop.mkv` |
| `Severance.S01E02.en.forced.srt` | `Severance - S01E02 - Half Loop.en.forced.srt` |

Examples illustrate output shape, not verified provider responses. Preserve technical qualifiers through optional tokens when the user wants them; show extension preservation and sanitisation in preview. Missing required metadata blocks the row; it never produces invented episode titles or an unexplained empty segment.

## Explicit exclusions

No media upload, AI matching, photo organisation, embedded metadata/tag writing, transcoding, folder renaming/reorganisation, cross-directory moves, duplicate deletion, continuous watching, Plex/Jellyfin server integration, or cloud account. Music filename renaming is in scope; music folder organisation and tagging remain excluded. Do not create empty controls for excluded future features.

## Release acceptance

Both catalog adapters pass recorded-fixture contract tests; live smoke tests are recorded when credentials are available. A user can complete the full folder → preview → rename → undo workflow with synthetic movies, TV episodes, and sidecars. A forced interruption between any journaled filesystem step produces an honest recoverable state. Collision, stale-plan, read-only-folder, unavailable-volume, and credentials failures preserve files and explain the next action.

Keyboard-only and VoiceOver operation reach all primary actions. At least 10,000 fixture entries can be scanned with incremental results and responsive UI; record measured duration and memory on the test machine rather than advertising an unmeasured speed target. The same folder cannot receive concurrent rename jobs from multiple windows/processes.
