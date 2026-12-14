# Media and *Arr Stack Setup

<p align="center">
  <img src="./media.svg" alt="Media stack diagram"/>
</p>

## Creating the login on a fresh volume

The Prowlarr and Sonarr manifests force Forms auth, so the apps skip their first-run prompt to create the login and instead show a login page no credentials work on. So we create the user once with the API key (Nushell, repo root):

```nu
let app = "prowlarr"   # or "sonarr"
let api = "v1"         # "v3" for sonarr
let key = sops decrypt $"k8s/apps/($app)/app/secret.sops.yaml" | from yaml | get stringData | values | first
let url = $"https://($app).k8s.murtadha.dev/api/($api)/config/host"
let pass = input -s "Password: "
let config = http get -H {X-Api-Key: $key} $url | merge {username: "murtadha", password: $pass, passwordConfirmation: $pass}
http put -t application/json -H {X-Api-Key: $key} $"($url)/($config.id)" $config
```

We can then restore from a backup or set the app up from scratch.

## Books

BookOrbit -> Prowlarr & qBittorrent

1. Add Prowlarr in BookOrbit (Settings -> Requests):
   - Base URL: `http://prowlarr.prowlarr.svc.cluster.local:9696`
   - Grab the Prowlarr API key from its UI or from the SOPS YAML secret.
   - Allow private addresses ☑️.
   - Enable newly discovered sources ☑️ so that newly added indexers join searches straight away (and then disable unwanted ones manually).
   - Retry without category filters ❌.
   - Use Prowlarr seed limits ☑️ so each indexer's seed ratio and seed time are sent from Prowlarr to qBittorrent with each grab.
2. Add qBittorrent as the download client:
   - URL: `http://10.20.30.50:9080`. Use the web UI login credentials.
   - Category: `books-bookorbit` (declared in the `qbittorrent.nix` module). BookOrbit treats
     everything in its category as its own, so manual book downloads use `books`.
   - Use hardlinks ☑️.
   - Allow private addresses ☑️.
   - Path mapping `/mnt/bulk/data/torrents/books-bookorbit` -> the same path: both apps mount the
     data root at the same path, so nothing needs translating. The mapping is there because BookOrbit only imports from mapped directories. The hardlink test needs the folder, which qBittorrent creates on its first download.
3. Create two libraries: the first (e.g. **Books**) at `/mnt/bulk/data/media/books` and is writable;
   requests are filed here. The second (e.g. **Seeding Books**) at `/mnt/bulk/data/torrents/books` and with **Read-only library** checked; metadata write replaces the file at its path, which would corrupt the torrent.

