# ReelFinch research-backed product roadmap

Prepared **30 September 2026**, from the [market research](MARKET_RESEARCH.md) and **0.1.2 (3)** source/evidence. The table preserves the research recommendations; the implementation update below records the subsequent authorized usability pass. The [work board](POLISH_WORK_BOARD.md) remains the only live ownership authority. The work board records actual owners and handoffs; roadmap acceptance criteria remain distinct from current verification.

The goal is a better everyday native Mac workflow for movies, TV/anime and music. Source-backed usability work fits existing autonomous polish authority; this research does not ask for another routine planning round. Provider replacements, later feature discussions and externally gated actions need their specific decisions. The research phase left 0.1.2 unchanged; subsequent implementation has its own candidate and gates.

## Implementation update

The 0.1.3 usability pass implements RF-N1 service presentation, RF-N2 unselected restoration, RF-N3 current anime targets, RF-N4 file/path blockers, RF-N10 actual Jellyfin parent checks, RF-N5 music query refinement, RF-N7 per-file corrections and RF-N8 filtering/folder search. RF-N6 gains a deliberate per-file catalog review queue; automatic album/season mapping and bulk confirmation are not implemented. RF-N9 gains safe preset replacement and clearer token guidance; selected-file template examples remain future work. [Usability results](NATIVE_USABILITY_RESULTS.md) and [current candidate gates](IMPLEMENTATION_STATUS.md) record actual checks. Full native task/keyboard/accessibility performance acceptance remains open.

The subsequent 0.1.4/0.1.5 passes implement reachable individual editing, efficient bulk inclusion, cancellable obsolete filters, indexed counts and selected-import rescans. The **0.1.6 (7)** pass preserves operation feedback after refresh failures, exposes retained metadata in frozen review/History and repairs outer workspace sizing in source. [Continued results](CONTINUED_POLISH_RESULTS.md) preserve that historical checkpoint. Current **0.1.7 (8)** repairs portable native allocation and details Escape, with verified local delivery and ongoing [native acceptance](FINAL_NATIVE_ACCEPTANCE_RESULTS.md).

## Priority and dependency order

