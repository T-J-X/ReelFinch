# ReelFinch architecture

> Scope update: the user subsequently authorised audio/music renaming with MusicBrainz and iTunes, drag-and-drop files, and Plex/Jellyfin naming presets. See [SCOPE_UPDATES.md](SCOPE_UPDATES.md). Original exclusions of music below are superseded; tag editing, server integration and folder moves remain outside this extension. Actual implementation evidence is recorded in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

## Chosen stack

Native SwiftUI application with focused AppKit/Foundation/Darwin bridges. Minimum macOS **15.7**; Swift **6** language mode with complete concurrency checking. Check in a normal Xcode app project and a local Swift package. Initial runtime dependencies are Apple frameworks only.

The app uses App Sandbox, user-selected read/write access, security-scoped bookmarks, outgoing HTTPS networking, and Keychain. It runs as a normal Dock app. There is no helper daemon, elevated service, backend, Electron shell, or application login.

The architecture session observed Xcode 27.0 build `27A5252f`, Swift 6.4, macOS 27.0 build `26A428`, arm64, selected developer directory `/Applications/Xcode-beta 2.app/Contents/Developer`. These are observations, not portable build requirements. Successful testing here does not establish macOS 15.7 runtime compatibility.

## Repository and target structure

The implementation now uses this app/package structure. Consult [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) and [POLISH_HANDOFF.md](POLISH_HANDOFF.md) for the current source map and verification limits; conceptual component names below need not match Swift type names one for one.

```text
ReelFinch.xcodeproj/                   app host, shared ReelFinch scheme
ReelFinch/
  App/                                app scene, composition root, commands
  Features/Library/                   folder scan, table, review inspector
  Features/History/                   results, recovery, undo
  Features/Settings/                  providers, templates, privacy
  Services/                          bookmark and Keychain UI integration
  Resources/Assets.xcassets/          final AppIcon and accent color
  ReelFinch.entitlements
  Info.plist
Packages/ReelFinchKit/
  Package.swift
  Sources/ReelFinchDomain/            immutable models, parsing, matching policy
  Sources/ReelFinchProviders/         HTTP transport, TMDb, TheTVDB, cache
  Sources/ReelFinchFileSystem/        scanner, scopes, planner, journal, executor
  Tests/                             Swift Testing and deterministic fixtures
ReelFinchUITests/                     app-hosted XCUITest scenarios
scripts/                             reproducible build/check helpers
assets/                              design masters and ready-to-import icons
docs/                                specification and implementation evidence
.agents/skills/                       versioned relevant skill snapshots
```

The app links the three library products. Providers and filesystem modules depend on Domain but not each other. Domain imports Foundation as needed and has no SwiftUI/AppKit/URLSession/filesystem effects. Avoid dozens of tiny packages, a dependency injection framework, or a protocol for each struct. Protocols belong at effect boundaries and where they enable meaningful fixture tests.

## Data flow

```mermaid
flowchart LR
    UI[SwiftUI library and inspector] --> Access[Folder access]
    Access --> Scan[Incremental scanner]
    Scan --> Parse[Filename parser]
    Parse --> Match[Matching coordinator]
    Match --> TMDb[TMDb adapter]
    Match --> TVDB[TheTVDB adapter]
    Match --> Review[User match review]
    Review --> Plan[Pure naming plan]
    Plan --> Preflight[Filesystem preflight]
    Preflight --> Preview[Reviewed preview]
    Preview --> Execute[Exclusive rename executor]
    Execute --> Journal[Durable operation journal]
    Journal --> History[History and recovery]
    History --> Undo[Validated inverse plan]
    Undo --> Preflight
```

## Responsibilities and contracts

| Component | Owns | Must not do |
| --- | --- | --- |
| Composition root | Concrete dependency creation and lifecycle | Store API secrets in view state |
| `LibraryModel` | Main-actor table selection, presentation, command state | Blocking directory enumeration or rename syscalls |
| `FolderAccessStore` | Bookmark resolution and balanced access leases | Treat stale grants as valid forever |
| `MediaScanner` | Bounded recursive traversal and stable snapshot IDs | Follow symlinks, read full video payloads, contact services |
| `FilenameParser` | Parsed title/year/kind/episode evidence | Assert a guessed identity as fact |
| `MatchCoordinator` | Query generation, per-provider work, cancellation, candidate ranking | Silently combine metadata across providers |
| `MetadataProvider` | Typed search/details/order capabilities and provenance | Form destination paths or rename files |
| `NamingEngine` | Token parsing, safe leaf-name rendering, diagnostics | Execute arbitrary template code or shell commands |
| `RenamePlanner` | Selected group closure, proposed paths, frozen plan digest | Hide blocked sidecars or stale selections |
| `RenameExecutor` | Serialised per-folder mutations, revalidation, staging | Overwrite or promise batch atomicity |
| `OperationJournal` | Durable versioned intents/outcomes and recovery state | Report success before the durable outcome exists |
| `HistoryStore` | Query journal summaries and prepare undo review | Assume an old path still points to the same file |

These names express responsibilities, not a requirement to introduce one heavyweight object per row. The detailed engine and provider documents own their record schemas.

## Domain model

Use typed stable IDs and immutable value types conforming to `Sendable`, `Codable`, and equality only where meaningful. Important records are `FolderGrantID`, `MediaEntry`, `FileSnapshot`, `MediaGroup`, `ParsedMediaName`, `ProviderID`, `CatalogIdentity`, `MetadataCandidate`, `ResolvedMatch`, `NamingTemplate`, `ProposedRename`, `RenamePlan`, `OperationID`, and `OperationResult`.

