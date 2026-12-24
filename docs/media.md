# Media and *Arr Stack Setup

<p align="center">
  <img src="./media.svg" alt="Media stack diagram"/>
</p>

## Folder Structure & General Workflow

```
/mnt/bulk/data/                 btrfs: downloads and libraries share one filesystem, so imports hardlink
├── torrents/                   what qBittorrent seeds, one folder per category
│   ├── tv, movies, stuff, books    manual downloads (Jellyfin, BookOrbit, and Stash read them in place)
│   ├── tv-sonarr                   Sonarr's downloads
│   ├── movies-radarr               Radarr's downloads
│   └── books-bookorbit             BookOrbit's downloads
├── media/                      libraries: app imports (hardlinks) + kept files that are not seeding
│   └── tv, movies, stuff, books
└── book-dock/                  BookOrbit's intake, hardlinked from its downloads

/mnt/usb-hdd/data/              btrfs (USB HDD): the same layout, for long-term keepers
├── torrents/                   keepers (tagged `keep`), seeded mostly to private trackers
│   └── movies, tv                  plus older manual downloads
└── media/                      keepers adopted by Sonarr and Radarr (hardlinks) + kept files that are not seeding
    └── tv, movies
```

- **Who does what:** Seerr takes requests and hands TV ones to Sonarr and movies to Radarr. They
  find releases through Prowlarr's indexers, send them to qBittorrent, and file finished downloads
  into `media/tv` and `media/movies`. Recyclarr keeps their quality profiles in line with TRaSH. Jellyfin serves both
  drives (each library reads its kind from `torrents/`, `media/` and the USB HDD). BookOrbit does
  the same for books, end to end: request -> search indexers for a release -> send to qBittorrent -> file into a library's folder (`media/books`) or the Book Dock (`book-dock/`) first -> read. And finally, Stash's library reads from both `torrents/stuff` and `media/stuff` (Stash doesn't file anything). qui deletes app downloads once no library uses them ([Cleanup](#cleanup)).
- **A hardlink is a second name for the same file:** the torrent seeds from `torrents/` while the
  library plays from `media/`, at no extra space. Space comes back only when both names are gone.
- **Categories belong to apps:** Sonarr, Radarr, and BookOrbit treat everything in their category as
  their own, so manual downloads never use `tv-sonarr`, `movies-radarr`, or `books-bookorbit`.

### The usual cycle

For TV; movies work the same way through Radarr, `torrents/movies-radarr`, and `media/movies`.

1. Request in Seerr. Sonarr grabs the release, qBittorrent downloads it into
   `torrents/tv-sonarr`, Sonarr hardlinks it into `media/tv`, and Jellyfin rescans.
2. Upgrades replace the library copy automatically; the old torrent seeds until qui cleans it up.
3. To free space, delete the show in Sonarr with Delete files ☑️ (or, for one season, its episode
   files under Manage Episodes). That removes the `media/` names, and qui deletes the torrents
   once they've seeded enough ([Cleanup](#cleanup)).

Manual downloads in `torrents/{tv,movies,stuff}` play from there. When no longer needed, delete the torrent along with its files.

### Long-term keepers

- These torrents are tagged `keep` in qBittorrent and they are meant to seed indefinitely (most of them are from private trackers). The qui cleanup rules exclude the tag rather than relying on paths.
- Files are seeded as they are: no renaming, no metadata writes, and moves only with qBittorrent's
  **Set location**, otherwise the torrent breaks.
- **Sonarr adopts them in place:** the USB HDD has its own root folder in Sonarr, and hardlinks only
  work within a drive, so a keeper's library copy has to live next to its torrent:
  1. Add the series with root folder `/mnt/usb-hdd/data/media/tv` and Monitor: None. Unmonitored,
     Sonarr never grabs an upgrade or a new episode for it: that download would land on bulk and be
     copied across drives.
  2. Manual Import from its folder in `torrents/tv`. The torrent stays where it is and keeps
     seeding.
  - No torrent to seed? Put the show's folder straight in `media/tv` and do step 1 only: Sonarr picks up the files already there. Check the episode numbers afterwards, as older releases can number them differently.
- **Movies work the same way in Radarr:** root folder `/mnt/usb-hdd/data/media/movies`, Monitor: None,
  then Manual Import from `torrents/movies`. For a movie with no torrent, put its folder in
  `media/movies` and use Library Import.
- **Promoting a show from bulk** (rare, so by hand): in qBittorrent, **Set location** to
  `/mnt/usb-hdd/data/torrents/tv`, tag it `keep`, and change its category to a manual one so Sonarr
  lets go of it. In Sonarr, switch the series' root folder to the USB HDD (No to moving files),
  delete its old folder in `media/tv`, then Manual Import as above.

## Creating the login on a fresh volume

The Prowlarr, Sonarr, and Radarr manifests force Forms auth, so the apps skip their first-run prompt to create the login and instead show a login page no credentials work on. We create the user once with the API key (Nushell, repo root):

```nu
let app = "prowlarr"   # or "sonarr", "radarr"
let api = "v1"         # "v3" for sonarr and radarr
let key = sops decrypt $"k8s/apps/($app)/app/secret.sops.yaml" | from yaml | get stringData | values | first
let url = $"https://($app).k8s.murtadha.dev/api/($api)/config/host"
let pass = input -s "Password: "
let config = http get -H {X-Api-Key: $key} $url | merge {username: "murtadha", password: $pass, passwordConfirmation: $pass}
http put -t application/json -H {X-Api-Key: $key} $"($url)/($config.id)" $config
```

We can then restore from a backup or set the app up from scratch.

## Books

1. <details>
   <summary>Add Prowlarr in BookOrbit (Settings -> Requests)</summary>

   - Base URL: `http://prowlarr.prowlarr.svc.cluster.local:9696`
   - Grab the Prowlarr API key from its UI or from the SOPS YAML secret.
   - Allow private addresses ☑️.
   - Enable newly discovered sources ☑️ so that newly added indexers join searches straight away (then disable unwanted ones manually within BookOrbit itself).
   - Retry without category filters ❌.
   - Use Prowlarr seed limits ❌: qui decides when torrents go ([Cleanup](#cleanup)).
   </details>
2. <details>
   <summary>Add qBittorrent as the download client</summary>

   - URL: `http://10.20.30.50:9080`. Use the web UI login credentials.
   - Category: `books-bookorbit` (declared in the `qbittorrent.nix` module). BookOrbit treats
     everything in its category as its own, so manual book downloads use `books`.
   - Use hardlinks ☑️.
   - Allow private addresses ☑️.
   - Path mapping `/mnt/bulk/data/torrents/books-bookorbit` -> the same path: both apps mount the
     data root at the same path, so nothing needs translating. The mapping is there because BookOrbit only imports from mapped directories. The hardlink test needs the folder, which qBittorrent creates on its first download.
   </details>
3. <details>
   <summary>Create two libraries</summary>

   - The first (e.g. **Books**) at `/mnt/bulk/data/media/books` and is writable; requests are filed here.
   - The second (e.g. **Seeding Books**) at `/mnt/bulk/data/torrents/books` and with **Read-only library** checked; metadata write replaces the file at its path, which would corrupt the torrent.
   </details>

## TV

1. <details>
   <summary>Add Sonarr to Prowlarr (Prowlarr Settings -> Apps -> Sonarr)</summary>

   - Sync Level: Full Sync so Prowlarr not only pushes its indexers into Sonarr but also overwrites
     whatever was added in there (keep Sonarr's indexers fully in sync *and* remain authoritative).
   - Prowlarr Server: `http://prowlarr.prowlarr.svc.cluster.local:9696`
   - Sonarr Server: `http://sonarr.sonarr.svc.cluster.local:8989`
   - API key: from Sonarr's UI or its SOPS YAML secret.
   </details>
1. <details>
   <summary>Add qBittorrent as the download client in Sonarr (Sonarr Settings -> Download Clients)</summary>

   - Host `10.20.30.50`, port `9080`, with the web UI login credentials.
   - Category: `tv-sonarr` (declared in the `qbittorrent.nix` module). Sonarr treats everything
     in its category as its own, so manual TV downloads stay in `tv`.
   - Remove Completed ❌: qui removes torrents instead ([Cleanup](#cleanup)).
   </details>
1. <details>
   <summary>Sonarr -> Settings -> Media Management (show advanced settings)</summary>

   - Rename Episodes ☑️ (which only touches the library copy in `media/tv`).
   - Standard Episode Format (TRaSH's recommendation): `{Series CleanTitleWithoutYear} {(Series Year)} - S{season:00}E{episode:00} - {Episode CleanTitle:90} {[Custom Formats]}{[Quality Full]}{[Mediainfo AudioCodec}{ Mediainfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}`.
     - Putting custom formats, HDR, audio, and release group in the name also lets Sonarr identify files again if it ever needs to rebuild the library.
   - Anime Episode Format (TRaSH's recommendation): `{Series CleanTitleWithoutYear} {(Series Year)} - S{season:00}E{episode:00} - {absolute:000} - {Episode CleanTitle:90} {[Custom Formats]}{[Quality Full]}{[Mediainfo AudioCodec}{ Mediainfo AudioChannels]}{MediaInfo AudioLanguages}{[MediaInfo VideoDynamicRangeType]}[{Mediainfo VideoCodec }{MediaInfo VideoBitDepth}bit]{-Release Group}`.
   - Series Folder Format (TRaSH's recommendation for Jellyfin): `{Series CleanTitleWithoutYear} {(Series Year)} [tvdbid-{TvdbId}]`.
     - Jellyfin reads the `[tvdbid-…]` tag and matches the show exactly instead of guessing from the
       title.
   - Delete Empty Folders ☑️.
   - Use Hardlinks instead of Copy ☑️.
   - Import Extra Files: `srt,ass`, so subtitles that come with a release land next to the episode.
   - Unmonitor Deleted Episodes ☑️ so that deleting an episode for example after watching it makes
     Sonarr treat it as unwanted rather than missing (and re-downloaded).
   - Root folders: `/mnt/bulk/data/media/tv`, where imports hardlink from `torrents/tv-sonarr`, and
     `/mnt/usb-hdd/data/media/tv` for the keepers ([Long-term keepers](#long-term-keepers)).
   </details>
1. <details>
   <summary>Add Jellyfin so it rescans a show right after a Sonarr import (Sonarr Settings -> Connect -> Emby / Jellyfin)</summary>

   - Host `10.20.30.50`, port `8096`.
   - API key: create one in Jellyfin (Dashboard -> API Keys).
   - Update Library ☑️.
   </details>
1. <details>
   <summary>Quality profiles come from Recyclarr</summary>

   - Sonarr picks a release (when it searches for an episode) in 3 layers:
     1. **Quality**: it reads the resolution and source from the release name. The *quality profile* says which qualities are allowed and how they rank. *Upgrades* let it replace a file with a better one later, up to the *cutoff*.
     2. **Custom formats (CFs)**: rules (typically pattern matched against the release name) that add or subtract points; e.g. "HDR: +500" or "known bad group: −10000". Each quality profile sets its own score for every CF. Among releases of the same quality, the highest score wins. A *minimum score* rejects anything below it.
     3. **Quality definitions (sizes)**: a minimum and maximum MB per minute of video for each quality to catch fakes and mislabelled files (e.g. a "2160p" episode that's 200 MB).
     - Sonarr's built-in profiles only cover layer 1, whereas layer 2 is where real decisions happen.
   - We use the recommended quality profiles, CFs, and sizes published and maintained by TRaSH Guides, which are kept up to date and synced to Sonarr by Recyclarr (overwriting Sonarr's UI edits too).
   - A *proper* or *repack* is a re-release that fixes a broken release. By default, Sonarr upgrades to one regardless of custom format scores, so we set Propers and Repacks to Do Not Prefer and we let TRaSH's Repack/Proper formats score it like any other format.
   - *CF groups* are TRaSH's bundles of related CFs, such as `"[HDR Formats] HDR"`. Groups marked as defaults are synced automatically with a profile; the optional ones we add ourselves.
   - We specifically sync TRaSH's `Remux 2160p (Combined)` and `[Anime] Remux-1080p` profiles with their custom formats daily; one is for all TV shows and one is for anime.
   - To sync right away (e.g. after the first deploy or a config change):
     `k -n recyclarr create job --from=cronjob/recyclarr recyclarr-manual`.
   </details>

## Movies

Radarr is set up like Sonarr, so these steps only cover what differs from [TV](#tv).

1. <details>
   <summary>Connect Prowlarr, qBittorrent, and Jellyfin as in the TV steps</summary>

   - Radarr Server (in Prowlarr): `http://radarr.radarr.svc.cluster.local:7878`
   - API key: from Radarr's UI or its SOPS YAML secret.
   - qBittorrent category: `movies-radarr` (declared in the `qbittorrent.nix` module).
   - Remove Completed ❌: qui removes torrents instead ([Cleanup](#cleanup)).
   </details>
1. <details>
   <summary>Radarr -> Settings -> Media Management (show advanced settings)</summary>

   - Rename Movies ☑️.
   - Standard Movie Format (TRaSH's recommendation): `{Movie CleanTitle} {(Release Year)} - {{Edition Tags}} {[MediaInfo 3D]}{[Custom Formats]}{[Quality Full]}{[Mediainfo AudioCodec}{ Mediainfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}`.
   - Movie Folder Format (TRaSH's recommendation for Jellyfin): `{Movie CleanTitle} ({Release Year}) [tmdbid-{TmdbId}]`.
   - Delete empty folders ☑️.
   - Use Hardlinks instead of Copy ☑️.
   - Import Extra Files: `srt,ass`.
   - Unmonitor Deleted Movies ☑️.
   - Root folders: `/mnt/bulk/data/media/movies` and, for the keepers, `/mnt/usb-hdd/data/media/movies`.
   </details>
1. <details>
   <summary>Quality profile comes from Recyclarr</summary>

   - TRaSH's `Remux 2160p (Combined)` for every movie, anime included. Pick it when adding one (a 4K remux is often ~50-90 GB).
   </details>
1. <details>
   <summary>Jellyfin libraries (Dashboard -> Libraries)</summary>

   - **Movies** reads `torrents/movies` and `media/movies` on bulk.
   - **Keepers (Movies)** reads `/mnt/usb-hdd/data/media/movies`. A keeper shows up once Radarr adopts it.
   </details>

## Cleanup

qui is the only thing that deletes app downloads: Prowlarr indexers carry no seed limits,
qBittorrent has no seeding limits, and Sonarr, Radarr, and BookOrbit never remove torrents. Its rule: a
download goes once nothing in a library links to it any more and it has seeded enough. Manual
categories are never touched.

1. <details>
   <summary>Give qui the files: Settings -> Instances -> edit the qBittorrent instance -> Local file access ☑️</summary>

   - qui mounts the data root read-only at the path qBittorrent uses, which hardlink detection needs.
   - The USB HDD isn't mounted, so qui can't inspect its torrents and no hardlink condition ever matches them.
   </details>
1. <details>
   <summary>Automations -> Workflows -> Import from an exported workflows backup or start fresh by adding one workflow per seeding requirement</summary>

   - Conditions (parent AND container group):
     - Tags -> 'not equals' -> `keep`.
     - Category is `tv-sonarr` OR `movies-radarr` OR `books-bookorbit` (OR sub-group).
     - Hardlink scope is not `Outside qBittorrent (library/import)`, i.e. no file is still in a library. One linked file keeps a whole season pack. If qui can't read a torrent's files, the condition is false and the torrent stays.
     - The seeding requirement:
       - For public trackers: Private is False and Seeding Time ≥ 7 days.
       - For private trackers: a workflow each, with Tracker set to its domain plus its minimum (e.g. Seeding Time ≥ 14 days OR Ratio ≥ 1). A private tracker without a workflow seeds forever.
   - Action: Delete, mode *Remove with files (preserve cross-seeds)*, so a cross-seed in another category keeps the files and only this torrent goes.
   - A download whose import failed has no library link either, so it goes too once it has seeded
     enough. That's the window to spot it in Sonarr's or Radarr's Activity -> Queue and import it by hand.
   - Before enabling, check the live preview and **Dry-run now**.
   </details>

## Requests

1. <details>
   <summary>Sign in with Jellyfin's admin account and add Jellyfin, Sonarr & Radarr (initial setup wizard)</summary>

   - Jellyfin at `http://10.20.30.50`, port `8096`, and external URL `https://jellyfin.home.murtadha.dev` (so links open Jellyfin from outside the cluster).
   - Sync libraries.
   - Sonarr:
     - Default Server ☑️
     - hostname: `sonarr.sonarr.svc.cluster.local`.
     - port: `8989`.
   - API key: from Sonarr's UI or its SOPS YAML secret.
   - External URL: `https://sonarr.k8s.murtadha.dev`.
     - Series Type: Standard.
       - Quality Profile: `Remux 2160p (Combined)`.
       - Root folder: `/mnt/bulk/data/media/tv`.
     - Anime Series Type: Anime.
       - Anime Quality Profile: `[Anime] Remux-1080p`.
       - And the same root folder.
       - Seerr uses these for shows it recognises as anime.
     - Season Folders ☑️
     - Enable Scan ☑️
     - Enable Automatic Search ☑️ (so a request starts downloading straight away).
   - Radarr:
     - Default Server ☑️
     - hostname: `radarr.radarr.svc.cluster.local`.
     - port: `7878`
     - external URL: `https://radarr.k8s.murtadha.dev`.
     - Quality Profile: `Remux 2160p (Combined)`.
     - Root folder: `/mnt/bulk/data/media/movies`.
     - Minimum Availability: Released (so it doesn't grab cinema recordings).
     - Enable Scan ☑️
     - Enable Automatic Search ☑️
   </details>
2. <details>
   <summary>Settings -> General</summary>

   - Application URL: `https://seerr.k8s.murtadha.dev`, used in notification links and emails.
   </details>
3. <details>
   <summary>Settings -> Users</summary>

   - Enable Local Sign-In ❌, so only Jellyfin accounts can sign in.
   - Enable New Jellyfin Sign-In ☑️ to allow existing Jellyfin users to sign in without first being explicitly imported.
   - Default Permissions: Request Series & Request Movies, without Auto-Approve.
   </details>
4. <details>
   <summary>Settings -> Notifications</summary>

   - Set up an agent (email, Telegram, Discord, web push…) so pending requests reach the admin and
     requesters hear when their show is available.
   </details>
