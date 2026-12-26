# Further ReelFinch feature ideas

Research checked **27 September 2026** against the public upstream repositories, READMEs, documentation and licence notices below. This is a recommendation record, not an implementation claim. No upstream code, assets, scripts or dependencies were copied into ReelFinch. No upstream application was installed or run.

**Later implementation update:** batch metadata editing for all three media kinds, destination moves, reviewed missing-folder creation and Jikan anime matching were subsequently authorized and implemented independently. See [current scope](SCOPE_UPDATES.md), [organization](ORGANIZATION.md) and [validation status](IMPLEMENTATION_STATUS.md). The table and boundaries below preserve the earlier research snapshot; batch editing is no longer merely proposed, and its in-place-only exclusions are superseded. Saved styles, comparison export, grouped conflict navigation and read-only embedded-tag adoption remain ideas.

## Best next additions

| Priority | Proposed addition | Concrete ReelFinch behaviour | What is already present |
| --- | --- | --- | --- |
| 1 | Saved naming styles | Save, name, duplicate and select several sets of movie/TV/music templates. Each set retains its Standard/Plex/Jellyfin base rules. Show the selected files in the existing Preview Names screen before adopting a saved style. | Standard, Plex, Jellyfin and one editable Custom configuration, generated examples, and a separate read-only Preview Names screen already exist. The new part is a reusable collection of named custom styles. |
| 2 | Batch TV metadata editing | Select related episodes and explicitly apply shared series title, premiere year and season. Present each file's episode numbers and titles in a review table; preserve those individual facts unless the user edits them. Any sequence assignment must show an explicit file order and every resulting mapping before confirmation. | Per-file manual editing, multi-episode identity and selected-row provider searches exist. Shared manual field editing and a batch mapping review are new. |
| 3 | Export the reviewed comparison | Save CSV containing relative folder, current/new leaf names, media kind, metadata source, naming style and blockers from a specific preview or frozen plan. Mark provisional Preview Names output clearly; a report cannot authorise execution or be imported as a trusted plan. | Side-by-side preview, frozen review, durable execution history and Undo exist. User-selected comparison export is new. |
| 4 | Explain conflicting names | Show the exact rows sharing a destination and identify whether case folding, Unicode normalisation or sanitisation made different inputs equal. Link to each affected row and show known distinguishing year/edition/track facts for manual correction. | Collision detection, blocking issues and no-overwrite execution exist. The new part is grouped explanations and navigation; never silently append arbitrary suffixes or delete a duplicate. |
| 5 | Read existing music tags | Offer a local, read-only view of embedded title, artist, album, disc and track fields beside filename hints and selected catalog metadata. Let the user explicitly adopt a fact for filename naming, retaining its source and missing/contradictory states. Start with formats whose metadata can be read safely with the platform's supported APIs and report unsupported formats honestly. | Filename inference, manual music fields and iTunes/MusicBrainz matching exist. An embedded-tag reader and its distinct provenance are new; they require a bounded, cancellable reader and compatibility-preserving domain work. |

All five preserve leaf-only renaming in existing folders, selected-file boundaries, frozen-plan review, APFS qualification, exclusive no-overwrite execution, journals and validated Undo. Report exports should use a user-selected destination, include no credentials, default to relative paths, and protect spreadsheet readers from formula-like filename values. Reading tags would neither modify tags nor identify audio by its contents.

## Upstream evidence and useful adaptations

### beets