`CatalogIdentity` includes provider, kind, title/series ID, and episode ID/order where applicable. A numeric TMDb ID is not interchangeable with a TVDB ID. `ResolvedMatch` retains selected language, order, match evidence, and confirmation origin. Metadata provenance is a tagged value: `catalog(identity, evidence)` or `manual(values, revision)`. Manual metadata never requires a fake provider ID or a network call. `MediaEntry` has an internal stable row ID independent of its current filename; a rename must not recreate the row as a different selection.

`FileSnapshot` carries a root grant, relative path, volume/file identity where supported, type, size, modification data, and parent identity. Unsupported or unreliable identity semantics are capability failures, not permission to use only a string path. `RenamePlan` contains the exact selected operations, original snapshots, destinations, policy/template version, metadata provenance, generation, and digest of meaningful inputs. The user sees exactly what the executor receives.

## State and invalidation

Application workflow: `empty → scanning → ready → matching → reviewing → preflighting → previewReady → applying → completed/partial/recoveryRequired`.

Scanning and matching can be cancelled and resumed through a new generation; show partial results explicitly. Renaming cancellation stops at a safe durable boundary and retains a partial result. Template, provider, locale, order, match, row selection, or file changes invalidate dependent preview generations. Late network/scan responses from older generations cannot change the current plan. User edits to a confirmed row are not overwritten by background matches.

One process-wide coordinator serialises mutation; a cross-process folder lock addresses a second app instance. Read-only windows may show the same folder but receive operation state rather than launching conflicting jobs. The first UI may use one library window for simplicity; the engine must not assume this is an exclusive filesystem lock against all other programs.

## Swift concurrency

- UI models and navigation state: explicit `@MainActor @Observable`; small views observe the state they need.
- Scans and syscall/journal work: a bounded dedicated filesystem worker with explicit cancellation checkpoints. Merely declaring a function `async` does not move blocking work off an executor.
- Providers: async `URLSession`; per-provider mutable limiter/cache/token state isolated in an actor, bounded concurrent requests, coalesced duplicate queries.
- Streaming: bounded/coalesced `AsyncStream` scan/progress events rather than a publish per file. Backpressure must keep a 10,000-item scan from buffering unbounded snapshots.
- UI tasks own cancellation handles and generation IDs; folder leases live for the actual I/O job, not just the view lifetime.
- No semaphore waits in async paths, unchecked Sendable escape hatches, or pervasive `Task.detached`. Record the package's isolation settings so Xcode default actor isolation cannot accidentally make parsing work main-actor-bound.

## Persistence

Use `Application Support/ReelFinch` within the actual app container. Store versioned small Codable preference/profile/template files with atomic replacement and non-secret UserDefaults UI preferences. Store credentials exclusively in Keychain. Security-scoped bookmark data belongs in protected local app storage; export/import excludes it by default.

History uses the append-only journal defined in [RENAME_ENGINE.md](RENAME_ENGINE.md), with durable flushes and recovery verification. It is not UserDefaults or SwiftData. Derived history indexes can be rebuilt. Journal format has an explicit version; unsupported newer records open read-only instead of being destructively migrated. Writes fail closed when journal durability cannot be established.

Provider cache is separate from operation history, scoped by provider/locale/query/detail/order and bounded by an eviction policy. Enforce provider terms and refresh rules. Store enough selected provenance in the operation record to explain a rename without keeping entire responses indefinitely. Disable shared URL cache persistence unless its contents, authentication boundaries, and deletion behavior are deliberate.

## Error handling

Translate typed errors at boundaries into actionable UI: folder needs access, stale file, ambiguous match, missing metadata, invalid template, conflict, provider credential failure, rate limited, offline, unavailable volume, journal failure, unsupported filesystem, partial completion. Include a retry button only when retry is meaningful. Preserve pending review state when a provider fails. Do not render arbitrary network response bodies or secret-bearing URLs to the user or logs.

## Filesystem capability boundary

Version 1 performs same-directory renames on supported local filesystems. APFS is the first qualified filesystem. External and network volumes can be scanned/reviewed but mutation is enabled only after identity, exclusive rename, scope, and journal/recovery behavior is qualified for that filesystem. Do not claim SMB/NAS support just because enumeration succeeds. Cloud placeholders require user-driven availability before eligibility. A metadata rename does not edit media bytes.

## Evolution

Music is now implemented through the authorised scope extension, with audio file kinds, music metadata, explicit providers and naming templates; see [SCOPE_UPDATES.md](SCOPE_UPDATES.md). Future AI suggestions would remain evidence-only. Photos and folder moves remain excluded; moves would require a separate planner and recovery design. Do not scaffold those features during polish.

## Implementation contract

[BUILD_PLAN.md](BUILD_PLAN.md) preserves original milestones; [POLISH_HANDOFF.md](POLISH_HANDOFF.md) defines the current pass, with acceptance in [TEST_PLAN.md](TEST_PLAN.md) and [POLISH_VALIDATION_BRIEF.md](POLISH_VALIDATION_BRIEF.md). The app host must be built in addition to package tests for implementation changes. Maintain [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) with actual behavior, gaps and environment. Preserve the current user instruction pausing GUI testing.
