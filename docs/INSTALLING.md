# Local installation and updates

Current verified local delivery: **ReelFinch 0.1.14 (15)**. Fresh 278-function package checks, actual offline model checks, normal production Release, separate Release test compilation, matched Debug and complete DMG/PKG verification passed. Three isolated production startup sessions and all eleven production Naming/Providers Settings routes passed their bounded checks. The Settings images rendered Dark; a requested Light argument does not establish Light acceptance. This update wraps complete match-review paths, explains filename templates and Append Token, names the inclusion action, adds Library Edit Metadata (⌥⌘E), and strengthens History identity and directory-capture checks. See [current results](../docs/COMPLETION_RESULTS.md), [candidate](../.build/finish-20261010/delivery/candidate.json) and [implementation status](../docs/IMPLEMENTATION_STATUS.md). Music Apply/History/Undo, matched Debug Light/Dark Settings and controlled Debug-to-Release recovery passed bounded checks. The direct Library Edit/video workflow remains unqualified; actual failures and remaining gates are separate in the current results. Current iTunes search passed; Jikan timed out in one bounded attempt. Full GUI, VoiceOver/audits/Instruments, native hierarchy, configured live providers, installed upgrade, older macOS/physical Intel and public release remain open.

The historical **0.1.10 (11)** delivery passed production Release, separate Release test compilation, 120 offline provider-error model checks and [complete DMG/PKG verification](../.build/gui-continuation-20261001/delivery-0110/delivery-verification.json). Its [retained candidate identity](../.build/gui-continuation-20261001/delivery-0110/candidate.json) records the historical app and installer paths/hashes.

The preserved 0.1.9 [delivery verification](../.build/denied-native-20261001/delivery-019/delivery-verification.json), [candidate identity](../.build/denied-native-20261001/delivery-019/candidate.json) and [GUI/UX results](GUI_UX_POLISH_RESULTS.md), 0.1.8 [delivery verification](../.build/denied-native-20261001/delivery/delivery-verification.json) and [candidate identity](../.build/denied-native-20261001/delivery/candidate.json), complete 0.1.7 DMG/PKG verification [report](../.build/final-native-20260930/delivery-verification-final.json), [earlier native acceptance](FINAL_NATIVE_ACCEPTANCE_RESULTS.md) and [0.1.6 continued results](CONTINUED_POLISH_RESULTS.md) remain historical evidence.

ReelFinch is self-contained. It needs **no background helper, extra software, server component or startup service**. The optional menu-bar item is part of the running app and closes when you quit. Online metadata searches need internet access and the selected provider's setup; manual naming works offline.

The current delivery is available in these two formats, both verified against the same optimized production Release app:

| Format | File in `.build/Installers/` | How to use it |
| --- | --- | --- |
| Native Installer | [ReelFinch-0.1.14-Local.pkg](../.build/Installers/ReelFinch-0.1.14-Local.pkg) | Open it and follow the branded macOS Installer pages. It installs `/Applications/ReelFinch.app`. |
| Drag to Applications | [ReelFinch-0.1.14-Local.dmg](../.build/Installers/ReelFinch-0.1.14-Local.dmg) | Open it, drag ReelFinch onto Applications, then eject the image. |

Verified current 0.1.14 SHA-256 values:

```text
DMG  852c760ca1f9dbd1cf5c80174d07637e3da6094ef3313eaeaf0e1d4d244ae937
PKG  e7c8498185203b5aae06e1f7a72cd55b16b39bb3c0e52a01a5f7f6d4d7c1765c
```

Historical verified 0.1.10 SHA-256 values:

```text
DMG  8624d3fb5ec2734be5579bc7fa72ac6f759345054ee71f051c7dd334d91876e1
PKG  e64f5e6e3374a0c35d51fff483ded986f3772601015548d8c3eb617a6a96dcb1
```

Historical 0.1.9 SHA-256 values:

```text
DMG  854e473165e9211afc45aa5fcfe5e7ce18839d4e1706d48e7dc29f46858f9c0b
PKG  2b9f08582370213967c50395c21ec7cd4c11d888d918fd084e83e29dd41dd942
```

Historical 0.1.8 SHA-256 values:

```text
DMG  4161ed8b08a775108d54289ee428b0749a006cca105f6a2e19301f087f5df653
PKG  c87e49e5b618aa4612342853f6b7a0466d5b95c5064234be8d37f17cde7ed878
```

**Recommended format: the DMG**, since ReelFinch is one self-contained app. Quit ReelFinch if running, open `ReelFinch-0.1.14-Local.dmg`, drag ReelFinch to Applications, choose **Replace** for any older installed copy, and open it from Applications. Keep the PKG as an alternative; you do not need to install both. The 0.1.0 build could crash during startup layout on macOS 27.2 and has been removed from the project installers.

Minimum deployment remains macOS 15.7. Current 0.1.14 payload, architecture, deployment and per-slice signature checks passed; the Release app contains Apple silicon/Intel slices. Intel and older-system runtime acceptance remain unverified. Prior apps/installers, including the preserved 0.1.10, 0.1.9 and 0.1.8 deliveries and [preserved 0.1.6 app](../.build/final-native-20260930/baseline-0.1.6.app), remain historical recovery evidence.

## Installing or updating

Finish any rename or Undo operation, then quit ReelFinch before updating. The PKG includes macOS's native app-close requirement. macOS may request authorization to install in Applications. With the DMG, use Finder's Replace action when updating.

Both formats replace the complete application, including its detailed light/dark swift icon. The PKG is explicitly nonrelocatable: it targets Applications rather than searching for another copy in the development workspace. It refuses to replace an unrelated bundle identifier and checks existing app versions. No custom install scripts execute, no app is automatically launched, and no media files or app-container settings/history are part of its payload. macOS keeps its normal package receipt.

After installation, open ReelFinch from Applications. **Settings → Appearance** chooses the running app's Dock icon; System Default restores the bundled icon. Finder uses the installed bundle icon. Light/dark variants follow macOS appearance. macOS may briefly retain a cached icon.

Local delivery uses an **ad-hoc signed app** and **unsigned, unnotarized PKG**, without public signing. Current build, delivery and native outcomes belong to [current continuation results](POLISH_CONTINUATION_RESULTS.md). The 0.1.9 production startup and named native workflows passed their documented subsets; they do not qualify a changed candidate. Actual installation/upgrade and existing-state startup remain unverified. Earlier 0.1.7 complete payload/signature/native read-only Installer checks and revision-bound workflow passes remain separate evidence. Full GUI, live-provider, minimum-macOS and Intel runtime acceptance remain open; public signing/notarization and release are separate gates. See [implementation status](IMPLEMENTATION_STATUS.md).

## Bounded startup diagnostics

The reproducible startup check is `python3 scripts/smoke_startup.py .build/Xcode/Build/Products/Release/ReelFinch.app .build/startup-check-UNIQUE`. It launches three isolated empty/synthetic/Launch Services sessions and checks workspace presence for at least four seconds. Use a new evidence directory. It does not install or exercise Apply/Undo, Finder, Settings or the wider GUI suite; follow the current authorization in AGENTS.md.

## Rebuilding the installers

Use the existing Xcode project and Release configuration:

```sh
./scripts/build.sh -configuration Release
./scripts/package_installer.sh
./scripts/package_local.sh
```

The Release app is `.build/Xcode/Build/Products/Release/ReelFinch.app`. Release disables Xcode's injected debugger entitlement while retaining sandbox, selected-file access, scoped bookmarks and outgoing network access. Debug development builds remain available through `./scripts/build.sh`.

Packaging scripts create dated outputs and refuse to replace existing artifacts. Neither installs, launches, changes global security settings, signs with a developer identity, uploads or notarizes anything. They use macOS packaging tools and Python already available in the development environment; **Python and Xcode are not required to run the installed app**.

`scripts/package_installer.sh` verifies the completed archive automatically. To independently compare an archive with its source bundle and record a new manifest:

```sh
python3 scripts/verify_installer.py \
  .build/Installers/ReelFinch-0.1.14-Local.pkg \
  .build/Xcode/Build/Products/Release/ReelFinch.app \
  .build/installer-verification.json
```

The verifier expands into a disposable directory and checks every app file, permission, signature, entitlement, installation policy and installer resource without installing. It refuses to replace a prior manifest. The [installer artwork and document sources](../assets/installer/README.md) include headless native text previews and reproduction instructions.
