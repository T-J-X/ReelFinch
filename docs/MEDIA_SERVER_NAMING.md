# Naming files for Plex and Jellyfin

ReelFinch prepares reviewed filenames and can optionally **organize a Plex or Jellyfin hierarchy beneath an explicitly chosen folder on the same local APFS volume**. It reuses matching existing folders and proposes missing folders for review before creating them. It does not move or rename existing folders, configure either server, rewrite music tags, split episodes, or change media contents. Ask the server to scan after applying the reviewed local changes.

The patterns below were checked against official documentation on 26 September 2026; episode-order, provider-identifier and anime references were rechecked on 27 September 2026. They describe server conventions; actual server matching still depends on folder layout, selected metadata provider, episode order and, for music, embedded tags.

See the [quick start](QUICK_START.md) for the current three-media preset matrix and manual metadata workflow. Provider choices remain separate from naming profiles; Custom retains its displayed base profile's conventions.

## Set up separate libraries

Create separate Movies, TV Shows, and Music libraries in your server. Point each library at its own existing content folder. Do not add the shared `Media` parent to all three libraries.

```text
Media/
  Movies/
    Arrival (2016)/
      Arrival (2016).mkv
  TV Shows/
    Severance (2022)/
      Season 01/
        Severance (2022) - S01E02 - Half Loop.mkv
  Music/
    Example Artist/
      Example Album/
        01 - Opening Song.flac
        02 - Second Song.flac
```

Use the Movies library type for `Movies`, Plex's TV Shows or Jellyfin's Shows type for `TV Shows`, and Music for `Music`. In ReelFinch, import the source files, confirm their metadata, choose Plex or Jellyfin naming, and optionally choose a destination. Review every proposed filename, full destination path, new folder and associated sidecar before applying changes. Existing folder names and embedded metadata remain unchanged.

Plex also supports movie files directly inside the Movies folder, although it recommends one folder per movie. Jellyfin recommends a separate folder for each movie. Both recommend a folder per series with season folders. Use the full word `Season`, preferably with two-digit numbers such as `Season 01`; specials belong in `Season 00`.

## Organize folders or choose an exact destination

Choose **Organize → Choose Destination…** in the workspace. **Organize Library Folders**, available with Plex/Jellyfin profiles, uses confirmed metadata to propose:

| Media | Hierarchy beneath a shared media root | Required folder facts |
| --- | --- | --- |
| Movie | `Movies/Title (Year)/filename.ext` | Confirmed title and release year |
| TV/anime episode | `TV Shows/Series (Year)/Season NN/filename.ext` | Confirmed series title, premiere year, season and episode mapping |
| Music | `Music/Album Artist/Album/filename.ext` | Confirmed album artist and album; track artist is not silently copied into album artist |

The chosen folder may already be a category root, matching movie/series folder, season folder, artist or album folder. ReelFinch recognizes that context without creating duplicate levels or traversing above the granted root. It can reuse a unique existing Movies/Films, Series/TV/TV Shows, or Music child. Multiple possible matches, a conflicting year, or a different season need an explicit choice. Existing TMDb/TVDB ID annotations are reused only when they agree with confirmed catalog provenance. See [organization details](ORGANIZATION.md).

**Existing Category Folders** routes each media type directly into an existing folder without proposing the title/season/album hierarchy. **Selected Folder** uses the exact chosen folder for all included files. **Keep Current Folders** retains in-place renaming. These options remain useful for layouts you already manage.

Saving routing and **Preview Names…** (⇧⌘P) are read-only. The final **Review Changes…** freezes source/new paths and lists missing folders to create, including destinations for eligible video companions. Apply creates only those reviewed folders, then renames or moves files with no-overwrite, journal, recovery and validated Undo protections. Undo restores eligible files; created directories are retained. Both locations must be on the same qualified local writable APFS volume. The chooser does not add NAS/SMB or cross-volume transfer support.

## Movies and television

| Content | Filename convention | Notes |
| --- | --- | --- |
| Movie | `Arrival (2016).mkv` | Keep the original file extension. Year distinguishes remakes. |
| Episode | `Severance (2022) - S01E02 - Half Loop.mkv` | Plex recommends including the series year. Episode title is optional to the servers. |
| Contiguous episodes in one file | `Example Series (2020) - S01E02-E04 - Episode Titles.mkv` | The range means episodes 2, 3, and 4. It must not represent only episodes 2 and 4. |
| Special | `Example Series (2020) - S00E01 - Special Title.mkv` | Match the special's numbering in the selected catalog. |
| Recognized subtitle sidecar | `Arrival (2016).en.forced.srt` | The sidecar uses the video's new stem and retains its own suffix and extension. |
| Split movie | `Example Movie (2020) - pt1.mkv` | Split parts are a different concept from separate editions or encodes. |

