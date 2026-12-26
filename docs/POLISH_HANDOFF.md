# ReelFinch — complete cleanup and polish handover

Prepared **27 September 2026** for a new chat in `/Users/terry/Documents/ChatGPT/Renaming media`.

Suggested title: **Polish ReelFinch — Movies, TV, Music, Plex & Jellyfin**.

This hands over an existing implementation for a sustained product-polish and cleanup pass. [NEW_CHAT_PROMPT.md](NEW_CHAT_PROMPT.md) is the ready-to-paste first message. Writing these files has not created or dispatched a new chat.

## 1. User intent and authority

The user wants the next chat to “clean up everything and make it more polished” and establish that **movies, TV series, and music can all be added and named in ways Plex or Jellyfin understands**.

Earlier requests remain part of the objective:

- Use as many agents as helpful to finish efficiently.
- Provide drag and drop alongside normal file/folder pickers.
- Provide Plex and Jellyfin naming choices and setup guidance.
- Add music providers now, superseding the original movie/TV-only scope.
- Show a side-by-side comparison before Rename.
- **Finish without remaining UI tests**, after unrelated system password dialogs repeatedly interrupted testing.

The next chat should implement useful improvements autonomously, build the app and document actual results. It should not stop after an audit or seek another routine architecture approval. The GUI-testing pause remains active unless the user explicitly resumes it. Continue source work and non-GUI verification without waiting for desktop access.

## 2. Read order and document roles

| Need | Read |
| --- | --- |
| Current operating instructions | [AGENTS.md](../AGENTS.md) |
| New chat's first message | [NEW_CHAT_PROMPT.md](NEW_CHAT_PROMPT.md) |
| Delivered state and test limits | [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md), [EXTENSION_VALIDATION.md](EXTENSION_VALIDATION.md) |
| Exact naming matrix and source-inspected polish targets | [POLISH_NAMING_BRIEF.md](POLISH_NAMING_BRIEF.md) |
| Official server conventions | [MEDIA_SERVER_NAMING.md](MEDIA_SERVER_NAMING.md) |
| Evidence, commands, and acceptance checklist | [POLISH_VALIDATION_BRIEF.md](POLISH_VALIDATION_BRIEF.md) |
| Authorised extensions | [SCOPE_UPDATES.md](SCOPE_UPDATES.md) |
| Product, layers, native UI | [PRODUCT.md](PRODUCT.md), [ARCHITECTURE.md](ARCHITECTURE.md), [UX_SPEC.md](UX_SPEC.md) |
| Rename safety and recorded qualification | [RENAME_ENGINE.md](RENAME_ENGINE.md), [FILESYSTEM_VALIDATION.md](FILESYSTEM_VALIDATION.md) |
| Catalog contracts and evidence | [PROVIDERS.md](PROVIDERS.md), [PROVIDER_VERIFICATION.md](PROVIDER_VERIFICATION.md) |
| Domain and application state evidence | [DOMAIN_VALIDATION.md](DOMAIN_VALIDATION.md), [APP_STATE_VALIDATION.md](APP_STATE_VALIDATION.md) |
| Security, tests, decisions | [SECURITY_PRIVACY.md](SECURITY_PRIVACY.md), [TEST_PLAN.md](TEST_PLAN.md), [DECISIONS.md](DECISIONS.md) |
| Skills | [project skill](../.agents/skills/reelfinch-development/SKILL.md), [SKILLS.md](SKILLS.md) |

Current user instructions and scope updates override old exclusions. Source and evidence establish what exists and what ran; specifications describe intended contracts. [BUILD_HANDOFF.md](BUILD_HANDOFF.md) and [BUILD_PLAN.md](BUILD_PLAN.md) preserve the original architecture/build history. Their original no-code state is obsolete; do not regenerate the application from that brief.

## 3. Workspace, app and environment

