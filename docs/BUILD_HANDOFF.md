# Build ReelFinch — native macOS media renamer

> **Historical architecture handoff, superseded for new work.** The app was subsequently implemented, including music, file/folder import, Plex/Jellyfin profiles and comparison. Start the next chat with [POLISH_HANDOFF.md](POLISH_HANDOFF.md) and [NEW_CHAT_PROMPT.md](NEW_CHAT_PROMPT.md); consult [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for evidence. The dispatch status, prompt and no-code statements below describe the original architecture session only. Do not use them to recreate the existing app or resume paused GUI testing.

## Dispatch status

**Ready for a new build chat; not dispatched.** The user explicitly authorised starting that chat after the architecture, skills and icon were complete. The architecture session has no `create_thread`, `fork_thread`, `send_message_to_thread`, or discovery tool. A subagent task is not a user-owned chat, so none is presented as one. No application implementation was started here.

Requested chat title: **Build ReelFinch — Native macOS Media Renamer**.

Workspace: `/Users/terry/Documents/ChatGPT/Renaming media`.

If a later session exposes `create_thread`, this existing authorisation is sufficient to create the build chat with this brief; do not ask the user to approve the architecture again. Otherwise the user can open a new chat in this project and paste the prompt below.

## Ready-to-use first message

```text
Build ReelFinch in /Users/terry/Documents/ChatGPT/Renaming media.

The architecture is complete and implementation is authorised. Read AGENTS.md,
docs/BUILD_HANDOFF.md, docs/ARCHITECTURE.md, docs/PRODUCT.md and
docs/BUILD_PLAN.md, then implement the milestones. Use the project skill in
.agents/skills/reelfinch-development/SKILL.md and relevant bundled skills.

This is a native SwiftUI macOS app (minimum macOS 15.7, Swift 6) with a checked-in
Xcode app project and local Packages/ReelFinchKit libraries. It lets me select a
folder, match movies and TV through either TMDb or TheTVDB, review filename
proposals, and apply recoverable same-directory renames. Both catalogs belong
in the first release. Include an offline/manual mode; AI is future scope.

Use the final swift-like film-bird icon in assets/AppIcon.appiconset and the
ReelFinch name. Preserve my media: develop and test mutations only on synthetic
disposable fixtures. Implement immutable preview plans, no-overwrite rename
primitives, source revalidation, a durable operation journal, interrupted-job
recovery and validated undo. Initial Apply support is local writable APFS.

Work autonomously through the build plan, using subagents with separate file
ownership when useful. Build the actual app and run meaningful package/UI
checks; document exact results and limitations. Do not wait for another routine
planning approval. Do not publish, create paid accounts, upload media, request
raw secrets in chat, or test mutation on my real library. Deliver a runnable
local .app, reproducible build/run instructions, and an honest status report.
```

## Confirmed user direction

- Original goal: architect a native Swift GUI, write `AGENTS.md`/`SKILL.md`, collect relevant skills, then start a new chat to build it.
- Provider choice: “Movies and TV, using TMDb / TVDB metadata (recommended).”
- Brand: coined working name ReelFinch; no objection or replacement requested.
- Icon refinement: “make the bird more swift”; the final icon has long swept wings and a forked tail. Keep this revision when integrating assets.

## Deliverables already present

The root README maps all documents. Product, architecture, UX, provider contracts, filesystem engine, security/privacy, tests, decisions and implementation milestones are written. Eighteen relevant skills are bundled with source hashes and supporting resources. Both root agent/skill entries and the discoverable project skill are included. The final artwork is packaged as a 1024-pixel PNG, `.icns`, and Xcode `AppIcon.appiconset`.

No `Package.swift`, Xcode app project, Swift application implementation, runtime fixtures, `.app`, app-test results, or live provider success exists yet. Asset packaging and document/skill validation are separate from application validation.

## Immediate implementation order

Follow [BUILD_PLAN.md](BUILD_PLAN.md): inspect Git/toolchain, create the app/library skeleton and exact shared contracts, then deliver an offline/manual vertical slice before enabling catalog networking. Build the safe file engine and recovery with fixtures, add both catalog adapters, integrate complete native review/history/settings flows, and finish with app-host verification.

The filesystem and provider documents define conceptual record names in some tables. At milestone 1, choose one canonical Swift spelling for each concept and update the contract map; do not create redundant types merely to satisfy synonyms across prose.

## Known practical limits

- Observed environment is macOS/Xcode 27 beta with Swift 6.4; test the source against the actual SDK and preserve the 15.7 deployment target.
- Provider documentation was researched; authenticated requests were not made. A working adapter plus fixture coverage is not evidence of live account access.
- TheTVDB licensing/access depends on the credentials and applicable terms. No paid account creation was authorised.
- Initial writes are limited to qualified local APFS; other volumes remain preview-only. Batch recovery is not an atomic filesystem transaction.
- macOS minimum-version execution, Intel builds, signing for distribution and notarisation remain unverified until performed.
- ReelFinch is a distinctive working name, not a legally cleared trademark or verified globally unique product name.

## Expected build completion report

Link the actual `.app`, source entry points and build instructions. Report tests performed and unverified live/OS cases. Maintain `docs/IMPLEMENTATION_STATUS.md` during work and `docs/BUILD_RESULTS.md` at completion. Any genuine blocker should name the failed command or unavailable capability and preserve completed work.