| Order / packet | Concrete outcome | Evidence and dependency | Suggested file boundary — not an ownership assignment |
| --- | --- | --- | --- |
| **P0 / RF-N1: Jikan continuity presentation** | Clearly explain the announced public-host retirement; retain explicit provider choice, manual anime naming and reviewed raw/target mappings. | [Service notice](research/2026-09-30/JIKAN_SERVICE_NOTICE.md). This is urgent explanatory work; a replacement service is a separate decision. | Coordinator-owned `SettingsModel`/`LibraryModel` readiness contract; worker presentation in Settings/candidate/workflow views only after contract agreement; coordinator localization/docs. |
| **P0 / RF-N2: selected-import relaunch boundary** | Returning to a file selection cannot silently broaden it to sibling primaries. Restore only the explicit boundary with verified identities, or reopen unselected with a clear explanation. | [Source gap](research/2026-09-30/SOURCE_GAPS.md). Session state is memory-only; same-session rescan protection already exists. No reproduced runtime failure is claimed. | Coordinator `LibraryModel`/`FolderAccessStore` contracts; independently owned new versioned app-state component and meaningful fixtures if chosen. No journal-schema rewrite. |
| **P1 / RF-N3: editable reviewed anime targets** | Reopening a mapping starts with the latest reviewed target and immutable source evidence; users can review related files together. | Depends on agreed raw-source/current-target value contract and RF-N1 presentation. Existing reopening favors original provider metadata. | `AnimeMappingModel`, `AnimeMappingSheet`, coordinator handoff for `LibraryModel`; domain mapping values/tests only if truly required. |
| **P1 / RF-N4: actionable review issues** | A blocked review names the affected file/path, reason and next valid action. Navigation returns to the relevant correction without changing the frozen plan. | Domain `PlanIssue` already has identity/code; UI currently reduces messages to strings. No executor change needed. | Coordinator issue-presentation snapshot contract; `RenameReviewSheet`, `LibraryPresentation`, relevant inspector/destination navigation. |
| **P1 / RF-N10: Jellyfin version-prefix correctness** | Validate the actual movie-version leaf against its exact destination parent across in-place, direct-folder and organized routes, including Custom templates and annotations. | [Confirmed source gap](research/2026-09-30/SOURCE_GAPS.md); current enforcement is partial. Server acceptance remains unrun. | Agreed naming-output/destination compatibility check in domain/planning, owned independently from presentation. No existing directory move/rename or server call. |
| **P1 / RF-N5: refine music search separately** | Edit title/artist/album search context in the candidate sheet; keep confirmed naming facts intact until accepting another exact result. | Current title-only query editing requires leaving the sheet for artist/album correction. Exact release/track resolve already exists. | `CandidateSheet` and coordinator query/generation contract; provider adapters only if a concrete supported query gap is found. |
| **P1 / RF-N6: grouped exact confirmation** | Review a series/season or album as a group, with each source file and exact episode/release-track identity visible and individually correctable. | Batch search exists. This adds confirmation convenience; it follows RF-N3/RF-N5 contracts rather than rewriting search. | New group-review value/model/view boundaries, coordinator selection/generation contract. Keep existing one-file route. |
| **P1 / RF-N7: efficient per-file correction** | Navigate next/previous or use an explicit per-row correction grid for episode titles/numbers, tracks/discs and movie parts. | Complements existing shared Keep/Set/Clear. Shared batch edits deliberately preserve individual numbering. | `ManualMetadataSheet` or a focused new correction view/model; existing batch semantics remain unchanged. |
| **P2 / RF-N8: inspect and choose at scale** | Artist/album/path search; media/inclusion facets; searchable existing-folder choices with recognized-context explanations. | All hidden included rows remain in review. Existing planner reuse/ambiguity logic stays authoritative. | Coordinator filters/search contract; `LibraryTable`, `DestinationSheet`/`DestinationModel` as separately owned packets. |
| **P2 / RF-N9: relevant template examples** | Explain preset replacement of all three templates; show selected-file facts and required-field errors alongside synthetic examples. | Current preset/template implementation already exists. Saved named styles/export remain a future discussion. | Coordinator `SettingsModel` contract; worker `SettingsView`/preview presentation; no arbitrary template-path interpretation. |
| **Cross-cutting / RF-Q1: native quality** | Keyboard/VoiceOver labels, focus, progress, long paths and minimum-window behavior meet a declared task benchmark. | [Native benchmark](research/2026-09-30/NATIVE_MAC_QUALITY_BENCHMARK.md). Source improvements can proceed; current native checks are blocked by an unrelated macOS dialog. | Narrow view/menu/bridge packets with localization reserved to coordinator. Preserve all startup protections. |
| **Cross-cutting / RF-Q2: candidate qualification** | Every new candidate binds affected checks, exact Release/DMG/PKG and honest open gates. | Existing package/model evidence is useful, but does not pass native, live, installed or other-host gates. | Coordinator builds/evidence/packaging only; independent read-only review. Serialize build/desktop locks. |

P0 precedes convenience expansion. RF-N3/N4/N5 can then be parallel packets after shared contracts; RF-N6 follows their reviewed value contracts. Persistence and grouped review are meaningful state changes and should not be hidden inside a wording patch. No dates or effort estimates are asserted without implementation discovery.

## Acceptance criteria for the next packets

### RF-N1 — honest provider continuity

- Make the public-service dependency understandable in provider readiness/search guidance and current instructions. Use dated evidence; don't describe a scheduled retirement as a demonstrated outage or promise a retry will fix it.
- Keep the user's explicit catalog preference, preserved identities and manual metadata intact. No alternate request is sent automatically; no existing selection becomes another catalog.
- Retain offline anime movie/episode naming and renewed review of target mappings. Clear failure/retry/cancellation preserves correct state.
- A future approved provider must have its own name/provenance, required access/terms, fixtures and live gate. See [continuity options](research/2026-09-30/ANIME_CATALOG_CONTINUITY.md); schema compatibility alone is insufficient.

### RF-N2 — resume inputs without execution authority

- Relaunch a synthetic three-file selection from a parent containing unrelated supported siblings: no sibling gains inclusion through restoration. Include rescan, changed/missing file, renamed/replaced parent, stale/unavailable grant and companion cases.
- Version app-owned session data explicitly. Bind boundaries to the granted physical root and actual file identities; a path alone cannot adopt a replacement file. Preserve old preferences/grants/history and handle a missing/unsupported snapshot safely.
- A minimal fix may restore the selected-input boundary or reopen unselected. Do not treat broader metadata/destination resume as implemented by that fix.
- If unfinished metadata is later persisted, preserve immutable provider evidence and explicit overrides; revalidate facts/files and require fresh proposal review. Do not serialize executable authority, resurrect a frozen plan or write media on startup.
- Use atomic durable app-state replacement where persistence is chosen; corrupt/truncated data must fail safely without deleting real state. Keep schema-1/2/3 journal and legacy JSON/digest contracts unchanged.