The runnable development artifact is `.build/Xcode/Build/Products/Debug/ReelFinch.app`. The final extension build passed, as did strict code-signature verification and plist/project syntax checks. The app is sandboxed and locally ad-hoc signed. No public distribution, notarisation, App Store upload, Git push or release occurred.

Historical implementation testing ran on macOS 27.0 beta `26A428`, Xcode 27.0 `27A5252f`, Swift 6.4 `swiftlang-6.4.0.33.1`, Apple silicon. During this handover a read-only check found **macOS 27.2 `26B5091g`**, with the same Xcode/Swift versions and `/Applications/Xcode-beta 2.app/Contents/Developer` selected. No fresh build or runtime qualification was performed during this documentation task. The next chat must distinguish old evidence from results on the changed host.

Keep macOS **15.7** minimum deployment, Swift **6**, complete concurrency checking. A beta compile does not prove minimum-OS or Intel runtime compatibility. Recheck installed tools rather than silently installing Xcode or switching the global developer directory.

Git is an **unborn master**, with the complete implementation, tests, assets and docs untracked. These are valuable user files. Do not run `git clean`, reset them away, treat them as temporary artifacts, or replace them with a skeleton. Reuse this checkout. `.build` contains ignored validation evidence; a Git snapshot alone would not preserve it.

## 4. What already exists

| Area | Current implementation | Qualification |
| --- | --- | --- |
| Native workspace | SwiftUI split view, native table, inspector, toolbar, Settings, history and menus | Polish the existing app rather than replace its shell |
| Import | Choose Folder, Choose Files, folder and same-parent file drops | One active root; no multi-root queue |
| Movies | Filename parsing, manual fields, TMDb/TheTVDB candidates | Authenticated live access is unverified |
| TV | Series/episode metadata, season/episode mapping, explicit order and video sidecars | Exact numbering and series year matter |
| Music | Ten audio formats, manual fields, iTunes/MusicBrainz | No tag/content/artwork/lyrics mutation |
| Naming | Standard, Plex, Jellyfin and custom templates; three-media examples | Filename formatting alone does not guarantee server matching |
| Comparison | Current/New table columns and full paired panels in workspace/review | Stable host layout is a deliberate crash fix |
| Apply | Frozen plan, APFS checks, exclusive staged rename, durable journal | No batch-atomicity promise |
| History | Honest partial outcomes, recovery, validated Undo | Later edits/destination occupants can block Undo |
| Access/secrets | Security-scoped grants/bookmarks and Keychain | No administrator helper or broad disk entitlement |
| Verification | Domain/provider/filesystem suites and app-host scenarios | Final extension GUI checks remain incomplete |

Treat implementation, package tests, app build, GUI exercise, and actual Plex/Jellyfin server scans as distinct evidence. Do not collapse them into “fully tested.”

## 5. Desired coherent user experience

The main workflow should be easy to follow:

1. **Add media:** choose files, choose a folder, or drop supported files/a folder.
2. **Inspect the inventory:** see movies, TV episodes and music, with uncertainty and included counts made clear.
3. **Choose metadata:** enter it manually or explicitly search the appropriate selected catalog; review exact identity.
4. **Choose naming:** Standard, Plex, Jellyfin or Custom, with a useful current-media example.
5. **Compare:** full original/proposed filenames side by side, with companions and blockers visible.
6. **Rename reviewed files:** execute only the frozen plan, then report actual outcomes and offer History/Undo.

This is a design goal, not a requirement to add a wizard. Improve the existing workspace and contextual actions. Avoid unnecessary setup screens, competing primary actions, and different windows for each media type.

Movies, TV and music deserve equal discoverability. Audit empty states, toolbar help, icons, supported-file messages, candidate summaries, metadata labels and Settings for inherited video-only assumptions. A music user should not need to discover that a film-labelled action also accepts albums.

