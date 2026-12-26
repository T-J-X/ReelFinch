# Music, import, naming presets and comparison validation

This is the historical extension checkpoint. The subsequent 27 September cleanup is recorded in [POLISH_RESULTS.md](POLISH_RESULTS.md) and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md); GUI automation remains paused.

User-requested extension on 26 September 2026. The environment remains Xcode 27.0 (27A5252f), Swift 6.4 and macOS 27.0 on Apple silicon; minimum deployment target remains macOS 15.7. All filesystem mutations use disposable generated files.

## Implemented changes

- Folder drops, same-parent audio/video file drops, and a native Choose Files action. File imports require appropriate folder access and include only the imported primary files, with explicitly associated video sidecars. Invalid paths, symlinks, packages, hard links and unavailable cloud files are rejected.
- Audio scanning and offline manual title/artist/album/album-artist/track/disc/year metadata. Audio and video keep separate explicit provider preferences. iTunes is the initial music choice; MusicBrainz is selectable after supplying its required contact URL/email in Settings. No automatic catalog fallback occurs.
- MusicBrainz recording/release/track identities and iTunes track/release/storefront identities are preserved. Unknown facts are not invented. No tag rewriting, fingerprinting, artwork downloads or lyrics renaming is performed.
- Standard, Plex and Jellyfin naming profiles, custom templates, movie/TV/music examples and official setup links. Server profiles preserve current directories, sanitize incompatible filename characters, use exact contiguous episode ranges and support known multidisc numbering. Music tags and folder organisation still need to be correct separately.
- Current/New tables and full wrapped side-by-side filename panes in both workspace and frozen review. Review selection includes associated subtitles; unchanged and changed names are labelled.
- A normal application-launch callback explicitly opens the SwiftUI workspace once. Scene restoration is disabled, and Window → Show Workspace (Command-0) reopens a closed workspace. Folder/bookmark restoration stays in the application model.

## Package and live-provider evidence

`swift test --package-path Packages/ReelFinchKit` passed 123 test functions: 57 Domain, 28 Providers and 38 FileSystem. Log: `.build/package-tests-extension-final.log`.

The final MusicBrainz contact-policy test landed after that build snapshot. `swift test --package-path Packages/ReelFinchKit --filter MusicProviderTests` then passed all 11 music tests, including missing/invalid contact rejected before any network call. Log: `.build/music-provider-tests-final.log`. Together these verify **124 distinct test functions**, including 29 provider tests. Parameterized executions are additional.

New checks cover all ten audio extensions, byte-preserving audio Apply/Undo, mixed-subset inclusion, missing metadata, safe rendering, exact episode-number roundtrips, single/multidisc profiles, and independent fixed pre-music JSON/digest fixtures. Legacy movie/manual/catalog plans retain their original canonical digest after decoding.

A temporary Swift executable linked the actual iTunes adapter from the package and performed public `Clair de Lune` search and exact lookup in the GB storefront. It returned 50 candidates and resolved track/album/artist/disc metadata while keeping the selection unconfirmed. Log: `.build/music-provider-live.log`; probe source: `.build/MusicProviderProbe.swift`. This was a read-only adapter probe, not an automated live catalog UI test.

Initial read-only MusicBrainz HTTP schema research succeeded before the contact requirement was fully checked. The final contact-configured MusicBrainz adapter has fixture coverage; its live flow has not been exercised with a real maintainer contact. No contact address was invented and no personal address was sent implicitly.

## Native app validation

The first extension build exposed an Observation initializer ordering error, fixed by computing initial settings as local values before property assignment. The next app build passed (`.build/app-build-extension-second.log`). A test build overlapped the new contact API and failed compilation before running tests; it is not passing evidence.

The first completed extension UI run exposed a startup presentation issue: the application launched with menus and no window. Disabling scene restoration alone did not fix it, and observing scene activation could not open an initially absent window. A diagnostic proved the explicit SwiftUI open-window command worked. The final fix observes the application delegate’s launch completion and invokes that action once. The strict close → Command-0 reopen → close → terminate → normal relaunch test passed in 14.493 seconds (`.build/UITests-Window-Launch-Explicit.xcresult`). The temporary diagnostic test was then removed; normal launch assertions remain strict. The later full run did not pass and was stopped after failures and unrelated external dialogs. Earlier failed/interrupted bundles are retained and are not passing evidence.

The new comparison initially triggered an AppKit split-view constraint-update exception when its whole view was inserted on selection. Bounding its content alone was insufficient. The final implementation keeps the comparison host at a stable 190-point height, including placeholders before selection; text wraps within a scroll region. The focused music run then reached complete manual music metadata entry and an exact Standard filename preview without that crash (`.build/UITests-Music-Stable-Layout.xcresult`, `.build/ui-tests-music-stable-layout.log`). It was interrupted while opening Naming settings, before preset Apply/Undo could be tested.

Independent authorization dialogs from other applications interrupted GUI automation. The dialogs were inspected, not approved. The user first cleared the desktop, then explicitly requested **“Finish without remaining UI tests”** when a codesign request for an unrelated keychain interrupted the focused run. GUI testing stopped at that point. The final test helpers fail on unexpected dialogs instead of letting XCTest handle them automatically.

An early Finder drag test was occluded by an existing Finder window and copied its generated fixture outside the temporary test folder. The agent removed only the exact bytes-verified synthetic file. The test now raises ReelFinch, checks that source and destination are hittable, and drags onto an actual workspace element. Production import also activates its native access panel and accepts drops in the workspace, sidebar and inspector. **The complete final Finder drop path was not rerun successfully.** No real media was used or renamed.

Current native verification is therefore limited: workspace close/reopen/relaunch passed; light/dark and minimum-window checks passed before the final comparison layout adjustment; the final music editor and Standard preview were exercised. Final music Apply/Undo through the GUI, final Finder import, preset persistence, and the full regression suite remain unverified. Package tests separately verify audio Apply/Undo, exact inclusion and all naming profiles.

## Remaining validation boundaries

No Plex or Jellyfin server was configured or scanned; presets follow the linked official naming guidance. No existing library was reorganised. Live authenticated TMDb/TheTVDB access, final MusicBrainz contact-configured live access, macOS 15.7 runtime, Intel runtime, comprehensive VoiceOver audit, distribution signing and notarisation remain unverified. No publication or remote push was performed.

## Final local build

After stopping GUI tests at the user's request, `./scripts/build.sh` passed on the final source (`.build/app-build-extension-final.log`). `codesign --verify --strict` passed for the resulting app. The signed bundle retains App Sandbox, user-selected read/write access, app-scoped bookmarks and outgoing network access. `plutil -lint` passed for the Info.plist, entitlements and Xcode project. No Xcode test process remained running.

Runnable artifact: `.build/Xcode/Build/Products/Debug/ReelFinch.app`. This is the same local ad-hoc development delivery as the initial build; no publication or notarisation was performed.
