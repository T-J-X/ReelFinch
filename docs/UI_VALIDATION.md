# App-host validation

The XCUITest target uses a new UUID for each test session. `--ui-testing
--ui-test-session <UUID>` isolates app preferences, application-support files,
history, folder grants, and the Keychain service. `--ui-fixture` generates only
disposable files in that session's app-container directory. It does not confirm
metadata or apply a rename automatically.

## Automated scenarios

`ReelFinchUITests.swift` covers the empty workspace, folder-panel cancellation,
a sandbox folder grant retained through relaunch, and a manual movie rename
with subtitle association followed by history and validated undo. The latter
uses a temporary directory and verifies both payloads after apply and undo.

`AdditionalUITests.swift` covers:

- Saving a deliberately invalid, synthetic TMDb token in the isolated Keychain
  service, verifying presence after relaunch, removing it, and verifying absence
  after a second relaunch. This does not validate live API access.
- A missing-credential error followed by an offline manual TV episode preview.
  The exact episode title is checked. Editing the naming preset in Settings
  invalidates that preview; a second review shows the revised exact name.
  Escape dismisses the preview without changing the original name.
- Native keyboard shortcuts for folder selection, inspector visibility,
  matching, review, Settings, and sheet dismissal where applicable.
- Light and dark screenshot attachments, a drag to the minimum window size,
  and accessible labels for the main icon buttons.
- A DEBUG-only abrupt exit after the first synthetic-file rename and before
  its outcome journal record. Relaunch preserves the same fixture session,
  exposes the unfinished operation in History, and explicitly reviews and
  completes recovery. This hook is restricted to the registered fixture root.

The root build coordinator records command results in
`IMPLEMENTATION_STATUS.md` and `BUILD_RESULTS.md`. The existence of these tests
is not evidence that they passed; consult those records and the corresponding
`.xcresult` bundle.

## Recorded results, 2026-09-26

The full eight-scenario run in `.build/UITests-Final.xcresult` passed seven
scenarios. Recovery reached the intended abrupt exit and relaunch, then failed
because the test expected a composed sidebar accessibility label that the native
list did not expose. The corrected test selects the operation and asserts its
visible detail status instead. Its targeted rerun passed in
`.build/UITests-Recovery.xcresult` (36.844 seconds). All eight scenarios therefore
have a passing run; the final eight-test invocation itself remains recorded as
failed rather than being relabelled.

The final light and dark window captures were visually inspected and show the
requested appearances. After the successful recovery run, a separate read-only
check compared both renamed fixture payloads and the excluded TV fixture with
their exact generated contents. All three matched, and no hidden staging file
remained in that recovered fixture directory.

## Remaining manual and environment checks

Automated element-label checks and shortcut use do not constitute a full
VoiceOver or keyboard-only workflow audit. Verify table announcements, focus
order, Settings navigation, candidate selection, and review/history navigation
with VoiceOver and Full Keyboard Access. Review the screenshot attachments for
truncation and contrast. Increased contrast, reduced transparency, reduced
motion, right-to-left layout, and live catalog states require separate runtime
checks. A successful run on the installed beta does not establish runtime
compatibility with macOS 15.7 or Intel hardware.

## Music, import, and comparison extension, 2026-09-26

The user requested delivery without the remaining GUI tests. The extension's
native UI validation is incomplete; the full twelve-scenario suite did not
pass. Package test and app-build results are recorded separately by the build
coordinator in `IMPLEMENTATION_STATUS.md` and `BUILD_RESULTS.md`.

`MusicAndImportUITests.swift` adds four scenarios: offline manual music metadata
with Standard/Plex preview, apply, and validated undo; Jellyfin preset persistence;
workspace close/reopen/relaunch; and a real Finder audio-file drag followed by a
native parent-folder grant. The music workflow checks exact old/new filenames
before apply, unchanged audio and lyrics bytes, and no created folders. These
assertions describe intended coverage, not completed validation.

Actual results:

- The strict workspace launch, close, Command-0 reopen, close, terminate, and
  relaunch scenario passed in 14.493 seconds in
  `.build/UITests-Window-Launch-Explicit.xcresult`. It exposed and verified a
  normal-startup fix; no test-only window-opening workaround remains.
- Light and dark/minimum-size scenarios passed in the later
  `.build/UITests-Extension-Validated.xcresult` run, before the final comparison
  layout changes. That full run was interrupted and is not a suite pass.
- Row selection initially caused a native constraint-update crash after the
  new comparison panel appeared. In the latest focused music run,
  `.build/UITests-Music-Stable-Layout.xcresult`, the revised stable comparison
  host survived row selection, all manual music fields, and the exact Standard
  preview `Harbor Lights - Blue Hour.FLAC`. An unrelated `codesign` authorization
  prompt for the MacNTFS signing key interrupted the test before selecting Plex,
  checking the paired comparison, applying, or undoing. Those later assertions
  have not passed on the extension build.
- Finder import has not passed end to end. One early automation attempt raised
  an existing Finder window over ReelFinch and dropped the disposable fixture
  into Documents. Its exact synthetic payload was verified and the test-created
  file removed. The test now activates ReelFinch, requires both the source and
  destination to be hittable, and checks that the fixture Finder window does
  not overlap the destination before dragging. This correction was not rerun.
- Unrelated TernDrive disk-authorization and MacNTFS signing prompts interrupted
  multiple runs. No password or approval was supplied by these tests. A shared
  interruption guard now stops on unexpected dialogs and leaves them untouched.

Remaining native checks are the complete music preset/apply/undo workflow,
preset persistence, the visible paired-name comparison and its screenshot,
the corrected Finder drop with only the selected audio included, and a clean
run of the full twelve scenarios against the final layout. The earlier eight
scenario passes remain historical evidence for the original movie/TV build;
they do not establish that the music/import extension passed its final UI suite.
