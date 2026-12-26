# ReelFinch market and product research

Research date: **30 September 2026**. Implementation baseline: **ReelFinch 0.1.2 (3)**. This is completed desk research and a source comparison, not a measured market ranking. The [current candidate/gates](IMPLEMENTATION_STATUS.md) remain authoritative; application code and delivered installers were not changed by this phase.

## Recommendation

Build ReelFinch toward the most understandable native Mac workflow for **identifying, reviewing and naming existing movies, TV/anime and music**. Make the next investment in unfinished-session boundaries, grouped exact-match review, per-file corrections, actionable blockers and demonstrated native quality. The resulting value proposition is a **product hypothesis** to validate, not an established superiority claim.

The immediate dependency is **Jikan's announced public API retirement on 1 October 2026**. Read the [first-party announcement](https://www.patreon.com/jikan/posts/jikan-public-api-161072697?l=en-GB), [provenance note](research/2026-09-30/JIKAN_SERVICE_NOTICE.md) and [continuity options](research/2026-09-30/ANIME_CATALOG_CONTINUITY.md). Its current fixed public host is unsuitable as an assumed long-term anime service. This research neither observed shutdown nor changed providers.

The competitive standard is already high. FileBot documents persistent revert history; other tools offer previews, flexible naming, bulk metadata changes and folder organization. Picard can rename/move with tag writing disabled. Native Mac positioning, music support, preview or Undo alone cannot justify uniqueness. These facts and their limits are documented in the [video comparison](research/2026-09-30/VIDEO_COMPETITORS.md) and [music/filename comparison](research/2026-09-30/MUSIC_AND_RENAMING_COMPETITORS.md), with official sources. ReelFinch's own safety design needs actual end-to-end evidence before any comparative reliability claim.

## Coverage and method

The benchmark set covers **21 shipped products**, **Finder as a built-in baseline**, and **one prelaunch watch-list product**. “Shipped” here means a current public product/download/project presence established by primary sources, not that its current binary was tested. This is a broad relevant comparison, not an exhaustive census or market-share study.

| Research area | Products / subjects | Detailed record |
| --- | --- | --- |
| Video organizers and Mac video metadata | FileBot, tinyMediaManager, MediaElch, Rename My TV Series, TV Rename, Flix Fixer, iFlicks, Subler, MetaMovie; Curator separately marked prelaunch | [Video competitors](research/2026-09-30/VIDEO_COMPETITORS.md) |
| Music identification and general Mac renaming | Picard, Mp3tag for Mac, Yate, beets, A Better Finder Rename, Name Mangler, Renamer | [Music and filename competitors](research/2026-09-30/MUSIC_AND_RENAMING_COMPETITORS.md) |
| Adjacent workflows and user-problem examples | Sonarr, Radarr, Lidarr, Shoko, Hazel, Finder; dated official support discussions | [Workflow substitutes and user signals](research/2026-09-30/WORKFLOW_SUBSTITUTES_AND_USER_SIGNALS.md) |
| Catalog and server contracts | TMDb, TheTVDB, Jikan/MAL, iTunes, MusicBrainz; Plex/Jellyfin naming, order, IDs, editions, tags and service/data terms | [Catalog/server requirements](research/2026-09-30/CATALOG_AND_SERVER_REQUIREMENTS.md) |
| Urgent anime dependency | Announced Jikan retirement, explicit existing-catalog choice, unqualified Tenrai/MAL/private-instance options | [Service provenance](research/2026-09-30/JIKAN_SERVICE_NOTICE.md), [continuity decision record](research/2026-09-30/ANIME_CATALOG_CONTINUITY.md) |
| Native Mac quality and delivery | Apple guidance on selection, errors, keyboard/VoiceOver, contrast/motion, layout, performance, grants, installed upgrades and distribution | [Native quality benchmark](research/2026-09-30/NATIVE_MAC_QUALITY_BENCHMARK.md) |
| Current actual implementation | Exact source paths/lines for remaining convenience, persistence and presentation gaps | [Source opportunities](research/2026-09-30/SOURCE_GAPS.md) |

Primary sources are official project/developer documentation, release notes, developer-authored store listings, Apple guidance and provider/server publications. Public support discussions are **anecdotal signals** only. Retrieval date is not publication date. Storefront/currency/version differences and conflicting older documentation are retained rather than silently normalized. API documentation fetch failures are distinguished from actual endpoint availability.

No competitor was installed, downloaded, launched or timed; no users were interviewed and no market-share, willingness-to-pay, retention, benchmark or accuracy data was collected. No catalog adapter, credentialed request, media upload, account, purchase, external message or desktop action was used. Explicit delegated ownership and review are recorded in the [work board](POLISH_WORK_BOARD.md). A machine-readable URL/identity/check record is retained under `.build/market-research-20260930/`.

