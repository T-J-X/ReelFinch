# Architecture decisions

Accepted design defaults on 2026-09-26. The movies/TV and TMDb/TheTVDB scope was explicitly confirmed by the user. Other defaults may be revised with evidence during implementation; keep this record current.

| ID | Decision | Reason and consequence |
| --- | --- | --- |
| D01 | Native SwiftUI + narrow AppKit bridges | Familiar macOS folder, table, menus and accessibility; no web runtime. |
| D02 | Checked-in Xcode app host + local SwiftPM libraries | Genuine sandbox, assets, signing and app UI tests, with independently testable domain code. |
| D03 | macOS 15.7+, Swift 6 | Stable native APIs and modern concurrency; newer visual APIs must be gated. Beta SDK testing does not prove minimum-OS execution. |
| D04 | Movies/TV with TMDb and TheTVDB first | User-confirmed scope; providers are individually selectable and have separate provenance/auth. |
| D05 | Explicit local/manual workflow | The app remains useful and testable without service accounts or connectivity. |
| D06 | Same-directory file renames only | Preserves library structure and keeps version 1 free of cross-volume copy/delete semantics. |
| D07 | Local writable APFS for initial Apply | Qualify real exclusive-rename/identity/recovery behavior; other volumes can be scanned/previewed until qualified. |
| D08 | Pure naming engine and frozen reviewed plan | Metadata, template and late-response changes cannot silently change what Apply executes. |
| D09 | Exclusive rename + staged dependency groups | Handle collisions, swaps and case-only changes without overwriting existing destinations. |
| D10 | Versioned append-only journal; validated inverse Undo | Partial work and interruptions remain explainable. No promise of atomic batch rollback. |
| D11 | Keychain + scoped folder bookmarks | Avoid plaintext credentials and broad filesystem permissions. |
| D12 | No third-party runtime dependencies initially | Apple frameworks cover the first release; fewer packaging and upgrade dependencies. |
| D13 | Native system controls/materials | Fits Mac behavior and older deployment targets; custom glass has no first-release requirement. |
| D14 | Project-local skill snapshots with hashes | Build chat receives the same guidance/resources without changing global configuration. |
| D15 | ReelFinch working name; swift-like film-bird icon | A distinctive media-oriented identity with the user's requested sleeker bird revision. Name clearance is unverified. |
| D16 | AI as a separate future suggestion boundary | Catalog identity and deterministic filename generation remain authoritative in version 1. |
| D17 | User-requested music extension | Add MusicBrainz and Apple iTunes Search as explicit audio catalogs, plus offline manual naming; filenames only, no tag rewriting or fingerprinting. See SCOPE_UPDATES.md. |
| D18 | Plex/Jellyfin naming and setup guidance | Use documented filename formats while preserving existing directories. Media-server connections and folder organisation are not part of these presets. |
| D19 | Folder and same-parent file drops | Obtain a native folder grant; file drops include only the selected primary media files. Scanning and import remain read-only. |

## Implementation questions that do not block starting

- Verify app-scoped bookmarks, Keychain behavior and sandbox entitlements in the real app host.
- Test APFS case-sensitive and case-insensitive behavior, source identity under concurrent changes, and actual flush behavior. Fail closed if the selected capabilities are unsupported.
- Use provider credentials in the local UI when the user chooses to supply them; fixture tests remain the normal build dependency. Confirm current terms before redistribution.
- Determine the final signing team and distributable bundle ID before public release. A clearly marked local development ID such as `local.reelfinch.app` is sufficient for initial development; no domain ownership is implied.
- Run on macOS 15.7 hardware/VM before claiming minimum-version runtime validation. Inspect SwiftUI SDK 27 macro/isolation changes only if they affect compilation.
- Measure large-directory performance on actual hardware, then adjust batching/concurrency rather than adding speculative infrastructure.
