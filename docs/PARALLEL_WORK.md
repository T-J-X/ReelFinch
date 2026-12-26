# Parallel ReelFinch production polish

Current verified local delivery: **ReelFinch 0.1.14 (15)**. Fresh 278-function package checks, actual offline model checks, normal production Release, separate Release test compilation, matched Debug and complete DMG/PKG verification passed. Three isolated production startup sessions and all eleven production Naming/Providers Settings routes passed their bounded checks. The Settings images rendered Dark; a requested Light argument does not establish Light acceptance. This update wraps complete match-review paths, explains filename templates and Append Token, names the inclusion action, adds Library Edit Metadata (⌥⌘E), and strengthens History identity and directory-capture checks. See [current results](../docs/COMPLETION_RESULTS.md), [candidate](../.build/finish-20261010/delivery/candidate.json) and [implementation status](../docs/IMPLEMENTATION_STATUS.md). Music Apply/History/Undo, matched Debug Light/Dark Settings and controlled Debug-to-Release recovery passed bounded checks. The direct Library Edit/video workflow remains unqualified; actual failures and remaining gates are separate in the current results. Current iTunes search passed; Jikan timed out in one bounded attempt. Full GUI, VoiceOver/audits/Instruments, native hierarchy, configured live providers, installed upgrade, older macOS/physical Intel and public release remain open.

Prepared **30 September 2026**. Start with [AGENTS.md](../AGENTS.md), the [production polish handover](PRODUCTION_POLISH_HANDOVER.md), and [current implementation evidence](IMPLEMENTATION_STATUS.md). This protocol coordinates authorized work; it does not certify production readiness or create another user-owned chat.

## Coordinator and working threads

Use one main conversation as the **orchestrator**. It inspects the actual checkout, assigns bounded work packets to worker subagents using the collaboration tools available in that session, integrates their changes, and owns final evidence and delivery. A reviewer can inspect completed work independently. Subagents are real working threads under the parent conversation; their existence does not mean an independent top-level chat was created.

The prepared [orchestrator prompt](ORCHESTRATOR_CHAT_PROMPT.md) starts that role. The [worker prompt](WORKER_CHAT_PROMPT.md) is an alternative for a separate user-opened working chat, but it must receive an assigned packet before editing. A second conversation must not independently begin broad changes to this shared checkout. This session has no tool for creating another top-level user-owned chat, so do not claim that writing a prompt dispatched one.

The inspected local Codex version is **0.148.0**. Multi-agent support was already enabled in the existing configuration; this handover does not claim to enable a new global setting. The project configuration is [`.codex/config.toml`](../.codex/config.toml), with project agent definitions for [orchestrator](../.codex/agents/reelfinch-orchestrator.toml), [worker](../.codex/agents/reelfinch-worker.toml), and [reviewer](../.codex/agents/reelfinch-reviewer.toml). Role names use `reelfinch_orchestrator`, `reelfinch_worker`, and `reelfinch_reviewer`. Configuration availability and actual tool availability must be checked in the active client; a file alone does not prove a running thread. The project limit is eight spawned agents, excluding the primary thread; the active session may impose a smaller usable limit.

The user's selected model for **all ReelFinch chats, workers and reviewers** is **GPT-6.1 Sol, ultra reasoning, Fast mode**. The project and each role set `model = "gpt-6.1-sol"`, `model_reasoning_effort = "ultra"` and `service_tier = "fast"`; the latter maps to the request's priority tier. Explicit spawn requests must also use Sol 6.1 / ultra. Do not replace that choice with another model for a lighter task. Model selection for an already running top-level chat remains controlled by its client; project defaults and prompts cannot retroactively switch it.

