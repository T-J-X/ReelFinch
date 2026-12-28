# Project skills

For current source and qualification use the [cloud handoff](CLOUD_HANDOFF.md) and [test evidence](IMPLEMENTATION_STATUS.md). Older delivery notes refer to other revisions.

ReelFinch includes **18 project-local skills**: one project-specific skill and 17 snapshots of relevant installed skills. Every selected snapshot includes its supporting references, scripts, templates, assets and bundled license files. Files are local; no global skills were changed and no skills were downloaded. Generated Python caches were excluded.

## Start here

1. Read [AGENTS.md](../AGENTS.md), [the board](POLISH_WORK_BOARD.md) and [reelfinch-development](../.agents/skills/reelfinch-development/SKILL.md). The [root skill](../SKILL.md) and [skill routes](../SKILLS.md) point here. [Chat starters](NEW_CHAT_PROMPT.md) cover each role.
2. Load the skill matching the current task and only the references needed for that task. The five core skills below are the normal development set; they are not a request to load every reference on each turn.
3. Follow the project architecture and current user instructions if generic examples in a snapshot use a different app structure or deployment target.

The copies live at `.agents/skills/<name>/SKILL.md`, using the conventional project-local skill layout. They can always be read by path; automatic discovery and UI listing depend on the active client/session. File presence does not prove that a corresponding MCP server, CLI or permission is available.

## Routing the cleanup and polish work

ReelFinch already implements movie, TV/anime and music import, explicit metadata selection, manual/batch editing, Standard/Plex/Jellyfin/custom naming, authorized same-volume organization, menus and icon options. Begin with actual code and [current evidence](IMPLEMENTATION_STATUS.md). The historical 0.1.1 startup repair remains protected. Current 0.1.14 [completion results](COMPLETION_RESULTS.md) distinguish local delivery from full production qualification. [EXTENSION_VALIDATION.md](EXTENSION_VALIDATION.md) and original handoffs preserve historical results, not the current feature list or completion gates.

| Task | Start with | Project-specific reference |
| --- | --- | --- |
| Find the next useful improvement and split agent ownership | `reelfinch-development`; available orchestration guidance; actual source | [PRODUCTION_POLISH_HANDOVER.md](PRODUCTION_POLISH_HANDOVER.md), [PARALLEL_WORK.md](PARALLEL_WORK.md) |
| Polish import, media-kind selection, Settings routing, batch, empty/error states and comparison | `swift-development`, `swiftui-specialist`, `swiftui-ui-patterns` | Current handover packets; [QUICK_START.md](QUICK_START.md), [UX_SPEC.md](UX_SPEC.md) |
| Simplify view structure or Observation ownership | `swiftui-view-refactor` plus the relevant SwiftUI specialist references | The handoff's stable comparison-host and window-lifecycle notes |
| Review movie/TV/anime/music naming, organization and required metadata | `swift-development`; add `modernize-tests` for meaningful changed cases | [ORGANIZATION.md](ORGANIZATION.md), [MEDIA_SERVER_NAMING.md](MEDIA_SERVER_NAMING.md), historical naming brief |
| Change catalog requests, cancellation, rate limiting, or scoped worker lifetime | `swift-development`, `swift-concurrency-expert` | [PROVIDERS.md](PROVIDERS.md), [PROVIDER_VERIFICATION.md](PROVIDER_VERIFICATION.md), [RENAME_ENGINE.md](RENAME_ENGINE.md) |
| Investigate layout thrash, scrolling, or excessive view updates | `swiftui-performance-audit`; `swiftui-whats-new-27` only for relevant beta behavior | [POLISH_VALIDATION_BRIEF.md](POLISH_VALIDATION_BRIEF.md), [EXTENSION_VALIDATION.md](EXTENSION_VALIDATION.md) |
| Verify noninteractive changes and record remaining gaps | `modernize-tests` when changing tests; task-relevant Swift guidance | [POLISH_VALIDATION_BRIEF.md](POLISH_VALIDATION_BRIEF.md), [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) |
| Change destination writes, directory creation, recovery or persistence | Swift/concurrency/testing guidance and independent safety review | [RENAME_ENGINE.md](RENAME_ENGINE.md), [FILESYSTEM_VALIDATION.md](FILESYSTEM_VALIDATION.md), legacy/schema-3 tests |
| Build/package the current Release candidate | Existing Xcode/script workflow; optional packaging reference | [INSTALLING.md](INSTALLING.md), [BRAND.md](BRAND.md), candidate gates |

