# ReelFinch provider architecture

> Current scope: explicit video choices are TMDb, TheTVDB and Jikan (MyAnimeList); music choices are iTunes and MusicBrainz. [Scope updates](SCOPE_UPDATES.md) supersede the initial exclusions below. Actual implementation evidence is recorded in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

**Service continuity update, 30 September 2026:** Jikan has announced public-host retirement. The current adapter still uses that host. [Dated notice/provenance](research/2026-09-30/JIKAN_SERVICE_NOTICE.md) and [explicit options](research/2026-09-30/ANIME_CATALOG_CONTINUITY.md) distinguish research from integration. Offline manual naming remains useful; no replacement, private endpoint or hidden fallback is implemented.

## Current anime adapter — 27 September 2026

The user explicitly chose **Jikan / MyAnimeList — no account setup**. `JikanProvider` uses the read-only v4 anime search, entry-detail and exact episode endpoints. Jikan is an unofficial MyAnimeList service. No credentials, media bytes or local paths are sent. Video and music preferences remain separate; Jikan is an additional explicit choice, never an automatic fallback. Its movie mode is for anime movies. Existing confirmed TMDb/TheTVDB selections retain their provenance.

MyAnimeList episode identifiers are entry-relative numbers, so ReelFinch records each identity as `entry:episode` and verifies the returned episode URL belongs to that entry. Source numbering is labelled **MyAnimeList entry numbering**, with internal `.absolute` and raw `myanimelist-entry` provenance. This does not assert a franchise-wide absolute sequence or aired order. An explicit mapping review supplies target series title/year, season and one target number for each fetched episode. Catalog IDs, original episode numbers, titles and nullable filler/recap facts survive that mapping. Missing facts remain unknown. Changing a mapping requires renewed review; no season is invented from an anime sequel or filename.