Selecting and including are separate. Selection inspects a row; inclusion controls the plan. Filtering does not silently exclude hidden rows. Imported subsets remain subsets through retries and rescans. Mixed libraries should not send music to a video provider or turn every item into whichever kind happens to be selected in one editor.

## 6. Metadata provider versus naming profile

A metadata provider answers “Which movie, episode or recording is this?” A naming profile answers “How should that reviewed metadata appear in the filename?” These choices are independent. Plex naming must not silently select TMDb or rematch an existing TheTVDB selection. Jellyfin naming must not require a MusicBrainz account.

| Media | Choices | Facts to preserve |
| --- | --- | --- |
| Movies | Manual, TMDb, TheTVDB | Title identity, year, provider, locale, confirmation |
| TV | Manual, TMDb, TheTVDB | Series identity/year, exact season/episodes, supported order |
| Music | Manual, iTunes, MusicBrainz | Artist, album/release, track/disc position, provider-specific identity |

iTunes is the initial music default and needs no setup. MusicBrainz needs a real contact URL/email in Settings for its request User-Agent. This is nonsecret contact information sent to that provider, not an API key. Never invent a maintainer contact, harvest one from the machine or implicitly send a personal address. TMDb/TheTVDB credentials belong in Keychain and are entered in the app.

Differentiate unconfigured, offline, rate-limited, no-results and ambiguous-results states. Give each a useful next action. Manual naming must remain available without credentials/network. Changing a preference should not rewrite the provenance of a confirmed row.

For music, the same recording may appear on several releases with different numbering. MusicBrainz recording, release and release-track IDs are distinct; iTunes track, collection and storefront also matter. Candidate display and deduplication must preserve these differences. Missing album/track facts stay unknown until resolved or entered manually.

## 7. Plex and Jellyfin naming contract

The detailed nine-cell media/profile matrix, exact current templates and edge cases are in [POLISH_NAMING_BRIEF.md](POLISH_NAMING_BRIEF.md). Official sources checked on 26 September 2026 are in [MEDIA_SERVER_NAMING.md](MEDIA_SERVER_NAMING.md). Check current official guidance before introducing a new convention.

Illustrative complete filenames, assuming the required metadata is known:

| Media | Standard | Plex/Jellyfin basic profile |
| --- | --- | --- |
| Movie | `Arrival (2016).mkv` | `Arrival (2016).mkv` |
| Episode | `Severance - S01E02 - Half Loop.mkv` | `Severance (2022) - S01E02 - Half Loop.mkv` |
| Single-disc track | `Example Artist - Opening Song.flac` | `01 - Opening Song.flac` |
| Known multidisc album, disc 2 track 3 | `Example Artist - Opening Song.flac` | `203 - Opening Song.flac` |

These illustrate rendering, not live responses. Plex and Jellyfin can share basic formats; do not invent a difference solely to justify separate labels. Edition/version conventions and guidance differ even when simple filenames match.

Preserve these details:

- Templates produce basenames, never paths; append the original extension exactly once and preserve its spelling.
- Server TV year means series premiere year, not the particular episode's air year.
- A contiguous set such as 1, 2, 3 may render `E01-E03`; episodes 1 and 3 alone must not imply episode 2. Server profiles currently block sparse sets.
- Specials keep catalog season-zero numbering. Do not guess DVD/absolute order from aired numbering.
- Plex editions use `{edition-…}` with the documented length limit. Jellyfin version grouping depends on an exact existing parent-folder prefix; a suffix alone cannot fix that folder.
- Split movie parts, editions and alternate encodes are distinct. Verify parse/render roundtrips.
- Server profiles visibly and deterministically sanitise problematic characters. Preserve meaningful Unicode within safe filename limits.
- Track numbers and disc prefixes come from exact release information. Do not invent a disc count or album artist to fill a token.
- Required missing fields block the proposal and offer a clear edit/search path. Empty punctuation and invented years are not substitutes.
- Reviewed video sidecars follow their group with suffix/extension preserved; shared artwork and music lyrics stay unchanged.