Use these evidence labels throughout the work:

- **Documented:** a first-party source describes the capability or condition; runtime remains untested.
- **Source-backed:** current ReelFinch code implements or omits a concrete behavior; this is not full GUI acceptance.
- **Measured:** a recorded actual check, bound to its candidate/scenario. Only the existing status qualifies current app results.
- **Proposed/inference:** our design recommendation, target or conclusion from the sources, still needing validation.
- **Unknown/unrun:** evidence was not established. It does not mean a competitor lacks the feature or an app has failed it.

## Competitive lessons by user job

| Job | Established competitive expectation | ReelFinch implication — inference |
| --- | --- | --- |
| Rename a movie or TV season | FileBot combines matching, rematching, expressions and operation history. Rename My TV Series pairs files/episodes and exposes order choices. Flix Fixer offers a direct Mac organization/template comparison. | Make exact-match correction and season-sized review convenient; show order assumptions where users decide. A short path to the right answer matters more than a broad unverified “automatic” promise. |
| Maintain a whole video library | tinyMediaManager/MediaElch include NFO/artwork/library management and broader metadata workflows. | Treat them as different, wider jobs. Keep ReelFinch's local reviewed organization coherent; NFO/artwork/server administration are not automatically assigned by this research. |
| Choose the right album/edition | Picard, Yate and Mp3tag offer release/file mapping and correction flows. beets supports interactive library/tagging workflows. | Provide an album/series context with visible per-file identities. Preserve unknown recording-only facts; an exact recording can occur on multiple releases. |
| Transform arbitrary filenames | A Better Finder Rename, Name Mangler and Renamer offer live comparison, multistep rules and reuse. Finder already handles basic batch transformations. | Selected-file examples, clear tokens and visible blockers are baseline expectations. Do not require scripting for ordinary media naming. Saved/exportable styles remain a separate feature discussion. |
| Organize anime | Shoko illustrates content-hash/AniDB/player-integrated management; current video competitors expose various episode-order controls. | Make source→target mapping explicit and editable as a group. MAL entries, conventional seasons and other catalogs are distinct. Do not imply that filenames alone identify arbitrary content. |
| Automate future imports | Sonarr/Radarr/Lidarr/Hazel and some direct competitors support broader unattended workflows. | This is a different audience and operating contract. Watch folders, download clients, scripts, uploads, cross-volume moves and server integration remain excluded. |
| Recover after something goes wrong | Some competitors document persistent revert, limited last-run Undo or editing snapshots; detailed interruption semantics often remain unqualified. | Explain recorded partial outcomes and validated inverse operations, then prove the existing recovery design. Do not claim every rival has weak or absent recovery. |

The tables in the detailed chapters provide individual citations and exact qualifications. No weighted product score is assigned: missing public evidence cannot fairly become a zero, and unrelated jobs cannot support a single “best overall” calculation.

## The user problems worth solving first

These are source-backed opportunities, aligned with the documented competitor expectations. They are not observed runtime failures unless separately recorded in status.

1. **Preserve the selected-file boundary when returning to work.** Same-session rescan protection exists, but imported-file limits and unfinished metadata are memory-only. Startup rescans the saved source grant. First restore explicit input boundaries safely or reopen unselected; resume metadata only through versioned identity-validated snapshots and fresh review.
2. **Review an entire season or album without repetitive one-row confirmation.** Batch search exists. Candidate confirmation and anime mapping remain one row at a time. Group review should retain each episode/track identity and let users fix individual exceptions without manufacturing numbers.
3. **Make music queries and release correction practical.** Artist/album are currently read-only search context in the candidate sheet. Let users refine query fields separately from confirmed naming metadata; keep exact release/track selection and unknowns intact.
4. **Make every blocked review explain the affected file and next action.** The domain has structured issues; presentation flattens them to strings. Carry identity/code through to actionable navigation while keeping the reviewed plan immutable.
5. **Help users inspect large mixed folders.** Add media/inclusion facets and artist/album/path search, plus clearer existing-destination choices. Hidden included files must still appear in frozen review.
6. **Make templates easier to evaluate.** Explain that a preset replaces all three media templates and provide selected-file examples. Don't turn leaf-name templates into arbitrary path expressions or infer missing metadata.
7. **Enforce Jellyfin movie-version prefixes across every destination route.** Source follow-up confirmed that the generated basename is not universally checked against the actual parent, especially annotated roots and Custom templates. Validate actual names/paths and explain mismatches; no existing folder is renamed. This is a source gap, not an observed server failure.

Exact evidence and line references are in [SOURCE_GAPS.md](research/2026-09-30/SOURCE_GAPS.md). The [roadmap](PRODUCT_ROADMAP.md) converts these into bounded packets with dependencies and acceptance criteria. Persistence is higher risk than presentation and needs an explicit schema/identity design before implementation.

