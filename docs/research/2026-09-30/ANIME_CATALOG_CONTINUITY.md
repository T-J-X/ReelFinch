# Anime catalog continuity decision record

Researched **30 September 2026**, integrated by `/root`. This is public-document research, not a live API test, catalog migration, legal clearance or authorization to add a service. The existing catalog contract remains explicit: no hidden fallback and no automatic numbering conversion.

## Immediate dependency

Jikan's announced public-service retirement creates an urgent dependency decision. The [service notice](JIKAN_SERVICE_NOTICE.md) records the primary announcement, full dated timeline, provenance and article-fetch limitations. No shutdown, uptime or current endpoint behavior was observed by this research.

Current [JikanProvider.swift](../../../Packages/ReelFinchKit/Sources/ReelFinchProviders/JikanProvider.swift), line 109, uses `api.jikan.moe/v4`. Keeping that host and presenting a temporary-outage-only explanation will not resolve a scheduled retirement. Existing manual metadata and reviewed mapping must remain usable; preserved Jikan provenance must not be relabeled as another catalog.

## Options and their limits

| Option | Verified basis | Decision and acceptance needed |
| --- | --- | --- |
| Keep the existing catalog visible with an accurate public-service notice; keep manual anime naming useful | Existing offline/manual and reviewed mapping are implemented. The notice concerns the public host, not loss of all anime naming capability. | Immediate explanatory work fits current provider-readiness scope. Do not silently switch the user's catalog, erase metadata or promise retry success. A new candidate must bind any changed wording/behavior to its own evidence. |
| User explicitly selects TMDb or TheTVDB for an anime title already represented there | These existing video catalogs resolve their own exact identities and aired numbering. | Explain that this is another catalog choice, not equivalent MAL numbering. Preserve explicit choice and new candidate review. Coverage for any title must be established, never inferred. |
| Evaluate Tenrai as a separately named MAL-data API provider | Its official documentation describes beta v1, public credential-free access, and Jikan-v4-compatible schemas for implemented endpoints including anime episode resources. Compatibility is a vendor statement, not a ReelFinch integration result. [Tenrai API documentation](https://api.tenrai.org/documentation) | Requires an explicit catalog/service scope decision, operator/data-rights review, exact schema/nullable-fact fixtures, endpoint coverage and live qualification, rate/cancellation/error tests and visible provenance. A base-URL substitution under the Jikan label is insufficient. Beta availability must remain honest. |
| Evaluate the official MyAnimeList API | An official [v2 reference](https://myanimelist.net/apiconfig/references/api/v2) exists, but was not retrievable in this research. | Authentication, permitted desktop use, episode-level facts, commercial access and attribution remain unqualified. Do not claim this is a complete drop-in replacement or invent credentials. |
| Operate or configure a private Jikan instance | The official [Jikan REST repository](https://github.com/jikan-me/jikan-rest) documents the open-source service and self-hosting. | This adds infrastructure/configuration outside the current self-contained app and explicit service contract. No deployment, arbitrary endpoint setting, helper or server connection is assigned. Software licensing does not by itself establish rights to catalog data. |

Tenrai's **4 July 2026** terms permit personal or commercial service use subject to their conditions and third-party rights. They provide no SLA/uptime commitment, do not grant rights in third-party catalog material, restrict raw API/proxy redistribution, and prohibit embedding private server credentials in client apps. These are provider-stated conditions, **not a conclusion that ReelFinch distribution is legally cleared**. The [terms](https://tenrai.org/terms) require a specific review of the intended app use. The [FAQ](https://api.tenrai.org/faq) says Tenrai cannot currently be self-hosted; no uptime or bug-free claim has been independently verified.

## Recommended order — product judgment

1. Make the announced Jikan public-host retirement visible in current documentation and the next scoped provider-readiness packet. Preserve manual work and raw/target mapping distinctions.
2. Prepare a concrete explicit-provider proposal and fixture matrix for any candidate replacement. Compare only the endpoints this app actually needs; don't adopt a broad “compatible” percentage as acceptance.
3. Resolve applicable service/data rights and user scope before implementing another provider or hosting anything. No external contact, purchase, account creation or API probe was performed here.
4. Validate any approved implementation against exact MAL-entry-relative identity, unknown years/titles, multi-episode entries, pagination, cancellation/stale generations, throttling/unavailability and renewed mapping review. Never translate to server seasons automatically.

An outage/retirement must leave the selected catalog unchanged, keep confirmed local facts available within their actual persistence lifetime, explain the failed request, and allow a deliberate manual route. Broader resumable-session persistence remains a separate source-backed roadmap item. This research changes neither the 0.1.2 adapter nor its open live-provider gate.