Load the listed skills only when their task applies. For a requested parallel review or broad refactor, an appropriate installed review/refactor skill may help if it is available in the new session; this does not require copying or installing more skills. Keep file ownership explicit and Xcode project edits under one coordinator.

Cloud work uses synthetic media and injected transports. Earlier desktop approvals do not authorize local sessions, provider accounts, Keychain access or installation here.

## Parallel execution and installed guidance

Use [one coordinator](PARALLEL_WORK.md), the [board](POLISH_WORK_BOARD.md) and [project roles](../.codex/agents). The [configuration](../.codex/config.toml) leaves model and reasoning to the active account. On 27 December the runtime allowed four simultaneous agents including the coordinator, within the project's higher ceiling. Check capacity before assigning work.

| Available on 27 December 2026 | Scope |
| --- | --- |
| GitHub connector and Git | Read private branches, PR and signature status. Build and replay the reviewed source diff locally. |
| Library skill and connector | Save a private source package and checksum, then verify both receipts. Drive is the historical recovery source. |
| Cloud runtime skill, Git, Swift 6.4.4, Python 3, plutil, pkg-config and OpenSSL | Linux package tests, syntax and resource checks. The package has no external Swift dependencies. |
| Deferred to an authorized Mac | No Apple SDK, Xcode or macOS execution connector here. SwiftUI, ImageIO, Keychain, sandbox grants, APFS and signing need separate checks. |

Provider adapters are app code. Offline response fixtures cover request and selection behavior. No connected account or extra metadata MCP is needed for those tests.

## Core development skills

| Skill | Load for |
| --- | --- |
| [swift-development](../.agents/skills/swift-development/SKILL.md) | All Swift implementation and review; Swift 6 language and API design. |
| [swiftui-specialist](../.agents/skills/swiftui-specialist/SKILL.md) | SwiftUI data flow, observation, identity, view structure, accessibility/localization APIs. |
| [swiftui-ui-patterns](../.agents/skills/swiftui-ui-patterns/SKILL.md) | Window content, selection, navigation, tables, toolbars, sheets and reusable views; use macOS-appropriate patterns. |
| [swift-concurrency-expert](../.agents/skills/swift-concurrency-expert/SKILL.md) | Actors, Sendable, isolation, cancellation and filesystem/provider service concurrency. |
| [modernize-tests](../.agents/skills/modernize-tests/SKILL.md) | Swift Testing patterns for domain and service tests; keep XCUITest for UI automation. |

## Conditional skills

| Skill | Load for |
| --- | --- |
| [macos-spm-app-packaging](../.agents/skills/macos-spm-app-packaging/SKILL.md) | Optional packaging/signing reference. Do not run its no-Xcode bootstrap: ReelFinch uses a checked-in Xcode app host with local packages. |
| [apple-swiftui-custom-liquid-glass](../.agents/skills/apple-swiftui-custom-liquid-glass/SKILL.md) | Only when implementing or reviewing custom glass chrome on macOS 26+; load the companion skills below. |
| [liquid-glass](../.agents/skills/liquid-glass/SKILL.md) | Material availability, AppKit/macOS details and accessibility; read its availability reference first. |
| [liquid-glass-motion](../.agents/skills/liquid-glass-motion/SKILL.md) | Glass morphing/animation and Instruments work; includes its trace helpers and vendored license. |
| [apple-motion-feel](../.agents/skills/apple-motion-feel/SKILL.md) | Choosing or revising animation timing/springs; respect Reduce Motion. |
| [swiftui-performance-audit](../.agents/skills/swiftui-performance-audit/SKILL.md) | Measured scrolling/rendering issues or excessive updates with representative large libraries. |
| [swiftui-view-refactor](../.agents/skills/swiftui-view-refactor/SKILL.md) | Refactoring view structure, dependency injection and Observation ownership. |
| [audit-xcode-security-settings](../.agents/skills/audit-xcode-security-settings/SKILL.md) | A requested build-security audit or a concrete hardening need; not an automatic gate for ordinary feature work. |
| [swiftui-whats-new-27](../.agents/skills/swiftui-whats-new-27/SKILL.md) | Only for SDK 27 migration or diagnostics; verify the active SDK and retain macOS 15.7 fallback behavior. |
| [screenshot](../.agents/skills/screenshot/SKILL.md) | Explicit desktop screenshots or UI verification where no app-specific capture is available. |
| [imagegen](../.agents/skills/imagegen/SKILL.md) | Creating or editing raster brand/icon artwork; prefer the built-in image-generation tool when available. |
| [openai-docs](../.agents/skills/openai-docs/SKILL.md) | Codex tooling questions or a future OpenAI provider. No OpenAI integration is required in release one. |

