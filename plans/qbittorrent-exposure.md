# qBittorrent's internet-facing port: risks and mitigations

For future consideration: nothing here is urgent, but each item shrinks what a
compromised qBittorrent could do.

## The exposure

TCP+UDP 45586 is forwarded twice: from the ONT to the UniFi gateway, then to
`nixos-ct` (`10.20.30.50`), where qBittorrent listens on it. This makes qBittorrent
"connectable": peers anywhere can open connections to it instead of waiting for it to
dial out, which matters for seeding on private trackers.

Only the BitTorrent listener is exposed. The web UI (9080) stays on the LAN and
Tailscale. Peers already learn the home IP from any torrent activity, so the forward
reveals nothing new.

## The risk

Any internet host can send crafted BitTorrent traffic to qBittorrent's torrent
engine (libtorrent). A remotely exploitable bug there would give an attacker code
execution as the qBittorrent process. What that process can reach decides the damage:

| Today | Effect if exploited |
|---|---|
| Runs as `murtadha` (uid 1000), the owner of `/mnt/media/documents` | Can read, encrypt, or delete the documents, and Syncthing would carry the damage to the laptop |
| `ProtectSystem = "full"` (from the NixOS module) leaves `/mnt` writable | Every bind-mounted disk is writable: documents, configs, all media |
| `nixos-ct` is a privileged LXC | A container escape is root on `prox`, and with it every guest |
| `nixos-ct` sits on the main LAN | A foothold can reach every other device and service at home |

Already in place: the NixOS module sandboxes the service well (`systemd-analyze
security`: 1.6, "OK"): no capabilities, a syscall filter, private devices,
`NoNewPrivileges`, a read-only `/usr`, `/boot` and `/etc`, and no access to `/home`.
qBittorrent is on the latest release (5.3.1) and is updated through nixpkgs.

## Mitigations, cheapest first

1. **Keep qBittorrent updated.** Deploy flake updates regularly. Most remote bugs are
   fixed upstream before they're exploited widely.
2. **Limit what the service can write to** (a few lines of Nix). Use
   `ProtectSystem = "strict"` with `ReadWritePaths` set to `/mnt/bulk/data`,
   `/mnt/usb-hdd` and the profile folder, and `InaccessiblePaths` set to
   `/mnt/media/documents` and `/mnt/media/syncthing`. This closes the biggest gap: a
   compromised qBittorrent could no longer touch documents. Check that nothing else
   breaks, such as the legacy save paths of torrents that haven't moved yet.
3. **A dedicated user**, e.g. `qbittorrent` with a shared `media` group for the data
   folders, instead of `murtadha`. It overlaps with 2 but holds up even outside
   systemd's sandbox. Needs a one-time ownership change on the data folders.
4. **Unprivileged `nixos-ct`** (`plans/nixos-ct-unprivileged.md`), so a container
   escape lands as an unprivileged host uid instead of root.
5. **Move qBittorrent into the cluster** (already planned alongside Sonarr). It gets
   the `restricted` Pod Security profile, a non-root uid, only the `data/` mount, and a
   Cilium policy limiting its traffic to peers, DNS, and the apps that talk to it. The
   port forward then targets a dedicated LoadBalancer IP. This is the end state
   that makes 2–4 moot for qBittorrent.
6. **Network segmentation:** a separate VLAN or UniFi zone for internet-facing
   workloads, with no route into the main LAN. That's heavier for `nixos-ct`, since
   it also hosts DNS and Caddy for the whole LAN, but it's natural once qBittorrent
   has its own LoadBalancer IP.

Not recommended here: a VPN. It hides the home IP, but private trackers often lock
sessions to residential IPs, and a VPN only gives you a forwarded port if the
provider supports it.

## Related

- The web UI password hash is committed in `Nix/modules/qbittorrent.nix` (marked as a
  TODO). Move it to agenix, especially if the repo is public.