The verified repository is [beetbox/beets](https://github.com/beetbox/beets); `beets/beets` returned HTTP 404 during this check. Its [README](https://github.com/beetbox/beets/blob/master/README.rst) describes music metadata management and filename-derived metadata.

- **Conditional naming rules:** [Path Format Configuration](https://github.com/beetbox/beets/blob/master/docs/reference/config.rst#path-format-configuration) documents templates selected by ordered metadata queries, with different defaults for albums, compilations and standalone tracks. A useful later ReelFinch extension is a small set of explicit applicability conditions on saved leaf-name styles, showing which rule was selected. It should not introduce executable scripts, filesystem path templates, implicit provider changes or fabricated album artists.
- **Explain disambiguation:** [Path Formats](https://github.com/beetbox/beets/blob/master/docs/reference/pathformat.rst#album-disambiguation) explains identifying otherwise identical albums using known year and other release facts. ReelFinch can expose the facts behind a collision and suggest editing a template or reviewed field. Beets also falls back to an arbitrary distinguishing number; that behaviour is not proposed for ReelFinch.

**Licence:** `MIT`, verified from the repository's [LICENSE](https://github.com/beetbox/beets/blob/master/LICENSE). The notice requires retaining its copyright and permission notice in copies or substantial portions. This research used feature descriptions only.

### MusicBrainz Picard

The verified repository is [metabrainz/picard](https://github.com/metabrainz/picard). Its [README](https://github.com/metabrainz/picard/blob/master/README.md) describes album-oriented matching, tagging and filename scripts.

- **Named custom styles:** The official [File Naming Script Editor](https://github.com/metabrainz/picard-docs/blob/master/config/options_filerenaming_editor.rst) documents named scripts, copy/add/delete operations, import/export and Before/After examples drawn from selected files. The useful ReelFinch adaptation is saved declarative styles built on its existing safe template grammar and preview, without Picard's directory scripting or tag mutation.
- **Read-only original metadata:** The official [main-screen guide](https://github.com/metabrainz/picard-docs/blob/master/getting_started/screen_main.rst) describes a metadata table with tag name, original file value and new value. ReelFinch could use a similar fact comparison for existing tags, filename hints and chosen catalog facts, with explicit adoption for filenames. It would have no tag-writing column or automatic write operation.

**Licence:** application `GPL-2.0-or-later`, verified from its [README](https://github.com/metabrainz/picard/blob/master/README.md), [COPYING.txt](https://github.com/metabrainz/picard/blob/master/COPYING.txt) and [application copyright header](https://github.com/metabrainz/picard/blob/master/picard/__init__.py). GitHub's generic API label `GPL-2.0` does not express the README/header's “or later” grant. The separate [Picard documentation repository licence](https://github.com/metabrainz/picard-docs/blob/master/LICENSE) is `CC0-1.0`; that is not the application code licence.

### MediaElch

The verified repository is [Komet/MediaElch](https://github.com/Komet/MediaElch). Its [README](https://github.com/Komet/MediaElch/blob/master/README.md) identifies it as a Kodi media manager for movies, TV, concerts and music, and links the official documentation.

- **Comparison export:** [Export to CSV](https://github.com/mediaelch/mediaelch-doc/blob/master/docs/source/export/export-csv.rst) documents selectable exported fields. Its documented export covers the full library. ReelFinch's adaptation would export only the explicitly selected preview/plan snapshot, including current/new names and blockers, to support review outside the app.
- **Batch TV workflow:** [TV Shows](https://github.com/mediaelch/mediaelch-doc/blob/master/docs/source/tvshow/index.rst) documents show/season/episode organisation and operations on selected shows. This motivates shared-field editing for selected ReelFinch episodes. The upstream documentation is marked work in progress and does not establish the exact batch metadata editor proposed here; that editor is a ReelFinch recommendation, not a claim of an identical MediaElch feature.

MediaElch's [renamer](https://github.com/mediaelch/mediaelch-doc/blob/master/docs/source/renaming.rst) has a Dry Run and placeholder examples. ReelFinch already has read-only filename preview, so this is confirmation of an existing useful workflow rather than a new feature request. MediaElch also creates directories and moves files; those actions are not proposed.

**Licence:** application `LGPL-3.0-only`, explicitly stated in upstream [debian/copyright](https://github.com/Komet/MediaElch/blob/master/debian/copyright), with the LGPL v3 text in [COPYING](https://github.com/Komet/MediaElch/blob/master/COPYING). Bundled third-party components have their own licences; the application licence is not a blanket licence for every bundled file.

## Boundaries

The upstream applications support broader operations than ReelFinch. Fingerprinting/AcoustID, tag writing, NFO/artwork/lyrics automation, folder creation or moves, duplicate deletion, transcoding, server integration and automatic matching authority remain excluded. Feature inspiration does not add an upstream runtime dependency or qualify its code for copying. Any future code reuse would need a separate file-specific licence and dependency review.

The present research was read-only public HTTPS inspection. It made no provider requests using user data, inspected no credentials, changed no authentication settings, and performed no GUI automation or media mutation.
