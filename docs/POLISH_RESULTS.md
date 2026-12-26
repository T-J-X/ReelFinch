# ReelFinch polish results — 27 September 2026

The subsequent [native branding pass](BRAND.md) adds a refined transparent bird, a layered macOS icon with six appearance previews, and a matching welcome screen. Xcode 27 compilation on macOS 27.2, asset packaging, signatures and localization checks passed; GUI acceptance remains paused. [Implementation status](IMPLEMENTATION_STATUS.md) records the exact current evidence, including the preceding 154-function package pass for native read-only preview.

This pass improves the existing native app for movies, TV episodes and music. The [quick start](QUICK_START.md) provides current usage instructions. [Implementation status](IMPLEMENTATION_STATUS.md) is the current validation record; the original polish handoff and acceptance briefs remain historical starting documents.

## Delivered behavior

- A subsequent user request moved the read-only comparison into **Preview Names…** in the native toolbar and Library menu. The new sheet compares included files/companions using current, Standard, Plex, Jellyfin or TV Numbers Only formats. Filename-derived proposals stay explicitly provisional; selected unconfirmed catalog metadata remains blocked. It changes no saved metadata/settings and exposes no Apply action. See the latest status for its separate 154-function package run and read-only model probe.
- The workspace names all three media types, explains file/folder import, distinguishes selection from inclusion, and offers a filter reset when no rows are visible. The inspector exposes unknown fields, exact catalog provenance, setup guidance, manual editing and filename-profile guidance. Both workspace and frozen review retain the stable, bounded side-by-side comparison, including complete long names and companions.
- Manual editing uses explicit media kind and local validation. Blank TV numbering cannot become Movie metadata. Movie edition/part values can be corrected or cleared. TV titles are separate fields keyed by episode number, so a literal `+` does not split a title. Clearing music fields keeps them unknown; release/storefront and source language/order survive same-kind edits. Movie↔TV conversion starts a new Manual identity.
- Parser roundtrips recognize server `pt` parts and explicit Plex edition markers. Edition contents cannot supply false season/year/part hints. Release/edition markers bound year inference so later encode/remaster dates do not replace the release year. Unlabelled arbitrary edition suffixes remain ambiguous.
- Settings separates catalogs from naming profiles, displays Custom's retained base conventions, supplies media-specific tokens including `{discPrefix}`, and renders four filename examples. TV title/no-title helpers keep the Plex/Jellyfin series year. No-op template resets preserve the profile. Existing-folder and music-tag requirements sit alongside official setup links.
- Candidate search distinguishes setup, loading, failure and empty results. Artist, release, disc/track, storefront and scoped record IDs are visible. iTunes exact lookup requires the captured storefront and consistent track identity. MusicBrainz checks complete release disc/track positions and shares contact validation with the setup UI. No provider is chosen automatically after a failure.
- Cancelled preview/history preparation cannot install a review after preflight. Obsolete candidates clear when their context changes. Interrupted file imports retain undiscovered requested leaves through retry, preserve explicit exclusions, and never merge a previous import's inclusion. Rematching retains reviewed movie qualifier corrections/clears and their override evidence.
- The English string catalog includes the compiler-extracted interface copy. Existing strings and all brand assets remain preserved.

## Environment and scope

Fresh inspection reported macOS **27.2 (`26B5091g`)**, Xcode **27.0 (`27A5252f`)**, Swift **6.4 (`swiftlang-6.4.0.33.1`)**, and arm64. The selected developer directory remains `/Applications/Xcode-beta 2.app/Contents/Developer`. The app still targets macOS 15.7 with Swift 6 and complete concurrency checking.

Git remains unborn `master`; the entire existing implementation was untracked and retained. No clean/reset, commit, remote push, toolchain install, global Xcode change, publication or external message was performed. The Xcode project, startup callback, mutation executor, journals and legacy model encodings were retained.

## Executed checks

The current final command results and artifact paths are recorded in [implementation status](IMPLEMENTATION_STATUS.md). The initial integrated package run passed **144 test functions**: 74 Domain, 32 Providers and 38 FileSystem. New coverage adds 10 manual-editing, 7 parser/preset and 3 provider test functions, plus parameterized cases. The crash child helper is deliberately skipped in the top-level invocation and is invoked by its parent process-recovery harness. All mutation fixtures are generated disposable files on the local test volume; no real media was touched. No fresh case-sensitive disk-image qualification was performed.

`./scripts/build.sh` passed both the integrated and final app builds. The final build includes string-catalog synchronization and the reviewed model/parser corrections; the final full package run also passed all 144 test functions. Strict deep signature verification, signed-entitlement inspection, plist/project syntax and bundle resource checks passed. App compilation establishes source integration, not visual or sandbox-permission acceptance.

The non-GUI Settings probe compiles the actual `SettingsModel`, credential/store worker and presentation sources against the built package. It uses a unique disposable preferences suite and invokes no Keychain method, network request, media access or app launch. It passed defaults, coordinated one-change profile invalidation, provider independence, Custom/base persistence across model reconstruction, title/no-title helpers, no-op reset and all four rendered examples. This checks model persistence, not native app relaunch.

Probe evidence: `.build/SettingsPolishProbe.swift`, `.build/run-settings-polish-probe.sh`, and `.build/settings-probe-polish-20260927-verified.log`. Two earlier probe setup attempts failed: the first assumed the old SwiftPM product path; the second compared Standard's optional music policy directly instead of its documented effective default. Both were harness errors, corrected before the successful run; neither is counted as an app regression or passing evidence. Their logs remain retained.

## Remaining limits

**GUI automation was not run**, following the user's continuing “Finish without remaining UI tests” instruction. Final layout, keyboard/VoiceOver, current-OS startup, Finder drops, native preset relaunch and music Apply/Undo acceptance remain unverified. Import retry, candidate/error state and late-cancellation model changes have source review and compilation evidence; they have no new end-to-end app-host run.

No live catalog requests occurred in this pass. Authenticated TMDb/TheTVDB and final contact-configured MusicBrainz access remain unverified. The earlier live iTunes probe is historical evidence only. No real Plex/Jellyfin server scan, minimum-macOS/Intel runtime, distribution signing or notarisation was performed.

The beta toolchain reports the existing `String(validatingCString:)` deprecation in filesystem path verification and the expected skipped App Intents metadata extraction. The filesystem implementation was retained; neither warning was hidden by changing safety behavior or adding an unrelated framework.
