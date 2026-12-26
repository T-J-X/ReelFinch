# ReelFinch — Implementation plan

> **Original build plan retained as design history.** The implementation now exists and music/import/server-profile extensions have been delivered. Use [POLISH_HANDOFF.md](POLISH_HANDOFF.md) for the current work plan, [SCOPE_UPDATES.md](SCOPE_UPDATES.md) for current scope, and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for completed/unverified work. Historical architecture-only statements below are not the current repository state.

Status: architecture and build handoff. The user's authorization permits the next build chat to implement and verify this plan autonomously. Milestones are execution checkpoints, not requests for repeated permission. Consult [AGENTS.md](../AGENTS.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [UX_SPEC.md](UX_SPEC.md) before changing code.

## Delivery target

Deliver a usable native macOS application named **ReelFinch**: choose a folder, match movie/TV files with one of multiple catalog providers, resolve ambiguous matches, preview exact proposed filenames, rename in place, and inspect/undo a journaled transaction. The app works with manual metadata and offline fixtures even when external credentials are absent.

The user confirmed Movies and TV with both TMDb and TheTVDB adapters in the initial scope. Their live operation depends on valid credentials and current provider terms; missing credentials must produce a working setup flow and accurately documented unverified live checks, not fake results. AI providers are an extension seam after the initial catalog workflow, not a dependency for delivering it.

## Decisive technical baseline

| Decision | Choice and reason |
| --- | --- |
| Product host | A checked-in Xcode macOS application project and shared `ReelFinch` scheme, so app sandboxing, asset catalogs, app resources, signing, and UI tests are first-class |
| Core modules | One local SwiftPM package, `Packages/ReelFinchKit`, with separate domain, provider, and filesystem targets and focused tests |
| Language | Swift 6 language mode and strict concurrency; explicitly isolate UI models rather than hiding all code behind main-actor default isolation |
| Minimum system | macOS 15.7; use an installed compatible Xcode SDK, recording the actual compiler and SDK versions |
| UI | SwiftUI with Observation, `NavigationSplitView`, `Table`, inspector, Settings, and small AppKit bridges where macOS behaviour needs them |
| Data and persistence | Foundation value types; explicit versioned storage and transaction journal in Application Support; Keychain for credentials |
| Filesystem access | Sandboxed user-selected read/write folders and security-scoped bookmarks; no helper or broad filesystem entitlement |
| Network | `URLSession`, provider-specific credentials and capabilities, bounded concurrency, cancellation, caching, and rate-limit handling |
| Testing | Swift Testing for package logic; XCTest only where Xcode UI automation requires it |
| Third-party dependencies | None required initially; do not add project generators, app updater frameworks, database wrappers, or SDKs without a concrete need |
| Distribution | A correctly bundled local development app first; signing identity selection, notarization, and external publication are separate release activities |

The SwiftPM packaging skill was reviewed. Its stand-alone `.app` assembly path is intentionally not the primary build path because the selected design uses an Xcode app host. Keep the package independently testable through `swift test`; do not create a second hand-assembled application bundle pipeline.

Use the installed compiler without silently switching the user's selected developer directory or installing beta toolchains. If a required tool is absent, keep implementing testable portions, record the exact missing tool, and distinguish completed source work from unverified app execution.

The architecture session observed Xcode 27 build `27A5252f`, Swift 6.4, and macOS 27 build `26A428` (beta). Recheck these at implementation start. A successful build and run on this beta host does **not** prove runtime compatibility with macOS 15.7. Verify availability at compile time and label minimum-OS runtime qualification unverified until it is run on that system; do not claim or imply it from the deployment target alone.

## Proposed repository shape

```text
AGENTS.md
README.md
ReelFinch.xcodeproj/                 # app project and shared scheme
ReelFinch/
  App/                              # app scene, commands, dependency composition
  Features/Library/                 # folder scan, matching, table, inspector, preview
  Features/History/                 # transaction detail, undo, recovery
  Features/Settings/                # providers, naming, privacy, general
  Services/                         # open panels, bookmarks, Keychain, Finder
  Resources/Assets.xcassets/         # app icon, accent colour
  Resources/Localizable.xcstrings
  ReelFinch.entitlements
Packages/ReelFinchKit/
  Package.swift
  Sources/ReelFinchDomain/
  Sources/ReelFinchProviders/
  Sources/ReelFinchFileSystem/
  Tests/                            # matching, planning, provider, file fixtures
ReelFinchUITests/
scripts/                            # build/test, fixture generation, local launch
docs/                               # architecture, UX, contracts, build evidence
assets/                             # source icon and brand deliverables
```

