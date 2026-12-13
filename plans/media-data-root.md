# One media data root on `/mnt/bulk/data`

Move every download and library onto one filesystem so downloads hardlink into
libraries: no copies, no path mappings, and a BookOrbit that can write its library.

```
/mnt/bulk/data/
├── torrents/{tv,movies,books,stuff}       ← what qBittorrent tracks, one folder per category
└── media/{tv,movies,books,stuff}          ← kept files that aren't seeding; later Sonarr's imports
```

Each library reads both halves of its kind (e.g. Jellyfin TV: `torrents/tv` and
`media/tv`). `tv`, `movies` and `stuff` hold manual downloads; Sonarr will get its own
category (e.g. `tv-sonarr`) so it never imports those. Anime folds into `tv`.

Manual TV torrents stay in Manual mode, saved to `torrents/tv/<Show>/Season NN`: Jellyfin
needs a folder per show, and Automatic mode would drop single-file torrents loose into
`torrents/tv`. Movies, stuff and books are Automatic (BookOrbit makes each loose file its
own book). Torrents added by an app (Sonarr, BookOrbit) are Automatic too, in their own
category (`tv-sonarr`, `books-bookorbit`), and the app files them into `media/`.

## Checklist

**Done**

- [x] Retire SABnzbd; disable Sonarr; delete `/mnt/media/{downloads,media,sonarr}`
      and `/var/lib/sabnzbd`; drop their Caddy routes.
