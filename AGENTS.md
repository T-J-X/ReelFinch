# ReelFinch agent instructions

## Mission and current baseline

Work from the verified signed parent in the [cloud handoff](docs/CLOUD_HANDOFF.md). Recheck `T-J-X/ReelFinch`, `main`, the review head, PR comments and the local diff before editing. Preserve the signed history, original files and assets. Never clean, reset or overwrite someone else’s work. Keep one isolated worktree for the active project.

Use the existing `ReelFinch.xcodeproj`, `ReelFinch/` and `Packages/ReelFinchKit/`. Target macOS 15.7 and Swift 6 with complete concurrency checking. Treat all older Mac builds and desktop permissions as historical. The current work is cloud-only source review with synthetic fixtures. Keep real media, live accounts, desktops, installed state and global tooling untouched. No paid fallback, publication, deployment or billing changes.

Keep online artwork opt-in. Use only the reviewed catalog’s genuine image references or an explicitly chosen local image. Keep API credentials in the user’s provider settings and Keychain. Preserve manual editing and offline naming when a service is unavailable.

## Read order

1. This file, [current handoff](docs/CLOUD_HANDOFF.md), [ownership and tasks](docs/POLISH_WORK_BOARD.md) and [verification](docs/IMPLEMENTATION_STATUS.md).
2. `docs/PARALLEL_WORK.md`, `docs/SKILLS.md` and `.agents/skills/reelfinch-development/SKILL.md`.
3. Current task sources, plus `docs/QUICK_START.md`, `docs/ORGANIZATION.md`, `docs/MEDIA_SERVER_NAMING.md`, `docs/PROVIDERS.md`, `docs/RENAME_ENGINE.md` and `docs/INSTALLING.md` as relevant.
4. `docs/POLISH_HANDOFF.md`, `docs/POLISH_NAMING_BRIEF.md`, `docs/POLISH_VALIDATION_BRIEF.md`, `docs/WORKFLOW_VALIDATION.md` and earlier validation records for original failure triggers and historical evidence.

Current user instructions and scope updates override older exclusions in snapshots. Specifications describe contracts; source and recorded commands establish implementation and verification. Files mentioning tools do not make those tools available.

## Authorized product scope

- Keep the native SwiftUI Dock/window app, narrow AppKit bridges, normal application menus and optional persistent menu-bar item. No web frontend, Electron, menu-bar-only replacement or project generator.
- Treat movies, TV/anime episodes and music as first-class import, identify, manual/batch-edit, compare and rename workflows. Source belongs on the left; Metadata & Naming is central; Destination and the obvious review/rename action are near the footer.
- Search movies and TV through **TMDb or TheTVDB** and music through **iTunes or MusicBrainz**. Keep separate choices with no fallback. Public Jikan requests are disabled. Preserve reviewed MyAnimeList matches and manual editing. iTunes needs no account. MusicBrainz requires the user’s real contact URL or email in its User-Agent. Keep credentials in Keychain and out of chat, source and logs.
- Preserve exact provider movie, episode, release, recording and track identity. Jikan numbers/IDs belong to the selected MyAnimeList entry; retain raw source identity and require reviewed target series/year/season/episode mapping. Never silently convert anime numbering or label it as verified aired/DVD order.
- Manual/offline naming and custom templates must work for all media kinds. Missing facts stay unknown and required fields block a proposal. Batch Keep/Set/Clear preserves individual episode/track/part facts by default.
- Keep provider selection distinct from **Standard/Plex/Jellyfin/Custom** naming. Explain folder, episode-order and embedded music-tag requirements; correct filenames do not prove server identification.
- Default is rename in place. The user explicitly authorized **same-volume file moves** and answered **“Create missing folders if they don't exist.”** Reviewed missing movie/show-season/artist-album descendants may be created beneath a granted destination. Recognize existing library hierarchy without duplicate nesting; ambiguous choices block the proposal.
- Preserve current/new names and full paths in both workspace and frozen review, including eligible companions and every proposed new directory. Preview Names is read-only; filename hints do not confirm metadata or approve execution.
- Import one folder or supported files from one parent. Include only selected primary files and their reviewed eligible video companions; rescans must not add unrelated siblings.
- Keep the accepted detailed navy swift/light ivory icon, paired dark composition, seven alternate Dock palettes and original artwork provenance. Use `docs/BRAND.md`. Alternate choices affect the running Dock icon; Finder uses the bundled icon.
- **Excluded:** server connections/configuration, moving/deleting existing directories, cross-volume copy/delete, NAS/SMB mutation, tag writing, media uploads, fingerprinting, transcoding, duplicate deletion, watch folders, telemetry and automatic catalog conversion. Future feature ideas require an explicit scope decision when they exceed this contract.

