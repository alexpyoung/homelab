# CLAUDE.md

Personal media homelab running natively on a single Apple Silicon Mac. FlareSolverr and Homepage run in Docker (`compose.yaml`); everything else is a macOS app/binary supervised by `launchd`, all fronted by an nginx reverse proxy. The repo is the declarative-ish source of truth: install scripts, launchd plists, compose file, nginx vhosts.

## Principles

- For every new feature, pick the most reliable, best-suited tool for the job (official install method, pinned versions, supported config over workarounds).
- When planning, favor the simplest implementation that works; remove moving parts rather than add them.
- Keep commits small and atomic: one logical change per commit.

## Stack

| Service      | Role                          | Runs as                                   | Port  |
|--------------|-------------------------------|-------------------------------------------|-------|
| nginx        | Reverse proxy (vhosts), TLS   | launchd → `/opt/homebrew/bin/nginx`       | 80, 443 |
| lego         | Let's Encrypt cert (daily)   | launchd → `/opt/homebrew/bin/lego`        | —     |
| Homepage     | Dashboard at `lab.alexyoung.io` | Docker (compose), bound to 127.0.0.1    | 3000  |
| Seerr        | Request UI                    | launchd → node@22 `/opt/seerr/dist/index.js` | 5055 |
| Plex         | Media server                  | launchd → Plex Media Server.app           | 32400 |
| Radarr       | Movies                        | launchd → `/Applications/Radarr.app`      | 7878  |
| Sonarr       | TV                            | launchd → `/Applications/Sonarr.app`      | 8989  |
| Prowlarr     | Indexer manager               | launchd → `/Applications/Prowlarr.app`    | 9696  |
| qBittorrent  | Download client (Web UI only) | launchd → `/Applications/qBittorrent.app` (agent app, no Dock icon) | 8080  |
| FlareSolverr | Cloudflare challenge solver   | Docker (compose)                          | 8191  |

Flow: Seerr → Radarr/Sonarr ↔ Prowlarr → qBittorrent → filesystem ← Plex. See the mermaid diagram in `README.md`. Access: every service is `<service>.lab.alexyoung.io`, plus `lab.alexyoung.io` for Homepage. Public DNS has `lab` and `*.lab` A records pointing at the homelab's Tailscale IP, so the names work on the host and anywhere on the tailnet, and nowhere else. Public internet access is deferred (see `PLAN.md`).

## Layout

