# Project skills

Current verified local delivery: **ReelFinch 0.1.13 (14)**. Separate Release test compilation, the normal production Release build and complete DMG/PKG payload verification passed. Three fresh isolated startup sessions passed; new catalog/Settings and rename/Undo observations are recorded separately in [current results](POLISH_CONTINUATION_RESULTS.md), [current gates](../.build/polish-continuation-20261002/delivery-0113/gates-final.json) and [implementation status](IMPLEMENTATION_STATUS.md). The update adds a pinned **Catalogs…** sheet, named Naming/Providers sections and clearer individual/batch metadata-save guidance. Earlier candidate passes remain historical. Full GUI, VoiceOver/audits/Instruments, native hierarchy, live configured providers, installed upgrade, older macOS/physical Intel and public release remain open.

ReelFinch includes **18 project-local skills**: one project-specific skill and 17 snapshots of relevant installed skills. Every selected snapshot includes its supporting references, scripts, templates, assets and bundled license files. Files are local; no global skills were changed and no skills were downloaded. Generated Python caches were excluded.

## Start here

1. Read [AGENTS.md](../AGENTS.md), [PRODUCTION_POLISH_HANDOVER.md](PRODUCTION_POLISH_HANDOVER.md), [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md), [SCOPE_UPDATES.md](SCOPE_UPDATES.md) and the [native acceptance checkpoint](FINAL_NATIVE_ACCEPTANCE_RESULTS.md), then [reelfinch-development](../.agents/skills/reelfinch-development/SKILL.md). The root [SKILL.md](../SKILL.md) is the skill entry point and [SKILLS.md](../SKILLS.md) points to this catalog. [NEW_CHAT_PROMPT.md](NEW_CHAT_PROMPT.md) routes to the orchestrator and worker starters.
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

The latest **“Complete all”**, **full GUI/UX/UI** and **“Carry on”** authorize continued reviewed isolated native scenarios under [current scope](SCOPE_UPDATES.md). Root owns the serialized desktop/build locks and exact current runtime/session binding; staging, source review and clear preflight are not acceptance. Workers prepare/review assigned packets and stop on interference. Only root may dismiss interfering requests within the recorded Deny/Don’t Allow authority, without credentials/access approval. Finder automation and `scripts/test.sh` remain excluded. Use [continued GUI results](CONTINUED_GUI_RESULTS.md) for actual current outcomes and historical records only for their bound revisions. Documentation-only work needs link/binding checks, not another build or launch.

## Parallel execution and installed guidance

Follow [PARALLEL_WORK.md](PARALLEL_WORK.md), the [ownership board](POLISH_WORK_BOARD.md) and project roles in [`.codex/agents`](../.codex/agents). [Project configuration](../.codex/config.toml) enables agents with up to eight spawned threads; local multi-agent execution was already enabled when inspected on 30 September. All project chats and agents use the user's **GPT-6.1 Sol / ultra / Fast** choice. Spawn explicitly with `gpt-6.1-sol` and `ultra`; Fast maps to the priority service tier. Client/runtime limits still apply. Permission/tool choices remain inherited; global configuration was not changed.

When available, the installed `orchestrate-batch-refactor` skill supplies packet/dependency guidance, `review-swarm` supports an explicitly requested parallel review, and `skill-creator` validates authored skill updates. They are optional installed resources, not additional vendored snapshots or runtime dependencies. `openai-docs` is relevant to Codex configuration/thread questions; fetch current official documentation before asserting client capabilities. No skill grants a top-level-chat creation tool.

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
- **Providers and naming:** Video uses explicit TMDb/TheTVDB/Jikan and music uses iTunes/MusicBrainz, with separate preferences and no fallback. iTunes/Jikan need no setup; MusicBrainz requires a real configured contact. Jikan keeps MyAnimeList entry numbering and reviewed target-season mapping. Naming profiles generate leaf names independently of authorized same-volume destination/folder plans. Server connections, moving existing directories, cross-volume copying and tag writing remain outside scope. Use official provider/server guidance and [ORGANIZATION.md](ORGANIZATION.md); OpenAI documentation is not authority for those catalogs.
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

The manifest separately records the authored `reelfinch-development` files and root skill entry point, revised for the current handover on **2026-09-30**. The root entry point is not counted as a second skill. Vendored snapshot hashes and contents remain unchanged. Their guidance may age, and availability assertions must be checked against the current SDK and official documentation.

## Maintaining this bundle

Update a skill only when its workflow is needed or an actual incompatibility is found. Preserve the source origin and license, copy referenced resources with it, review any changed guidance, and refresh its manifest hashes. Do not replace global skill installations. If a project-specific correction is needed, record it in project guidance instead of silently changing a vendored snapshot.

The original bundle check established that all 186 snapshot files matched their installed sources and manifest hashes, and that relative Markdown links inside the copied trees resolved. The authored skill and root entry point are validated again when revised; document exact results with the handoff. These checks establish instruction and bundle integrity, not application behavior. No bundled runtime helper scripts need to run merely because they were copied.

On 2026-09-27, Skill Creator's existing `quick_validate.py` passed for both `.agents/skills/reelfinch-development` and the root entry point, using an already cached PyYAML module without installing dependencies. All 186 vendored files again matched the manifest's SHA-256 and byte counts; vendored manifest entries were preserved. Only authored skill/interface and root-entrypoint hashes were refreshed. An independent completed-handoff review verified all 189 recorded file hashes, all 17 aggregate snapshot hashes, 105 local Markdown links, and the referenced source paths and test names. These are documentation/skill checks, not new app qualification.

On **2026-09-30**, both Skill Creator validations passed again using the existing cached module. The authored YAML interface, current Markdown links/fences/whitespace and project/role TOML/model settings passed; native `codex features list` confirms parallel/Fast features enabled. All **189** recorded file hashes and **17** snapshot aggregates passed; the **186** vendored files and their manifest entries remain unchanged. Only the authored skill/interface/root-entry records and date were refreshed. Exact command evidence is in `.build/polish-handover-validation-20260930.log` and [current status](IMPLEMENTATION_STATUS.md). No app or GUI qualification was run for these instruction/configuration changes.

That retained handover validation precedes the resumed native guidance updates. The historical 0.1.7 guidance refresh changed only the authored `reelfinch-development/SKILL.md` SHA-256 and byte count in the manifest; all 186 vendored file records remain unchanged. Later authored-skill edits require fresh validation and manifest refresh under explicit ownership; the historical hash check does not certify a changed entry point or app runtime.

On **2026-10-01**, the current 0.1.11 authored-skill hash/byte count and authored date were refreshed after the independent final review found the older record stale. All **189** recorded file hashes and **17** aggregates passed fresh checks; all **186** vendored file records and contents remain unchanged. [Actual manifest validation](../.build/gui-continuation-20261001/skill-manifest-validation-r1.json) and [literal frontmatter validation](../.build/gui-continuation-20261001/skill-frontmatter-validation-r1.json) record the exact inputs and scopes. The bare Skill Creator [CLI attempt](../.build/gui-continuation-20261001/skill-entry-validate-r1-outcome.json) failed because PyYAML is unavailable; no dependency was installed and no fresh CLI pass is claimed. Current document checks cover Markdown links/fences/whitespace separately. This is instruction integrity evidence, not app or native qualification.