An appropriate existing library layout can be illustrated as:

```text
Media/
  Movies/
    Arrival (2016)/
      Arrival (2016).mkv
  TV Shows/
    Severance (2022)/
      Season 01/
        Severance (2022) - S01E02 - Half Loop.mkv
  Music/
    Example Artist/
      Example Album/
        01 - Opening Song.flac
```

ReelFinch does not create this tree. Users configure separate library types/roots in their server. Music matching, especially Jellyfin's, depends on embedded tags. Renaming cannot set track/disc tags, album artist or artwork. Explain these limits where they help a decision without adding a warning modal to every operation.

Optional provider IDs must be typed to the correct provider and item. An episode ID is not its series ID; a recording ID is not a movie ID. Current basic templates omit provider IDs. Folder-only annotations cannot be implemented by pretending a basename token renames a series directory.

## 8. Import and comparison polish

Import currently accepts one folder or audio/video files sharing one parent. A folder can scan recursively. File import validates/request grants for the parent and includes only imported primary files and explicitly reviewed eligible video companions. Other scanned siblings may be visible but stay excluded.

`MediaImport` validates at most 10,000 supplied URLs on the filesystem worker. It rejects ineligible paths, symlinks, packages, hard links and unavailable cloud entries. Narrow normalisation of macOS `/var` and `/tmp` ancestor aliases is not general symlink-following authority. Valid grants can be reused; stale/missing access needs the native panel. The import panel activates the app and is tracked for cancellation.

There are separate drop receivers for sidebar, workspace and inspector, with shared highlighting. Improve discoverability, accepted-type wording, hover state, busy-state behavior, cancellation and error explanations. Explain mixed-parent rejection directly instead of importing only an arbitrary subset or widening access. Multi-root support would need a separate plan/access design and is not required for this polish pass.

Keep both filenames selectable and accessible, with wrapping or usable scrolling for long names. Table truncation alone is inadequate. Workspace proposals are mutable working previews; final review displays exactly the frozen plan Apply consumes. Metadata/profile/file changes invalidate it rather than silently updating the confirmation.

Review should show changed/unchanged/blocked counts, companions and parent context. A conflict needs a corrective path. Do not add a redundant confirmation after the reviewed Rename action or allow Return in candidate search to rename files.

The comparison panel uses a stable **190-point host**, equal-width panes, wrapping and internal scrolling. For a nonempty workspace it remains present with placeholders before selection. Conditional insertion caused a macOS 27 AppKit split-view constraint loop; adding a height around the conditional content was insufficient. Preserve the stable structure unless a replacement is proved against the original failure.

## 9. Visual and interaction direction

Aim for a calm Mac file utility: native controls, clear table hierarchy, consistent spacing, legible names and restrained use of the existing accent. Retain the final swift-like bird asset; a new logo or generated mockup is not needed.

Review the complete experience:

- Empty state: three media kinds, files/folder/drop choices, short next-step explanation.
- Toolbar: discoverable import, catalog and naming actions without narrow-window crowding.
- Sidebar/table: stable counts/selection, readable names, clear inclusion, native sorting.
- Inspector: media-specific facts, provenance, missing-field actions and honest multi-selection state.
- Editor: correct movie/TV/music labels, numeric validation and no misleading field reuse.
- Candidate chooser: concise distinctions between remakes, episodes and release editions.
- Naming Settings: three-media examples, profile guidance, complete token help and actionable template errors.
- Results/history: honest partial/recovery states and discoverable validated Undo.
- Accessibility: useful labels/order, keyboard actions, semantic contrast and non-colour change indicators.

The default window is around 1180×760 with a 900×600 minimum view. Treat small-window usability as an acceptance goal requiring later-permitted UI verification. Standard materials are sufficient. Custom Liquid Glass/motion is optional, must be availability gated, and must not raise the minimum OS.

