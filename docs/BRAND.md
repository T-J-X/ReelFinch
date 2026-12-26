# ReelFinch identity

**ReelFinch** combines film/media with a small precise bird. Tagline: **Give every file its proper name.** The interface subtitle is **Movies, TV & Music**. Use the name exactly with capital R and F; bundle/display names should agree. It is a coined working name for this project, not a verified trademark or global availability claim.

A limited Apple Search API query for Mac software returned no exact-name match on 2026-09-26. This does not establish worldwide app-name, domain or trademark availability.

The user requested a more swift-like bird after seeing the first concept. The final artwork therefore uses a streamlined film bird in flight, with sharply swept wings and a forked tail. Keep the ReelFinch name; the shape refinement did not request a product rename.

## Current identity — 27 September 2026

The current **v4 paired light/dark composition** preserves the accepted v3 bird exactly: a detailed **navy swift on a light ivory tile**, with curved wing, body and tail planes, a subtle eye, a small copper beak and the same three film perforations. The v3 source, v4 source and active icon foreground have the same SHA-256 (`51b949cdc1a46dc45d853866ee6d8f8693395495aa18f1f5b2d82b284f89c38a`). No new bird was generated for this revision.

Light appearance retains the painted navy detail at full opacity. Dark appearance uses an ivory foundation beneath the same foreground at 22% opacity on navy `#142D50`, keeping the folded planes visible rather than reducing the bird to a flat silhouette. Icon Composer supplies the native mask, lighting and material. The foreground uses a white fill for system tinting; clear and tinted renditions follow the native renderer. Keep the transparent bird separate from the system tile, without a second rounded mask.

The welcome screen uses the same transparent bird as an adaptive semantic-color template beside live system typography; it shows the silhouette rather than the default icon's painted navy detail. It introduces movies, TV and music, import actions, metadata confirmation, side-by-side review, and the naming choices. Decorative artwork is hidden from accessibility. No custom view glass or animation was added; native controls and materials remain in use.

| Current file | Purpose |
| --- | --- |
| [ReelFinchIcon.icon/icon.json](../ReelFinch/Resources/ReelFinchIcon.icon/icon.json) | Authoritative layered icon document, compiled directly by Xcode |
| [ReelFinchMark-generated.png](../assets/brand/v4/ReelFinchMark-generated.png) | Exact copy of the accepted transparent v3 navy Imagegen source |
| [ReelFinchMark.imageset](../ReelFinch/Resources/Assets.xcassets/ReelFinchMark.imageset/Contents.json) | In-app template mark |
| [ReelFinchBrandHeader.swift](../ReelFinch/Features/Library/ReelFinchBrandHeader.swift) | Native wordmark and welcome screen |
| [ReelFinch-Default-1024.png](../assets/brand/v4/ReelFinch-Default-1024.png) | Detailed navy-on-ivory renderer export; five additional appearance PNGs live beside it |
| [ReelFinch-Dark-1024.png](../assets/brand/v4/ReelFinch-Dark-1024.png) | Coordinated ivory-and-navy dark renderer export |
| [ReelFinch.icns](../assets/brand/v4/ReelFinch.icns) | Xcode-generated legacy fallback |
| [ICON_PROMPT.md](../assets/brand/v3/ICON_PROMPT.md) | Original accepted v3 generation prompt; v4 reuses that foreground |
| [package_brand.py](../scripts/package_brand.py) | Repeatable headless native packaging and appearance exports |

Run `python3 scripts/package_brand.py` with the selected Xcode 27 to reproduce the preview exports and legacy ICNS. The app build uses `ASSETCATALOG_COMPILER_APPICON_NAME = ReelFinchIcon`; both icon keys are generated from that document. The deployment target remains 15.7.

Packaging writes six design-generation-27 appearance exports and a legacy ICNS under `assets/brand/v4`. Actual build and inspection results are recorded in [implementation status](IMPLEMENTATION_STATUS.md). Headless asset checks do not establish Dock/Finder behavior, welcome layout, accessibility or older-OS runtime acceptance; those GUI checks remain paused.

## Dock options and menu-bar mark

**Settings → Appearance** offers **System Default** plus seven paired light/dark styles. Each uses the accepted swift shape. The selected style and the independent menu-bar visibility toggle persist as app preferences; they do not change naming settings or invalidate a frozen review.

| Style | Light treatment | Dark treatment |
| --- | --- | --- |
| Navy | Detailed navy bird on ivory `#F8F2E6` | Ivory foundation on navy `#142D50` |
| Midnight | Detailed navy bird on pale blue `#E6ECF8` | Pale blue foundation on deep blue `#101529` |
| Copper | Copper foundation on warm cream `#F6ECE0` | Light copper foundation on brown `#412A22` |
| Forest | Green foundation on pale green `#E6EFE8` | Pale green foundation on evergreen `#17382F` |
| Plum | Plum foundation on pale violet `#F1E7EE` | Pale violet foundation on deep plum `#352239` |
| Graphite | Graphite foundation on light gray `#E9EAED` | Light gray foundation on graphite `#252830` |
| Classic | Ivory foundation on the original teal `#075565` | Ivory foundation on deep teal `#073B4A` |