These settings follow the official [subagent configuration](https://learn.chatgpt.com/docs/agent-configuration/subagents) and [config reference](https://learn.chatgpt.com/docs/config-file/config-reference), checked on 30 September. Tool/permission availability is inherited; global Codex configuration and Xcode settings were not changed.

## Ownership before editing

Every mutable file has exactly one owner. The coordinator initially owns:

- `ReelFinch/Features/Library/LibraryModel.swift`
- `ReelFinch/Services/SettingsModel.swift`
- `ReelFinch/App/ReelFinchApp.swift`
- `ReelFinch/Resources/Localizable.xcstrings`
- `ReelFinch.xcodeproj/project.pbxproj`
- Integration, version changes, release artifacts and validation records.

Confirm these paths against the checkout before assigning a packet. A worker may read another owner's files and propose a contract change, but must not edit them. Transfer ownership only after the current owner has stopped edits and both sides have acknowledged the exact paths and pending work. Shared APIs must be agreed before dependent workers implement against them. Prefer separate areas such as domain/naming, provider adapters, filesystem safety, isolated presentation files, or documentation; file size alone does not justify restructuring a state machine.

All agents share the same files. Their edits are immediately visible; completion does not require copying an imaginary branch back into the workspace. Git was an **unborn master with all project files untracked** at the latest inspection. Recheck it, preserve the existing implementation and assets, and do not run `git clean`, reset, replace the project with a skeleton, or assume automatic worktrees can reconstruct this source. No commit or push is required by this protocol.

## Work packet and lifecycle

The coordinator creates a packet with a specific behavior, owned files, acceptance evidence, dependencies and restrictions. Workers keep the packet small enough to review and return a concise summary of the final changes, actual checks, failures and remaining limitations.

| State | Meaning and next action |
| --- | --- |
| `READY` | Scope and ownership are assigned; dependencies needed to start are available. |
| `RUNNING` | The named owner is actively implementing or verifying the packet. |
| `REVIEW` | Changes are ready for independent review; report actual checks and evidence paths. |
| `BLOCKED` | Name the missing dependency, permission or failing prerequisite. Stop dependent mutations; continue separately owned independent work where useful. |
| `DONE` | The coordinator accepted the changes and recorded the required evidence and any explicitly deferred acceptance. This means the packet is complete, not that the whole app is production-qualified. |

An unrun check never becomes a pass because source looks correct, an agent finished, or a build succeeded. If an acceptance condition cannot be met, record it as blocked or deferred with its effect on the production gate. A review that requests changes returns the packet to `RUNNING` under the same ownership, or uses an explicit transfer.

Use the following template in the coordinator's persistent [work board](POLISH_WORK_BOARD.md), and link completed command evidence from [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md). The handover holds stable goals; the board holds live packet state and the current candidate's gates. The coordinator owns board updates to avoid concurrent edits. Unassigned backlog entries are not `READY` or `RUNNING`; assign ownership first. This template contains no preassigned pass or fictitious running agent.

```text
Packet ID / title:
State: READY | RUNNING | REVIEW | BLOCKED | DONE
Owner: actual agent path or user-opened chat label
Owned paths:
Goal and observable acceptance:
Dependencies / agreed contracts:
Allowed checks and fixture limits:
Build / desktop lock needed:
Actual changes:
Actual commands, results and evidence paths:
Unrun acceptance and reason:
Reviewer findings / coordinator decision:
Next action / explicit ownership transfer:
```

## Shared build and desktop locks

One coordinator controls a **build lock** for commands that share Derived Data or Swift package build outputs. A worker requests the lock, states the exact command and output path, receives the assignment, then reports completion and releases it. Do not start competing `xcodebuild`, package builds, localization extraction, icon packaging or installer publication against the same outputs. Read-only source reviews can continue. Rebuild only as needed for the changes and required integration gates; use unique log and result-bundle names and preserve failed evidence.

Desktop activity requires a separate **desktop lock** and current authorization for the specific scenario. Only one owner can launch or automate the test app, manipulate windows or capture the app during that scenario. The latest Complete all/full GUI/UX/UI/Carry on instructions authorize reviewed isolated native scenarios under [current scope](SCOPE_UPDATES.md). Root serializes actual desktop and build activity; no worker may execute without a concrete assigned command/scenario and lock. Use exact current app/source/helper identities and fresh UUID state; staging/clearance/source review are not acceptance. [Continued GUI results](CONTINUED_GUI_RESULTS.md) records passing, failed and open current cases. Workers stop on interference; only root may dismiss requests within the recorded negative Deny/Don’t Allow authority. Finder automation, real-user-state mutation, unrelated desktop interaction and `scripts/test.sh` remain excluded. Meaningful package checks and app builds are separate commands; changed product source needs a new frozen candidate and affected reruns.

## Required contracts for every worker

The current verified local delivery is **0.1.14 (15)**, with **160 frozen source inputs**; [implementation status](IMPLEMENTATION_STATUS.md) binds actual evidence. Preserve the split-column `GeometryReader` boundary, stable **190-point** comparison host, explicit initial workspace open/reopen callback and isolated test preferences documented in the startup repair. Package/build/payload checks do not validate an installed app opening with existing saved state or close pending native cases.

Preserve frozen reviewed plans, current/new filenames and full destination paths, stale-result guards, exclusive no-overwrite operations, local writable APFS qualification, scoped grants, durable recovery and validated Undo. Optional organization is limited to the same qualified volume and reviewed missing folders beneath a granted destination. Retain schema-3 directory identities, schema-1/2 journal compatibility and legacy plan digests. Undo restores eligible media paths and retains created directories. No name-only recovery, silent folder adoption, tag writing or cross-volume copy/delete may be introduced as polish.

Provider choice and naming profile remain independent. Preserve explicit TMDb/TheTVDB/Jikan video catalogs, iTunes/MusicBrainz music catalogs, offline manual metadata, exact source identities and unknown fields. Jikan numbering remains scoped to the selected MyAnimeList entry; target season mapping requires review. Never silently change catalogs, invent track/episode facts or supply a fabricated MusicBrainz contact.

All mutation verification uses disposable synthetic fixtures. The user's Silo folder remains read-only. Preserve real preferences, grants, Keychain items, history, media and retained validation evidence. Existing source and icons are the starting point, not a request to regenerate the app.

## Production gates and user authority

The orchestrator can proceed autonomously with authorized source work, meaningful package checks, native builds, artifact verification and local packaging. Routine implementation does not require another planning approval. Production quality remains an evidence target: completion requires assessing the current startup, workflow, provider, compatibility, accessibility, performance and distribution gaps in the handover.

A blocked desktop gate stays unrun until its recorded prerequisite is cleared; elapsed time is not permission or desktop clearance. Missing live provider credentials or a real MusicBrainz contact must not be invented. Signing, notarization, installation, external publication, server integration and real-media mutation are separate actions; local production preparation does not authorize them automatically. Finish independent preparation and provide a concrete reviewable result before asking for any genuinely necessary action or information.

The final report distinguishes implemented behavior, passing package/model checks, successful app builds, actual GUI acceptance and release qualification. Workers and the orchestrator must not label ReelFinch production-ready while required gates remain open.