## 10. Source map

Paths below are relative to the workspace. Inspect source before editing; this table assigns responsibilities rather than promising every design feature is implemented.

| Area | Files |
| --- | --- |
| Lifecycle and commands | `ReelFinch/App/ReelFinchApp.swift` |
| Workspace and drop regions | `ReelFinch/Features/Library/LibraryView.swift` |
| Workflow state/orchestration | `ReelFinch/Features/Library/LibraryModel.swift` |
| Table and inspector | `LibraryTable.swift`, `LibraryInspector.swift` in that directory |
| Comparison/final review | `FilenameChangeView.swift`, `RenameReviewSheet.swift` |
| Manual entry/candidates | `ManualMetadataSheet.swift`, `CandidateSheet.swift` |
| History | `ReelFinch/Features/History/HistoryDetailView.swift` |
| Settings | `ReelFinch/Features/Settings/SettingsView.swift`, `ReelFinch/Services/SettingsModel.swift` |
| Import, grants, secrets | `ReelFinch/Services/MediaImport.swift`, `FolderAccessStore.swift`, `CredentialStore.swift` |
| Row presentation | `ReelFinch/Services/LibraryPresentation.swift` |
| Domain | `Packages/ReelFinchKit/Sources/ReelFinchDomain/Models.swift`, `FilenameParser.swift`, `NamingPreset.swift`, `NamingEngine.swift`, `RenamePlanner.swift` |
| Provider contracts/transport | `Packages/ReelFinchKit/Sources/ReelFinchProviders/MetadataProvider.swift`, `ProviderHTTP.swift`, `ProviderRequestLimiter.swift` |
| Catalog adapters | `TMDbProvider.swift`, `TVDBProvider.swift`, `ITunesProvider.swift`, `MusicBrainzProvider.swift` in Providers |
| Filesystem | `Packages/ReelFinchKit/Sources/ReelFinchFileSystem/Scanner.swift`, `FileAccess.swift`, `Contracts.swift`, `Preflight.swift`, `Executor.swift`, `Journal.swift`, `Recovery.swift`, `RenameCoordinator.swift`, `HistoryProjection.swift` |
| Focused package tests | `MusicAndPresetTests.swift`, `LegacyPlanCompatibilityTests.swift`, `AudioFileSystemTests.swift`, `MusicProviderTests.swift` under package Tests |
| UI tests | `ReelFinchUITests/ReelFinchUITests.swift`, `AdditionalUITests.swift`, `MusicAndImportUITests.swift`, `UIInterruptionGuard.swift` |
| Strings and assets | `ReelFinch/Resources/Localizable.xcstrings`, `Assets.xcassets`, `assets/` |
| Build helpers | `scripts/build.sh`, `scripts/run.sh`, `scripts/test.sh` |

At handover `LibraryModel.swift` is roughly 757 lines, `SettingsView.swift` 387, `LibraryView.swift` 352 and `SettingsModel.swift` 268. These are useful review boundaries, not proof they need splitting. Extract coherent responsibilities where clarity improves; do not spread one state machine across arbitrary helpers simply to reduce file length.

## 11. Contracts vulnerable to casual cleanup

**Profile persistence.** App `NamingProfile` offers Standard/Plex/Jellyfin/Custom; Domain `NamingPreset` defines actual naming rules. Custom templates retain their base profile's conventions, including sanitisation and edition formatting. Do not replace this with a cosmetic label or reset custom templates on launch.

**Generation invalidation.** Applying a profile updates three templates as one coordinated settings change. Intermediate observers are suppressed, then review is invalidated once. Provider/contact/locale/metadata changes also invalidate dependent work. Preserve generation guards so late scans/provider results cannot revive an old plan or overwrite manual edits.

**Observation initialisation.** An earlier build failed when observed properties were read before all stored properties were initialised. The current settings initializer computes local initial values and then assigns properties. Do not reintroduce reads of partially initialised observed `self`.

