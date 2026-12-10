# Media and Arr* Stack Setup

## Prowlarr

### Creating the login on a fresh volume

The manifest forces Forms auth, so Prowlarr skips its first-run prompt that creates the login and
shows a login page no credentials work on. Create the user once with the API key (Nushell, repo root):

```nu
let key = sops decrypt k8s/apps/prowlarr/app/secret.sops.yaml | from yaml | get stringData.PROWLARR__AUTH__APIKEY
let url = "https://prowlarr.k8s.murtadha.dev/api/v1/config/host"
let pass = input -s "Password: "
let config = http get -H {X-Api-Key: $key} $url | merge {username: "murtadha", password: $pass, passwordConfirmation: $pass}
http put -t application/json -H {X-Api-Key: $key} $"($url)/($config.id)" $config
```

Then restore from a backup or start manually adding indexers if starting fresh.

## Books

BookOrbit -> Prowlarr & qBittorrent

1. Add Prowlarr in BookOrbit (Settings -> Requests):
   - Base URL: `http://prowlarr.prowlarr.svc.cluster.local:9696`
   - Grab the Prowlarr API key from the UI or the SOPS YAML secret.
