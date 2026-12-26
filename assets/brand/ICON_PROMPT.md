# ReelFinch icon generation

Mode: built-in Imagegen; generated and revised for this project. The first generation used no reference images. The final revision used `ReelFinch-concept-v1.png` as its sole edit target.

## Initial generation prompt

Use case: logo-brand. Asset type: production macOS app icon for ReelFinch, a native media-file renaming app. Create one square 1024 × 1024 icon image. A friendly, precise abstract finch bird is formed from one folded warm ivory film ribbon with three restrained film perforations; the wing suggests a small filename tag. A tiny copper-orange beak points right. Place the bold sculptural symbol on a deep petroleum-teal rounded-square tile, with subtle glazed ceramic depth and soft studio light from the upper left. The tile occupies about 88% of the square canvas, centered with even breathing room and completely transparent pixels outside its gently rounded macOS-style silhouette. Elegant Apple-desktop visual craft, simple strong silhouette readable at 32 pixels, quiet premium utility feel, crisp edges, controlled depth, no heavy drop shadow. Limit detail to the bird/ribbon and the tile. No letters, words, numerals, watermark, signature, border, extra objects, checkerboard, surrounding scene, mockup, multiple alternatives, or presentation sheet. The output is the icon itself, straight-on, with a genuine alpha background. This is an original mark; do not imitate any existing app logo.

## Final revision prompt

User direction: “make the bird more swift”.

Use case: precise-object-edit. Edit target: the provided ReelFinch macOS app icon. The user says 'make the bird more swift'. Change only the bird's silhouette and pose to evoke a fast swift in flight: slim streamlined body, smaller head and tiny discreet eye, long sharply swept-back crescent wings, an elegant forked tail, soaring dynamically to the upper right. Keep an original film-ribbon construction, with only three restrained film perforations in one wing; avoid copying the official Swift language logo exactly. Retain warm ivory folded ceramic/paper material and a very small copper-orange beak. Preserve the existing deep petroleum-teal rounded-square tile, exact tile footprint, palette, soft upper-left light, polished three-dimensional native macOS icon finish, and actual transparency outside the tile. The silhouette should read as athletic, precise and fast rather than round or perched. Keep generous breathing room inside the tile and a bold recognisable silhouette at 32px. No text, lettering, watermark, new objects, scene, presentation layout or checkerboard. One finished square icon.

## Packaging

Preserve the original generated image and its alpha channel. Produce a standard macOS AppIcon.appiconset and .icns through mechanical size conversion only. The raster master is the source of truth; do not claim a layered Icon Composer asset exists.

The built-in tool returned a 1254 × 1254 final revision. `scripts/package_icon.py` creates the standard 1024 × 1024 master and macOS sizes with `sips` and packages `.icns` using `iconutil`. The original revision is preserved as `ReelFinch-generated.png`; the initial concept remains `ReelFinch-concept-v1.png`.