**Legacy encodings/digests.** Optional music metadata, template and preset fields preserve old canonical encodings when absent. Independent legacy JSON/digest fixtures protect existing movie/TV journals. Changing a default from absent to encoded can invalidate old recovery plans. Treat Codable/model changes as compatibility work.

**Media boundaries.** Audio and video remain distinct file kinds. Music selections cannot rename videos and video matches cannot rename audio. Audio groups are standalone; shared album files do not become video sidecars. Unknown provider facts remain unknown.

**Mutation enforcement.** Descriptor traversal, no-follow access, physical-root locks, identity revalidation, exclusive `renameatx_np`, durable journal ordering, staging and recovery each serve real failure cases. Do not rewrite these to make the executor stylistically resemble a view model. APFS remains the qualified mutation boundary.

**Provider networking.** Keep approved HTTPS origins, credential isolation, redirect denial, bounded responses, shared rate limits, retry rules, cancellation and cache scoping. Current limiter pacing is at least 1.05 seconds for MusicBrainz and 3.1 seconds for iTunes. A new helper bypassing it changes provider behavior.

**Scope lifetime.** Hold folder leases for actual I/O, including cancellation/recovery; do not tie them only to sheet visibility. Closing a view cannot terminate a writer in the middle of an unsafe step. Stopping a rename finishes its connected group and reports partial progress.

## 12. Known failures, fixes and unverified paths

### Workspace launch

On the prior beta host the app sometimes launched with menus but no window. Declarative default launch behavior plus disabled restoration did not fully solve it. Observing scene activation could not open a scene that never appeared. The final app observes the delegate's `applicationDidFinishLaunching` and calls SwiftUI `openWindow(id: "workspace")` once. Window → Show Workspace (Command-0) can reopen it.

The strict close → Command-0 reopen → close → terminate → ordinary relaunch scenario passed. Keep that distinction: a diagnostic that manually opens a window does not prove normal startup. Do not remove the explicit callback as redundant without exercising the original trigger on an authorised UI run.

### Comparison layout

AppKit reported excessive constraint-update passes around split-view minimum sizing. Conditional comparison insertion was replaced by the stable bounded host described above. The final focused run reached complete manual music entry and the exact Standard preview without that crash. That partial success is not a complete regression pass, especially on the newly updated host OS.

### Finder automation hazard

An early test activated Finder, allowing an existing large Finder window to cover ReelFinch. The generated audio fixture was copied into Documents rather than dropped into the app. Only that exact bytes-verified synthetic file was removed; no real media was changed. The revised test raises ReelFinch, checks source/target hittability and positions, and drags to a real workspace element. The final path has not passed end to end.

If GUI testing resumes, preserve those checks. Do not close/minimise the user's unrelated windows or infer a safe destination from guessed coordinates. All mutation checks must remain in isolated synthetic roots.

### External password dialogs

TernDrive first requested disk-format authorisation; later codesign requested an unrelated `MacNTFS-Personal` keychain. Neither was approved by ReelFinch automation. The user then explicitly stopped remaining UI tests. `UIInterruptionGuard` now fails on unexpected dialogs instead of letting XCTest's ordinary interruption handling interact with them.

Do not resume automation, click those dialogs, request a password or describe them as ReelFinch setup. ReelFinch requires no administrator helper. A generic request to polish does not overturn the explicit testing pause.

### Concrete source-inspection backlog

The naming agent identified these review targets; reproduce with narrow package/model evidence where possible before treating them as confirmed runtime defects:

- Renderer emits split-part `pt1`, while the parser recognises CD/Part forms: check repeated import/rename roundtrips.
- Movie edition/part values are not exposed as editable manual fields even though naming rules support them.
- `{discPrefix}` is implemented and used by presets but absent from parts of Settings token help/insertion UI.
- Manual TV kind is inferred from nonempty season/episode fields instead of passing explicit chosen kind; blank numbering can lead to Movie interpretation.
- Multi-episode title entry depends on a literal ` + ` separator and needs clearer guidance/structure.
- Blank total-disc input can preserve a previous value, so clearing a known count may not behave as users expect.
- Manual music reconstruction can lose storefront information while retaining release identity; review provenance consistency.