- `init.sh` — machine setup, meant to be safe to re-run. One bash function per step (`logs`, `power`, `remotelogin`, `packages`, `tailnet`, `battery`, `plex`, `radarr`, `sonarr`, `prowlarr`, `qbittorrent`, `seerr`, `tls`, `nginx`, `lucy`, `launchagents`), called from `main`. `packages` runs `brew bundle` on `Brewfile` (nginx, lego, node@22, Docker Desktop, tailscaled, batt). Apps are downloaded to `/tmp` and moved to `/Applications`, skipping any that already exist: arm64 builds for the *arr apps (ad-hoc codesigned, quarantine stripped), the universal zip from plex.tv's download API for Plex (checksum verified), and the pinned dmg from the official SourceForge `qbittorrent-mac` folder (Homebrew's cask is disabled). `qbittorrent()` also sets `LSUIElement` and re-signs the app so it runs without a Dock icon. Seerr is built from source into `/opt/seerr`.
- Always on: `power()` sets `pmset -a disablesleep 1` (the MacBook stays awake with the lid shut and no external display, on battery too) and, on AC, no system/disk sleep, Wake on LAN and TCP keepalive. `remotelogin()` turns on macOS's own sshd (Remote Login) and installs `sshd/homelab.conf` as `/etc/ssh/sshd_config.d/200-homelab.conf`: keys only, no root. Reach it as `ssh <user>@<tailscale-ip>`; keys go in `~/.ssh/authorized_keys`. Undo the lid override with `sudo pmset -a disablesleep 0`. `battery()` caps charging at 80% with `batt` (root service via `sudo brew services start batt`, limit in `/opt/homebrew/etc/batt.json`; `batt status` to check; changing it needs `sudo batt limit`); Optimized Battery Charging is off so the two don't fight. Like `tailscale`, root `brew services` takes root ownership of its Cellar paths.
- Screen Sharing (System Settings → General → Sharing, "Only these users": `alex`; set by hand, not by `init.sh`): connect from another tailnet Mac with `vnc://alexs-homelab` and the macOS account password. It listens on :5900 on every interface, the LAN included.
- Tailscale: the open-source `tailscaled` (Homebrew formula `tailscale`) runs as a root LaunchDaemon via `sudo brew services start tailscale` (`tailnet()` in `init.sh`), so the tailnet is up at boot, before login. Not the GUI app: it came back disconnected (`WantRunning` false) after every restart. Never install both. The CLI needs `sudo` (`sudo tailscale status`). It can't use exit nodes but advertises itself as one (`sudo tailscale set --advertise-exit-node`; its traffic leaves through Proton VPN); it doesn't touch system DNS, which the lab names don't need (public DNS). Key expiry is disabled for this machine in the admin console. `brew services` as root takes root ownership of the formula's Cellar paths, so `brew upgrade tailscale` needs `sudo rm` on them first.
- Restarts: FileVault is on, so there is no auto-login and a plain restart waits at the unlock screen (no SSH, no Tailscale). Always restart with `sudo fdesetup authrestart`, which unlocks the disk and logs in once on the next boot, so the LaunchAgents start.
- `state.sh` — `backup DIR` / `restore FILE` for app state outside the repo: the *arr, Plex, qBittorrent and Seerr settings and databases (copied with `sqlite3 .backup`, so it is safe while running), Plex preferences, `.env` and `~/.config/homelab`. Run `backup` from the main checkout (`.env` is gitignored). Add any new service's state directory to `DIRS`. Media is not included: it lives on `/Volumes/Lucy`.
- `lucy.sh` (symlinked by `init.sh` to `/usr/local/bin/lucy`) — `lucy eject` quits Plex (AppleScript) and qBittorrent (Web API `app/shutdown`), then `diskutil eject`s `/Volumes/Lucy`, listing open files if it fails. `lucy attach` is run by `launchctl/com.homelab.lucy.plist` at login and on every `/Volumes` change: once Lucy is mounted it kickstarts whichever of Plex, qBittorrent, Radarr and Sonarr isn't running. It is the only thing that starts them: their plists have no `RunAtLoad`, so they never run without Lucy. Clean quits exit 0, so `KeepAlive` doesn't fight the eject.
- `start.sh` / `stop.sh` — start/stop everything. `start.sh` iterates `launchctl/*.plist`, reads each `Label` via `plutil`, and `kickstart -k`s if loaded or `bootstrap`s if not (idempotent). `stop.sh` `bootout`s every loaded `com.homelab.*` job. Both also run `docker compose up -d` / `stop` for the containers. All three scripts `cd` to their own directory first.
- `heal.sh` — recovery after a network outage, through each app's API (keys read from its `config.xml`). Runs Test All on indexers in Prowlarr first, then on indexers and download clients in Sonarr and Radarr, then queues `MissingEpisodeSearch` / `MissingMoviesSearch`. Order matters: while Prowlarr backs off an indexer it returns 429 to the *arrs, and they disable that indexer for 24h. It starts downloads for everything monitored and missing, so ask before running it.
- `launchctl/com.homelab.<service>.plist` — LaunchAgents in the `gui/$(id -u)` domain. `init.sh` symlinks them into `~/Library/LaunchAgents` so launchd loads them at every login; `start.sh` bootstraps from the repo path, which doesn't survive a reboot on its own. Logs (where configured) go to `/usr/local/var/log/homelab.<service>[.error].log`.
- `nginx/nginx.conf` — sets the shared `ssl_certificate` (lego's `/usr/local/var/lego/certificates/lab.alexyoung.io.{crt,key}`) and a `:80` server that 301s every lab name to https; includes `/usr/local/etc/nginx/conf.d/*.conf`. `init.sh` symlinks `nginx/` → `/usr/local/etc/nginx` and `nginx.conf` → `/opt/homebrew/etc/nginx/nginx.conf`, so edits in the repo are live after an nginx reload.
- `nginx/conf.d/<service>.conf` — one file per service: a `listen 443 ssl` server block for `<service>.lab.alexyoung.io` that `proxy_pass`es to `localhost:<port>` (the cert is inherited from `nginx.conf`). Proxy headers (Host, X-Forwarded-*, WebSocket Upgrade) are also set once in `nginx.conf`; don't add `proxy_set_header` in a vhost, or it stops inheriting all of them.
- `compose.yaml` — FlareSolverr and Homepage, with pinned image tags.
- `homepage/config/*.yaml` — Homepage config. Widget secrets are `{{HOMEPAGE_VAR_*}}` placeholders filled from a gitignored `.env` (template: `.env.example`). Widgets reach host services via `host.docker.internal`.
- `nginx/nginx.conf` also has a `default_server` that closes connections (444, TLS handshake rejected) for any name without a vhost.
- nginx runs in the foreground (`-g 'daemon off;'` in its plist) so launchd can supervise it. Don't remove that. Never run nginx with `sudo`: root-run nginx recreates `/opt/homebrew/var/run/nginx/*_temp` owned by `nobody`, and the user-run nginx then truncates large proxied responses (blank Plex Web page). Fix: `rmdir` those empty dirs and reload.
- TLS: `launchctl/com.homelab.lego.plist` runs `lego run` at load and daily; it proves control via Cloudflare DNS-01 (token in `~/.config/homelab/cloudflare.env`, outside the repo), renews only when due and reloads nginx. One wildcard cert covers every `*.lab` service.

## Conventions

- **Commits:** Conventional Commits, scope = service or component: `feat(sonarr): run bin via launchctl`, `fix(launchctl): makes scripts idempotent`, `doc(README): ...`. The author uses `git commit --fixup` + autosquash; don't push `fixup ...` commits — squash them first.
- **Adding a service** touches, in order: an `init.sh` function (+ call in `main`), `launchctl/com.homelab.<svc>.plist`, `nginx/conf.d/<svc>.conf` (copy an existing one, change `server_name` and port), and a tile in `homepage/config/services.yaml`. DNS and TLS are covered by the wildcard record and cert.
- **Shell:** bash, `main() { ... }; main "$@"`, `local` vars, 2-space indent in `init.sh`, 4-space in `start.sh`/`stop.sh`. Target is macOS: BSD userland (`mv`, `sed`, etc. — no GNU long flags), `launchctl`, `plutil`, Homebrew at `/opt/homebrew`.
- **launchd:** use the modern `bootstrap` / `bootout` / `kickstart` / `print` subcommands with `gui/$(id -u)/<label>`, not `load`/`start`/`stop`.

- **App settings outside the repo** (set in each app's UI or API; re-apply after a reinstall):
  - Plex: Server version updates = "Ask me" (`init.sh` sets it). Network → Custom server access URLs = `https://plex.lab.alexyoung.io:443`, so the apps can reach it over the tailnet (Plex advertises it via plex.tv). Remote Access is off (it mapped through a VPN exit address behind double NAT and never worked).
  - Radarr/Sonarr/Prowlarr: Bind Address `127.0.0.1` (reachable only via nginx and Homepage); Authentication Required = "Disabled for Local Addresses" (they count private LAN IPs as local, so this is only safe while bound to localhost). nginx omits `X-Forwarded-For` for them so tailnet clients count as local.
  - Radarr/Sonarr release ranking (automatic grabs rank quality → CF score → protocol → indexer priority → seeders, with seeders compared by order of magnitude; these settings let seeders decide): delay profile torrent delay 120 min, preferred protocol torrent, "Bypass if Highest Quality" off; Media Management → Propers and Repacks = "Do not Prefer"; HD-1080p profile groups WEBDL/WEBRip/Bluray-1080p as one "1080p" item (the cutoff), HDTV-1080p below it; every title on HD-1080p (no "Any"). No custom formats.
  - Prowlarr: every indexer at priority 25 and App Minimum Seeders ≥ 5 (1337x 10). Prowlarr full-syncs both to the apps, so set them in Prowlarr, not in Radarr/Sonarr.
  - qBittorrent: Web UI bound to `127.0.0.1` (reachable only via nginx), "Bypass authentication for clients on localhost" on. Advanced → Network interface = "Any interface", Optional IP address to bind to = `10.2.0.2` (Proton VPN's tunnel address), so torrent traffic only flows while the VPN is up. Don't bind by interface name: the `utunN` number changes across reboots and reconnects.
- Jobs that need media (qBittorrent, Plex, Radarr, Sonarr) have no `RunAtLoad` and use `KeepAlive` → `Crashed=true` (`SuccessfulExit` implies `RunAtLoad`); `lucy attach` starts them once Lucy is mounted. Don't wrap them in `/bin/sh -c`: launchd kills it with a Launch Constraint Violation at login. `start.sh` runs `lucy attach` after bootstrapping.
- Other launchd jobs use `KeepAlive` → `SuccessfulExit=false`: restart on crash, not after a clean exit (apps quit to self-update). Plist edits need `bootout` + `bootstrap` (kickstart keeps the old definition); a `bootstrap` right after `bootout` can fail with error 5 while the old job unloads: wait and retry. Quit Plex with `osascript -e 'tell application id "com.plexapp.plexmediaserver" to quit'` before a `bootout`; it ignores SIGTERM.

## Working here

- These scripts mutate the host (`sudo`, `/Applications`, `/opt`, launchd, Docker). Don't run `init.sh`, `start.sh`, `stop.sh`, or `sudo` commands without asking. Read-only checks are fine: `nginx -t`, `plutil -lint launchctl/*.plist`, `launchctl print gui/$(id -u)/com.homelab.<svc>`, `bash -n *.sh`, `shellcheck`.
- After editing nginx config: `nginx -t` then `nginx -s reload` (ask before reloading).
- Logs: `tail -f /usr/local/var/log/homelab.<svc>.error.log`; the *arr apps also log under `~/Library/Application Support/<App>/logs/`.
- Public hostnames and the Tailscale IP live in these configs; treat them as private and don't send them to outside services.
- Current in-progress work and known issues: see `PLAN.md`.
