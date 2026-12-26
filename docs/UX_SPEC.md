# ReelFinch — Native macOS experience

> Scope update: the user subsequently authorised audio/music renaming with MusicBrainz and iTunes, drag-and-drop files, and Plex/Jellyfin naming presets. See [SCOPE_UPDATES.md](SCOPE_UPDATES.md). Original exclusions of music below are superseded; tag editing, server integration and folder moves remain outside this extension. Actual implementation evidence is recorded in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

Status: original UI specification, with the app and music/import/naming extensions now implemented. Read [POLISH_HANDOFF.md](POLISH_HANDOFF.md) for the current three-media polish direction and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for evidence. Older single-provider/video-only descriptions below are superseded by [SCOPE_UPDATES.md](SCOPE_UPDATES.md). Requirements here are not proof that every described interaction has passed validation. Preserve the user instruction pausing GUI testing.

## Product promise

**Choose a folder. Find the right titles. Review every change. Rename with a way back.**

ReelFinch is a normal macOS application with a Dock icon and a resizable main window. Its first version handles movie and television video filenames, including clearly associated subtitle sidecars. It leaves file contents and folder structure intact. It supports multiple metadata providers behind one consistent matching and preview experience.

The user selected Movies and TV with both TMDb and TheTVDB in the first release. Each integration must respect its current credential and licensing requirements. Manual matching and filename templates remain useful without credentials or an internet connection. AI naming providers belong to a later extension; no nonfunctional AI control appears in the initial product.

The default task is renaming files within their existing parent directories. Moving libraries into new folder layouts, downloading artwork into a library, transcoding, deleting duplicates, music tagging, and photo management are outside the first version.

## Design direction

Use the visual density and clarity of Finder, with the calm review workflow of a file comparison tool. The interface should feel like a Mac utility, not a dashboard in a web wrapper.

- Standard system type, semantic colours, native selection, system spacing, SF Symbols, and standard toolbar materials.
- Restrained teal accent from the ReelFinch icon; no accent tint on every surface.
- Current and proposed filenames stay legible. Use selectable text and a monospaced treatment for filename details; do not use a monospaced font for the entire interface.
- The inspector and candidate chooser use text metadata in the first release. Poster fetching is a future, separately opted-in feature.
- System chrome adapts to newer macOS releases. No custom Liquid Glass layers or bespoke animations are required. Any later custom effect must be availability gated and preserve the macOS 15.7 baseline.
- Use honest status text such as “Ready”, “Needs review”, and “Name conflict”; confidence is never communicated by colour alone.

## Window structure

Use a SwiftUI `NavigationSplitView` for the sidebar and main content, a native `Table` for the file collection, and a standard inspector for row details. The initial app has one workspace window plus Settings and auxiliary sheets. This keeps one visible plan authoritative and avoids accidental competing operations on the same folder. Services still enforce one writer independently of the UI.

Target a comfortable initial size of approximately 1180 × 760 points. Support at least 900 × 600 points by collapsing the inspector and sidebar; never hide the rename action, error summary, or selected folder solely because the window is narrow. These are initial layout targets, to be validated on the actual system rather than fixed pixel artwork.

```text
┌ ReelFinch ──────────────────────────────────────────────────────────────────────┐
│ Choose Folder…   Provider ▾   Match   Template ▾   Search       Inspector         │
├────────────────┬───────────────────────────────────────┬────────────────────────┤
│ WORKSPACE      │ Movies                                 │ Selected file          │
│ All Files   28 │ /Volumes/Media/Movies                  │                        │
│ Needs Review 3 ├───┬────────────────┬───────────────────┤ Current name           │
│ Ready       22 │ ✓ │ Current Name   │ Proposed Name     │ Proposed name          │
│ Conflicts    1 │ ✓ │ …              │ …                 │                        │
│ Skipped      2 │ ✓ │ …              │ …                 │ Match • provider • ID  │
│                │   │ …              │ …                 │ Choose Match…          │
│ HISTORY        │   │                │                   │                        │
│ Today          │   │                │                   │ Episode / format       │
│ Earlier        │   │                │                   │ Associated subtitles   │
├────────────────┴───────────────────────────────────────┴────────────────────────┤
│ 28 files · 22 ready · 3 need review · 1 conflict            Review 22 Changes…    │
└─────────────────────────────────────────────────────────────────────────────────┘
```

