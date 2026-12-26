# ReelFinch v2 artwork and native icon

Created on 27 September 2026 using the **built-in Imagegen tool**. The prior `../ReelFinch-1024.png` icon was supplied as the visual reference. The generated transparent foreground is preserved byte-for-byte as `ReelFinchMark-generated.png`; the original v1 artwork is unchanged. Two ivory extraction trials were rejected because of stray alpha-edge pixels and are not product assets.

## Accepted generation prompt

Use case: logo-brand. Refine the supplied ReelFinch bird identity into a FLAT, SOLID DEEP PETROLEUM TEAL (#075565) bird logo with a tiny copper-orange beak, on a transparent background. The reference is only for the swift-like pose and film-ribbon concept, NOT the ivory color or dimensional texture. Exactly three simple generous rounded rectangular transparent perforations in the long left wing. Bird flies to the right, two swept crescent wings reaching upward-left, forked tail trailing lower-left. Precision graphic design: smooth geometric curves, bold simplified body, no fine outline, no eye, no shadows, no grain, no highlights, NO WHITE OR IVORY PIXELS, no fold texture. The entire bird is one solid flat teal silhouette with a small copper beak. Distinct elegant original film-swift identity with strong readability at 32 pixels. Square 1024-like canvas, bird centered occupying roughly 76% canvas with ample transparent margin. Clean transparent alpha everywhere outside bird and inside all three perforations, no stray pixels or debris. No tile, no text, no checkerboard, no mockup. This is a finished clean graphic symbol.

## Native composition

The generated image is the foreground only. [ReelFinchIcon.icon](../../../ReelFinch/Resources/ReelFinchIcon.icon/icon.json) defines a separate ivory tile, a teal dark-appearance tile, an ivory dark foreground and a white tinted foreground. The latter keeps the system tint readable. Position scale is 0.68 with a −15 point horizontal optical correction. The system supplies masking, restrained depth, lighting and clear/tinted materials; there is no second baked-in rounded tile.

[package_brand.py](../../../scripts/package_brand.py) copies the unchanged foreground into the app's icon document and template image set, exports six design-generation-27 renditions with Apple's `ictool`, and uses `actool` at a 15.7 deployment target to produce the classic ICNS. It performs no network requests, creative raster edits, GUI automation or app launch. The full app build compiles the same icon document directly.

In-app branding uses the mark as a template in semantic primary color, alongside live system-type “ReelFinch” and “Movies, TV & Music”. This keeps text sharp and adapts the mark to the user's appearance and contrast settings.

The PNG appearance exports are renderer previews, not screenshots of the Dock. Actual Dock/Finder appearance and accessibility acceptance remain unrun while GUI testing is paused.