## Scope and dependencies

- **App host:** The selected architecture is a native checked-in Xcode project plus local Swift packages. The SwiftPM packaging templates are a reference resource; copying them does not authorize replacing the app host or adding Sparkle, notarization uploads, tags or releases.
- **OS/toolchain:** macOS 15.7+ remains the deployment baseline and Swift 6 the language mode. An installed Swift 6.4/Xcode 27 beta does not make SDK 27 APIs available on older systems. Verify source examples against the active SDK and gate newer APIs at runtime.
- **Glass:** Standard native controls come first. Custom glass is optional and requires a usable non-glass fallback. `apple-swiftui-custom-liquid-glass`, `liquid-glass`, `liquid-glass-motion` and `apple-motion-feel` are all bundled so their explicit companion requirements can be met.
- **Xcode and security audit tools:** Some Apple skills reference Xcode-native MCP commands, task tools or approval UI that may not exist in this client. Discover capabilities before use; report unavailable portions accurately. Read-only `xcodebuild` inspection can still establish actual build settings. A separate audit workflow does not silently become a prerequisite for building ordinary features.
- **Screenshots and profiling:** Screen capture needs macOS permission. Instruments helpers need compatible Xcode command-line tools and an executable to profile. Do not claim runtime/accessibility/performance validation from static source review alone.
- **Artwork:** `imagegen` includes the fallback script and references, but its CLI requires separately authorized API use and credentials. Do not treat a copied script as a configured service. Keep generated product assets inside the project.
- **Providers and naming** — Search video through TMDb or TheTVDB and music through iTunes or MusicBrainz. Keep the choices independent and never switch catalogs automatically. iTunes needs no setup. MusicBrainz requires a real configured contact. Keep public Jikan requests disabled and preserve reviewed MyAnimeList numbering and mappings. Naming profiles format filenames independently of same-volume folder plans. Server connections, moving existing directories, cross-volume copying and tag writing remain outside scope. Use official catalog and server guidance and [ORGANIZATION.md](ORGANIZATION.md).
- **No unrelated carryover:** PXEase-specific skills, iOS simulator skills, Metal/game ports, Figma, React, Tuist and privileged-helper workflows are outside this app’s scope. The installed `xcode-mcp-research` is a symlink to a PXEase-specific workflow and was intentionally omitted. No symlinks were followed during the snapshot copy.
- **Historical examples:** The copied `swiftui-ui-patterns` scroll-reveal reference names two original author-local example files. They are illustrative provenance, are not bundled or required dependencies, and must not be read as paths in this project; the complete pattern is included in the reference itself.
- **External services:** Copying a skill grants no provider credentials, network accounts, release permission or new external tool access. No first-release feature depends on image-generation or OpenAI tools at runtime.

## Sources and integrity

Snapshot date: **2026-09-26**. The table lists source directories using the roots below. `swift-development` intentionally has a project directory matching its frontmatter name; its installed source directory is `swift-best-practices`.

- `codex` = `/Users/terry/.codex/skills/`
- `agents` = `/Users/terry/.agents/skills/`

The [machine-readable manifest](skill-sources.json) records each absolute source path, project destination, full SHA-256 for every copied file, the `SKILL.md` SHA-256, and a full snapshot SHA-256. A snapshot hash is SHA-256 of the UTF-8 concatenation of lines `<file SHA-256><two spaces><relative POSIX path><newline>`, sorted by relative path. The table shows the first 12 characters for reading; use the manifest for integrity checks.

