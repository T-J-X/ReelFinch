# Provider implementation and verification

## Current bounded public search — 10 October 2026

The current actual package adapters made one public search per catalog, with retries disabled for this probe. iTunes returned HTTP 200 and 49 filtered results for the GB/en “Clair de Lune” query, preserving exact release/track identity. Jikan’s “Cowboy Bebop” series search timed out after about 21 seconds without an HTTP response. This does not establish a shutdown or its cause. No resolve, configured TMDb/TheTVDB/MusicBrainz, sandbox GUI request, contact/credential access or automatic fallback was exercised. Exact commands, adapter inputs and independent outcomes are in `.build/finish-20261010/live-no-setup/` and [completion results](COMPLETION_RESULTS.md).

## Historical read-only adapter checks — 30 September 2026

The 0.1.4 adapter sources are byte-identical to 0.1.3. The [current bounded helper](../.build/acceptance-completion-20260930/LiveCatalogProbe.swift) executed public GB iTunes search/lookup (both HTTP 200), preserving exact release/track/storefront and nullable source facts. Explicit Jikan search returned HTTP 504 in both one-attempt probes; no resolution or inferred shutdown. The configured helper could not obtain a usable TMDb token/TheTVDB key, and a real configured MusicBrainz contact was unavailable. Process-only no-dialog Keychain reads logged no private values and altered no credential/access settings. [Current results](ACCEPTANCE_COMPLETION_RESULTS.md) distinguish adapter success from unrun sandbox GUI/live TV/locale/storefront acceptance. Earlier checks below remain historical.

Updated 26 September 2026. TMDb, TheTVDB, MusicBrainz and Apple iTunes Search adapters are implemented in `Packages/ReelFinchKit/Sources/ReelFinchProviders`. The user explicitly added music to the build scope. No authenticated TMDb/TheTVDB request was made; music-service read-only checks are recorded below.

## Official contracts checked

