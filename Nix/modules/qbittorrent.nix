{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.homelab.qbittorrent;

  # An empty save path puts a category in <DefaultSavePath>/<name>. An app gets a category of its
  # own (`<kind>-<app>`), since it treats everything in its category as its downloads. Its `-usb`
  # one saves to the USB HDD, as imports only hardlink when the library is on the same drive.
  # `cross-seed` is qui's, which sets each torrent's save path itself.
  categories =
    lib.genAttrs
      [
        "tv"
        "movies"
        "books"
        "stuff"
        "books-bookorbit"
        "tv-sonarr"
        "movies-radarr"
        "cross-seed"
      ]
      (_: {
        save_path = "";
      })
    // {
      "tv-sonarr-usb".save_path = "/mnt/usb-hdd/data/torrents/tv-sonarr";
      "movies-radarr-usb".save_path = "/mnt/usb-hdd/data/torrents/movies-radarr";
    };
in
{
  options.homelab.qbittorrent = {
    enable = lib.mkEnableOption "Enable qBittorrent-nox with homelab defaults";
  };

  config = lib.mkIf cfg.enable {
    # openFirewall only opens TCP; uTP and DHT use the torrenting port over UDP.
    networking.firewall.allowedUDPPorts = [ config.services.qbittorrent.torrentingPort ];

    # Written on every start, like qBittorrent.conf, so categories made in the web UI
    # don't survive a restart.
    systemd.services.qbittorrent.preStart = ''
      install -Dm600 ${pkgs.writeText "categories.json" (builtins.toJSON categories)} \
        "${config.services.qbittorrent.profileDir}/qBittorrent/config/categories.json"
    '';

    services.qbittorrent = {
      enable = true;
      openFirewall = true;
      user = "murtadha";
      group = "murtadha";
      webuiPort = 9080;
      # Pinned for the router's port forward: the config file is regenerated on every
      # start, so an unset port would be a new random one after each restart.
      torrentingPort = 45586;
      # Use this for torrent migrations and the like: https://github.com/jslay88/qbt_migrate
      profileDir = "/mnt/media/qbittorrent";
      serverConfig = {
        LegalNotice.Accepted = true;
        BitTorrent.Session = {
          QueueingSystemEnabled = false;

          # Headroom on a ~100 Mbit/s uplink to avoid saturating it and starving the ACKs of
          # every other device.
          GlobalUPSpeedLimit = 7000; # kB/s (56 Mbps)
          AlternativeGlobalDLSpeedLimit = 15000; # kB/s (120 Mbps)
          AlternativeGlobalUPSpeedLimit = 3750; # kB/s (30 Mbps)

          # Peer caps, mostly to limit the churn of short-lived flows through the
          # router's connection table rather than to limit throughput.
          MaxConnections = 300; # instead of 500 default
          MaxConnectionsPerTorrent = 50; # instead of 100 default
          MaxUploads = 8; # instead of 20 default
          MaxUploadsPerTorrent = 2; # instead of 4 default

          # Categories save to subfolders here, so downloads share a filesystem with the
          # libraries for hardlinks.
          DefaultSavePath = "/mnt/bulk/data/torrents";
          # Torrents follow their category's folder, and a save path change moves the
          # files instead of switching the affected torrents to manual.
          DisableAutoTMMByDefault = false; # Default Torrent Management Mode -> Automatic
          DisableAutoTMMTriggers = {
            CategorySavePathChanged = false; # When Category Save Path changed -> Relocate affected torrents
            DefaultSavePathChanged = false; # When Default Save Path changed -> Relocate affected torrents
          };
        };
        Preferences = {
          WebUI = {
            # AlternativeUIEnabled = true;
            # RootFolder = "${pkgs.vuetorrent}/share/vuetorrent";
            Username = "murtadha";
            # Generate a password: nix run git+https://codeberg.org/feathecutie/qbittorrent_password:main -- -p <password>
            # TODO: for testing. replace later with proper secrets
            Password_PBKDF2 = "@ByteArray(FS2FD/7c7tMa1L+lG+7vng==:Cdl48KcH17YqJudyzVNC8KAG4q4kf78JLMfvtItTngcg4nBueXikO8kUf3Sg0R26Ltul/+tkKW7RkhYcCnwmsw==)";
          };
          General.Locale = "en";
        };
      };
    };
  };
}
