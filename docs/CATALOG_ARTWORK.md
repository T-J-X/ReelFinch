# Movie and TV matching and artwork

This source review extends the existing macOS app. [Quick start](QUICK_START.md#review-movie-and-tv-artwork) covers the controls. The [cloud handoff](CLOUD_HANDOFF.md) separates historical releases from this candidate. The deployment target remains macOS 15.7. No provider account, live subscription, server integration or distribution approval is implied by the offline tests.

## From search to a reviewed filename

1. **Choose Match…** opens a file-specific draft. The file's relative folder distinguishes identical basenames. The full path is selectable in the header. The media type and search method are explicit, including for overlapping numeric movie and series IDs. An ID lookup drops title and year. There is no automatic fallback to a different catalog or a title search.
2. **Search** passes a validated `CatalogSearchRequest` to the selected provider. Grouping in `CatalogSearchBatch` sends a repeated query once in a batch, in first-seen order. File IDs stay local. An account, quota or offline failure can pause the affected catalog for the rest of this batch. Unrelated catalogs can still finish.
3. Results belong to that full request. A different title, year, language, artist, album, media type, ID namespace or provider hides stale results. Credential changes invalidate transient matches. **Test Connection** bypasses the normal search cache. A malformed video record can be retried without clearing valid records for other URLs.
4. **Use This Match** resolves one selected identity and verifies the returned record and aired episodes. Season 0 supports specials. Each episode must have one matching record and its own ID. Aired numbers must fit the naming engine. Jikan's separate source numbering still requires its own mapping step.
5. Confirmation uses the existing `CatalogReview`. Each file requires a separate choice. Search failures stay separate from rename preflight issues. **Review Changes** still freezes the plan before any write. Neither an image selection nor a poster download approves metadata, changes a filename, creates an image sidecar or writes an artwork tag.

## What the app displays

| Surface | Behavior |
| --- | --- |
| Match list | Optional thumbnails beside the title, type, year and provider record. A missing or unsupported image leaves the metadata usable. |
| Selected record | Larger preview with catalog credit, a provider link and a retry for unavailable images. Selection and confirmation remain separate. |
| File table and inspector | A local choice takes precedence. Online artwork requires the same active provider, reviewed catalog identity, root and file evidence. Changed content invalidates the association. |
| Local image picker | Review a single selected file before using it. Removing a choice affects only session memory. A workspace holds up to 16 local choices. |

Online artwork is off by default. TMDb supplies a poster path. ReelFinch requests only the `w185` and `w500` renditions on `image.tmdb.org`. TheTVDB supplies complete image URLs. ReelFinch accepts HTTPS poster paths under `artworks.thetvdb.com/banners/` and checks any typed movie or series record components. It uses a supplied thumbnail when available. Unsupported URLs are ignored. There is no scraping, search-engine fallback or bundled catalog artwork.

`PosterLoader` uses a separate ephemeral session without API headers, cookie storage, credential storage, redirect following or a disk cache. It checks the response URL, type and bounded bytes, shares downloads and limits concurrency to three. The compressed cache holds at most 64 entries and 24 MiB. ImageIO rejects unsupported or multi-frame containers, input above 8,192 pixels per axis or 32 megapixels, and thumbnails outside the requested bounds. Online input is capped at 5 MiB and local input at 16 MiB. The rendered image cache has a 16 MiB cost limit. Preview decoding is capped at 720 pixels. Repeated views share a decode.

Image bytes, URLs and local grants do not become part of catalog selection serialization, rename plans or journals. Local reads use a single selected URL, a balanced security scope, a local-volume check and pre/post file evidence. Turning online posters off, clearing the cache, changing video catalogs or replacing credentials invalidates online display work. Opening a new workspace clears local selections too.

## Native qualification

Run on an authorized Mac with an isolated build directory, synthetic media and the actual Xcode scheme. Keep personal media and existing preferences out of these checks. The package tests and the positive local picker test use the project's original app icon as an image fixture. It is never presented as provider artwork.

```sh
set -eu
swift test --package-path Packages/ReelFinchKit
./scripts/build.sh -configuration Release -jobs 1
run="$(mktemp -d)"
xcrun xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch \
  -destination 'platform=macOS' -configuration Release -jobs 1 \
  -derivedDataPath "$run/DerivedData" build-for-testing
xcrun xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch \
  -destination 'platform=macOS' -configuration Release -jobs 1 \
  -derivedDataPath "$run/DerivedData" -resultBundlePath "$run/Catalog.xcresult" \
  -parallel-testing-enabled NO -test-timeouts-enabled YES \
  -only-testing:ReelFinchUITests/ReelFinchUITests/testChooseMatchCatalogIDsAndAiredDraftsLeaveReviewedMovieUntouched \
  -only-testing:ReelFinchUITests/ReelFinchUITests/testPosterOptInAndLocalPickerCancellationPreserveReviewedMovie \
  -only-testing:ReelFinchUITests/ReelFinchUITests/testLocalArtworkPreviewAndRemovalKeepTheReviewedPlanAndFiles \
  -only-testing:ReelFinchUITests/ReelFinchUITests/testCredentialFreeMatchReadinessWithoutSubmittingSearch \
  test-without-building
```

- Check **Choose Match…** through the inspector and the file table. Try duplicate names in different folders, narrow and wide windows, keyboard-only navigation, VoiceOver, Light and Dark. Check that type changes clear the previous identifier, a quick lookup frees controls, and search errors preserve earlier reviews.
- Verify the larger preview on a real screen. Check aspect ratio, orientation, missing images, a failed decode followed by retry, cancellation, rapid scrolling and memory pressure. Confirm the local picker rejects links, packages, unavailable cloud files and malformed images. Test the actual sandbox and security-scoped access.
- Use an authorized account only for separately approved live checks. Confirm the selected provider's current image hosts, permitted sizes, account scope, attribution, rate limits, Keychain replacement and clearing behavior. Check that no catalog credential reaches an image host. Reconcile the human-reviewed English entries with a fresh Xcode extraction.
- Re-run the existing [native history and recovery gates](CLOUD_HANDOFF.md) on disposable local APFS. Verify with the frozen movie and subtitle review, then inspect History and Undo. Release and installer qualification remain separate.

Provider references include [TMDb image construction](https://developer.themoviedb.org/docs/image-basics), [TMDb attribution and licensing](https://developer.themoviedb.org/docs/faq), [TheTVDB API information](https://thetvdb.com/api-information) and [TheTVDB v4 endpoints](https://thetvdb.github.io/v4-api/). Confirm current terms before distribution.
