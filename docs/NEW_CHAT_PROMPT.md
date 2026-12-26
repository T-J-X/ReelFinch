# ReelFinch production-polish chat starters

Start with [the full current handover](PRODUCTION_POLISH_HANDOVER.md). The 27 September prompt described an older in-place-only scope and is superseded by the current destinations, reviewed folder creation, Jikan catalog, menus, batch editing and the implemented native app. Current delivery is **0.1.14 (15)**; [current results](COMPLETION_RESULTS.md) and the handover define its exact gates.

- [Orchestrator chat prompt](ORCHESTRATOR_CHAT_PROMPT.md): one main coordinator delegates and integrates the production-polish packets.
- [Worker chat prompt](WORKER_CHAT_PROMPT.md): a delegated or separate manual worker implements only an explicitly owned packet.
- [Parallel-work protocol](PARALLEL_WORK.md): ownership, dependencies, serialized checks and the live status template.

Project roles are in `.codex/agents/`; project multi-agent settings are in `.codex/config.toml`. Multi-agent execution was already enabled locally before this update. These files configure future project sessions, not new top-level chat creation. Available delegation tools can start actual worker threads; a client without chat-creation tools must not claim it dispatched a new user-owned chat.

The current isolated full GUI authorization, negative-only dialog dismissal, synthetic-only mutation checks and release boundaries are included in both starters. Do not use historical prompts to restore removed installers or undo later scope decisions.
