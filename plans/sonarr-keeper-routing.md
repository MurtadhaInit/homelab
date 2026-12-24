# Route new keepers to the USB HDD

Let Sonarr download long-term keepers straight to the USB HDD, so that choosing the USB root folder
for a show is all it takes to keep it.

## The problem

Existing keepers are adopted, but adding a new one is still manual. A hardlink can't cross drives, so
a keeper's torrent and its library copy both have to be on the USB HDD. In Sonarr, though, the root
folder only decides where the library copy goes; the download follows the qBittorrent category, and
the only one (`tv-sonarr`) saves to bulk. So today either:

- we move the torrent, delete the old library folder and re-import by hand, or
- Sonarr copies the episodes across drives: twice the space, and qui later deletes the torrent that
  was meant to seed forever, since nothing links to it.

This is also why adopted keepers have to stay unmonitored, so their new seasons aren't picked up.

## The approach

| Piece | Why |
|---|---|
| qBittorrent category `tv-keep`, saving to `/mnt/usb-hdd/data/torrents/tv-keep` | Puts the download on the same drive as the library. qui's cleanup only covers the app categories it lists, so these seed forever with no extra rule. |
| Second Sonarr download client, same qBittorrent, category `tv-keep`, tag `keep` | Sonarr prefers a client whose tag matches the series, and uses untagged ones for everything else. Normal shows don't change. |
| Sonarr auto-tagging rule: root folder is the USB one -> tag `keep` | One choice instead of two. Without it, forgetting the tag brings back the cross-drive copy. |
| Keeper variants of both Recyclarr profiles, with upgrades off | An upgrade would leave the replaced torrent seeding forever on a nearly full drive. This is what makes it safe to monitor a keeper. |

Afterwards:

- **New keeper:** add it with the USB root folder and a keeper profile, then pick the release with
  Interactive Search. With upgrades off, the first grab is the one we keep.
- **Promoting a show from bulk:** changing the torrent's category to `tv-keep` moves its files. The
  root folder switch and Manual Import stay manual. Downloading it again is simpler, but costs
  credit on private trackers.

## Steps

1. [ ] `Nix/modules/qbittorrent.nix`: add `tv-keep` with an explicit save path (the others leave it
       empty, which means bulk). Deploy.
2. [ ] `k8s/apps/sonarr/app/media.yaml`: add `lookupcache=positive` to the USB volume, now that
       qBittorrent creates files there for Sonarr to import.
3. [ ] `k8s/apps/recyclarr/app/app.yaml`: list each profile's `trash_id` a second time with
       `upgrade.allowed: false`. Entries sharing a `trash_id` all need an explicit `name`, so keep
       the current names on the originals, and point `assign_scores_to` at names.
4. [ ] Sonarr UI: the `keep` tag, the second download client (Remove Completed ❌), and the
       auto-tagging rule. Move the adopted keepers to the keeper profiles.
5. [ ] Test with one small show: it lands in `tv-keep`, `stat -c %h` on an episode prints `2`, and
       qui's dry run doesn't list it.
6. [ ] Update `docs/media.md` (Long-term keepers) and add a decisions entry, as the 2026-12-21 one
       rejected this routing.

## Trade-offs

- The client, tag and rule live in Sonarr's database, not in Git.
- Keepers are never cleaned up: removing one means deleting it in both Sonarr and qBittorrent.
- Worth doing only if new keepers come up regularly. For one or two a year, the manual way is enough.

Radarr can follow the same pattern later with a `movies-keep` category.
