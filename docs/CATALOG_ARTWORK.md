# Movie and TV matching and artwork

This source review extends the existing macOS app. [Quick start](QUICK_START.md#review-movie-and-tv-artwork) covers the controls. The [cloud handoff](CLOUD_HANDOFF.md) separates historical releases from this candidate. The deployment target remains macOS 15.7. No provider account, live subscription, server integration or distribution approval is implied by the offline tests.

## From search to a reviewed filename

With a movie year and a single compatible leaf-name tag, **Fill** copies an unverified ID into the draft. Numeric IDs stay with their own catalog. A supported IMDb ID keeps its leading zeros. Folder names, split evidence alone, episode labels, ambiguous tags and music never supply a movie ID. Filling the draft neither starts a request nor displays previous ID results. The workspace search continues to use title hints.

The workspace counts files even when several share one request. **Review Matches…** starts at the first selected file with an outcome, including a validation error or an empty search. A cancelled search leaves earlier outcomes reviewable. A failed confirmation keeps the candidates available for another choice.

1. **Choose Match…** opens a file-specific draft. The file's relative folder distinguishes identical basenames. The full path is selectable in the header. The media type and search method are explicit, including for overlapping numeric movie and series IDs. An ID lookup drops title and year. There is no automatic fallback to a different catalog or a title search.
2. **Search** passes a validated `CatalogSearchRequest` to the selected provider. Grouping in `CatalogSearchBatch` sends a repeated query once in a batch, in first-seen order. File IDs stay local. An account, quota or offline failure can pause the affected catalog for the rest of this batch. Unrelated catalogs can still finish.
3. Results belong to that full request. A different title, year, language, artist, album, media type, ID namespace or provider hides stale results. Credential changes invalidate transient matches. **Test Connection** bypasses the normal search cache. A malformed video record can be retried without clearing valid records for other URLs.
4. **Use This Match** resolves one selected identity and verifies the returned record and aired episodes. Season 0 supports specials. Each episode must have one matching record and its own ID. Aired numbers must fit the naming engine. Jikan lookups are disabled. Existing MyAnimeList numbering still needs explicit mapping review.
5. Confirmation uses the existing `CatalogReview`. Each file requires a separate choice. Search failures stay separate from rename preflight issues. **Review Changes** still freezes the plan before any write. Neither an image selection nor a poster download approves metadata, changes a filename, creates an image sidecar or writes an artwork tag.

When TheTVDB pages disagree about an episode ID or number, retry the same selection. ReelFinch discards the conflicting pages and keeps unrelated cached responses. A missing requested season clears the relevant series detail. A missing episode clears the consulted season pages, including an empty final page. TMDb drops its affected season response. The next explicit attempt can read a correction. TheTVDB requests episode translations only after all requested aired numbers are present. Blank or zero date fields can fall back to another usable date on that record.

A TMDb result or detail supplying a conflicting IMDb ID blocks that match. The original lookup and contradictory detail can both refresh. The candidate’s lookup ID and response identifier stay in memory. A missing IMDb field alone does not disqualify the exact selected TMDb record. Check its title, type and year.

**Check split parts against the chosen title.** For `North.Pier.Part.2.2020.mkv`, choosing *North Pier Part 2* keeps the number in the title once. A marker after the year or a `CD2` marker still identifies a split file. Check the destination before applying. If an episode list such as `S01E02, 03, 04 - Finale` is ambiguous, review the numbers explicitly.

## What the app displays

| Surface | Behavior |
| --- | --- |
| Match list | Optional thumbnails beside the title, type, year and provider record. A missing or unsupported image leaves the metadata usable. |
| Selected record | Larger preview with catalog credit, a provider link and a retry for unavailable images. Selection and confirmation remain separate. |
| Current File | With no results, review the current title and match status. An eligible local poster takes priority over a permitted online preview. **Edit Metadata…** opens that file directly, without sending the search or copying draft text into the reviewed fields. |
| Table, Dual Rail and inspector | The same checked source follows the file in both layouts. A local choice takes precedence. Online artwork requires the active catalog, reviewed identity, root and matching file evidence. |
| Local image picker | Review a single selected file before using it. Removing a choice affects only session memory. A workspace holds up to 16 local choices. |

Online artwork is off by default. TMDb supplies a poster path. ReelFinch requests only the `w185` and `w500` renditions on `image.tmdb.org`. TheTVDB supplies complete image URLs. ReelFinch accepts HTTPS poster paths under `artworks.thetvdb.com/banners/` and checks any typed movie or series record components. It uses a supplied thumbnail when available. Unsupported URLs are ignored. There is no scraping, search-engine fallback or bundled catalog artwork.

Check both TheTVDB image sizes against the same movie or series. An explicit season, episode, person or other unrelated subject disqualifies the pair. A missing or rejected poster leaves the catalog text available.

`PosterLoader` uses a separate ephemeral session without API headers, cookie storage, credential storage, redirect following or a disk cache. It checks the response URL, type and bounded bytes, shares downloads and limits concurrency to three. The compressed cache holds at most 64 entries and 24 MiB. ImageIO rejects unsupported or multi-frame containers, input above 8,192 pixels per axis or 32 megapixels, and thumbnails outside the requested bounds. Online input is capped at 5 MiB and local input at 16 MiB. The rendered image cache has a 16 MiB cost limit. Preview decoding is capped at 720 pixels. Repeated views share a decode.

Confirming metadata with posters off can retain a checked reference in workspace memory. An opt-in during a search can also authorize the result when it arrives in the same session. The first opt-in checks the current file, reviewed record and provider before displaying a saved reference. A partial index cannot authorize an absent file.

Switching online images off revokes the current session immediately. A single loader keeps cancelled transfers in its three slots until the transport actually stops. Old requests and decoder errors cannot use or evict a new session’s cache entries.

The local limit covers the entire workspace. At capacity, **Remove Unlisted Poster** can release an absent choice after a complete scan. Each menu item carries the scan and choice versions. Verified moves update the relative path without replacing the image. A stale menu, a partial scan and a filter cannot evict a choice.

Image bytes, URLs and local grants do not become part of catalog selection serialization, rename plans or journals. Local reads use a single selected URL, a balanced security scope, a local-volume check and pre/post file evidence. Turning online posters off, clearing the cache, changing video catalogs or replacing credentials invalidates online display work. Opening a new workspace clears local selections too.

## Native qualification

Run on an authorized Mac with an isolated build directory, synthetic media and the actual Xcode scheme. Keep personal media and existing preferences out of these checks. The package tests and the positive local picker test use the project's original app icon as an image fixture. It is never presented as provider artwork.

Follow [native package checks](CLOUD_HANDOFF.md#native-package-and-release) and the [individual UI selectors](CLOUD_HANDOFF.md#user-entry-points). Use a fresh result bundle per attempt. The filesystem fixtures use `REELFINCH_TEST_ROOT` on the chosen disposable APFS volume. The macOS image decoder suite uses the system temporary directory.

- Check **Choose Match…** through the inspector and the file table. Try duplicate names in different folders, narrow and wide windows, keyboard-only navigation, VoiceOver, Light and Dark. Check that type changes clear the previous identifier, a quick lookup frees controls, and search errors preserve earlier reviews.
- Verify the larger preview on a real screen. Check aspect ratio, orientation, missing images, a failed decode followed by retry, cancellation, rapid scrolling and memory pressure. Confirm the local picker rejects links, packages, unavailable cloud files and malformed images. Test the actual sandbox and security-scoped access.
- Use an authorized account only for separately approved live checks. Confirm the selected provider's current image hosts, permitted sizes, account scope, attribution, rate limits, Keychain replacement and clearing behavior. Check that no catalog credential reaches an image host. Reconcile the human-reviewed English entries with a fresh Xcode extraction.
- Re-run the existing [native history and recovery gates](CLOUD_HANDOFF.md) on disposable local APFS. Verify with the frozen movie and subtitle review, then inspect History and Undo. Release and installer qualification remain separate.

Provider references include [TMDb image construction](https://developer.themoviedb.org/docs/image-basics), [TMDb attribution and licensing](https://developer.themoviedb.org/docs/faq), [TheTVDB API information](https://thetvdb.com/api-information) and [TheTVDB v4 endpoints](https://thetvdb.github.io/v4-api/). Confirm current terms before distribution.