### Sidebar

The Workspace section contains All Files, Needs Review, Ready, Conflicts, and Skipped. Counts refer to the current scan and update as results arrive. Filters change what is visible, not which files are included in the plan. Do not silently exclude filtered-out rows.

History lists recent rename transactions, with a distinct interrupted-operation badge where necessary. Selecting a transaction shows its actual outcome, original/new paths, timestamps, and recovery or undo availability. “Clear History…” must never remove unresolved recovery records or the journal for an operation in progress.

### Main table

Default columns are Include, Current Name, Proposed Name, Status, and Match. Optional columns include Provider, Folder, Media Kind, Year, and Size. Native column resizing, sort descriptors, multi-selection, keyboard navigation, and context menus should work. Preserve selection and scroll position as matching results update.

Selection and inclusion are separate concepts: selecting a row inspects it, while its inclusion checkbox decides whether it enters the preview. A “Select All” command selects rows; an “Include Selected Files” command changes inclusion. The footer always reports the number included across every filter.

Rows have stable session identities independent of current or proposed path. Renaming, sorting, filtering, and editing a title must not reconstruct the row identity or discard focus. A computed current file URL is not a safe identity for a renaming application.

### Inspector

The inspector contains:

1. Current and proposed names, with changed segments emphasized accessibly.
2. Movie/series title, year, episode identity and ordering where applicable.
3. Provider name, stable catalog ID, match status, and “Open on Provider” if a valid provider URL exists.
4. A brief explanation of the match evidence, such as title/year agreement or an explicit episode number; do not invent statistically meaningful confidence percentages.
5. “Choose Match…” and explicit metadata override fields, with reset-to-provider behaviour.
6. Selected template and a resolved token preview.
7. Associated sidecars and suffixes that will be preserved.
8. Specific validation messages and their corrective action.

Multiple selected rows display a count, shared editable settings, and bulk inclusion actions. Never show one file's metadata as though it represents all selected files.

## Primary workflow

### 1. Choose a folder

An empty workspace displays the icon, a short explanation, and “Choose Folder…”. The standard folder picker grants the sandbox access. A dropped folder uses the same acquisition and validation path; if the dropped URL lacks persistent permission, open the folder picker at that location. An inaccessible recent folder offers “Grant Access…” rather than silently switching paths.

The initial scan includes subfolders. Show this default in the folder summary and allow “Include Subfolders” to be changed before rescanning. Ignore hidden files, package contents, and symbolic-link traversal by default. List unsupported entries in a scan summary, with an explanation; never misreport them as renamed or failed.

Scanning is local and read-only. Show the folder, file count as it grows, progress when the total is known, and Cancel. A user can inspect already discovered rows during scanning. Cancelling retains the results already found but clearly marks the inventory as incomplete until resumed or rescanned.

Do not send network requests merely because a folder was selected. Matching begins with an explicit Match action. Explain next to provider configuration that title/year/episode search terms are sent to that provider, while file contents and complete local paths remain local.

### 2. Select a provider and match

The toolbar provider picker lists configured providers and a “Manage Providers…” item. An unconfigured provider is visible with “Set Up…” and does not masquerade as connected. Store credentials in Keychain; only masked credential fields and connection status appear in Settings.

Settings stores one preferred metadata provider, initially TMDb. Each batch shows one explicitly selected provider; the user may override it or explicitly search selected rows with another configured provider. Do not silently send the same query to every provider. A changed preference or toolbar selection applies to new searches. Existing matches and their provenance remain unchanged until the user explicitly rematches the affected rows.

Matching displays progress and supports cancellation. Network failures are isolated per request; already reviewed matches remain valid. Rate limiting shows a retry time where available. An expired credential points to the relevant provider settings. Cancellation is a normal state, not an error alert.

A strong match may preselect a candidate and appear as a labelled suggestion in the final preview. Reviewing and applying that exact plan accepts the suggestion without requiring a separate candidate-chooser step. This does not allow an ambiguous match into the plan or merge match-decision state with plan approval.

Ambiguous candidates enter Needs Review and are excluded from rename until resolved. The candidate sheet supports editable search terms, year/type refinement, catalog title/year/ID, and a clear “Use This Match” action. Television candidates must include a selected series and an explicit episode mapping and order. Specials, alternate episode order, or multi-episode files remain unresolved when the catalog cannot provide enough information. Manual entry remains available: show “Manual” provenance, require the values used by the selected template, and do not fabricate provider or catalog IDs.