The detailed evidence and intended acceptance are in [POLISH_NAMING_BRIEF.md](POLISH_NAMING_BRIEF.md). Fix narrowly without inventing data, widening writes or rewriting provider identity semantics.

## 13. Honest validation baseline

The full extension package run passed **123 functions**: 57 Domain, 28 Providers, 38 FileSystem. A later focused run passed 11 music-provider tests, including one added contact-policy test. Combined this is **124 distinct passing functions**, with 29 provider functions in the final suite. There was no single full 124-function run at that checkpoint.

The real iTunes adapter passed public search and exact lookup in a temporary Swift probe. Final contact-configured MusicBrainz live access remains unverified; earlier HTTP schema research is not final adapter qualification. Live authenticated TMDb/TheTVDB calls also remain unverified.

The original movie/TV checkpoint had 90 package tests and eight native scenarios passing across corrected runs. These are historical results. Final extension UI evidence includes the strict window lifecycle and a partial music editor/Standard preview. Final music GUI Apply/Undo, Finder drop, preset persistence and complete regression remain unverified. Light/dark and minimum-window checks passed before the last comparison change.

No actual Plex/Jellyfin server scan, comprehensive VoiceOver audit, minimum macOS 15.7 runtime, Intel runtime, distribution signing or notarisation was completed. These limitations do not block authorised local polish; state them accurately.

Retain relevant artifacts:

- `.build/package-tests-extension-final.log`
- `.build/music-provider-tests-final.log`
- `.build/music-provider-live.log` and `.build/MusicProviderProbe.swift`
- `.build/app-build-extension-final.log`
- `.build/UITests-Window-Launch-Explicit.xcresult`
- `.build/UITests-Music-Stable-Layout.xcresult`

Failing/interrupted bundles remain evidence of failures, not passes. The [validation brief](POLISH_VALIDATION_BRIEF.md) gives exact commands, focused test suite names, artifact details and a full acceptance matrix. Use fresh log/result paths rather than overwriting the baseline.

## 14. Parallel agent plan

These are suggested roles for the new chat, not assumptions that prior agent sessions survive. Dispatch bounded tasks with exclusive file ownership and agree shared contracts before consumers implement against them.

| Role | Ownership | Deliverable |
| --- | --- | --- |
| Coordinator | Integration, Xcode project/configuration, status, final build | Coherent app and accurate completion |
| Domain/naming | Domain sources/tests | Three-media rules, roundtrips and legacy compatibility |
| Providers | Provider sources/tests/evidence | Exact identities, capabilities, setup/error behavior |
| App state/import | LibraryModel, SettingsModel, import/access services, presentation mapping | Inclusion, cancellation, provenance, invalidation |
| SwiftUI presentation | Library/Settings/History views excluding model files | Consistent native workflows and comparison |
| Validation/review | Read-only cross-layer review; assigned test files | Meaningful evidence and unrun-check list |

Only one owner edits `Localizable.xcstrings`; other agents send requested string changes. Only the coordinator edits the Xcode project. Serialise builds using shared derived data. Only one agent may control the desktop if UI tests are later resumed. Avoid two agents changing the same model while each believes it owns “integration.”

Earlier implementation roles were domain, providers, filesystem, app_model, ui, app_validation and safety_review. Their knowledge is recorded in source/docs; the next chat need not depend on those sessions being available. Use extra agents for genuine independent work, not duplicate audits.

## 15. Skills for this pass

Start with the authored [reelfinch-development skill](../.agents/skills/reelfinch-development/SKILL.md). [SKILLS.md](SKILLS.md) maps bundled skills and provenance. Load relevant references progressively.