Requests share a 1.05-second minimum interval across adapter instances, serial transport, bounded caching, cancellation and the existing retry/Retry-After policy. Search does not impose a hidden content filter. No cross-catalog ID lookup or automatic TMDb/TVDB numbering conversion is offered. See [ORGANIZATION.md](ORGANIZATION.md) for Plex/Jellyfin order requirements and the [official Jikan API reference](https://docs.api.jikan.moe/). Its published terms link returned 404 during research; the API implementation's MIT license is not a license for the underlying catalog data. Public-distribution review remains separate from this local integration.

The remaining sections preserve the initial architecture contract; their two-provider and no-music restrictions are historical.

Status: implementation specification. Official documentation checked on 26 September 2026. No authenticated API calls or provider account qualification have been performed.

## Release scope and authority

The first release renames movies and television media using **TMDb and TheTVDB**, with a complete, selectable adapter for each. Build TMDb first to prove the shared contracts, then TheTVDB before declaring the first release complete. The user explicitly selected movie and TV metadata as the initial scope.

Catalog providers supply identifiable movie, series and episode records. They do not receive media contents and never perform filesystem operations. ReelFinch parses filenames locally, queries the selected catalog, presents candidates and creates a reviewable rename plan. The rename planner and executor remain independent of networking.

The app also works without credentials: local parsing, manual title/year/episode correction, naming templates and preview/apply/undo remain available. Online matching is unavailable until the relevant catalog is configured; this is a useful local mode, not a fabricated metadata result.

AI suggestions and music are future extensions. **Do not build AI settings, model pickers, AI network requests or MusicBrainz support for the first release.** The extension boundaries below prevent future additions from changing catalog authority or rename safety.

## Selection and visible behavior

Settings stores one preferred catalog, initially TMDb. Each batch has one explicitly selected catalog for both movie and television searches. The user may override it for the batch or explicitly choose “Search with TheTVDB” or “Search with TMDb” for selected rows. A changed preference or batch selection applies to new searches; existing matches and their provenance remain unchanged until an explicit rematch of those rows. There are no separate movie/television defaults in version 1.

The matching toolbar identifies the selected catalog and whether its credentials are ready. An unavailable provider offers credential setup, another configured catalog or manual entry. There is no automatic cross-provider fallback: it would disclose a title to another service and can change episode numbering. The user explicitly chooses “Search with TheTVDB” or “Search with TMDb.”

Every catalog candidate and catalog-selected match carries a provider badge, stable identifier, human-viewable catalog link, requested language, actual title language when available, and retrieval time. Manually supplied metadata carries explicit “Manual” provenance and a local revision, with no fabricated catalog ID or catalog link. Repeated files from a series share a series choice within the batch. Choosing a series still requires an unambiguous episode mapping for every file.

Do not combine one provider's season number with another provider's episode title. A selected match has a single authoritative catalog record set. External IDs are links for a deliberate lookup, not permission to merge incompatible numbering systems.

## Capability and authentication matrix

| Adapter | Required first-release capabilities | Credential design | Release considerations |
|---|---|---|---|
| TMDb | Movie and TV search, detail lookup, series/season/episode metadata, locale-aware titles, supported external-ID lookup | User supplies an API Read Access Token; send it as an HTTP bearer header. TMDb also permits a v3 query API key, but ReelFinch should prefer headers to reduce accidental URL logging. | Noncommercial API use requires attribution. Commercial distribution requires checking the applicable license with TMDb. |
| TheTVDB v4 | Movie and series search, detail lookup, available season types, episode retrieval in the chosen order, translations and available remote IDs | User supplies an API key; call `/login`, store the returned bearer token securely, and refresh under a single credential actor. The published schema also accepts optional `pin`; only request it when the user's applicable access arrangement requires it. | Its current public API page uses revenue-based licensing tiers and attribution. Do not tell every user that a paid subscriber PIN is required. |
| Local/manual | Deterministic filename parsing and explicit user values | None | Available without network access or provider accounts; label manually supplied metadata. |

Provider capabilities must be represented by data, not by scattered `if provider == …` conditions in views. The initial set covers supported media kinds, search/detail/translation/external-ID capabilities and available episode ordering. An adapter may reject a capability that a particular catalog record lacks, even when the provider generally supports it.

Use direct `URLSession` HTTP adapters and `Codable` response DTOs unless implementation reveals a concrete need for an SDK. Avoid committing to a general plugin loader, remote scripts or third-party executable providers.

## Swift boundaries

Use Swift 6 strict concurrency, `Sendable` value types crossing isolation boundaries, `@MainActor` observable UI state and actors only for genuinely shared mutable state. Async APIs alone do not move CPU-heavy parsing off the main actor. Preserve cancellation between parsing, HTTP, pagination and decoding steps.

The following names describe responsibilities; the application architecture may choose equivalent names while preserving the boundary.

| Boundary | Contract |
|---|---|
| `MetadataProvider` | Async throwing search and detail methods; stable provider identity and supported capabilities. Accepts normalized queries and returns domain records, never filesystem URLs. |
| `MovieMetadata` / `SeriesMetadata` / `EpisodeMetadata` | Separate typed domain records. Provider IDs are scoped by provider and media kind; preserve raw IDs as opaque strings. Movie release year and series first-air year remain distinct. |
| `EpisodeOrdering` | Typed order identity plus the provider's raw order identifier. Includes aired, DVD, absolute and provider-defined order when actually available; unsupported choices are visible and cannot be guessed. |
| `MatchEvidence` | Parsed facts, provider facts, agreements, conflicts, missing facts, source record IDs, retrieval time and matching algorithm version. |
| `MatchDecision` | Unresolved, suggested, user-selected or manually supplied, with explicit reasons. Separate this state from whether a rename plan has been approved. |
| `MetadataProvenance` | `catalog(...)` preserves provider, typed record IDs and retrieval evidence; `manual(...)` preserves a local selection identity, supplied values and revision without requiring a provider. Catalog-based overrides retain their source and the explicit edits. See `RENAME_ENGINE.md` for the selection contract. |
| `ProviderHTTPClient` | HTTP transport, origin checks, bounded payloads, cancellation and normalized errors. Request construction remains adapter-specific. |
| `CredentialStore` | Keychain reads, writes and removal; keys are indexed by provider and credential role. No `UserDefaults` secret storage. |
| `ProviderSession` | Actor coordinating authentication refresh and session state. Expired tokens cause at most one shared refresh, preventing parallel refresh storms. |
| `MetadataCache` | Actor owning persistence, deduplicated requests, cache policy and eviction. Cache DTO schema and adapter versions are explicit. |
| `MatchCoordinator` | Performs parse → search → evidence → candidate review. Receives injected providers, cache, clock and transport; has no rename authority. |

Provider DTOs belong inside each adapter. Domain models must not inherit a provider response shape or depend on an HTTP SDK. Decoding ignores additive unknown fields while rejecting missing identity fields or malformed order references.

Use injectable transport fixtures for development and tests; account credentials are not needed for the offline build or test suite. Keep small representative, redacted fixtures and their source/version metadata. Do not dump complete licensed databases into the repository.

## Filename matching pipeline

1. **Parse locally.** Extract likely title, year, media kind, explicit provider/external ID if supported, `S01E02` or `1x02` tokens, multi-episode ranges, specials, air date when explicit, edition and release noise. Retain the original tokens for review. Unknown patterns remain unresolved. An absolute episode number must not be interpreted as a season/episode pair.
2. **Constrain the query.** Search movies and series separately. Send a normalized title and useful year/language/region filters; avoid full local paths. Use a valid explicit ID through a supported lookup before a broad title search, but still check for a media-kind conflict or contradictory parsed facts.
3. **Group conservatively.** Deduplicate identical movie searches and series queries. Directory names may offer local context, but do not assume every file in one folder is the same series or movie. A user series selection can be applied to explicitly selected related rows.
4. **Retrieve details.** A search hit is a candidate, not complete canonical metadata. Load enough details to show title, original title, year, distinguishing overview when available and provider ID. Fetch the selected series order and exact episode records before planning filenames.
5. **Evaluate evidence.** Record title/alias agreement, year agreement, explicit ID match, episode existence, selected order and conflicts. Provider popularity or search rank may order ties; neither is a probability of correctness.
6. **Present a decision.** Distinguish “Strong match,” “Review needed” and “Unmatched.” Provide short reasons such as “Title and year match; ID TMDb movie:…”, “Two series share this title,” or “Episode 12 absent from the selected order.” Do not display uncalibrated percentages such as “97% confidence.” A strong match may preselect a candidate, but filesystem changes still require the reviewed apply action.
7. **Freeze the selection.** Store an immutable snapshot of selected metadata, typed provenance, order, locale, evidence and user overrides in the rename plan. Catalog provenance includes provider and record IDs; manual provenance does not. Later cache refreshes cannot alter the plan. Explicit rematching or changes to a row's selected provider/order/template regenerate and require review of affected rows; changing only the preferred provider does not rewrite existing matches.

Examples that require explicit handling:

| Input or situation | Required outcome |
|---|---|
| `Dune.2021.2160p.mkv` | Query movie title “Dune” with year 2021; show a distinct 1984 result as a different candidate if returned. |
| `The.Office.S01E01.mkv` | Present plausible country/year variants; do not use popularity as proof of the intended series. |
| `Show.S00E02.mkv` | Keep season zero as specials; do not silently convert it to season one. |
| `Show.S01E02E03.mkv` | Resolve both episode records in the same selected order; retain a multi-episode naming representation. |
| `Show.105.mkv` | Treat “105” as ambiguous unless a local rule or user choice establishes absolute versus season/episode numbering. |
| Filename year differs by one from a catalog release year | Explain the discrepancy; regional premieres can differ. Do not silently ignore it or hard-reject every variant. |
| Localized title missing | Show the fallback source title and language; never claim it is a retrieved translation. |
| Episode title is unavailable | Permit a reviewed template using series and episode numbers; do not invent the title. |
| TMDb and TheTVDB disagree | Retain separate candidate provenance and require an explicit provider/order choice. |

## Episode ordering, languages and IDs

First release must support standard aired order for each catalog and expose any implemented alternative order only after the adapter can retrieve and preserve its exact mapping. TMDb episode groups and TheTVDB season types are provider-specific concepts. They require adapter mappings, not interchangeable integer enums. If DVD or absolute order is unimplemented, say so in the relevant choice rather than displaying it as working.

TheTVDB order types should be obtained from its documented capability endpoints or current typed data, not guessed from display labels. Paginate complete episode sets when needed; do not interpret an incomplete first page as a missing episode.

The fetched TheTVDB v4 specification documents `/seasons/types`, `/series/{id}/episodes/{season-type}` and its translated `/{lang}` variant. Episode lists require a `page` query parameter, starting at zero. The season-type examples include `default`, `official`, `dvd`, `absolute`, `alternate` and `regional`: `default` means that series' default order, so it must not be silently labeled “Aired.” It also documents `/search`, `/search/remoteid/{remoteId}`, separate movie/series extended-detail routes and entity translation routes. Use these verified contracts as the integration starting point and check current schemas before coding.

Maintain requested UI metadata language separately from original language and regional release preferences. Language selection changes translated title preference, not the underlying ID. Cache these preferences independently. Preserve Unicode and diacritics in domain metadata; filesystem sanitization belongs to the naming layer. Transliteration is an explicit naming preference.

Do not treat an IMDb ID, TMDb ID and TheTVDB ID as interchangeable strings. Model an external-ID namespace and type-check its use. Catalog identities scope movie versus series versus episode as well as provider, because numerical IDs can overlap.

## Cache, rate limiting and failure behavior

Cache keys include provider, adapter schema version, endpoint/query, media kind, ID or normalized search, language, region and episode order. Do not include credentials. Partition any account-sensitive responses if introduced later. Deduplicate concurrent identical requests and fetch one series season once for its related files.

Use a small bounded metadata cache. Provisional engineering defaults are one day for search results, seven days for catalog details, shorter expiry for not-yet-aired episodes, and a few minutes for empty searches. These are application defaults, not a statement of provider caching rights: verify the applicable terms before public distribution and make policies configurable. Record fetch and expiry times. Offer “Use cached result” with stale status when offline; never silently represent stale data as fresh. Clear cached metadata independently of deleting credentials.

Each provider has a request scheduler with low bounded concurrency. A provisional starting point of two concurrent catalog requests avoids flooding the service; tune only with evidence. Honor `Retry-After` when supplied. Retry idempotent reads for rate limits and transient failures with bounded exponential backoff and jitter. Do not retry invalid credentials indefinitely. Do not retry an explicit cancellation. Cancellation of one consumer must not destroy a deduplicated request still needed by other consumers.

TMDb documents that its old 40-per-10-second limit is retired; its current approximate upper bound can change. Do not hard-code the historical limit or treat the stated approximate rate as a guaranteed allowance. TheTVDB limits and account permissions must be observed from current documentation and live responses during integration; this architecture does not invent a fixed entitlement.

Translate failures into actionable states: missing credential, invalid credential, access not permitted, rate limited with retry time if known, offline, timed out, unavailable, malformed response, unsupported order, no candidate, or cancelled. A failure affects only the dependent rows. Preserve already reviewed choices and permit manual editing. Store HTTP status and redacted request IDs for diagnostics, never API headers or complete private paths.

## Credentials and data disclosure

Store catalog keys, optional TVDB PINs and session tokens in Keychain using a ReelFinch-specific service name and provider/role account identifier. Disabling a provider stops new requests; removing credentials deletes its Keychain items and in-memory session. Do not ship a developer-owned secret in the binary or ask users to paste keys into a chat, project file or terminal command.

Only contact configured official HTTPS catalog origins. If a response or redirect changes origin, do not forward authorization headers. Cap response sizes and redact authentication fields from logs. Movie and TV artwork is separately opt-in. The provider returns a path or URL with a catalog record. The image loader accepts only checked TMDb or TheTVDB poster locations and rejects redirects. See [catalog and artwork review](CATALOG_ARTWORK.md) for cache scope, source controls and native checks.

First-release network payloads contain title search text, useful year/episode context, language preferences and provider IDs. Media bytes, subtitle text, folder paths and directory listings are never uploaded. Tell users this beside provider configuration. Local diagnostics should avoid filenames by default; an explicit exported diagnostic bundle must show its contents before sharing.

Do not claim that a cloud lookup is private merely because media bytes stay on disk: search titles still leave the Mac. The offline/manual mode must issue no network requests, including credential validation, artwork or connectivity checks.

## Attribution and account qualification

TMDb requires its approved logo and the notice **“This product uses the TMDB API but is not endorsed or certified by TMDB.”** Place this in About/Credits, keep the logo less prominent than ReelFinch branding and follow its logo guidance. Retain source labels beside matches as useful provenance.

TheTVDB currently requires attribution with a direct link to TheTVDB.com visible to users viewing its metadata unless otherwise approved. Include the linked source in candidate/match details; an About-only credit is insufficient for this GUI requirement. Its suggested wording is “Metadata provided by TheTVDB. Please consider adding missing information or subscribing.”

Do not hard-code provider pricing into the product or this architecture. Link users to official account and licensing pages. Personal development can use the user's applicable credentials; a public or commercial release must qualify its actual distribution and revenue arrangement. No automatic sign-up, payment, subscription or license purchase belongs in the build task.

## Future extension: AI suggestion providers

Reserve a separate `SuggestionProvider` contract, not another implementation of `MetadataProvider`. Its future input is minimal normalized filename text, parsed facts and a bounded list of catalog candidates already retrieved. Its result is a schema-validated suggestion referring to supplied candidate IDs, or an explicit abstention. Any claimed new catalog ID must be resolved against that catalog before it can become metadata. AI text is not authoritative evidence.

The first AI use case is helping interpret an ambiguous filename or ranking existing candidates. It cannot name arbitrary filesystem destinations, execute tools, read directories, run shell commands, approve changes or select a different network provider. Filename and catalog text are untrusted data, never instructions. Deterministic matching remains usable without AI.

| Future adapter | Grounded integration direction | Requirements before implementation |
|---|---|---|
| OpenAI | Responses API with a supported structured-output model; official APIs use bearer credentials. | Fetch current API/model guidance, verify model access and output schema behavior, use `store: false` where supported and explain that this is not a promise of zero retention. |
| Anthropic | Messages API and current documented authentication/version headers; the retrieved overview supports bearer authentication and documents `x-api-key` as a legacy fallback. | Recheck exact headers and structured-output capabilities at build time. Treat API version separately from model identity. |
| Gemini | Current documented content-generation API and schema-constrained output; API keys use the documented authentication mechanism, currently `x-goog-api-key` in REST examples. | Recheck standard versus authorization key requirements and available APIs at implementation time; avoid assuming all account tiers have identical data policies. |
| Ollama | Local HTTP API with a downloaded, locally executing model. Local requests normally need no API credential. | Discover installed models; require a reachable local service and an appropriate structured-output capability. A loopback endpoint can still route to a cloud model: a “Local only” promise requires cloud routing disabled and a verified local model. |

Do not prescribe a “latest” model string in source or this document. Future setup must let users select supported, available models, show the exact model identity used and preserve it in suggestion provenance. A release-maintained capability list may constrain models where discovery cannot establish output features. Never download a model without a visible user action.

Hosted AI is opt-in per provider and displays what will be sent. A future bring-your-own-key desktop path stores the user's own credential in Keychain and must be reviewed against then-current provider requirements. A distributed app-funded service must keep service-owned credentials on a backend; Keychain in a shipped client is not a way to hide the developer's shared secret. No backend or AI credential flow is needed for version one.

Before an AI batch, show provider/model, item count, token/output limits and a cost estimate only when a current pricing basis is available. An estimate is not a hard invoice cap. Enforce request/token budgets, limit output, deduplicate suggestions and show actual reported usage. No silent paid retries after a budget is exhausted and no fallback to another billable provider. Avoid media uploads, web-search tools and autonomous agent loops.

OpenAI's fetched data-controls documentation says API data is not used for training by default unless opted in, while abuse-monitoring retention can still apply. Do not extend that claim to other vendors or translate it into “nothing is retained.” Present each provider's current policy during its future setup.

## Future extension: music

MusicBrainz is a separate later feature because recordings, releases, artists and track/disc numbering differ from movie/TV models. Its current read API does not require an API key, requires a meaningful application `User-Agent`, and its ordinary source-IP rule is approximately one request per second. Album-edition matching, tags and acoustic fingerprints require their own design. Do not route music files into the initial movie/TV matcher.

## Acceptance checks

- TMDb and TheTVDB can each search and select a movie and a television series through injected fixtures, and live smoke tests run only when the user has configured applicable credentials.
- Selecting an episode preserves provider, series identity and selected order through the rename preview and journal metadata.
- Same-name films/series, missing years, remakes, specials, multi-episode files, translated titles and unavailable episode metadata produce honest evidence and review states.
- A TVDB token refresh is deduplicated under concurrent requests; failed credentials, pagination, rate limits, timeouts and cancellation do not corrupt reviewed matches.
- Missing credentials and offline mode still permit local parsing, manual correction and a valid rename plan without any network calls.
- Credential removal clears session access; logs and fixtures contain no secret values or private paths.
- Attribution appears in the required GUI locations. Matching does not upload media, full paths or subtitles.
- No initial-release AI requests, model selectors or hidden automatic provider fallbacks exist.

## Official sources and research limits

The following pages were fetched directly on 26 September 2026. These are documentation references, not a claim of an authenticated integration or legal clearance.

1. [TMDb application authentication](https://developer.themoviedb.org/docs/authentication-application) — API Read Access Token bearer header and v3 API-key alternative.
2. [TMDb FAQ](https://developer.themoviedb.org/docs/faq) — noncommercial/commercial usage distinction, logo and exact attribution notice.
3. [TMDb rate limiting](https://developer.themoviedb.org/docs/rate-limiting) — retired historical limit and changeable current protections.
4. [TheTVDB API information](https://thetvdb.com/api-information) — current revenue-tier licensing and GUI attribution with direct link.
5. [TheTVDB v4 API documentation](https://thetvdb.github.io/v4-api/) and [published OpenAPI specification](https://thetvdb.github.io/v4-api/swagger.yml) — `/login`, required `apikey`, optional `pin` and returned token. Token lifetime described in the schema must be rechecked during implementation; do not rely on it as an eternal constant.
6. [OpenAI API overview](https://developers.openai.com/api/reference/overview), [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs) and [data controls](https://developers.openai.com/api/docs/guides/your-data) — bearer authentication, schema output and retention distinctions.
7. [Anthropic API overview](https://platform.claude.com/docs/en/api/overview) — current authentication, versioning and endpoint overview. The former `docs.anthropic.com` URL redirected here.
8. [Gemini API keys](https://ai.google.dev/gemini-api/docs/api-key) — current key types, REST authentication and secret handling.
9. [Ollama API introduction](https://docs.ollama.com/api/introduction) — distinct local/cloud routes and authentication, including cloud access through a local server.
10. [MusicBrainz API](https://musicbrainz.org/doc/MusicBrainz_API) and [rate limiting](https://musicbrainz.org/doc/XML_Web_Service/Rate_Limiting) — read access, identification and request limits.

No official documentation search tool was available in this session; the attempted OpenAI site search URL returned 404, after which the relevant official pages above were fetched directly. TMDb's endpoint-reference pages returned HTTP 403 to this fetch environment; its authentication, FAQ and rate-limit guides were accessible. Current model access, account quotas, credential validity, exact commercial permission and provider-specific cache rights remain integration/release checks. Search, episode-group and translation payloads must be verified against current official API references when each adapter is implemented; no authenticated endpoint has been exercised here.