### 3. Choose a naming template

Provide a short preset menu:

| Preset | Example |
| --- | --- |
| Movie | `Arrival (2016).mkv` |
| Television | `Severance - S01E02 - Half Loop.mkv` |
| Television, no episode title | `Severance - S01E02.mkv` |

Custom templates use a documented allowlist of tokens, token insertion controls, and a live example. They produce only the basename before the extension, never an absolute path or directory traversal expression. There is no editable extension token. The engine appends the original extension exactly once, preserving its spelling; for a sidecar it inserts the preserved association suffix before that sidecar's own original extension. Missing required tokens, path separators, unusable names, and collisions appear inline. The preset examples above show complete output filenames, including these engine-appended extensions.

Preserve language, forced, and accessibility subtitle qualifiers when a sidecar association is unambiguous: `Original.en.forced.srt` becomes `New Name.en.forced.srt`. A sidecar which could belong to more than one video is left unchanged and called out for review. Group inclusion is visible; a user can see exactly which companion files enter the plan.

Changing the template or metadata invalidates the previous preview and creates a new revision. Never silently change the target names of an already displayed confirmation.

### 4. Review the exact changes

“Review N Changes…” opens a review sheet with the exact current → proposed names and parent folders, grouped with associated sidecars. It shows the included count, unchanged count, and blocked count, and offers “Back” and **“Rename N Files”**.

The review contains a frozen plan revision. Any source change, folder-access change, template edit, or stale scan invalidates that revision and returns the user to an actionable state. Revalidation occurs immediately before execution. A conflict in any included item blocks that plan; the user may fix or explicitly exclude the item and review the smaller plan.

No overwrite button is provided. Name collisions identify the existing file or colliding planned row. Files already at the desired name are “Unchanged” and do not inflate the rename count. On filesystems that cannot distinguish the proposed names, show the conflict even when their text differs by case or Unicode form.

The review sheet is the confirmation step. The Rename button should not be followed by an identical redundant confirmation alert. It is never the default action of the candidate-matching sheet, and pressing Return in search must never rename files.

### 5. Apply and report

During a transaction, the footer and progress sheet show real progress and disable actions that could alter its plan. “Stop After Current Group” requests cancellation at the next completed connected-group boundary, showing “Finishing current group” while it waits. It must not imply that earlier changes will automatically disappear. An interrupted transaction follows the recovery behaviour of the file engine, with the UI reporting actual committed/restored/unresolved outcomes.

Keep file operations out of view tasks: closing a sheet must not detach or terminate the writer. If the user quits during a transaction, offer to wait or stop at a safe boundary. Sudden application or system termination is handled by the persisted journal on the next launch.

On completion, show actual renamed, unchanged, skipped, and failed counts, “Show in Finder”, and “Review Undo…”. Never use an all-success banner when any operation remains unresolved. A transaction that stopped after only some files were renamed remains visible in History.

### 6. Undo and recover

History's “Review Undo…” produces a new inverse plan. It revalidates that the renamed files are still the same files and that original destinations are either vacant or occupied by verified participating sources in the same inverse dependency group. The engine stages those participating sources to support inverse swaps and cycles. Foreign occupants and changes made by other applications are visible blockers. Undo does not overwrite, reconstruct deleted content, or claim to restore edited media bytes.

After relaunch, any unfinished journal appears before new overlapping writes. Show “Review Recovery…” with observed file locations, completed operations, and the available recovery action. If access has expired or a volume is disconnected, offer Grant Access or Retry. Preserve the journal and explain unresolved files rather than guessing or deleting evidence.

## Settings

Use a native Settings window with General, Providers, Naming, and Privacy panes.

| Pane | Contents |
| --- | --- |
| General | Include subfolders default, supported file type preferences, reveal results preference, recent folders management |
| Providers | TMDb/TheTVDB setup, Keychain credential replacement/removal, connection test, preferred provider, catalog language, TV order where supported, attribution/licensing links |
| Naming | Presets, custom token editor with examples, title language, explicit punctuation policy |
| Privacy | Description of transmitted search fields, local cache controls, exportable redacted diagnostics, resolved history retention |

