# Domain contracts and validation

Verified on 26 September 2026. This document describes implemented code in
`Packages/ReelFinchKit/Sources/ReelFinchDomain` and its Swift Testing suite.
Application-host, sandbox and UI evidence is recorded separately.

## Canonical contracts

The architecture's conceptual names map to these concrete types; callers do not
need duplicate `MediaEntry`, `ResolvedMatch`, or `ProposedRename` domain records.

| Concept | Implemented contract |
| --- | --- |
| Stable scanned row / file snapshot | `FileSnapshot`: UUID `id`, `rootID`, original `relativeComponents`, `identity`, `parentIdentity`, and `.video`/`.audio`/`.sidecar` `kind`. Computed `leafName`, `basename`, `pathExtension`, `parentComponents`, `relativePath`. |
| File identity | `FileIdentity`: volume UUID, device, inode, birth seconds/nanoseconds, modification seconds/nanoseconds, size, link count. `matchesObject` and `matchesContent` require explicit `allowDeviceChange: true` for a verified remount. |
| Parsed filename evidence | `ParsedMediaName`: title, optional year, kind, optional season, ordered episode numbers, optional edition/part, warnings. `FilenameParser.parse(_:)` never selects metadata. |
| Catalog identity | `CatalogIdentity`: provider, media kind, opaque record ID, optional series ID, episode IDs, semantic order and provider-specific raw order. Optional release and track IDs distinguish music recordings on different releases. `.series` distinguishes a series search result from resolved `.episode` metadata. |
| Candidate / resolved metadata | `MetadataCandidate` is a suggestion; `MetadataSelection` freezes confirmed values, language, ordering, provenance, explicit overrides, actual title language and catalog URL. `EpisodeMetadata` retains number, optional title, ID and actual title language. |
| Metadata source | `MetadataProvenance.catalog(identity:retrievedAt:)` or `.manual(selectionID:revision:)`; manual selections never fabricate a provider identity. |
| Music facts | `MusicMetadata`: optional artist, album, album artist, track number, disc number/count, release ID and storefront. Candidate, selection and parsed-name snapshots retain this record. The common `title` and `year` fields hold track title and release year. |
| Naming settings | `NamingTemplate(source:)` and versioned `NamingPolicy(movieTemplate:episodeTemplate:maximumNameBytes:musicTemplate:preset:)`. Optional additions omit nil keys to preserve old plan digests. `NamingPreset.standard`, `.plex`, and `.jellyfin` supply `.policy`. Version 1 is implemented; unsupported versions block naming. |
| Associated group | `MediaGroup` contains a primary ID and explicit `SidecarAssociation(fileID:suffix:)` records; its ID is the stable primary ID. |
| Reviewed exact operation | `RenameEntry`: stable entry UUID, complete source snapshot, exact destination leaf, group UUID and optional frozen metadata. `isUnchanged` compares UTF-8 spelling, so normalization-only changes remain visible. |
| Frozen plan | `RenamePlan`: ID, root grant ID, optional verified root identity, generation UUID, exact entries, issues, policy, creation time and SHA-256 digest. Filesystem Apply requires a root identity; its optional initializer default supports pure tests only. |
| Blocking issue | `PlanIssue(code:message:fileID:)`; selected unresolved/invalid rows block the whole plan until explicitly deselected or corrected. |

`ScanRequest`, `ScanResult`, execution reports, journals, recovery and Undo effect
contracts belong to `ReelFinchFileSystem`. Domain imports Foundation and CryptoKit;
it performs no file enumeration, mutations, credential reads, or network requests.
Its synchronous pure APIs do not themselves move work to a background executor.

## Pure public entry points