One file containing several episodes remains one physical video. Plex may list the episodes separately but play the whole file for each; Jellyfin describes a single entry with combined episode metadata. ReelFinch does not split the file. A non-contiguous set of episodes needs explicit handling rather than an invented continuous range.

Choose the server order that matches the reviewed episode mapping. Plex's current TV agent defaults to **The Movie Database (Aired)**. If your filenames were numbered using TheTVDB's official aired order, choose **TheTVDB (Aired)** in Plex's library **Advanced → Episode Ordering** setting, or the individual show's Advanced settings. Plex also documents DVD, Absolute and other show-specific alternate orders; those are distinct mappings. A TheTVDB number is not automatically interchangeable with a TMDb number, even when both are called aired.

ReelFinch's TMDb adapter resolves standard season/episode records; its TheTVDB adapter resolves the explicit `official` order. These adapters currently support aired order only. Importing a filename previously renamed by TheTVDB does not recover its provider or order. `S02E03` remains a hint until you confirm the correct catalog episode. Optional `{tvdb-…}`/`[tvdbid-…]` labels are excluded from title/year inference, but are not automatically trusted or used to switch providers. Keep confirmed prior metadata when it is correct; changing a naming profile does not require a new catalog search.

Jellyfin's official show guide requires names to match the chosen metadata provider and notes that specials numbering varies by provider. Verify the server's chosen catalog and episode mapping separately; ReelFinch does not change Jellyfin settings.

## Anime and MyAnimeList entry numbering

Choose **Jikan (MyAnimeList)** as the video metadata provider for anime. It needs no account or key. Jikan is an unofficial, read-only service exposing MyAnimeList metadata, not a TMDb or TheTVDB alias. In the match sheet, choose **Series / Episodes** or **Movie** explicitly; a filename year does not force a movie lookup. MyAnimeList often represents seasons, parts, films and specials as separate entries. Choose the exact entry, then enter its source episode numbers explicitly. A bare filename number such as `012` is never automatically interpreted as season 1 episode 12.

After resolving episodes, review the target series title, series premiere year, season and each target episode number. Confirm that the mapping agrees with your server's configured order. ReelFinch retains the original MyAnimeList entry and source episode numbers separately; it does not claim that this manual mapping was supplied by TMDb, TheTVDB or Plex. Known filler/recap flags are displayed as catalog facts. Missing flags and titles remain unknown.

Changing the catalog or selecting **Plex** naming cannot convert MyAnimeList numbering to TheTVDB aired, DVD or absolute order. The mapping review is required before an anime episode can produce a filename or hierarchy. For example, MyAnimeList entry episode 12 could be mapped to `S02E12` only after you verify that specific relationship; the app does not derive it from the entry's name or release date. Anime movies use their exact movie record and release year without episode mapping.

Jellyfin lists AniList, AniDB, AniSearch and Kitsu metadata plugins and the third-party Shokofin integration. Those are server-side options, not additional ReelFinch catalogs. ReelFinch does not install plugins, fingerprint media, connect to a server or silently fall back to those services.

## Provider IDs and editions differ between servers

These are optional server annotations. The table uses each server's documented examples:

| Detail | Plex | Jellyfin |
| --- | --- | --- |
| TMDb movie ID | `Movie (2020) {tmdb-123}.mkv` | `Movie (2020) [tmdbid-123].mkv` |
| IMDb movie ID | `Movie (2020) {imdb-tt1234567}.mkv` | `Movie (2020) [imdbid-tt1234567].mkv` |
| TV series IDs | Plex documents `{tmdb-…}`, `{tvdb-…}`, or `{imdb-…}` in the **series folder**. | Jellyfin documents provider IDs on series, season, and episode items; each ID must identify that specific item. |
| Movie edition/version | `Movie (2020) {edition-Director's Cut}.mkv` | `Movie (2020) - Directors Cut.mkv` |

Jellyfin also documents the shorter `tmdb`, `tvdb`, and `imdb` ID aliases and accepts square brackets, parentheses, or curly braces. Its accepted identifier forms therefore overlap with Plex's. This does not make their edition and version behavior equivalent.

Plex's edition feature requires Plex Pass for the server administrator and the current Plex Movie agent. Edition text has a documented maximum of 32 characters. Plex's edition distinction is not the same as Jellyfin's multiple-version grouping.

Jellyfin's movie-version filenames must begin with the **exact parent folder name**, including its year and any provider ID, followed by a version separator and label. A correctly formatted filename alone cannot fix a differently named parent folder. ReelFinch does not rename that parent. Keep a plain `Title (Year)` preset when you do not need server-specific editions or identifiers. In 0.1.3, ReelFinch checks the rendered Jellyfin version basename against its actual target parent in in-place, direct and organized modes. Case and UTF-8 composition must match; differing composition conservatively blocks. Custom templates deliberately omitting `{edition}` are ordinary filenames and do not request this version check. Root-folder relocation after review also requires a new review. These checks do not prove Jellyfin ingestion.