Do not add analytics or cloud accounts. “Remove Credential” removes that Keychain item and invalidates its authenticated session. “Clear Cache” does not delete rename journals or recovery records. Provider branding and acknowledgments belong in an accessible About/attributions view as required by current terms.

## States and copy

| State | Visible text/action |
| --- | --- |
| No folder | “Choose a folder to start.” / Choose Folder… |
| No supported files | “No supported video files found.” / Choose Another Folder… |
| Folder unavailable | “This folder is unavailable.” / Retry or Grant Access… |
| Scanning | “Scanning… 184 files found” / Cancel |
| No provider credential | “Set up TMDb to search its catalog.” / Set Up… |
| Matching | “Matching 18 of 42 files…” / Cancel |
| Offline | “The provider is unavailable. Your reviewed matches are saved.” / Retry |
| Ambiguous match | “Choose a title before renaming.” / Choose Match… |
| Name conflict | “Another file already uses this name.” / Inspect Conflict |
| Stale preview | “Files changed since this preview.” / Refresh Preview |
| No changes | “These files already use the proposed names.” |
| Interrupted operation | “A previous rename needs attention.” / Review Recovery… |

Technical diagnostics belong behind a disclosure or in a redacted export; users should see a concrete consequence and the next available action first.

## Commands and accessibility

Use menu commands as the source of keyboard shortcuts, with focus-aware enablement and consistent toolbar actions.

| Command | Shortcut |
| --- | --- |
| Choose Folder… | ⌘O |
| Find/filter table | ⌘F |
| Select All visible rows | ⌘A |
| Settings… | ⌘, |
| Toggle Sidebar | ⌃⌘S |
| Toggle Inspector | ⌥⌘I |
| Match Included Files | ⇧⌘M |
| Review Changes… | ⇧⌘R |
| Review Undo Rename… | ⌘Z when rename history owns focus; preserve normal text undo in fields |
| Cancel/dismiss noncommitting work | Escape |

Do not assign a global shortcut that bypasses the final rename preview. Keyboard users must be able to choose a folder, configure a provider, resolve a match, review changes, apply, and inspect history without a pointer.

Every icon-only button has a useful accessible label. Table rows announce current name, proposed name, inclusion state, and validation state. Progress announcements are coalesced so VoiceOver is not flooded. Changed filename segments use more than colour. Respect increased contrast, reduced transparency, reduced motion, right-to-left layout, system appearance, and text accessibility settings. Tooltips supplement labels rather than replacing them.

## UI data flow and performance

- Explicit `@MainActor @Observable` models own UI state; the root owns them using private `@State`. Value state remains local when it does not need reference semantics.
- Services are injected at the composition root. Feature views receive narrow values or their persisted row models. They do not reach through a global collection to find each row.
- Scan and provider services publish batched updates; do not perform filesystem enumeration, decoding, template expansion, or large sort/filter work in `body` or on the main actor.
- Derive displayed collections only when inputs change. Stable IDs and prepared row values keep large tables usable.
- `.task(id:)` may own candidate-search requests, which are cancelled when their query changes. A transaction's lifetime belongs to the application service, not the view hierarchy.
- One enum models mutually exclusive sheets. No parallel booleans that can present preview, candidate picker, and recovery at once.
- Use localizable string resources and string catalogs for user-facing copy, including plural file counts. Provider content and filenames retain their original values.

## Acceptance scenes

Capture and verify these with generated fixture folders, never by modifying the user's media library:

1. First launch; no credentials; folder selection and cancellation.
2. A folder containing movies, nested TV episodes, subtitles, unsupported files, and a symlink.
3. Candidate resolution, catalog switch, missing credentials, offline retry, and rate-limit state.
4. A preview containing a duplicate target, a case-only rename, an unchanged name, and an ambiguous sidecar.
5. Apply a valid plan, inspect history, and undo it; confirm fixture bytes are unchanged.
6. Relaunch with an interrupted transaction and review recovery.
7. Keyboard-only navigation and VoiceOver labelling at the minimum window size in light and dark appearance.
8. A 10,000-row fixture inventory with scrolling, sorting, filtering, and progressive matching remaining responsive. Record the hardware and measured behaviour before making performance claims.

The build may refine spacing and presentation after running the app. Preserve the workflow invariants: explicit provider choice, exact preview, no overwrite, truthful partial outcomes, and validated recovery.