| Skill | Installed source | Snapshot SHA-256 prefix | Files |
| --- | --- | --- | --- |
| swift-development | `codex/swift-best-practices` | `0db39b768567` | 5 |
| swiftui-specialist | `agents/swiftui-specialist` | `ee71ca29bb2d` | 10 |
| swiftui-ui-patterns | `codex/swiftui-ui-patterns` | `ee7b73e262a9` | 32 |
| swift-concurrency-expert | `codex/swift-concurrency-expert` | `56b1cba7c059` | 5 |
| modernize-tests | `agents/modernize-tests` | `60b05b757a32` | 1 |
| macos-spm-app-packaging | `codex/macos-spm-app-packaging` | `cd419e58c29d` | 17 |
| apple-swiftui-custom-liquid-glass | `codex/apple-swiftui-custom-liquid-glass` | `78385e7b65e5` | 2 |
| liquid-glass | `codex/liquid-glass` | `d8cb35f7ec85` | 12 |
| liquid-glass-motion | `codex/liquid-glass-motion` | `345cb6fb231e` | 24 |
| apple-motion-feel | `codex/apple-motion-feel` | `2b0cb06c21a5` | 1 |
| swiftui-performance-audit | `codex/swiftui-performance-audit` | `6cac5fa1a57e` | 9 |
| swiftui-view-refactor | `codex/swiftui-view-refactor` | `c5fe93647d7a` | 3 |
| audit-xcode-security-settings | `agents/audit-xcode-security-settings` | `69ea572a53cf` | 17 |
| swiftui-whats-new-27 | `agents/swiftui-whats-new-27` | `428a77b8496f` | 8 |
| screenshot | `codex/screenshot` | `89d181815a1c` | 11 |
| imagegen | `codex/.system/imagegen` | `8db1a61c1404` | 12 |
| openai-docs | `codex/.system/openai-docs` | `e946a30117a9` | 17 |

The manifest records the project skill and root entry point separately. Both were refreshed on **2026-12-27**. Verify their lengths and SHA-256 hashes after edits. Preserve all vendored snapshots and licenses. Check version-sensitive advice against the target SDK.

## Maintaining this bundle

Update a skill only when its workflow is needed or an actual incompatibility is found. Preserve the source origin and license, copy referenced resources with it, review any changed guidance, and refresh its manifest hashes. Do not replace global skill installations. If a project-specific correction is needed, record it in project guidance instead of silently changing a vendored snapshot.

The original bundle check established that all 186 snapshot files matched their installed sources and manifest hashes, and that relative Markdown links inside the copied trees resolved. The authored skill and root entry point are validated again when revised; document exact results with the handoff. These checks establish instruction and bundle integrity, not application behavior. No bundled runtime helper scripts need to run merely because they were copied.

On 2026-09-27, Skill Creator's existing `quick_validate.py` passed for both `.agents/skills/reelfinch-development` and the root entry point, using an already cached PyYAML module without installing dependencies. All 186 vendored files again matched the manifest's SHA-256 and byte counts; vendored manifest entries were preserved. Only authored skill/interface and root-entrypoint hashes were refreshed. An independent completed-handoff review verified all 189 recorded file hashes, all 17 aggregate snapshot hashes, 105 local Markdown links, and the referenced source paths and test names. These are documentation/skill checks, not new app qualification.

On **2026-09-30**, both Skill Creator validations passed again using the existing cached module. The authored YAML interface, current Markdown links/fences/whitespace and project/role TOML/model settings passed; native `codex features list` confirms parallel/Fast features enabled. All **189** recorded file hashes and **17** snapshot aggregates passed; the **186** vendored files and their manifest entries remain unchanged. Only the authored skill/interface/root-entry records and date were refreshed. Exact command evidence is in `.build/polish-handover-validation-20260930.log` and [current status](IMPLEMENTATION_STATUS.md). No app or GUI qualification was run for these instruction/configuration changes.

That retained handover validation precedes the resumed native guidance updates. The historical 0.1.7 guidance refresh changed only the authored `reelfinch-development/SKILL.md` SHA-256 and byte count in the manifest; all 186 vendored file records remain unchanged. Later authored-skill edits require fresh validation and manifest refresh under explicit ownership; the historical hash check does not certify a changed entry point or app runtime.

On **2026-10-01**, the current 0.1.11 authored-skill hash/byte count and authored date were refreshed after the independent final review found the older record stale. All **189** recorded file hashes and **17** aggregates passed fresh checks; all **186** vendored file records and contents remain unchanged. Actual manifest validation (historical local-only record: `.build/gui-continuation-20261001/skill-manifest-validation-r1.json`; unavailable in this source checkout) and literal frontmatter validation (historical local-only record: `.build/gui-continuation-20261001/skill-frontmatter-validation-r1.json`; unavailable in this source checkout) record the exact inputs and scopes. The bare Skill Creator CLI attempt (historical local-only record: `.build/gui-continuation-20261001/skill-entry-validate-r1-outcome.json`; unavailable in this source checkout) failed because PyYAML is unavailable; no dependency was installed and no fresh CLI pass is claimed. Current document checks cover Markdown links/fences/whitespace separately. This is instruction integrity evidence, not app or native qualification.