Foundation treatments retain the detailed source above the solid color at 22% opacity. Classic recalls the original palette while using the current swift; it does not replace the preserved v1 concept.

[package_icon_variants.py](../scripts/package_icon_variants.py) creates the fourteen layered variant documents and renderer previews in [assets/brand/variants](../assets/brand/variants). It uses `actool` and `iconutil` to extract native, padded 256-pixel representations, stored as 2× images in the seven `DockIcon*.imageset` resources. Each imageset has a light/default and a dark appearance. Keeping native icon margins prevents these alternatives from appearing oversized beside other Dock icons.

The selection uses `NSApplication.applicationIconImage` for the **running app’s Dock icon only**. Finder continues to use the icon included with the installed app. System Default clears the override so macOS uses the bundled layered icon; its Settings thumbnail uses the Navy preview. Missing artwork also clears the override and displays an explanation in Appearance. Alternate styles are reapplied when the application appearance changes. There is no bundle rewriting, Finder custom-icon mutation or global appearance change.

The separate **Show ReelFinch in the menu bar** preference defaults on, as requested. A template swift appears while ReelFinch is running, alongside the normal Dock/window app and its application menus. The template rendering adapts to the menu bar’s foreground; the user can turn it off in Appearance. [ReelFinchMenuBarMark.imageset](../ReelFinch/Resources/Assets.xcassets/ReelFinchMenuBarMark.imageset/Contents.json) contains 20- and 40-pixel representations derived from the same transparent mark.

[AppIconPreferences.swift](../ReelFinch/Services/AppIconPreferences.swift) owns these independent preferences and explicit Dock application. [IconSettingsView.swift](../ReelFinch/Features/Settings/IconSettingsView.swift) presents the choices with names, descriptions and selection indicators. The resource/persistence probe is prepared separately from the app build and does not create an `NSApplication` instance. Its actual results belong in the implementation record; real Dock updates, menu interaction and live appearance changes remain GUI acceptance items.

## Preserved v3 refinement

The first detailed navy-bird composition, its original source, six appearance exports, ICNS and generation prompt remain under `assets/brand/v3`. Its [archived native icon document](../assets/brand/v3/ReelFinchIcon.icon/icon.json) preserves the previous dark silhouette treatment. The v4 composition reuses the source bytes and changes the native light/dark layering.

## Preserved v2 refinement

The simpler teal-on-ivory mark, original source, six appearance exports, ICNS, prompt and packaging record remain under `assets/brand/v2`. Its [archived native icon document](../assets/brand/v2/ReelFinchIcon.icon/icon.json) and adjacent `Assets` preserve the earlier composition independently of the active v4 document. Current primary-icon packaging writes only the v4 output directory and active app assets; the separate variants script writes its own documents, previews and imagesets.

## Preserved v1 visual direction

A warm ivory film ribbon forms the bird, with three film perforations and a small copper beak. A deep petroleum-teal tile gives the Dock icon contrast. The app interface should use native macOS typography, system semantic colors and controls; it need not cover the content area in the icon's teal.

Approximate design colors: deep teal `#075565`, ivory `#F8F2E6`, copper `#D98B45`. These are brand accents, not accessibility-approved foreground/background pairs. Use system label/selection colors for tables and status; do not rely on color alone.

## Preserved v1 assets

| File | Purpose |
| --- | --- |
| `assets/brand/ReelFinch-generated.png` | Original full-resolution final Imagegen revision; preserve alpha |
| `assets/brand/ReelFinch-1024.png` | Standard 1024 × 1024 raster master |
| `assets/brand/ReelFinch.icns` | Ready-to-use classic macOS icon bundle |
| `assets/AppIcon.appiconset/Contents.json` | Complete macOS Xcode icon set, 16–512 pt at 1×/2× |
| `assets/brand/ReelFinch-concept-v1.png` | Retained first concept; do not use as the app icon |
| `assets/brand/ICON_PROMPT.md` | Exact original and revision prompts and generation mode |
| `scripts/package_icon.py` | Repeatable mechanical resizing/packaging using macOS tools |

These were the original delivery assets and remain preserved. The old `AppIcon.appiconset` is no longer the selected app icon. The v1 source is a raster icon with transparent corners; the current layered document uses the separately authored v3 foreground in the v4 composition above.

Regenerate only the preserved v1 packaged sizes with `python3 scripts/package_icon.py` on macOS. This script uses the original local master, performs no network requests or creative edits, and preserves the generated revision. Use `package_brand.py` for the current artwork.
