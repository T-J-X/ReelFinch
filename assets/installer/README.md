# ReelFinch Installer resources

These resources give the native macOS Installer a restrained welcome, installation notes and getting-started page. System typography supplies the document hierarchy. The accepted navy-on-ivory and ivory-on-navy swift icons supply the light/dark branding without introducing new artwork.

Only `resources/` belongs in the product archive:

| Resource | Distribution element |
| --- | --- |
| `welcome.rtf` | `<welcome file="welcome.rtf" mime-type="text/rtf"/>` |
| `readme.rtf` | `<readme file="readme.rtf" mime-type="text/rtf"/>` |
| `conclusion.rtf` | `<conclusion file="conclusion.rtf" mime-type="text/rtf"/>` |
| `background.png` | `<background file="background.png" alignment="bottomleft" scaling="none"/>` |
| `background-darkAqua.png` | `<background-darkAqua file="background-darkAqua.png" alignment="bottomleft" scaling="none"/>` |

The PNGs are transparent 320 × 336 pixels at 144 dpi (160 × 168 points). They position an unmodified accepted icon at 92 × 92 points within the lower-left sidebar, with padding for Installer's footer. Native Installer keeps ownership of its text, step list and controls. No web content or remote resources are involved.

The documents explain the app-only installation, finishing operations and quitting before updates, the refreshed bundle icon, preserved preferences/history, local development signing status, and the source → metadata/naming → reviewed destination workflow. They do not request keys, install helpers, launch the app or mutate media.

## Reproduce and inspect

From the project root:

```sh
xcrun swiftc -parse-as-library -swift-version 6 assets/installer/render_resources.swift -o /tmp/reelfinch-installer-resources
/tmp/reelfinch-installer-resources
```

The renderer imports each generated RTF through `NSAttributedString`, checks an exact text round trip, and draws resource-only previews through the native AppKit text system. It does not create `NSApplication`, launch Installer, or touch preferences. The paired backgrounds mechanically reuse the renderer exports in `assets/brand/v4`.

On 27 September 2026, all three RTF documents imported successfully and their preview images and both PNG backgrounds were visually inspected. At 410 points wide, document text heights were 249 points (welcome), 385 points (readme) and 353 points (conclusion); the longer documents use Installer's native scrolling. These are resource checks, not Installer-window screenshots or GUI acceptance. Actual Installer placement, scrolling, dark appearance and update behavior remain unrun.

The `*-resource-preview.png` files show only native document rendering on a plain light background. They deliberately contain no simulated Installer chrome. Standard RTF `\\pict` images were rejected because native AppKit did not import them as attachments; keeping artwork in the supported Installer background avoids that compatibility problem.
