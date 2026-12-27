# Parallel ReelFinch production polish

Start with [AGENTS.md](../AGENTS.md), [the signed source and gates](CLOUD_HANDOFF.md), [the active board](POLISH_WORK_BOARD.md) and [implementation evidence](IMPLEMENTATION_STATUS.md). Earlier local build and desktop records apply only to their dated revisions.

## Coordinator and working threads

Use one main conversation as the **orchestrator**. It inspects the actual checkout, assigns bounded work packets to worker subagents using the collaboration tools available in that session, integrates their changes, and owns final evidence and delivery. A reviewer can inspect completed work independently. Subagents are real working threads under the parent conversation; their existence does not mean an independent top-level chat was created.

The prepared [orchestrator prompt](ORCHESTRATOR_CHAT_PROMPT.md) starts that role. The [worker prompt](WORKER_CHAT_PROMPT.md) is an alternative for a separate user-opened working chat, but it must receive an assigned packet before editing. A second conversation must not independently begin broad changes to this shared checkout. This session has no tool for creating another top-level user-owned chat, so do not claim that writing a prompt dispatched one.

Inherit the user's selected account, model, reasoning, tools and permissions. The December cloud request specifies GPT-6.3 Astra Fast Persistent under the existing allowance. Use only available capacity. A project setting cannot authorize a paid fallback or add threads.

The [project configuration](../.codex/config.toml) and [three roles](../.codex/agents/) keep review read-only. Confirm the runtime limits and record concrete file ownership on the board.

## Ownership before editing

Every mutable file has exactly one owner. The coordinator initially owns:

- `ReelFinch/Features/Library/LibraryModel.swift`
- `ReelFinch/Services/SettingsModel.swift`
- `ReelFinch/App/ReelFinchApp.swift`
- `ReelFinch/Resources/Localizable.xcstrings`
- `ReelFinch.xcodeproj/project.pbxproj`
- Integration, version changes, release artifacts and validation records.

Confirm these paths against the checkout before assigning a packet. A worker may read another owner's files and propose a contract change, but must not edit them. Transfer ownership only after the current owner has stopped edits and both sides have acknowledged the exact paths and pending work. Shared APIs must be agreed before dependent workers implement against them. Prefer separate areas such as domain/naming, provider adapters, filesystem safety, isolated presentation files, or documentation; file size alone does not justify restructuring a state machine.

All agents share the isolated checkout. Compare the current head, staged tree and unstaged changes before integrating any returned file. Preserve other owners’ patches. Do not push or sign from this environment.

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

No desktop lock is available in this cloud session. Reserve Mac acceptance for an explicitly authorized host with fresh UUID state and disposable files. Earlier [GUI results](CONTINUED_GUI_RESULTS.md) remain historical. Do not run `scripts/test.sh` or `scripts/run.sh` in the cloud.

## Required contracts for every worker

Preserve explicit initial window opening and reopening, the split-column GeometryReader allocation boundary and the stable 190-point comparison host. Retest affected paths on the exact candidate.

Preserve frozen reviewed plans, current/new filenames and full destination paths, stale-result guards, exclusive no-overwrite operations, local writable APFS qualification, scoped grants, durable recovery and validated Undo. Optional organization is limited to the same qualified volume and reviewed missing folders beneath a granted destination. Retain schema-3 directory identities, schema-1/2 journal compatibility and legacy plan digests. Undo restores eligible media paths and retains created directories. No name-only recovery, silent folder adoption, tag writing or cross-volume copy/delete may be introduced as polish.

Provider choice and naming profile remain independent. Preserve explicit TMDb/TheTVDB/Jikan video catalogs, iTunes/MusicBrainz music catalogs, offline manual metadata, exact source identities and unknown fields. Jikan numbering remains scoped to the selected MyAnimeList entry; target season mapping requires review. Never silently change catalogs, invent track/episode facts or supply a fabricated MusicBrainz contact.

All mutation verification uses disposable synthetic fixtures. The user's Silo folder remains read-only. Preserve real preferences, grants, Keychain items, history, media and retained validation evidence. Existing source and icons are the starting point, not a request to regenerate the app.

## Production gates and user authority

Return source and test evidence privately. The coordinator rechecks the signed review branch, verifies the patch in an isolated index and records the parent, candidate tree, path list and SHA-256 before handing off to the owner. Continue independent tasks while signing is pending.

Keep live accounts, distribution, real media, local machines and paid compute out of cloud validation. Record missing Apple tools and each unrun check.

The final report distinguishes implemented behavior, passing package/model checks, successful app builds, actual GUI acceptance and release qualification. Workers and the orchestrator must not label ReelFinch production-ready while required gates remain open.