## Correctness and service readiness are product features

Keep these distinctions visible:

- Catalog choice identifies content; Standard/Plex/Jellyfin/Custom formats names. Correct filenames do not prove server identification.
- Current TMDb/TheTVDB adapters support aired order; alternative orders require exact provider mapping and new qualification. Jikan/MAL entry numbers require explicit reviewed target mapping.
- A recording, a release, and a release-track are different identities. A track-only result must not invent an album edition, disc or position. Existing exact validation is an asset to preserve, not missing functionality to rebuild.
- Music servers rely on embedded metadata as well as layout. ReelFinch currently preserves tags. Do not advertise it as a tagging repair tool.
- No-setup access is not guaranteed availability or commercial permission. Provider terms, rate limits, attribution and distribution rights need current specific review.
- Preview Names is an example/comparison, not rename authority. Final Review Changes must bind included primaries, eligible companions, full paths and directories; every relevant change requires fresh review.

The [catalog/server chapter](research/2026-09-30/CATALOG_AND_SERVER_REQUIREMENTS.md) records current changes and unresolved rights/access questions. It also identifies new server edition conventions as future capability decisions, rather than silently treating existing naming profiles as fully updated support.

## What “best” must eventually mean in evidence

The proposed target is excellent **task success, clarity and reliability** for the agreed local workflows. The [native benchmark](research/2026-09-30/NATIVE_MAC_QUALITY_BENCHMARK.md) defines measurable proposals, not Apple-mandated scores or completed results. Minimum criteria include:

| Dimension | Evidence required before claiming excellence |
| --- | --- |
| Exact identity | Golden fixtures covering ambiguous titles, episode orders, MAL entries and album editions; correct resolved identity or an honest unresolved result. No invented facts or automatic cross-catalog conversion. |
| User comprehension | Users can identify included/hidden files, source/target numbering, affected names/paths/companions and created directories before Apply. Measure errors and corrections, not merely clicks. |
| Workflow efficiency | Time and interactions to a **correct reviewed plan** for single movie, season, anime mapping, album and mixed-folder tasks; compare equivalent jobs and disclose service/setup conditions. |
| Mutation and recovery | Synthetic interruption/stale/collision fixtures; durable recorded outcomes, no overwrites, balanced grants and validated Undo retaining directories. Current native Apply/Undo acceptance remains unrun. |
| Native access | Keyboard-only and VoiceOver task completion, focus/progress/error behavior, contrast/motion and long-path/minimum-window usability. Current runtime acceptance is open. |
| Scale | Reproducible measurements on 100/1,000/10,000-file synthetic workspaces, with machine/build data and separate scan/search/plan/render timings. Existing package count is not a throughput benchmark. |
| Platform/delivery | Exact current candidate on minimum macOS/Intel and installed existing-state scenarios; public Developer ID/notarized/quarantined delivery only if separately authorized. Build slices are not runtime proof. |

A later head-to-head study needs the same declared ground truth, scenarios, hardware and product versions, with unsupported jobs reported separately. Trials, installs, participant sessions, outreach and resumed desktop testing are not part of this completed research. User-study targets in the roadmap are proposed research design, not current data or authorization to contact people.

## Positioning, pricing and release decisions

Suggested positioning: **“Give every file its proper name, with every change reviewed.”** This is a proposal tied to existing product behavior; it is not a certified safety guarantee. Keep the detailed paired bird and native Mac workspace rather than a visual rebrand. The opportunity is coherence across movies, TV/anime and music, with clear boundaries and fewer repetitive corrections.

The detailed purchase snapshots show both free/open-source tools and paid annual/lifetime/one-time offerings. FileBot's current purchase labels differ from older forum prices; storefronts vary and trials differ. Price matching alone is a weak strategy. **No ReelFinch price or business model is selected:** demand, support costs, catalog agreements, beta quality and willingness to pay are unknown. Research supports a clear self-contained DMG and transparent limitations now; charging or publishing needs a separate concrete release decision.

Do not use “most accurate,” “safest,” “fastest,” “fully automatic,” “guaranteed Plex/Jellyfin recognition,” “best on the market” or “production-ready” as current claims. These would require evidence or capabilities beyond this research. Public release also needs specific provider/data-rights and attribution review, signing/notarization and installed/platform acceptance. Neither open-source provider code nor supplying a personal API key alone settles commercial data use.

The next implementation sequence is in [PRODUCT_ROADMAP.md](PRODUCT_ROADMAP.md). Its source-backed packets can proceed within the existing autonomous polish authorization after ownership/contract assignment. Replacement providers, broader features and external gates remain explicit decisions. No routine new architecture/planning approval round is proposed.
