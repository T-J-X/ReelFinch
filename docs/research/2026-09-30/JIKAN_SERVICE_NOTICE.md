# Jikan public-service notice evidence

Checked **30 September 2026**, research packet **MR-STANDARDS**. This note records public documentation provenance; it does not report live endpoint availability.

**Source:** [Jikan Public API Discontinuation](https://www.patreon.com/jikan/posts/jikan-public-api-161072697?l=en-GB), the Jikan API Patreon account. The extract is signed **Irfan (Nekomata)**. Its heading says **14 June**; its timeline explicitly identifies **June 14, 2026**.

The exact short excerpt is:

> Jikan public API will be discontinued on October 1, 2026.

The announced timeline, paraphrased:

| Date | Announced action |
| --- | --- |
| 14 June 2026 | Public service enters maintenance-only operation without new features. |
| 1 September 2026 | Public service enters brownout mode. |
| 1 October 2026 | Public API service is planned to end. |

The notice discusses migration to private instances or another service. That is a maintainer suggestion, not authorization to add infrastructure, replace ReelFinch's catalog or change allowed origins. [Primary announcement](https://www.patreon.com/jikan/posts/jikan-public-api-161072697?l=en-GB).

## Official account linkage

- The [official Jikan REST repository README](https://github.com/jikan-me/jikan-rest/blob/master/README.MD), in its Backers section, links its patron account to `https://www.patreon.com/jikan`.
- The [OpenAPI document used by Jikan's official documentation](https://raw.githubusercontent.com/jikan-me/jikan-rest/master/storage/api-docs/api-docs.json) also links `https://www.patreon.com/jikan` from its introductory information.
- Opening [that account](https://www.patreon.com/jikan) returned the Jikan API identity; the notice is within the same account's posts path. These first-party links establish the account provenance independently of third-party summaries.
- No cross-post was verified in the inspected repository README or homepage assets. The README still describes public access; its generic description does not revoke the dated maintainer notice.

## Exact retrieval methods and limits

The successful web invocation was an `open` of the exact URL below, with `response_length: "long"`:

```json
{
  "open": [
    {
      "ref_id": "https://www.patreon.com/jikan/posts/jikan-public-api-161072697?l=en-GB"
    }
  ],
  "response_length": "long"
}
```

The web tool returned a 204-line first-party article extract, marked **crawled 3 days ago**, including the short quoted sentence, the three timeline dates and the author signature. A search for `Jikan public API shutdown October 1 2026 official announcement` also returned the primary notice, marked published about three months ago. The coordinator independently retrieved the primary announcement through web search.

This is a tool-served document extract, not proof of a fresh HTTP 200 from the notice origin. The alternative canonical post URL was inaccessible to the web tool, the coordinator recorded a direct-open failure, and an independent Python standard-library fetch of the exact URL at **2026-09-30T06:53:04.438289+00:00** returned **HTTP 403 Forbidden**. Those access failures are preserved here; they do not erase the indexed first-party announcement or establish API service status.

The standard-library origin fetch was equivalent to:

```python
urllib.request.urlopen(
    "https://www.patreon.com/jikan/posts/jikan-public-api-161072697?l=en-GB",
    timeout=15
)
```

The clock tool reported **2026-09-30 06:53:02 UTC** at the retrieval-record step. Earlier web calls were on this same research date; their exact wall-clock instants were not separately recorded.

No `api.jikan.moe` catalog endpoint was requested. The existing [JikanProvider.swift](../../../Packages/ReelFinchKit/Sources/ReelFinchProviders/JikanProvider.swift) still points to its approved public origin. The historical adapter HTTP 504 remains historical, and this notice does not prove its cause. Production availability and a future provider decision remain open.

## Follow-up: maintainer confirmation, 27 December 2026

The [maintainer-authored issue #613](https://github.com/jikan-me/jikan-rest/issues/613), opened 10 October 2026, confirms public API discontinuation on 1 October 2026. This supersedes the earlier prospective timeline above without changing its historical retrieval record. No live API request was made for this follow-up. ReelFinch now disables production Jikan queries, preserves existing reviewed MyAnimeList provenance and supports manual naming. The offline fixture adapter does not qualify a replacement service, and no automatic fallback is configured.