Only use an ID from the stated provider and for the correct media kind. An episode ID is not its series ID; an iTunes track ID or MusicBrainz recording ID is not a TMDb/TVDB ID. Manual metadata has no catalog ID. Default names can omit IDs entirely.

Jellyfin documents these characters as problematic: `< > : " / \ | ? *`. Server-compatible names replace unsafe title characters visibly and deterministically. Metadata supplies individual validated folder components, never arbitrary paths. Review the resulting names and paths before applying them.

## Music needs album folders and accurate tags

Plex recommends `Music/Artist/Album/TrackNumber - TrackTitle.ext`. For a single-disc album, `01 - Opening Song.flac` is a suitable filename. For a multi-disc album, Plex prepends the disc number directly to the padded track number: disc 1 track 1 becomes `101 - Opening Song.flac`, and disc 3 track 2 becomes `302 - Another Song.flac`.

Jellyfin expects one album per folder and primarily uses **embedded metadata**, not filenames, to identify music. It identifies multi-disc albums from the disc-number and total-discs tags; all discs can share the album folder, with optional disc subfolders. Plex also relies on embedded metadata and says multi-disc files need correct disc tags. A server-friendly filename does not repair missing or incorrect tags.

MusicBrainz and iTunes catalog results are sources of proposed track information to review. Check the recording, artist, album/release, track position, and disc rather than treating a similarly titled result as confirmation. Manual metadata remains useful offline. **Batch Edit Metadata…** (⇧⌘E) can set shared album, album artist, artist and disc facts after every selected file is reviewed, while retaining individual track numbers and titles by default. This metadata supplies filenames and optional folder components; it does not write ID3/Vorbis/MP4 tags or embed artwork. Moving a track into an album folder does not fix its tags.

MusicBrainz's API policy requires requests to identify the application and provide enough information to contact its maintainer. Any configured contact URL or email is sent to MusicBrainz in the request's User-Agent header; it is separate from an account or API credential. Use a contact you intend to share with that service. The iTunes metadata service does not require this MusicBrainz setting.

For compilations, Plex recommends an album folder under `Various Artists`. The album-artist tag should be `Various Artists`, while each track's artist tag identifies its performer. Those tags must already be correct or be edited separately in a tagging application.

Keep lyrics and other music companions in mind before renaming or moving. Jellyfin's external `.lrc`, `.elrc`, and `.txt` lyrics convention requires the same stem as the audio track. Only companions explicitly shown in ReelFinch's reviewed plan are renamed or moved; do not assume every nearby file is included. Album artwork and music lyrics do not follow audio automatically.

## Official references

- [Plex: movie naming, optional IDs, editions, and split parts](https://support.plex.tv/articles/naming-and-organizing-your-movie-media-files/)
- [Plex: television naming, multi-episode ranges, and episode ordering](https://support.plex.tv/articles/naming-and-organizing-your-tv-show-files/)
- [Plex: TV Series agent advanced settings](https://support.plex.tv/articles/advanced-setting-plex-tv-series-agent/)
- [Plex: music folders, disc prefixes, tags, and compilations](https://support.plex.tv/articles/200265296-adding-music-media-from-folders/)
- [Jellyfin: movie folders, provider IDs, versions, and supported sidecars](https://jellyfin.org/docs/general/server/media/movies/)
- [Jellyfin: television folders and multi-episode examples](https://jellyfin.org/docs/general/server/media/shows/)
- [Jellyfin: provider identifier forms and aliases](https://jellyfin.org/docs/general/server/metadata/identifiers)
- [Jellyfin: official anime metadata plugins and third-party integrations](https://jellyfin.org/docs/general/server/plugins/)
- [Jellyfin: album folders, embedded tags, discs, and lyrics](https://jellyfin.org/docs/general/server/media/music/)
- [MusicBrainz](https://musicbrainz.org/)
- [MusicBrainz: request pacing and User-Agent contact policy](https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting)
- [Apple: iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/index.html)
- [Jikan v4 API, exact anime/episode resources and rate limits](https://docs.api.jikan.moe/)
- [TMDb: episode groups are a separate API from standard season records](https://developer.themoviedb.org/reference/tv-series-episode-groups)
- [TheTVDB v4: episode season-type API](https://thetvdb.github.io/v4-api/)

Documentation research does not establish a tested Plex/Jellyfin server import. Actual server scans and live account/catalog calls remain separate from ReelFinch's local naming/move validation. See [implementation status](IMPLEMENTATION_STATUS.md) for current evidence and unrun GUI checks.