Avoid gratuitous modules and protocol wrappers. Split target responsibilities at real boundaries: pure rules, outbound provider integration, and local filesystem effects. UI views should not need to import provider payload types or manipulate journals directly.

## Autonomous workflow and ownership

Before implementation, inspect the repository, Git status, existing work, local instructions, selected developer directory, and signing capabilities. Reuse the current workspace when it is suitable. The architecture-only state is the baseline; do not mistake untracked planning assets for disposable files.

For parallel work, give each agent exclusive files or directories and share the domain contracts before consumers implement them. A practical split after milestone 1 is:

- Domain/parser/planner owner: pure parsing, templates, normalized metadata, immutable plans.
- Provider owner: TMDb, TheTVDB, URL transport, fixture-backed adapter tests.
- Filesystem owner: scan, identity, preflight, journal, execution, recovery and undo.
- UI owner: app host, native screens, state model and mocked service integration.

The coordinating agent owns project configuration, composition, integration and end-to-end acceptance. Parallel agents must not each regenerate or overwrite the Xcode project. Each milestone ends with the relevant focused tests and a build before downstream work relies on it. No intermediate user approval is required for routine implementation choices, fixture tests, or local reversible build work.

Do not mutate real media to prove the app works. Every automated apply/undo test must use a generated temporary fixture root. Runtime use of the completed app gives the person the normal product preview and Rename action described in the UX specification.

## Milestone 1 — Compile the foundation

1. Record installed Xcode/compiler/SDK details and create the native app host with macOS 15.7 deployment, Swift 6 settings, a shared scheme and the local package reference.
2. Define the stable domain models and public contracts from the architecture: file identity, parsed hints, catalog candidate, selected match/provenance, template, plan revision, plan entry, preflight issue, transaction, and recovery state.
3. Separate sendable value models from `@MainActor` observable presentation models. Decide service isolation explicitly; no blanket `@unchecked Sendable` or semaphore bridges.
4. Establish one dependency composition root and a deterministic fixture mode for UI development.
5. Add the generated app icon to the app asset catalog and preserve its editable source in `assets/`. Build the standard app bundle; do not treat an image file alone as an installed icon.
6. Create minimal build/test scripts and a README that states actual prerequisites and commands.

**Done when:** the package compiles and its first meaningful domain tests pass; the Xcode app builds and opens into a native empty state when a compatible Xcode installation is available; the build output contains the expected app icon, bundle identifier and deployment target. Document exactly which checks were run.

## Milestone 2 — Folder access and trustworthy inventory

1. Implement folder selection and balanced security-scoped access; persist and resolve bookmarks and handle stale/revoked access.
2. Scan supported video types and candidate subtitle sidecars without writing to the folder. Keep enumeration and parsing off the UI actor, check cancellation, and stream batched progress.
3. Record stable file identity and the information needed to detect later changes. Resolve URLs and enforce the selected-root boundary; skip symbolic-link traversal, hidden entries and packages according to policy.
4. Parse title/year/episode hints deterministically. Do not interpret an arbitrary number as an authoritative episode identity.
5. Wire inventory into the table, selection, inclusion, filters and inspector using stable row IDs.
6. Make an offline manual metadata path usable from the start so later provider outages cannot make the app unusable.

**Done when:** fixture tests cover nested files, cancellation, symlinks, unusual Unicode, unsupported entries, missing access and stale bookmarks where automation permits. The app can select a fixture folder and present an accurate, responsive inventory. No media bytes or filenames change during scanning.

## Milestone 3 — Safe name planning before external integration

