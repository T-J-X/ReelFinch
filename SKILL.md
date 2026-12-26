---
name: reelfinch-project
description: Entry point for coordinated production polish of ReelFinch's native macOS movie, TV/anime and music workflows, safe library organization and local app packaging.
---

# ReelFinch project entry point

Read [AGENTS.md](AGENTS.md), [the current handover](docs/PRODUCTION_POLISH_HANDOVER.md) and [IMPLEMENTATION_STATUS.md](docs/IMPLEMENTATION_STATUS.md). Load [reelfinch-development](.agents/skills/reelfinch-development/SKILL.md) and relevant [skill routes](docs/SKILLS.md). Follow [PARALLEL_WORK.md](docs/PARALLEL_WORK.md) for owned worker packets, shared-file handoffs and serialized checks.

The existing Xcode/SwiftUI app and local package are the implementation. Current local candidate is 0.1.14 (15); [completion results](docs/COMPLETION_RESULTS.md) bind its verified local delivery and separate open acceptance gates. The startup repair remains protected; local packaging is not public-release qualification. Preserve explicit TMDb/TheTVDB/Jikan and iTunes/MusicBrainz identity, reviewed anime mapping, offline/batch metadata, Standard/Plex/Jellyfin/Custom naming, authorized same-volume APFS moves/folder creation, frozen comparison, exclusive writes, durable recovery, validated Undo and legacy compatibility.

Use **GPT-6.1 Sol / ultra / Fast** for all project chats and workers. Keep actual assignments and candidate gates in [the work board](docs/POLISH_WORK_BOARD.md); project configuration sets matching orchestrator, worker and reviewer defaults.

Keep the startup/split/comparison protections, real media read-only, the current GUI-testing boundary and original assets/evidence. Use [the orchestrator prompt](docs/ORCHESTRATOR_CHAT_PROMPT.md) to begin coordinated implementation; [the worker prompt](docs/WORKER_CHAT_PROMPT.md) requires an assigned packet. A prompt or subagent is not a dispatched new user-owned chat.