```swift
FilenameParser.parse(_ leafName: String) -> ParsedMediaName
NamingEngine.validate(_ template: NamingTemplate) throws
NamingEngine.destinationLeaf(
    for: FileSnapshot, metadata: MetadataSelection,
    policy: NamingPolicy = NamingPolicy()
) throws -> String
NamingEngine.basename(metadata: MetadataSelection, policy: NamingPolicy = NamingPolicy()) throws -> String
NamingEngine.validateLeaf(_ leaf: String, maximumNameBytes: Int = 255) throws
SidecarAssociator.groups(in files: [FileSnapshot]) -> [MediaGroup]
RenamePlanner.plan(
    rootID: UUID, rootIdentity: FileIdentity? = nil, generation: UUID,
    files: [FileSnapshot], selections: [UUID: MetadataSelection],
    selectedIDs: Set<UUID>, policy: NamingPolicy = NamingPolicy()
) -> RenamePlan
```

Templates support `{title}`, `{year}`, `{series}`, `{season}`, `{episode}`,
`{episodeTitle}`, `{edition}`, `{part}`, `{providerID}`, `{artist}`, `{album}`,
`{albumArtist}`, `{track}`, `{disc}`, and `{discPrefix}`. Season, episode, track and
disc accept `:02` padding. The extension is appended automatically with original spelling;
`{ext}` is rejected. Optional edition and part tokens own their separators. The default
TV template requires every episode title; `.episodeWithoutTitle` explicitly omits it.
Multi-episode output retains each resolved number and title: contiguous numbers use
a first/last range; Standard uses an explicit E-list for noncontiguous numbers.
Server presets block noncontiguous episodes rather than representing a false range.

New names use NFC text, replace slash/backslash/colon/control characters, collapse
whitespace, remove edge dots/spaces, and validate a single nonhidden leaf against its
UTF-8 byte limit. Missing usable metadata blocks instead of producing an empty segment.
The planner uses conservative canonical/case-equivalent destination collision checks.
Filesystem preflight separately inspects actual directory contents, capabilities and identities.

Sidecars use indexed exact UTF-8 stems within a verified parent identity. Recognized
language/flag suffixes retain their original spelling. Ambiguous owners, unpaired
`.sub`/`.idx`, generic `season.nfo`/`tvshow.nfo`, and unrelated suffixes remain unassigned.
Selecting a primary freezes its associated group in the reviewed plan.
Audio files are standalone primary groups. They never acquire movie sidecars, album
artwork, lyrics, cue sheets, or shared album files through automatic association.

The digest is SHA-256 over a version-1 JSON payload with sorted keys, unescaped slashes,
and numeric epoch dates. It includes root identity, every exact entry/source snapshot,
frozen metadata, policy, generation, issues and creation time. Filesystem timestamps
remain integer seconds plus nanoseconds. `validateDigest()` detects changed persisted
inputs; a digest is an integrity check, not filesystem permission or user authorization.

## Music and server presets

The user explicitly extended the initial movie/TV scope to music and server naming.
`MediaKind.music`, `FileKind.audio`, `ProviderID.musicBrainz`, and `.iTunes` are
additive raw-value enum cases. Music parsing extracts conservative artist/title/track
hints from supported audio filenames; it does not infer album, disc, or catalog identity.
Music naming requires explicitly confirmed metadata. Album artist never silently falls
back to track artist; absent fields used by a custom template block the row.

| Preset | Representative output |
| --- | --- |
| Standard music | `Harbor Lights - Blue Hour.FLAC` |
| Plex / Jellyfin single-disc music | `03 - Blue Hour.FLAC` |
| Plex / Jellyfin known multi-disc release, disc 1 track 3 | `103 - Blue Hour.FLAC` |
| Plex movie edition | `Film (2020) {edition-Director's Cut}.mkv` |
| Jellyfin movie edition | `Film (2020) - Director's Cut.mkv` |
| Plex / Jellyfin contiguous TV episodes | `Series (2020) - S01E01-E03 - First + Second + Third.mkv` |

Server music uses `{discPrefix}{track:02} - {title}`. The optional prefix emits a
disc number only when the release has more than one disc or its disc number exceeds
one. A known multi-disc release without its disc number blocks naming. Standard music
uses `{artist} - {title}` and does not require release-specific track numbering.