### RF-N3 / RF-N6 / RF-N7 — grouped review with exact identities

- Display each source file, raw catalog identity/number and reviewed target side by side. Group context is convenience, never proof that all files share a series/release.
- Changing target values clears the relevant review acknowledgment. Reopening preserves the latest reviewed target for editing while keeping raw source evidence distinct.
- Keep individual episode/track/part values by default. If explicit sequence entry is proposed, show every generated target before confirmation and require the user to choose its ordering. No inferred offsets, gap-filling or silent aired/DVD/absolute conversion.
- Leave unresolved/missing/duplicate relationships actionable. Do not auto-confirm by rank, title similarity or an uncalibrated percentage. Ambiguous occurrences of a recording in a release must still block resolution.
- Cancellation or a newer query/import/settings change prevents stale results from being installed. Confirmation records metadata only; execution still requires frozen Review Changes.
- Cover mixed types, partial matches, multi-episode files, specials, repeated recordings, multidisc albums, unknown fields and a user-corrected row. Preserve existing one-file and shared Keep/Set/Clear behavior.

### RF-N4 / RF-N5 / RF-N8 / RF-N9 — explain and correct

- Structured issue presentation retains identity/code and a correct, accessible affected-row/path link. Missing grant, collision, metadata and destination ambiguity have distinct valid next actions; no misleading generic “Retry.”
- Search-query editing changes query state, not confirmed facts. Cancellation/no results/unavailability retain the old confirmation and never revive stale candidates.
- Search/facets never change selection/inclusion. Counts explain hidden included files; final review remains complete across filters and includes all eligible companions/directories.
- Existing destination choices expose recognized category/movie/show-season/artist-album context; ambiguity stays blocked and later exclusive identity checks remain in force.
- Template examples use only known current facts, show missing required fields, preserve extensions and the separate destination model. Explain replacement before discarding custom text; keep native text undo.

### RF-N10 — validate actual version names and destination

- For movie paths claiming Jellyfin version grouping, compare the actual generated basename to the actual parent folder basename, including year and provider annotation. Cover all destination modes and Custom templates; current organization checks alone are insufficient.
- Use synthetic annotated/plain/Unicode/sanitized parents, matching and mismatching leaves, selected exact movie roots and reused hierarchy children. Avoid both false acceptance and rejecting a correctly matching Custom leaf.
- A mismatch produces an actionable proposal issue; do not rename an existing folder, silently change metadata/template or append uniqueness text to claim compatibility. Preserve immutable review, legacy plan digests and journal schemas.
- These checks qualify a documented naming rule only. They do not prove actual server identification, multi-version playback or live catalog coverage.

## A concrete comparison corpus

This is a **proposed** golden corpus, not generated files or completed tests. Use fictitious synthetic media and fixture metadata; exact provider-schema identities in offline fixtures must be clearly marked as synthetic. Real Silo/media remains read-only. No catalog database downloads or licensed bulk snapshots are needed.

| Scenario | Ground truth / expected decision |
| --- | --- |
| Same-title movies in two years | Two distinct movie IDs; accept only the reviewed intended year/identity. |
| Movie edition and split part | Preserve distinct editable edition/part facts and complete reviewed companion paths; no silent suffix merely to avoid a clash. |
| TV country/remake variants | Keep series premiere year and exact provider series/episode identities distinct. |
| Aired versus another order | Adapter's supported aired order is explicit; unimplemented order is not mislabeled or guessed. |
| Specials and multi-episode file | Season zero stays zero; consecutive range constraints enforced; missing title stays unknown. |
| Anime sequel/part entry | Retain MAL-entry-relative IDs/numbers and the different reviewed target series year/season/episodes. |
| Anime remapping reopened | Current reviewed target seeds editing; raw provider evidence remains unchanged. |
| Standard/deluxe/remaster album editions | Recording may be shared; release and exact disc/track identity decide the intended edition. |
| Repeated recording and multidisc release | An ambiguous recording occurrence blocks until an exact track mapping is established; no invented positions. |
| Loose music track without album facts | Unknown release/album/track remains unknown; manual route and required-field errors are clear. |
| Mixed folder and selected-file relaunch | Inclusion/filter/import boundaries remain exact; unrelated siblings/sidecars do not enter execution. |
| Existing hierarchy and missing descendants | Reuse correct existing context; list every new directory; ambiguity/collision blocks. |
| Stale/cancelled/outage search | Never change catalog automatically or install superseded results; retain confirmed facts. |
| Collision/interruption/Undo | No overwrite; recorded partial outcomes and revalidated inverse; created directories retained. |
| Long/Unicode/case-only names | Complete paths readable, normalization/case behavior preserved and safely staged where required. |