1. Implement the documented basename-only template grammar and presets. The engine appends each original extension exactly once and preserves clearly associated sidecar suffixes; templates have no editable extension token.
2. Resolve metadata into proposed basenames with deterministic punctuation and Unicode policy. Invalid paths, directory separators, traversal, empty names, volume constraints and length violations produce validation issues.
3. Construct a frozen plan revision from explicit inclusions and selected matches. Record provenance and the inputs that produced each name.
4. Detect existing-target conflicts, duplicate targets, case and normalization equivalence according to the destination filesystem, self-renames, cycles, and invalid associations.
5. Wire live proposed names and a real review sheet, with apply still unavailable until the writer is complete.

**Done when:** the planner is deterministic and meaningful fixture tests cover movie and TV names, specials/multi-episode uncertainty, subtitles, malformed templates, same-name no-ops, collisions, case-only changes and cycles. Editing an input invalidates the old preview. No file mutation is required for this milestone.

## Milestone 4 — Multiple real provider adapters

1. Check current official TMDb and TheTVDB API/authentication/attribution requirements before coding the adapters. Record the exact documentation reviewed and avoid relying on guessed endpoints or obsolete subscription assumptions.
2. Implement capability-aware search and detail resolution. Preserve provider IDs, languages, media type, episode ordering and response provenance in normalized domain values.
3. Build an injectable HTTP transport with timeouts, bounded concurrency, request coalescing, cancellation, scoped caches, server-directed retry delays and sanitized errors. Credentials and local paths must not enter logs or fixture recordings.
4. Add provider Settings and Keychain storage, connection test, masked credential editing and removal. No credential should be required in source control or the test suite.
5. Implement candidate selection, explicit per-file provider retry, manual override, and clear unresolved states. Never silently fan queries out to all configured providers.
6. Keep AI-related contracts small and capability-oriented if needed for future extension; do not add nonfunctional adapters or unverified vendor SDKs.

**Done when:** both catalog adapters pass fixture-backed request/response and failure tests, including expired credentials, malformed payloads, cancellation, rate limits, no results and incomplete episode data. Live smoke checks are opt-in through already available user credentials; missing credentials are reported as unverified live integration while offline development continues.

## Milestone 5 — Journaled execution, recovery and undo

This milestone is correctness-critical. Read the filesystem contract and threat/failure model before implementing mutations.

1. Implement a single-writer transaction service and application-owned lifetime, independent of SwiftUI sheet tasks.
2. Preflight the frozen plan immediately before mutation: folder access, root boundaries, file identity, observed state, volume support and destination conflicts.
3. Use a no-overwrite primitive with explicit handling of case-only changes and cycles. If the filesystem cannot provide the required safety guarantees, block writes there and explain the unsupported condition.
4. Persist durable intent before each mutation and durable observed outcomes after it. A transaction is not a single atomic operation; recovery reconciles the journal with the filesystem after every possible interruption boundary.
5. Never delete media as a cleanup strategy. Avoid cross-volume copy/delete operations; the first version renames in place.
6. Handle requested stop, I/O failure, disappearing volumes, stale access and process interruption truthfully. Recover only when identity and observed locations are unambiguous.
7. Implement undo as a new validated inverse transaction. Original destinations must be vacant or occupied by verified participating sources in the same inverse component; stage those sources to support inverse swaps and cycles. Foreign occupants and externally changed or missing files block unsafe restoration.
8. Connect history, execution progress, quit handling and relaunch recovery UI.

**Done when:** generated fixture tests prove preserved file bytes, refusal to overwrite, correct case-only/cycle behaviour, real recovery after interruption, safe failure on external changes, and validated undo. Reconciliation tests inject failures before/after every filesystem step and journal boundary. Unsupported volume semantics produce a blocked operation rather than weakened guarantees.

## Milestone 6 — Complete the native application flow

1. Integrate folder selection → provider matching → candidate resolution → template → review → apply → history → undo, without fixture-only shortcuts in production paths.
2. Finish native Settings, menus, focus-aware shortcuts, Find/filter, table sorting, inspector, file reveal and attributions.
3. Implement every meaningful loading, empty, ambiguous, invalid, offline, interrupted and recovery state from the UX document.
4. Localize static copy and counts; add accessible labels and keyboard navigation; check reduced motion, contrast and appearance.
5. Batch scan/provider updates, cache prepared table collections, and measure the 10,000-row fixture. Investigate measured stalls instead of adding speculative caching or background tasks everywhere.
6. Add redacted diagnostic export and safe clearing of expendable cache/history. Unresolved journals remain protected.