- [TMDb application authentication](https://developer.themoviedb.org/docs/authentication-application): Read Access Token bearer authentication, fetched with `curl -L --fail --max-time 30`.
- [TMDb movie search](https://developer.themoviedb.org/reference/search-movie): official API origin, title/year/language/region query parameters, fetched with the same command.
- [TheTVDB official v4 OpenAPI specification](https://raw.githubusercontent.com/thetvdb/v4-api/master/docs/swagger.yml): downloaded with `curl -L --fail --max-time 30`; reported version **4.7.10**, SHA-256 `5d7caa274c72c96a3176571d69a8539460b71fcca247e1ba3ecedc1e638edfef`.
- [TMDb logos and attribution](https://www.themoviedb.org/about/logos-attribution): downloaded the unmodified approved blue short SVG to `assets/providers/tmdb-approved-blue-short.svg`. Source and attribution are recorded beside the asset.

TheTVDB's specification explicitly describes `/login` with `apikey` and optional `pin`; a PIN is not supplied when blank. It describes `/search`, `/search/remoteid/{remoteId}`, movie/series extended details, entity translations, `/seasons/types`, and `/series/{id}/episodes/{season-type}` with required zero-based `page`. A search `language` parameter filters original language rather than requesting translated display titles, so ReelFinch uses returned translation dictionaries and dedicated translation routes instead.

TheTVDB `official` order is preserved as the raw provenance value and mapped to the application's aired order only after checking `/seasons/types`. `default` is never labeled aired. DVD and absolute orders are visibly unsupported by adapter capabilities. The un-translated episode-list endpoint is combined with selected episode translation lookups because the current translated-list response schema does not completely describe its episodes payload.

## Implemented boundaries

- Immutable normalized queries, typed catalog identities, explicit movie/series separation and user-unconfirmed metadata selections. Both adapters resolve series details and exact multi-episode records, including specials. Missing/ambiguous episodes block resolution.
- Requested language is separate from actual title language. Where TMDb does not identify a fallback title's language, the actual language remains unknown. TheTVDB translations record their returned language; missing translations preserve the source title without inventing a translated title.
- Direct ephemeral URLSession HTTPS transport; no shared URL cache or cookies; only fixed official origins (`api.themoviedb.org`, `api4.thetvdb.com`, `musicbrainz.org`, `itunes.apple.com`). Redirects are refused before authorization can be forwarded. Requests have finite timeouts, responses are streamed with a 2 MB cap, and errors never include response bodies, credentials or complete URLs.
- Each adapter owns an actor-backed queue capped at two simultaneous requests by default. Equal GET requests share work. Cancelling a consumer completes that consumer promptly while another consumer can still receive the shared result. Authentication waiting has the same consumer cancellation behavior.
- Bounded idempotent retry for HTTP 429/5xx and transient timeout/unavailable errors. `Retry-After` seconds and HTTP dates are parsed; a delay above 30 seconds is returned as an actionable rate-limit state instead of occupying the caller indefinitely. Authentication errors do not retry indefinitely.
- Per-instance metadata cache with schema-versioned URL keys, which inherently include provider, endpoint, ID/query, locale and episode order. Credentials are excluded. Defaults are 128 records / 8 MB, five-minute searches, seven-day details and at most one-day episode lists; an injected clock controls expiry.
- TVDB bearer acquisition and one-time 401 refresh are shared. The app supplies a Keychain-backed token-store protocol. Invalidation cancels and awaits login persistence before removing its stored token, preventing stale login completion from restoring removed credentials. No source code logs authorization or stores tokens in defaults/files.
- Movie/series IMDb lookup is supported by both adapters; TMDb also supports typed TVDB series IDs. Lookup never merges record sets across providers. Episode-specific external-ID lookup is not advertised.
- TheTVDB pagination uses only reconstructed official endpoints, never a returned next URL. Repeated episode identities, inconsistent series IDs, malformed page references and the page cap fail as incomplete/malformed responses rather than falsely reporting an episode absent.

## Validation

Observed toolchain: Xcode 27.0 build `27A5252f`, Apple Swift 6.4 `swiftlang-6.4.0.33.1`, arm64, macOS 27 SDK; package deployment target remains macOS 15.7. `swift build --package-path Packages/ReelFinchKit --target ReelFinchProviders` succeeded. Final coordinated `swift test --package-path Packages/ReelFinchKit` completed with exit 0: **18 provider tests passed** in 0.084 seconds, alongside 39 domain and 31 filesystem tests. The local full-suite log is `/tmp/reelfinch-frozen-package-tests.log`; the app coordinator records project-wide evidence in `IMPLEMENTATION_STATUS.md`.

The provider cases cover query encoding, credential headers, catalog/media-kind identities, cache locale separation and injected-clock expiry, missing identity/malformed payloads, response caps, Retry-After, bounded concurrency, one-consumer cancellation, shared authentication refresh, exact multi-episode specials, translations and fallback provenance, movie details, external lookup, pagination bounds, authentication cancellation, transient timeout retry, explicit cancellation without retry, and invalidation during a suspended token-store write. The last case proves that credential removal waits for started persistence before removing the token.

## Limits still requiring qualification

- No live account, entitlement, network timeout, actual service rate-limit or live pagination smoke test was run. Fixtures are synthetic schema-v1 JSON embedded in Swift tests, not licensed catalog exports. Schema checking is not a claim of live API success.
- This first cache is bounded **in memory**. It returns only unexpired responses; no stale-as-fresh behavior exists. Persistent offline cache browsing and an explicit stale-result choice remain unimplemented.
- Search results are bounded to the first response page (TMDb's first page; TheTVDB limit 50). Refine an ambiguous title instead of assuming the visible candidates exhaust the entire catalog.
- Live Keychain, sandbox/network and app integration verification are tracked by the app coordinator. Minimum-OS runtime compatibility and commercial/public provider-license qualification remain separate release gates.

## Music scope extension

Music uses a separate explicit provider selection: **Apple iTunes Search** or **MusicBrainz**. Neither requires an API key. MusicBrainz requires a configured real maintainer contact for its identifying User-Agent header; missing or invalid contact blocks every request before networking. It is not replaced with an invented contact, repository, email or website. The contact is non-secret but is sent to MusicBrainz and must be explained by Settings. iTunes is usable without configuration. There is no cross-service fallback, audio upload, artwork/preview download, or audio-tag editing.

Official documentation fetched with `curl -sSL --fail --max-time 30`:

- [MusicBrainz API](https://musicbrainz.org/doc/MusicBrainz_API), [recording search](https://musicbrainz.org/doc/MusicBrainz_API/Search) and [rate limiting](https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting). MusicBrainz requires meaningful app/version/contact identification, no more than one request per second, and commercial-use qualification where applicable.
- [Apple iTunes Search parameters](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/Searching.html) and [result fields](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/UnderstandingSearchResults.html). The archived official guide describes an approximate 20 calls/minute limit, song versus music-video entities, country storefront, and only `en_us`/`ja_jp` response-language parameters. No unsupported translation is claimed.

`MusicBrainzProvider(userAgentContact:)` searches `/ws/2/recording/` using escaped, quoted title/artist/album terms. Release candidates retain separate recording, release and release-track identifiers so album editions and repeated appearances of the same recording remain distinct. Resolve loads the recording and selected `/ws/2/release/{id}?inc=recordings+artist-credits&fmt=json`, checks its complete track list and exact recording/track mapping, and retains release-specific track title, track artist credit, album artist credit, album, date, medium position and disc count. A recording without a selected release can supply title/artist while album/track/disc stay unknown. Ambiguous repeated tracks fail instead of choosing the first match. Search projections do not invent a total disc count from an incomplete medium list.

`ITunesProvider()` searches `/search` with `media=music&entity=song`, then resolves the exact `/lookup?id={trackId}` result. Song results retain `artistName` separately from `collectionArtistName`; `collectionName`, `collectionId`, track/disc numbers, total disc count and release date remain optional when absent. The selected two-letter storefront is retained through lookup. Catalog links must be HTTPS on `music.apple.com` or `itunes.apple.com`; arbitrary remote links are discarded.

Both return unconfirmed `.music` selections with typed catalog provenance and `MusicMetadata`. Title, artist and album search values reject absolute paths, control characters and excessive lengths. Existing TMDb/TheTVDB adapters reject music queries before any network request. Missing metadata is never fabricated to satisfy a naming template. Music filenames do not repair embedded tags; media-server naming limitations are recorded in `MEDIA_SERVER_NAMING.md`.

Music request pacing wraps transport, so retries also pass through it. Default limiter actors are shared across provider instances: MusicBrainz starts are separated by at least 1.05 seconds, and iTunes by 3.1 seconds, with one request at a time. Waiting consumers remain cancellable. HTTP payload bounds, cache policy, locale-separated keys, retry limits and cache invalidation reuse the tested provider client.

### Music validation evidence

The coordinated package run in `.build/package-tests-extension-final.log` passed **28 provider tests**, including ten music cases: separate release identity, exact release-track/disc resolution, repeated-track ambiguity, missing fields, artist versus album-artist, iTunes storefront preservation, catalog-link restrictions, video/music isolation, title/artist/album privacy validation, shared pacing and cancellation while waiting for the limiter. The subsequent `swift test --package-path Packages/ReelFinchKit --filter MusicProviderTests` passed **all 11 music tests**, including the added contact-rejection case proving missing/invalid contact sends no request; see `.build/music-provider-tests-final.log`. Together these runs cover **29 passing provider tests** and 124 unique package tests across the domain, filesystem and provider modules.

Read-only public-title searches for “Clair de Lune” succeeded through `curl` against both official APIs, and a MusicBrainz release lookup confirmed the actual `media[].tracks[]` response shape. Those initial MusicBrainz schema probes preceded the maintainer-contact enforcement fix; successful HTTP responses do not establish policy compliance. No contact-configured live run of the final MusicBrainz adapter is claimed.

The root coordinator compiled a temporary Swift executable against the actual package and ran iTunes search and exact lookup for the same public title. `.build/music-provider-live.log` records **PASS**, with 50 search candidates and a resolved track retaining artist, album, disc 1 and track 6. This validates one live adapter flow, not all stores or provider outages. Fixtures remain synthetic JSON embedded in Swift; no live catalog dump is checked into tests.

MusicBrainz [data licenses](https://musicbrainz.org/doc/About/Data_License) and API commercial requirements, and Apple's [Search API terms](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/index.html), remain public-distribution qualifications. Metadata-only integration does not grant rights to artwork, audio previews, promotional content or licensed media.

A subsequent coordinator run including durable History projection also passed all 18 provider tests; the full total is now 90 test functions. Final log: `.build/package-tests-final.log`.