Measure separately: exact identity errors/unresolved results, user corrections, time to **correct reviewed plan**, query/setup cost, comprehension, cancellation response and local scan/plan/render cost. Never count a plausible wrong match as success. Competitors must be evaluated only on equivalent supported jobs and their actual versions; no head-to-head scores exist yet.

For a later usability study, a proposed starting design is **12 participants across novice, experienced-server and music/anime workflows**, balanced task/product order and stated prior experience. Observe whether they can explain included files, target numbering and changed paths before Apply. Predeclare success/error definitions and retain anonymized aggregate results only with specific consent. This is a design proposal, not statistical representativeness, recruitment authority, an interview result or permission to send external messages.

## Scope decisions kept separate

| Idea from the research | Why it is not an assigned polish packet |
| --- | --- |
| Tenrai, official MAL API, private Jikan or another catalog | Changes the explicit service/capability contract; requires data/access/identity and user scope decisions. No base-URL swap under an old label. |
| Verified DVD/absolute/provider-defined orders | Requires exact provider mappings and corresponding server compatibility; current adapters advertise aired behavior. |
| Reading embedded tags/local technical metadata | Already recorded as a later feature discussion; requires source/override/privacy and format-support design. Tag **writing** remains excluded. |
| Saved styles, template/review export or richer reusable recipes | Useful competitor expectation, but handover places them in later product discussion; no fabricated implementation claim. |
| New catalog IDs in generated folders, TV editions or new version tokens | Current folder contracts/persistence need an explicit capability change and compatibility design. Existing directories cannot be moved/renamed. |
| NFO/artwork writing, server connections, library-player synchronization | Extends the current filename/local-organization job. No server recognition guarantee from naming alone. |
| AI matching/rule generation or content fingerprinting | Neither needed nor validated for current flows. Fingerprinting/uploads are excluded; a new AI proposal needs explicit scope and evidence. |
| Watch folders, CLI automation, cross-volume/NAS mutation, folder moves/deletion | Changes operating and safety contracts; excluded by current user instructions. Research does not authorize it. |
| Public pricing, sales, auto-updates, Developer ID/notarization/publishing | Commercial/legal/trust and external-action decisions. Prepare concrete release evidence first; don't install, upload or publish automatically. |

## Verification and release discipline

Implementation uses existing SwiftUI/Xcode/package architecture and the accepted paired artwork. Preserve the GeometryReader split allocation, stable 190-point comparison host and explicit initial open/reopen callback. UI state remains `@MainActor @Observable`, immutable Sendable snapshots cross boundaries, and bounded filesystem work stays off the UI/cooperative executor. New defaults/snapshots are persistence changes requiring meaningful fixtures, not cosmetic cleanup.

After meaningful code changes, run affected checks and package tests as appropriate, then `./scripts/build.sh -configuration Release` separately, with serialized shared outputs. Do not run `scripts/test.sh`. Build and review do not pass full GUI acceptance. Bind new source/versions/executable/DMG/PKG hashes and actual results to one current-candidate gate record; previous 0.1.2 results qualify only that unchanged app.

The latest Complete all instruction resumed isolated app-only native acceptance; the first case was interrupted by an unrelated UserNotificationCenter dialog, so further desktop work remains blocked until the user clears it. Current live-provider credentials/contact, installed-state/upgrade, macOS 15.7/Intel and public-distribution gates remain open until their applicable prerequisites and authorization exist. Independent source work can continue. Any future native/performance/head-to-head measurements must use their actual authorized bounded scenarios and disclose failures/unrun portions.

This roadmap selects what to improve and how to assess it. It does not certify production quality, assign fictitious agents, reopen Finder automation or silently expand the product.

## Acceptance completion — 0.1.4 (5)

The [current results](ACCEPTANCE_COMPLETION_RESULTS.md) add reachable individual edit navigation, efficient bulk inclusion and eight compiled native acceptance scenarios. Package/model/read-only stored-state/build/installer checks passed; live iTunes search and exact resolution passed. Jikan returned HTTP 504; unavailable configured credentials/contact and the unrelated desktop dialog keep remaining live/native gates open. Historical 0.1.3 and research acceptance statements above retain their original scope. No market-leadership or complete production qualification is claimed.
