# Production-polish results — 30 September 2026

Current verified delivery is **ReelFinch 0.1.7 (8)**; use [current status](IMPLEMENTATION_STATUS.md) and [final native results](FINAL_NATIVE_ACCEPTANCE_RESULTS.md). The candidate-specific evidence below is historical.

Historical **0.1.2 (3)** results. The current **0.1.3 (4)** usability delivery and gates are in [native usability results](NATIVE_USABILITY_RESULTS.md) and [implementation status](IMPLEMENTATION_STATUS.md).

**ReelFinch 0.1.2 (3)** is the current local Release delivery. Use the recommended `.build/Installers/ReelFinch-0.1.2-Local.dmg`, or the alternative `.build/Installers/ReelFinch-0.1.2-Local.pkg`. Both contain the same verified universal app. Quit an older copy, drag the DMG app to Applications and choose Replace. See [installation instructions](INSTALLING.md) and [exact candidate evidence](IMPLEMENTATION_STATUS.md).

## Implemented improvements

- Provider Setup and Provider Settings open **Providers**; Templates and Naming Guidance open **Naming**. Generic Settings retains the current session tab. Routes do not change saved preferences or invalidate a frozen review.
- **Search Catalogs** uses one workspace/menu gate and explains selected versus included targets. Empty, skipped and stale targets cannot start a search. Setup applies only to catalogs needed by the actual targets. Relevant missing setup is visible; manual metadata stays available offline. Jikan/iTunes remain account-free, and catalogs never silently fall back.
- Batch editing explains homogeneous groups and mixed/unknown/stale blockers without changing inclusion or numbering. **Load Folder/Files** and **Review Changes…** are consistent across workspace and menus.
- Catalog details show exact provider, recording/release/track IDs and known disc/track positions; missing facts stay unknown. Search cancellation/retry guidance is explicit. Anime source IDs/numbers stay separate from renewed target mapping review.
- Destinations show exact selected paths and actionable ambiguity/blocker guidance. Frozen review includes current/new paths, companions and every proposed folder; final actions distinguish rename, move and restoration.
- History shows recorded completed/unchanged/not-started/verification counts and partial/resolved/inspection states. Recovery/Undo checks current identities before changes; recorded paths are historical observations. Undo retains created folders and may be blocked by later changes.

The native Dock/window app, paired artwork, all three startup protections, immutable plans, grants, exclusive filesystem writes and schema 1/2/3 recovery contracts are retained. Package sources/tests and bundled icon assets are unchanged. No media-server connection, tag editing, cross-volume transfer, existing-directory move or automatic catalog conversion was added.

## Actual verification

- Full current package suite: **258 functions passed** (147 Domain, 40 Providers, 71 FileSystem).
- Actual isolated model probe: search/setup/selection/inclusion/stale/batch/modal cases and Settings routing preserving a real frozen plan passed; existing organization/anime regressions also passed.
- **28** in-memory presentation checks passed. Final Debug and Release builds passed; English localization covers **646** extracted keys.
- Bounded isolated empty/synthetic/Launch Services startup passed with visible workspace windows for at least four seconds and no new crash report observed.
- Universal slices, minimum-OS declaration, exact Release entitlements, assets and ad-hoc signatures passed. Full DMG/PKG payload bytes/types/modes match that exact app; checksum, native Installer requirements/resources and script-free payload checks passed. No installation occurred.
- Independent source review findings were corrected before final packaging. The [ownership board](POLISH_WORK_BOARD.md) records real delegated owners and final gates; exact logs/hashes and the preserved failed verifier attempt are in implementation status.

## Remaining acceptance

Full GUI workflow/Apply/Undo, Settings/Dock/Finder/grant acceptance, narrow-window/accessibility/performance, current live catalogs, installed upgrade/existing user state, Intel/macOS 15.7 execution and public release remain unqualified. The old full GUI backlog remains paused. Local app signing is ad-hoc; PKG is unsigned/unnotarized. Historical passes and provider outages are preserved separately. Real media and real app data were not mutated.