| Task | Skill |
| --- | --- |
| Any Swift implementation | `swift-development` |
| SwiftUI state/environment/selection | `swiftui-specialist` |
| View decomposition and Observation ownership | `swiftui-view-refactor` |
| Native composition/bindings | `swiftui-ui-patterns` |
| Cancellation/isolation/service tasks | `swift-concurrency-expert` |
| Layout churn/table update performance | `swiftui-performance-audit` |
| SDK 27-specific behavior | `swiftui-whats-new-27`, checked against actual SDK and minimum OS |
| Meaningful Swift Testing improvement | `modernize-tests` as needed; retain XCTest for XCUITest |
| Concrete entitlement/signing-settings issues | `audit-xcode-security-settings` |
| Deliberate motion/glass work | `apple-motion-feel` and relevant Liquid Glass skills |
| Later-authorised desktop capture | `screenshot`; loading it does not resume paused GUI work |
| Maintaining authored skills | `skill-creator` from the available catalog |

The SwiftPM packaging skill is a reference, not permission to replace the Xcode host. Do not import unrelated PXEase, privileged-helper, Metal/game, React, Figma, iOS simulator or web workflows. A copied skill cannot make absent tools callable. Do not install dependencies merely because a reference mentions them.

Vendored skill snapshots retain their source hashes. Keep project corrections in the authored skill/docs and update only their manifest entries. Do not silently edit generic snapshots or global skill installations.

## 16. Recommended implementation sequence

### A. Establish the real baseline

Read source/current evidence, inspect Git/toolchain and allocate ownership. Account for the macOS update. Identify specific friction or correctness gaps, separating inspection findings from reproduced failures. Start useful implementation after a concise plan; do not spend the chat writing another plan.

### B. Make the three-media workflow consistent

Improve import/empty-state copy, media-specific entry/provider choices, profile examples, exact candidate identities and paired comparison. Make missing metadata and setup failures recoverable. Keep manual workflows available and inclusion stable.

### C. Tighten naming behavior

Use the nine-cell matrix and source-inspected backlog to check parsing/rendering, fields, profiles and edge cases. Fix demonstrated gaps with focused tests. Preserve numbering, sanitisation, extension/sidecar behavior, profile persistence and stale-plan invalidation. Do not add advanced features instead of making the basics clear.

### D. Simplify where it helps

Remove proven duplication/dead code, extract coherent components and reduce unnecessary observation. Reconcile strings/docs. Preserve startup/layout fixes, access lifetime, concurrency and journal compatibility. Avoid an architecture rewrite for aesthetic reasons.

### E. Validate and deliver

Run focused checks for changed behavior, then a full package suite and actual app build after integration. Inspect signature/entitlements/resources when affected. Keep GUI checks unrun while the pause applies. Record exact commands, environment, passes, failures and limitations in current status plus a concise polish-results document.

Completion means an improved local app and clear guidance for adding movies/TV/music, selecting metadata, choosing profiles, comparing names and renaming safely. It does not require publication or server connectivity. If an interaction remains unverified without automation, name the specific check rather than claiming a pass or discarding completed work.

## 17. Scope boundaries and tempting shortcuts

Do not add automatic network matching on drop, silent provider fallback, hidden inclusion changes, overwrite options, folder-moving templates, tag writes, fingerprinting, art downloads, server connections, NAS mutation or new catalog integrations as a substitute for polish. The current four providers cover the requested media kinds.

Do not lower compatibility, remove sandboxing, replace Keychain with preferences, hide MusicBrainz contact setup, dismiss an unrelated password prompt or test on real media for a faster screenshot. Do not erase logs, unresolved journals, user preferences/windows or another process's fixtures to make validation easier.

Preserve the working app, improve its ordinary workflows, fix supported shortcomings and leave evidence that another chat can assess.