## Safety and persistence invariants

- Scanning, metadata search, preview and template editing never mutate media.
- Apply consumes an immutable, reviewed plan. File/settings/metadata/destination changes invalidate it; cancellation and stale-result generations remain explicit.
- Revalidate grants, identities, boundaries and collisions immediately before each write. Use exclusive no-overwrite primitives; check-then-move alone is insufficient.
- Writes require qualified local writable APFS and the same volume. Scanning another filesystem does not authorize mutation there.
- Eligible inputs are supported regular files beneath the grant. Skip symlinks, packages, hard links, unavailable files and unhydrated cloud placeholders.
- Exclusive directory creation and durable identity outcomes precede media moves. Never adopt a folder that appeared later just because its path matches the plan.
- Operations can partially complete. Preserve per-operation durable journals, honest partial progress and recovery. Undo is a new validated inverse operation, can be blocked by later changes, and retains created directories.
- Preserve schema-1/2 journals, schema-3 directory journals, old movie/TV JSON encodings and canonical digests. New defaults may be persistence changes; `LegacyPlanCompatibilityTests` and recovery fixtures guard these contracts.
- Maintain balanced security-scoped access for all actual I/O, including cancellation/recovery. Never erase real preferences, Keychain items, grants, journals, history or app-container data to simplify testing.
- Use synthetic disposable fixtures for mutation checks. The user's real media, including the Silo folder, remains **read-only** even when filesystem access is available.

## Implementation and parallel ownership

Use `@MainActor @Observable` UI state, immutable `Sendable` snapshots and actors only for mutable ownership. Filesystem work uses the bounded dedicated worker, not the UI or cooperative executor. Avoid unchecked Sendable or detached-task workarounds. Preserve stable row identity, native text undo, selection versus inclusion and cancellation.

The user requests coordinated parallel work. Use one main orchestrator with narrow worker packets and independent review. Follow `docs/PARALLEL_WORK.md`: one owner per file, agreed shared contracts, and explicit handoff before ownership changes. The coordinator initially owns `LibraryModel.swift`, `SettingsModel.swift`, `ReelFinchApp.swift`, `Localizable.xcstrings`, the Xcode project and integration evidence. Serialize shared derived-data builds and all permitted desktop work.

Use the active account’s selected model and runtime limits for every role. The orchestrator coordinates independent workers and a read-only reviewer. A project role or skill cannot provision a tool, add capacity or authorize desktop activity. Follow [the current skill routes](SKILLS.md).

Before changing layout, read the handoff's failure notes. Preserve **all three** current protections: the `LibraryView` split-column `GeometryReader` allocation boundary, the stable **190-point comparison host**, and the explicit initial `openWindow` callback/reopen behavior. Preserve safe Observation initialization and Finder-drop guards. Do not remove these as stylistic cleanup without proving the original failure trigger.

## Verification and production acceptance

The coordinator serializes builds. Run these checks from the project root in the cloud.

```sh
swift test --package-path Packages/ReelFinchKit
./scripts/check_portable.sh debug
./scripts/check_portable.sh release
```

Use the [Mac acceptance procedure](docs/CLOUD_HANDOFF.md#required-mac-acceptance) later on a separately authorized host. Do not run `scripts/test.sh` or `scripts/run.sh` in this workflow. Apple SDK compilation, SwiftUI, VoiceOver, Keychain, ImageIO, live providers and transactional APFS checks each need their own evidence.

Record exact commands, candidate version/hashes, host/toolchain, real outcomes and unrun/blocked gates in `docs/IMPLEMENTATION_STATUS.md`. Keep one current-candidate gate record so historical passes cannot qualify changed code. Fix meaningful failures and verify the affected behavior; do not manufacture pass status or endlessly repeat checks already sufficient.

Hand off a reviewed source patch, exact parent and candidate tree, target branch, SHA-256 and test evidence privately for owner-local GPG signing. Keep working on independent checks while signing is pending. Reconcile any changed upstream head first. No owner impersonation, key export, push, merge or release from this workflow.