- [x] Backup: `~/Backups/prox-media-2026-12-12` on the laptop (documents,
      qbittorrent, jellyfin, syncthing). Verified, except two Jellyfin `.mblink`
      pointer files whose names differ only in case (harmless: the paths are also in
      the library's `options.xml`).
- [x] Storage round 1: `/mnt/media` 361G → 200G; the freed 160G added to bulk as
      `pve/bulk2`; bulk metadata `raid1`. Bulk is 1.07TiB with ~165G free.

**Next**

1. [x] Claude: document the storage change (README storage section, mounts notes in
       `ansible/playbooks/proxmox-fs-host-1.yaml`, `docs/decisions.md`).
   [ ] You: `docs/storage.drawio`.
2. [x] Claude: qBittorrent Nix change: default save path `/mnt/bulk/data/torrents`,
       Automatic Torrent Management by default with relocation on save path changes,
       port pinned to 45586 and opened on TCP and UDP.
   [x] You: commit and deploy.
   [x] You: forward TCP+UDP 45586 on the ONT (to the UniFi gateway) and in UniFi (to
       `10.20.30.50`). Port test: open. Risks and mitigations: `plans/qbittorrent-exposure.md`.
3. [x] Claude: declare the categories `tv`, `movies`, `books`, `stuff` in Nix (written to
       `categories.json` on every start; empty save paths, so each is `torrents/<name>`).
   [x] You: commit and deploy, then check the categories show in the web UI.
4. [x] You: stop Jellyfin; move the torrents on bulk and `/mnt/media` into categories.
       Movies, stuff: set the category, then Automatic Torrent Management. TV, books:
       set the category, then Set location to their show/season or book folder (stays
       Manual). Torrents on the USB HDD stay Manual and don't move.
5. [x] You: `mv` what qBittorrent doesn't track into `data/media` (the Black Clover
       move crosses filesystems, so it's a 78G copy):
       ```bash
       prox# install -d -o murtadha -g murtadha -m 775 /mnt/bulk/data/media/stuff "/mnt/bulk/data/media/tv/BoJack Horseman"
       prox# mv "/mnt/media/to-stream/tv/Black Clover" "/mnt/bulk/to-stream/tv/Cowboy Bebop" "/mnt/bulk/To Stream/Shows/Fullmetal Alchemist Brotherhood" /mnt/bulk/data/media/tv/
       prox# mv "/mnt/bulk/To Stream/Shows/BoJack.Horseman.S06.COMPLETE.1080p.NF.WEBRip.DDP5.1.x264-MIXED[rartv]" "/mnt/bulk/data/media/tv/BoJack Horseman/Season 06"
       prox# rm /mnt/bulk/to-stream/stuff/.DS_Store
       prox# mv /mnt/bulk/to-stream/stuff/* /mnt/bulk/data/media/stuff/
       prox# mv /mnt/bulk/books/* /mnt/bulk/data/media/books/
       prox# rmdir /mnt/media/to-stream/tv /mnt/media/to-stream /mnt/bulk/to-stream/tv "/mnt/bulk/To Stream/Shows" "/mnt/bulk/To Stream" /mnt/bulk/books /mnt/bulk/to-stream/stuff /mnt/bulk/to-stream
       ```
6. [x] Claude: repoint Stash (`k8s/apps/stash`) to `/mnt/bulk/data`, mounted at the same
       path. The PV's NFS path is immutable, so the PV and PVC are renamed
       (`stash-library` → `stash-data`) and Flux prunes the old pair.
   [x] You: commit and push (or reconcile `stash`). Then in Stash, Settings → Library:
       replace the old path with `/mnt/bulk/data/torrents/stuff` and
       `/mnt/bulk/data/media/stuff`, then Scan. Scan before any Clean: a scan matches
       moved files by fingerprint and keeps their scenes, a clean deletes the scenes of
       missing files.
7. [x] You: repoint Jellyfin's libraries and start it: TV → `data/torrents/tv` +
       `data/media/tv`, Movies → `data/torrents/movies` + `data/media/movies`, plus the
       USB HDD folders. Watched status usually survives for items matched to TMDB/TVDB.
       The Movies library today points at `/mnt/usb-hdd/To Stream/Movies`,
       `/mnt/bulk/To Stream/Movies`, `/mnt/bulk/to-stream/movies` and
       `/mnt/media/to-stream/movies`.
8. [ ] Storage round 2 (optional; `/mnt/media/to-stream` is now empty): section 4 below.
9. [x] Claude: the data tree in the playbook (legacy dirs dropped, no `chattr +C`, so
       downloads keep checksums and compression); `/mnt/bulk/data` exported read-write to
       the workers in place of `/mnt/bulk` read-only; category `books-bookorbit`;
       BookOrbit mounts the data root at its host path (PV renamed to `bookorbit-media`),
       Book Dock at `/mnt/bulk/data/book-dock`, egress to qBittorrent; docs.
   [ ] You, in order:
       1. Run `ansible/playbooks/proxmox-fs-host-1.yaml` (re-exports NFS).
       2. Deploy nixos-ct (the new category).
       3. Commit and push BookOrbit.
       4. In BookOrbit's existing library: add `/mnt/bulk/data/media/books`, turn off
          **Read-only library**, keep `/books` for now. Create a library **Seeding books**
          on `/mnt/bulk/data/torrents/books` with **Read-only library** on. Scan both.
          BookOrbit matches moved files by hash, so books keep their progress.
       5. Once no book shows as missing, remove `/books` from the library. Removing a
          folder deletes the books still filed under it, so not before.
       6. Add qBittorrent as the download client (`docs/media.md`) and run its hardlink test.
   [ ] Claude, after 5: set `LIBRARY_BROWSE_ROOT: /mnt/bulk/data`. It's unset until then,
       because BookOrbit refuses to save a library whose folders (`/books`) sit outside it.

**Watch**

- [ ] `/mnt/bulk` mounts after the next planned reboot of `prox`.
- [ ] `Metadata,RAID1` headroom in `btrfs filesystem usage /mnt/bulk` (see section 3).

**Later**

- qbit_manage to clean up torrents whose library copy is gone.
- qBittorrent and Sonarr into the cluster (LoadBalancer IP and a port forward for
  peers). Seerr has no backend until then.
- Real backups: restic or Kopia with an off-site copy, and Syncthing file
  versioning on `documents`.
- prox2's spare space: bigger Longhorn disks on both workers, or a backup target.

---

# Storage runbook: merge `/mnt/media`'s spare space into bulk

Shrink the `pve/media` LV on `prox`'s NVMe and hand the freed space to the bulk
btrfs filesystem as a second device, so bulk grows in place without moving data.

## Why

One writable data root (`/mnt/bulk/data/{torrents,media}`) on one filesystem, so
downloads and libraries can hardlink. Bulk is full (6G free) while `/mnt/media` is
40% used, and the `pve` VG has no free extents, so the space has to come from
shrinking `/mnt/media`.

`/mnt/media` stays its own filesystem for the irreplaceable and system data
(documents, Syncthing, the qBittorrent profile, Jellyfin, the Longhorn disk), so a
failure of the bulk pool can't touch it.

| | Before | After round 1 | After round 2 (optional) |
|---|---|---|---|
| `/mnt/media` | 361G | 200G | 140G |
| bulk | 932G | ~1.09T | ~1.15T |

Round 2 can only happen after `media/to-stream` (97G) has moved into
`bulk/data`.

**Cost:** with data stored `single`, bulk needs both the SATA SSD and the NVMe. Losing
either loses the files whose data sat on it. Metadata goes `raid1` so the
filesystem stays mountable to recover the rest. An NVMe failure already takes the
whole host down, and bulk's content is re-downloadable.

## Conventions

- `prox#` = root shell on `prox` (`ssh root@10.20.30.40`), bash.
- `laptop>` = Nushell on the laptop.
- Sizes: btrfs and LVM both read `g` as GiB.

## 0. Backup

Copy what can't be re-downloaded off the host. Snapshot first, so the copy is
consistent while services keep running.

```nu
laptop> ssh root@nixos-ct systemctl stop jellyfin qbittorrent
```

```bash
prox# btrfs subvolume snapshot -r /mnt/media /mnt/media/.backup-snap
```

```nu
laptop> ssh root@nixos-ct systemctl start jellyfin qbittorrent
laptop> let dest = $"($env.HOME)/Backups/prox-media-(date now | format date '%F')"
laptop> mkdir $dest
laptop> rsync -aH --info=progress2 --exclude /proxmox --exclude /to-stream --exclude /jellyfin/cache root@10.20.30.40:/mnt/media/.backup-snap/ $"($dest)/"
# Verify: a checksum dry run that lists nothing means the copy matches.
laptop> rsync -aHn --checksum --itemize-changes --exclude /proxmox --exclude /to-stream --exclude /jellyfin/cache root@10.20.30.40:/mnt/media/.backup-snap/ $"($dest)/"
```

```bash
prox# btrfs subvolume delete /mnt/media/.backup-snap
```

Delete the snapshot once verified: it pins the 97G of `to-stream` and grows as the
Longhorn disk changes.

## 1. Pre-flight

```bash
prox# btrfs device stats /mnt/media; btrfs device stats /mnt/bulk   # all zeros
prox# btrfs scrub start -B /mnt/media                                # no errors
prox# btrfs filesystem usage -h /mnt/media                           # Used well under 190GiB
prox# vgs pve                                                        # VFree 0
```

## 2. Shrink `/mnt/media` (round 1)

Order is what keeps this safe: **filesystem first, below the target; then the LV,
to the target; then grow the filesystem back to fill the LV.** The LV must never
be smaller than the filesystem.

```bash
prox# btrfs filesystem resize 190g /mnt/media    # online; relocates chunks past 190GiB
prox# btrfs filesystem show /mnt/media           # devid 1 size 190.00GiB
prox# lvreduce -t -L 200g pve/media              # dry run
prox# lvreduce -L 200g pve/media
prox# btrfs filesystem resize max /mnt/media     # back up to exactly the LV size
prox# btrfs filesystem show /mnt/media           # size 200.00GiB
```

`lvreduce` defaults to `--fs checksize`. If it refuses because it can't check
btrfs, confirm the `show` output says 190GiB, then rerun with `--fs ignore`.

Rollback before `lvreduce`: `btrfs filesystem resize max /mnt/media`.

## 3. Add the freed space to bulk

```bash
prox# lvcreate -l 100%FREE -n bulk2 pve
prox# btrfs device add /dev/pve/bulk2 /mnt/bulk
```

The SATA SSD has no unallocated space, but `raid1` metadata needs a chunk on both
devices. A plain metadata balance rewrites the DUP metadata chunk onto `bulk2`, the
only device with space, which frees about 2GiB on the SSD. Relocating data chunks
instead fails with ENOSPC on a full filesystem, and none are empty enough for
`-dusage` to pick.

```bash
prox# btrfs balance start -m /mnt/bulk
prox# btrfs balance start -mconvert=raid1 /mnt/bulk   # system chunks follow metadata
prox# btrfs filesystem show /mnt/bulk                 # two devices
prox# btrfs filesystem usage -h /mnt/bulk             # Data single, Metadata/System RAID1
```

Rollback, only while bulk's data still fits on the SSD:
`btrfs device remove /dev/pve/bulk2 /mnt/bulk`.

Until content on the SSD is deleted, it stays fully allocated, so new `raid1`
metadata chunks can't be allocated there. The two existing chunks leave several
times today's metadata as headroom; watch `Metadata,RAID1` in `btrfs filesystem usage`.

At boot, `LABEL=bulk` mounts once udev has seen both devices. The `pve` VG is active
early because root is on it. `nofail` means a missing member leaves bulk unmounted
instead of blocking boot.

## 4. Round 2 (optional, after `media/to-stream` is moved)

```bash
prox# btrfs filesystem resize 130g /mnt/media
prox# lvreduce -L 140g pve/media
prox# btrfs filesystem resize max /mnt/media
prox# lvextend -l +100%FREE pve/bulk2
prox# btrfs filesystem show /mnt/bulk                  # note bulk2's devid
prox# btrfs filesystem resize <devid>:max /mnt/bulk
```

140G covers the Longhorn disk at its full 60G, plus documents and configs, with about
50G of headroom.

## Afterwards

- Document `bulk2` and the new `/mnt/media` size in the README storage section,
  `docs/storage.drawio`, and the mounts NOTE in `ansible/playbooks/proxmox-fs-host-1.yaml`.
- Record the decision in `docs/decisions.md`.