Server profiles additionally sanitize `< > " | ? *`, use ` - pt1` parts, and apply
their own edition conventions. Plex edition text is limited to 32 characters without
braces. TV `{year}` must be the selected series premiere year. All presets rename
filenames within existing folders; they cannot repair folder organization, embedded
music tags, or mismatched Jellyfin version-folder prefixes. Official references and
limitations are recorded in [MEDIA_SERVER_NAMING.md](MEDIA_SERVER_NAMING.md).

`LegacyPlanCompatibilityTests` contains fixed pre-music manual and catalog plan JSON
with independently calculated SHA-256 digests. It verifies missing new optional keys
stay omitted, existing timestamp precision and provenance survive, and the original
digests remain valid after decoding and re-encoding. Music facts are frozen into new
plans, so changing release or storefront facts changes their integrity digest.

## Commands and actual results

Environment: Apple M4 Pro, `Mac16,8`, 24 GiB RAM; macOS 27.0 `26A428`; Xcode 27.0
`27A5252f`; Apple Swift 6.4 `swiftlang-6.4.0.33.1`, Swift driver 1.168.6. Targets remain
Swift 6 language mode and macOS 15.7 minimum.

```sh
swift build --package-path Packages/ReelFinchKit --target ReelFinchDomain
swift test --package-path Packages/ReelFinchKit
```

The domain target build passed. The complete package test run after the requested
music and server-preset extension passed; `.build/package-tests-extension-final.log`
records these results:

| Test target | Test functions | Suites | Reported duration |
| --- | ---: | ---: | ---: |
| ReelFinchDomainTests | 57 | 7 | 1.040 s |
| ReelFinchProvidersTests | 28 | 2 | 0.086 s |
| ReelFinchFileSystemTests | 38 | 11 | 3.972 s |

Parameterized cases run in addition to these 123 test-function counts. The domain
suite covers movie/year and TV parsing, specials and multi-episode ranges, ambiguous
numbering, missing metadata, unsafe templates, Unicode/extension preservation,
byte limits, sidecar ownership/pairs, selected-row closure, collisions, no-op and
case/normalization-only proposals, digest tampering including the root identity,
nanosecond evidence and explicit remount handling. Added coverage verifies music
parsing/naming, server presets, single/multi-disc formats, absent metadata, invalid
numbering, media-kind compatibility, exact audio extensions, excluded music sidecars,
contiguous/noncontiguous episode roundtrips, and pre-music manual/catalog journal digests.

The initial integrated run identified an overly strict provider retry-delay test
using a real clock, and two filesystem tests expecting thrown history errors instead
of evidence-preserving blocked history summaries. Their owners corrected those tests,
including injected time and assertions that blocked history prevents Apply. The final
full run passed; the initial failing run is not represented as passing evidence.

## Synthetic measurements and limits

The debug domain measurement created 5,000 synthetic videos plus 5,000 recognized
sidecars, parsed the videos and generated all 10,000 planned leaves. It verified no
blocking issues, complete attachment membership, suffix preservation and digest validity.

| Measured operation | Actual duration |
| --- | ---: |
| Parse 5,000 video filenames | 0.366466416 s |
| Build 10,000-entry plan, including SHA-256 digest | 0.511076166 s |

These are single-run debug measurements on the above machine, not user-interface
responsiveness or release-build throughput claims. The same package run's separate
filesystem fixture benchmark reported a 10,000-file scan of 0.837643792 s, cancellation
of 0.000193959 s, and peak test-process resident memory of 125,534,208 bytes; memory
is process-wide, not attributable solely to the scanner or planner.

No real media files or live provider credentials were used. This document does not
establish macOS 15.7 runtime behavior, Intel support, a main-thread stall measurement,
accessibility, sandbox permission handling, power-loss durability, live catalog access,
or public-distribution readiness. See app and filesystem verification evidence for
their separate tested scope.

