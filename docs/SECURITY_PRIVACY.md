# Security and privacy architecture

> Current scope includes music, explicit Jikan anime matching, reviewed same-volume file destinations and missing library-folder creation. See [SCOPE_UPDATES.md](SCOPE_UPDATES.md). Server integration, tag editing, media uploads and cross-volume copying remain excluded. Actual evidence is recorded in [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md).

This is an implementation contract, not a completed security audit.

## Access and data boundaries

The app needs only files the user selects and outgoing provider requests. Start with App Sandbox, `com.apple.security.files.user-selected.read-write`, `com.apple.security.files.bookmarks.app-scope`, and `com.apple.security.network.client`. Use the app's normal Keychain access without broad access groups. No Full Disk Access, administrator access, listening server, automation entitlement, privileged helper, or background login item is necessary.

Resolve security-scoped bookmarks, refresh stale grants while authorised, balance access leases, and reacquire missing access through the folder picker. App Sandbox access is separate from filesystem identity and does not prevent another app from changing a file. Follow [RENAME_ENGINE.md](RENAME_ENGINE.md) for descriptor traversal, no-overwrite behavior, and race limitations.

## What leaves the Mac

| Action | Data sent | Local-only data |
| --- | --- | --- |
| Scan folder | Nothing | File inventory, relative paths, parsed name evidence |
| Match through TMDb/TheTVDB | Selected search title, year/kind/episode evidence as supported, locale, provider IDs, service credential | Full absolute paths, unrelated filenames, media payloads, bookmarks |
| Match through iTunes/MusicBrainz | Selected textual title/artist/album and catalog identifiers; MusicBrainz additionally receives the deliberately configured contact in its User-Agent | Audio bytes, full local paths, tags not explicitly entered as query metadata, bookmarks |
| Match through Jikan/MyAnimeList | Selected anime search title and exact entry/episode identifiers; no account credential | Full local paths, media bytes, destination layout and user-reviewed server mapping |
| Fetch catalog details | Provider record ID and requested locale | Local media file content |
| Show online movie and TV posters, off by default | Selected image path and rendition to the catalog’s HTTPS artwork host | API key, session token, local paths, media, directory listings and file IDs |
| Choose a local poster | Nothing | Only the explicitly selected image is read. The decoded preview is held in memory for this workspace. |
| Preview/apply/undo | Nothing | Exact paths, naming plan, identity checks, journal |
| Optional diagnostic export | No automatic upload | Locally previewed and saved diagnostic file |

With online posters enabled, displaying a result, reviewed video or larger preview can request its image. Turning the preference off cancels outstanding image requests and drops the current online image cache. Local poster selections stay available. For offline work, leave online posters off and use manual metadata. The [artwork review](CATALOG_ARTWORK.md) describes the limits and approval boundaries.

Providers inherently receive the network request and IP address. Do not describe metadata matching as fully offline. Initial folder selection does not trigger matching. Explain the selected provider and request data when credentials are configured and beside the matching action; do not require a repetitive consent modal for every ordinary query.

No telemetry, analytics, automatic crash uploads, media uploads, AI calls, or external backend in version 1. System-level crash collection is controlled by macOS and is not an app analytics feature.

## Credentials and networking

Keychain stores user-supplied provider credentials and relevant token state. Non-secret provider selection, language and display preferences may be persisted separately. Show credential presence and a Replace/Remove flow without redisplaying complete secrets. A credential change invalidates the appropriate token/cache state and old in-flight requests cannot install credentials after removal.

Use HTTPS, platform TLS validation, finite timeouts, bounded retry with jitter and `Retry-After`, and cancellation. Never disable certificate verification to make a request succeed. Validate base URLs in code rather than exposing an arbitrary endpoint field for v1. Authentication headers are sent only to their provider origin; reject cross-origin credential-bearing redirects. Artwork fetching is future scope. If introduced, treat poster URLs as untrusted and allow only documented HTTPS image hosts without provider auth headers.

No raw response bodies, authorization headers, full request URLs containing secrets, or full filesystem paths in routine logs. Use opaque IDs and redacted typed error information. Mock fixtures must contain synthetic data and dummy credentials. CI and local tests should not need a live account.

The provider adapters must handle auth expiry, 401/403, 429, malformed payloads and partial outages. Provider failure preserves the user's review and does not trigger a request to a different service. TheTVDB licensing/PIN eligibility is distinct from the technical existence of an API-key field; follow [PROVIDERS.md](PROVIDERS.md).

## Filesystem mutation and recovery

All writes consume an explicitly reviewed plan. The local filesystem executor alone has mutation authority; views and metadata adapters cannot perform direct renames. Destination names are validated single components. Unexpected source identity or destination occupancy invalidates a step. Exclusive rename syscalls remain the enforcement boundary even after preflight succeeds.

The destination extension freezes every additional root grant and existing ancestor identity. Missing descendants use exclusive creation with durable intent/outcome records before media moves. Recovery never claims a directory based only on its name, and Undo does not delete created or unrelated directories. No directory is created during scanning, destination discovery or preview. See [the current engine extension](RENAME_ENGINE.md#current-destination-extension--27-september-2026).

Journals contain filenames, relative paths and identities; store them in private app-container storage with restrictive permissions. Persist intents before mutation and retain unresolved evidence. User-visible history clearing must not remove recovery records for incomplete operations. Never automatically delete staging files based only on their prefix.

Offer history retention controls only with an explicit explanation that deleting a completed record removes app-provided Undo for it. No automatic expiry of unresolved journals. Reacquire access before recovery; do not silently scan all disks searching for media. Do not claim whole-batch rollback, power-loss atomicity, or protection against every external source-replacement race.

## Threat-oriented acceptance

| Risk | Required evidence |
| --- | --- |
| Malicious provider title contains path separators/control bytes | Naming tests cannot escape the parent directory |
| Another application creates destination after preview | Exclusive operation fails without replacement |
| Source/parent replaced, symlink introduced, mount changes | Identity/containment checks stop or mark recovery ambiguous |
| Long/malformed API response | Bounded decoding, typed errors, no main-thread stall or arbitrary execution |
| Key removed while an authentication call is in flight | No stale credential is persisted or reused |
| App crashes during rename | Reconciliation preserves journal and reports each actual state |
| Logs/fixtures accidentally capture a credential | Review/scan shows secrets absent and redaction verified |
| Wrong provider/episode order causes plausible filename | Provenance and chosen order visible in review; no silent equivalence |

## Distribution boundary

Local development may use the available development signing configuration. Public distribution additionally needs a chosen bundle identity, valid signing, hardened runtime, notarisation or App Store flow as appropriate, a privacy statement, provider attribution/licensing, icon/name checks, and tested OS support. Those external distribution actions are not part of the current architecture/build authorisation. Missing release credentials do not prevent building a local app or testing the domain with fixtures.
