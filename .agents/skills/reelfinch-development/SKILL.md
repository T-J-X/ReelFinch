---
name: reelfinch-development
description: Maintain and polish ReelFinch's native macOS movie, TV/anime and music workflows, explicit catalogs, reviewed naming and library organization, safe execution, recovery and local packaging.
---

# ReelFinch development

Start with [AGENTS.md](../../../AGENTS.md), [the cloud handoff](../../../docs/CLOUD_HANDOFF.md), [the board](../../../docs/POLISH_WORK_BOARD.md) and [current evidence](../../../docs/IMPLEMENTATION_STATUS.md). Confirm the signed private review head and uncommitted work before editing the existing app and local package.

Use [PARALLEL_WORK.md](../../../docs/PARALLEL_WORK.md) to assign exclusive paths and [SKILLS.md](../../../docs/SKILLS.md) for the relevant snapshots. Inherit the active session model, permissions and tool limits. The [earlier production handover](../../../docs/PRODUCTION_POLISH_HANDOVER.md) documents Mac history.

## Read the contract for the assigned packet

| Packet area | Required routing |
| --- | --- |
| Import, workspace, Settings navigation, batch and accessibility | `swift-development`, `swiftui-specialist`, `swiftui-ui-patterns`; [QUICK_START.md](../../../docs/QUICK_START.md), [UX_SPEC.md](../../../docs/UX_SPEC.md), real views/models |
| Naming, parser, server profiles and confirmed metadata | Swift guidance; [MEDIA_SERVER_NAMING.md](../../../docs/MEDIA_SERVER_NAMING.md), [ORGANIZATION.md](../../../docs/ORGANIZATION.md), domain source and compatibility tests |
| Catalog identity, requests, cancellation and provenance | `swift-development`, concurrency guidance when relevant; [PROVIDERS.md](../../../docs/PROVIDERS.md), [PROVIDER_VERIFICATION.md](../../../docs/PROVIDER_VERIFICATION.md), [SECURITY_PRIVACY.md](../../../docs/SECURITY_PRIVACY.md) |
| Destination discovery, planning, grants and mutation/recovery | [RENAME_ENGINE.md](../../../docs/RENAME_ENGINE.md), [FILESYSTEM_VALIDATION.md](../../../docs/FILESYSTEM_VALIDATION.md), dedicated filesystem source/tests; independent safety review |
| Startup, split sizing, large-library rendering and refactoring | Relevant SwiftUI/performance references; [original failure notes](../../../docs/POLISH_HANDOFF.md), latest startup-repair evidence and the existing view boundary |
| Release bundle, paired icons, DMG/PKG and artifact verification | [INSTALLING.md](../../../docs/INSTALLING.md), [BRAND.md](../../../docs/BRAND.md), existing scripts; keep Xcode app host |
| Meaningful changed tests and acceptance evidence | `modernize-tests` for package-test work; [TEST_PLAN.md](../../../docs/TEST_PLAN.md), [POLISH_VALIDATION_BRIEF.md](../../../docs/POLISH_VALIDATION_BRIEF.md), current gate record |

Support macOS 15.7+ with Swift 6 complete concurrency. Gate newer APIs. Use `@MainActor @Observable`, immutable Sendable snapshots and the bounded filesystem worker; preserve stable row identity, cancellation, selection versus inclusion and native text undo. Avoid unchecked Sendable/detached-task workarounds.

## Preserve the current product and safety contracts

- Movies/TV use explicit TMDb/TheTVDB; anime also offers the user-selected Jikan/MyAnimeList catalog. Music uses iTunes/MusicBrainz with separate preferences and no fallback. iTunes/Jikan need no setup; MusicBrainz requires a real configured contact disclosed in its requests. Keys remain in Keychain.
- Jikan announced 1 October 2026 as its public API discontinuation date. Preserve that announced-date context for unavailable/timed-out requests without asserting an observed shutdown; manual metadata/naming remains available. Account-free Jikan/iTunes access denial must not imply a required user account. App error presentation uses the request's captured provider ID and preserves other typed errors, cancellation and stale-result guards.
- Catalog facts are candidates, never rename authority. Preserve exact episode/release/recording/track identity and missing fields. Jikan IDs/numbers remain entry-relative; require reviewed target-season mapping without inventing aired/DVD equivalence.
- Offline manual naming and batch Keep/Set/Clear work for all media kinds. Individual episode, track, disc and part facts remain unless explicitly edited. Metadata confirmation is not execution.
- Standard/Plex/Jellyfin/Custom naming is independent of catalog choice. Profiles generate leaf names; destination planning separately proposes the authorized hierarchy. Explain music tags, existing folders and episode-order requirements.
- Default is in-place renaming. Same-volume APFS file moves and reviewed missing descendant-folder creation are authorized. Recognize existing category/movie/show-season/artist-album paths without duplicate nesting. Moving existing directories, cross-volume copy/delete, NAS writes, tag editing, server connections, uploads and fingerprinting remain excluded.
- Import preserves selected-file boundaries and reviewed eligible companions; rescans cannot include unrelated siblings. Balanced scoped grants cover actual I/O and recovery. Skip ineligible files/symlinks/packages/hard links/cloud placeholders.
- Preview Names is read-only. Preserve full current/new names and paths in both workspace and frozen review, including companions and planned directories. Changed settings/files/metadata invalidate the plan; stale results cannot revive it.
- Revalidate identities, grants, volume, boundaries and collisions before exclusive no-overwrite writes. Preserve exclusive directory creation, durable identity binding before media movement, partial-progress journals, validated recovery and inverse Undo. Never adopt an appeared directory by path alone. Undo retains created directories.
- Preserve schema-1/2/3 decoding and canonical old movie/TV plan digests. Defaults can alter persistence; use legacy fixtures and meaningful recovery cases when contracts change.
- Keep the accepted detailed paired bird/variants and original artwork. No background helper or extra software is required. Local packaging remains ad-hoc/unsigned without public-release authority.

## Protect demonstrated runtime fixes

Keep the `LibraryView` GeometryReader at the native split allocation boundary, the stable 190-point comparison host, and explicit initial workspace open/reopen behavior. Read the original startup/comparison failure triggers before changing them. Preserve safe Observation initialization, modal cancellation and Finder-drop guards. File size alone is not a reason to rewrite the state machine or executor.

The 0.1.11 layout keeps title/Provider Setup and intrinsic pinned naming/order/metadata actions/batch reason outside a flexible catalog-only scroll area. Preserve its existing controls-height formula and two-row action fallback. Native minimum-window fit, four-action anime/non-Aired variants and complete catalog reachability require actual candidate-bound checks; source structure alone is not acceptance.

## Verify honestly and finish the assigned work

Use the [current commands](../../../docs/CLOUD_HANDOFF.md#required-mac-acceptance) for later Mac qualification. In the cloud, serialize `swift test --package-path Packages/ReelFinchKit` and `./scripts/check_portable.sh` with `debug` and `release`. Use offline transports and synthetic fixtures. Keep real media, credentials and original assets untouched.

Check both success and refusal paths. A filled movie ID is a draft. Remote images require consent and a matching catalog identity. Poster selection cannot change a plan. Return the changed paths, commands, results and unresolved gates. For guidance changes verify relative links, role files and authored manifest hashes. Reconcile any new signed head before handing the reviewed source to the owner. Continue independent work while signing is pending.