**Done when:** the complete workflow succeeds on a generated fixture folder using the native app. A UI test or documented hands-on run demonstrates apply and undo, and a relaunch run demonstrates recovery. The table preserves identity and selection during updates, and keyboard-only operation reaches all core actions.

## Milestone 7 — Verify the deliverable and hand it over

1. Run package tests, app build, appropriate UI tests and one clean launch through the built `.app` bundle.
2. Inspect bundle structure, icon assets, sandbox and network entitlements, credential storage behaviour, and resource inclusion. A command-line package test does not verify sandbox behaviour; exercise folder access in the actual app host.
3. Run the fixture acceptance matrix below. Record results, exact toolchain, app path, known limitations, provider checks performed, and any unsupported filesystem cases.
4. Review the final diff for accidental secrets, unnecessary dependencies, actor isolation escapes, unsafe overwrite paths, placeholder features and misleading success copy.
5. Update README with concrete build/run commands and a short user workflow. Maintain `docs/IMPLEMENTATION_STATUS.md` during implementation for milestone progress and remaining gaps. At handover, produce the separate `docs/BUILD_RESULTS.md` as the final evidence record containing exact commands, passed/failed/unverified checks, toolchain, and launch location; link it from the ongoing status document.
6. Return a self-contained build summary. Do not claim live provider success, notarization, Intel support, minimum-OS execution, or network-volume safety without corresponding evidence.

**Done when:** there is a runnable local `.app` and reproducible source/build instructions, or a precise toolchain/environment blocker with all independent source work completed. No external publication, paid provider account creation, or real-library mutation is part of this development handoff.

## Verification commands

Run from the repository root after the specified files and scheme exist. The scripts may wrap these commands, but must expose logs and correct exit status.

```bash
xcodebuild -version
swift --version
swift test --package-path Packages/ReelFinchKit
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -destination 'platform=macOS' -derivedDataPath .build/Xcode build
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -destination 'platform=macOS' -derivedDataPath .build/Xcode test
```

The Xcode test scheme must include the intended app/UI tests and any package tests it relies on. Configure the UI-test launch environment to use generated fixture directories and a separate test store. Never hardcode the user's media directory in tests. Missing signing credentials may require an explicitly recorded local development signing configuration; do not remove sandbox entitlements to make a test pass.

The expected development product path is `.build/Xcode/Build/Products/Debug/ReelFinch.app`, subject to the actual build configuration. Verify it exists before documenting or opening it. A launch script may use `open` on this bundle after a successful build; it must never terminate an unrelated process by broad name matching.

## Minimum acceptance matrix

| Area | Evidence required |
| --- | --- |
| Name parsing | Title/year/episode fixtures; uncertainty remains explicit |
| Templates | Missing tokens, illegal/path names, extension preservation, Unicode and length cases |
| Provider contracts | Success, no results, auth failure, 429/retry, malformed responses, unsupported episode order |
| Sidecars | Exact association, language/forced suffix, ambiguous association excluded |
| No overwrite | Existing target, concurrent target creation, duplicate planned destination, case/normalization collisions |
| Identity | Source replaced/changed after preview, stale revision, disconnected volume, revoked access |
| Execution | Single writer, case-only rename, name swap/cycle, cancellation, per-step injected failure |
| Journal | Crash/relaunch reconciliation around every durable boundary; corrupt/truncated record handling |
| Undo | Successful inverse including swaps/cycles, original path occupied by a foreign file, missing source, changed identity, partial recovery |
| Sandbox | Real app folder picker/bookmark lifecycle and network access with minimal entitlements |
| Credential privacy | Keychain storage/removal; no secrets or full paths in provider requests/logs |
| Native UI | Complete fixture workflow, menus, keyboard-only path, VoiceOver labels, resize, light/dark |
| Performance | Recorded 10,000-row inventory behaviour and tool/hardware context; no invented benchmark claims |

## After the first usable release

Only after this acceptance target is complete, consider optional AI hint providers, user-selected metadata source priority/fallback, richer custom templates, saved workspaces, additional catalogs, or explicit directory reorganization. Each extension must preserve review-before-write, provenance, credentials privacy, deterministic validation, and recoverability. Do not expand first-release scope merely because an adapter protocol makes expansion possible.
