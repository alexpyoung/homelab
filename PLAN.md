# PLAN.md

Started 2026-11-15, after ~5 months idle (previous commit 2026-06-09). Last updated 2026-12-15.

## History

| Date       | Phase | What landed |
|------------|-------|-------------|
| 2026-03-12 | Bootstrap the *arr stack | `init.sh` installers, launchd plists for Radarr, Sonarr, Prowlarr, Seerr; `start.sh`/`stop.sh`; FlareSolverr via Docker |
| 2026-04-08 | Reverse proxy + DNS | nginx via launchd, per-service vhosts on `*.local`, `/etc/hosts` block, public `tv.alexyoung.io` → Seerr, `init.sh main`, README with arch diagram |
| 2026-04-08 | (pushed only) | `7962843 wip` on `origin/main`: second public hostname for Seerr. **Not on local `main`.** |
| 2026-05-23 | Launchd hardening | Idempotent start/stop; plists for Plex and qBittorrent |
| 2026-06-09 | Fixup | `b5e7296 fixup 032e530`: `start.sh` reworked to bootstrap-or-kickstart from plist Labels |

## Branch state

- Was: local `main` 4 ahead / 1 behind `origin/main`, with an unsquashed fixup.
- 2026-11-15: rebased onto `origin/main` (fixup squashed into `fix(launchctl): makes scripts idempotent`) and fast-forward pushed. `7962843 wip` keeps its message since it was already public.

## Work in progress found on 2026-11-15 (main checkout, uncommitted)

All of this is now committed except dnsmasq (see Next steps §2).

Theme: **move local DNS from `*.local` to `*.lab` and make it work for other LAN devices**, plus expose Plex publicly.

1. **`.local` → `.lab` rename** across `hosts` and every `nginx/conf.d/*.conf` (`.local` is reserved for mDNS/Bonjour on macOS and resolves poorly).
2. **IPv6:** `listen [::]:80;` added to every service's local `:80` block.
3. **dnsmasq** (`opt/homebrew/etc/dnsmasq.conf`, staged, new): listens on `127.0.0.1` and the server's LAN IP, answers `seerr.lab` only; the `.lab` wildcard and `plex.lab` lines are commented out; upstream 1.1.1.1 / 8.8.8.8. The repo `opt/` directory is root-owned — it was probably created with `sudo`.
4. **Plex wrapper:** new `plex.sh` (`exec`s Plex Media Server); `init.sh plex()` symlinks it to `/usr/local/bin/plex.sh`; the plist now runs the wrapper. Not wired into `init.sh main`.
5. **Public Plex:** `watch.alexyoung.io` server block in `plex.conf` (`proxy_buffering off`).
6. **Second public Seerr host** in `seerr.conf` (same as `origin/main`'s `wip`).
7. **`init.sh main`:** every step except `dns` is commented out. This looks like a temporary edit to re-run only `dns`, and it should not be committed.

## Next steps

### 1. Reconcile git
- [x] Rebase local commits onto `origin/main`, squash the fixup, push.

### 2. Land the WIP as focused commits
- [x] `.local` → `.lab` rename, IPv6 listen, Plex wrapper script, public Plex hostname.
- [x] dnsmasq **retired** (2026-11-15): brew service stopped and uninstalled. Superseded by public DNS → Tailscale IP (§3).

### 3. Access model (2026-11-15)
Goal: easy, resilient access to every service from the host and the tailnet. Tailnet only (decided 2026-12-15): no public access planned.
- [x] Names: `<service>.lab.alexyoung.io`, plus `lab.alexyoung.io` → Homepage. Subdomains, not paths: Plex and Seerr don't support a base path (Seerr's docs: "Base URLs cannot be configured").
- [x] Dropped `.lab`, the `hosts` file and `/etc/hosts` management, and the self-signed TLS redirect blocks.
- [x] Homepage v2.8.0 (Docker, compose) with widgets for Plex, Seerr, Radarr, Sonarr, Prowlarr and qBittorrent. FlareSolverr moved into the same `compose.yaml`, pinned to v3.5.2.
- [x] **DNS records (at Namecheap, moved to Cloudflare in §4):** `lab` A `100.68.47.46` and `*.lab` A `100.68.47.46`. Use A records, not a CNAME to `*.ts.net`; the CNAME broke when the machine was renamed from `alexs-macbook-pro` to `alexs-homelab`.
- [x] Fill `.env` from `.env.example`. qBittorrent has no Web UI login, so its two vars stay empty.
- [x] Host cleanup: `/etc/hosts` homelab block, the root-owned `opt/` dir and `nginx/certs/` removed from the main checkout.
- [x] First start (2026-11-15): nginx reloaded on the new vhosts, pre-compose `flaresolverr` container removed, `docker compose up -d` from the main checkout. Every `*.lab.alexyoung.io` name answers, and all Homepage widgets show live data.
- [x] Public hostnames removed (2026-11-16): `tv.alexyoung.io`, `watch.alexyoung.io` and `tv.vasvikejriwal.com` vhosts dropped; their DNS records were already gone.

### 4. TLS — evaluation (2026-11-15)
**Constraint:** the names resolve to a Tailscale CGNAT IP, so Let's Encrypt can't reach the server. The HTTP-01 and TLS-ALPN-01 challenges are out; **DNS-01 is the only option**, which needs API access to the DNS zone. DNS-01 also allows a wildcard cert (`*.lab.alexyoung.io` + `lab.alexyoung.io`): one cert for every service, with no per-service changes when services are added.

| Option | Verdict |
|---|---|
| **Move DNS to Cloudflare (free; Namecheap stays the registrar) + `lego` DNS-01** | **Recommended.** Cloudflare imports existing records, and an API token can be scoped to DNS edits on one zone. `lego` is a single Go binary (`brew install lego`) with first-class Cloudflare support. Renewal is `lego renew` in a daily launchd job that reloads nginx after renewing. The same zone also sets up Cloudflare Tunnel for public access later. |
| Namecheap API + lego/acme.sh | Fragile. Namecheap's API needs account eligibility (a balance/spend/domain-count threshold) and a **whitelisted static source IP**, which a home connection doesn't have. |
| `_acme-challenge` CNAME delegation to acme-dns / deSEC | Works and keeps Namecheap, but adds another service and account to keep alive. More moving parts than moving DNS. |
| certbot + `certbot-dns-cloudflare` | Works, but on macOS the plugin means pip-installing into Homebrew's certbot environment, which is brittle across upgrades. lego covers the same ground with one binary. |
| Caddy instead of nginx | Built-in automatic HTTPS, but DNS-01 needs a custom build with a Cloudflare module (not the stock brew formula), and it would replace a working nginx setup. Not worth it now. |
| Tailscale certs (`tailscale cert` / `serve`) | Only issues certs for `*.ts.net` names, not `lab.alexyoung.io`. |
| Manual DNS-01 | Not resilient: Let's Encrypt lifetimes are shrinking (90 → 45 days), so this would be a recurring chore. |

**Implemented (2026-11-16):**
- [x] DNS moved to Cloudflare (Namecheap stays registrar); all records DNS-only (grey cloud): GitHub Pages apex/www, Fastmail MX/SPF/DKIM, `lab` / `*.lab`.
- [x] API token with `Zone:DNS:Edit` + `Zone:Zone:Read` on `alexyoung.io`, in `~/.config/homelab/cloudflare.env` (mode 600).
- [x] `launchctl/com.homelab.lego.plist`: `lego run` (v5 issues and renews in one command, renewing only when due) at load and daily at 04:17, deploy hook `nginx -s reload`. Propagation is checked against `1.1.1.1` because the local resolver caches the challenge TXT record. Account and certs in `/usr/local/var/lego` — back it up.
- [x] nginx: shared `ssl_certificate` in `nginx.conf`, every lab vhost on `listen 443 ssl`, `:80` → 301 to https, `X-Forwarded-Proto` passed; Homepage `href`s on https.

### 5. Remaining gaps
- [x] 2026-11-17: `init.sh` installs Plex, qBittorrent (pinned dmg; the cask was disabled 2026-09-01 for failing Gatekeeper), Docker Desktop and Tailscale (via `Brewfile`). `state.sh` backs up and restores app state; the new-machine runbook is in `README.md`. The restore path has only been tested against scratch directories, not on a clean Mac.
- [x] launchd jobs were bootstrapped from the repo's `launchctl/` directory, so they didn't come back after a reboot. `init.sh` now symlinks the plists into `~/Library/LaunchAgents` (a symlinked plist bootstraps fine). Verified 2026-11-17: after a reboot all `com.homelab.*` jobs loaded without `./start.sh`.
- [x] After that reboot, `Lucy` (exFAT) was not mounted when the jobs started. qBittorrent failed to restore 126 torrents and had to be restarted once Lucy was up; Plex, Radarr and Sonarr also ran without media. Make the jobs wait for `/Volumes/Lucy`, or find why it mounts late.
  - 2026-11-27: `lucy.sh` + `com.homelab.lucy` restart Plex and qBittorrent when Lucy mounts after they started (and `lucy eject` / auto-start on re-plug). Verified 2026-12-12: `lucy eject` quit both cleanly (exit 0, no launchd restart) and re-plugging started them again ~10s after mount; loading the job also restarted both after Lucy was re-attached under them. Not yet verified across a reboot. Radarr and Sonarr aren't restarted; they recheck root folders on their own.
  - 2026-12-12 reboot (after the battery ran flat): Lucy mounted after login, but `lucy attach` restarted nothing: the device node's ctime reads as 1969/1976 on this fskit exFAT mount, so the "started before mount" check never fires. qBittorrent only got away with it because loading its torrents took ~2 min.
  - 2026-12-12: first fix wrapped the four plists in `/bin/sh -c 'until mount | grep …; exec app'`. The 2026-12-13 authrestart showed launchd killing it for Plex, Radarr and Sonarr (`OS_REASON_CODESIGNING | Launch Constraint Violation … failure proc: /bin/sh`); they came back only via later restarts.
  - 2026-12-13 fix: the four media plists have no `RunAtLoad` and use `KeepAlive` → `Crashed=true` (verified with a test job: `SuccessfulExit` implies `RunAtLoad`, `Crashed` doesn't, and restarts after SIGSEGV but not SIGTERM). `lucy attach` starts all four once Lucy is mounted; `start.sh` calls it after bootstrapping. Verified by the 2026-12-13 01:19 authrestart: `lucy` started all four at login, each on its first spawn (runs = 1, no launch failures), and qBittorrent restored all 384 torrents. Lucy was already mounted at login, so the late-mount path (WatchPaths on /Volumes) was covered only by the earlier eject and re-plug test. Trade-off: a crash that exits non-zero without a signal is no longer restarted.
- [x] 2026-11-17: after the reboot qBittorrent was offline (0 DHT nodes): it was bound to interface `utun7`, but Proton VPN came back as `utun5`. Now bound to Proton's address `10.2.0.2` with interface "any"; peers connect from `10.2.0.2` and the external address is a Proton exit.
  - That leaked: with the VPN off, tracker announces (e.g. `arenabg.com:1337`) went out from `192.168.1.161`. 2026-12-13: bound by interface name (`utun5`) plus `10.2.0.2`, VPN off, forced reannounce of every torrent: no socket left `10.2.0.2` and trackers stayed "not contacted". `qbittorrent-vpn.sh` (launchd, every 30s) keeps the interface name current. Still leaks nothing qBittorrent controls, but tracker hostnames are resolved by the system resolver, so DNS lookups can reach the ISP while the VPN is off.
- [x] 2026-12-12 always on: `init.sh` `power()` disables sleep (lid closed, no display) and `remotelogin()` enables key-only sshd. Verified: sshd on :22, password logins refused.
- [ ] FileVault stays on (decided 2026-12-12), so auto-login is impossible: an unplanned restart (panic, flat battery) waits at the unlock screen with no SSH or Tailscale until someone types the password at the Mac. Restart only with `sudo fdesetup authrestart`; install macOS updates by hand (auto-install is off).
- [ ] Reboot checklist, set by hand: keep the Mac on AC (sleep is disabled on battery too); Proton VPN auto-connect at launch. Docker Desktop is opened at login by `launchctl/com.homelab.docker.plist` (2026-12-13). Remote access is Screen Sharing; SSH keys aren't needed (decided 2026-12-13).
- [x] Tailscale comes back disconnected after a restart (2026-12-12 and 2026-12-13 authrestarts): the app starts at login but `WantRunning` is false, so the lab names and SSH over the tailnet are down until `tailscale up`. `restartState = maintainCurrentState` doesn't help. Decided 2026-12-13: switch to the open-source `tailscaled` as a system daemon (`brew "tailscale"`, `sudo brew services start tailscale`; runs at boot, before login). 2026-12-13: app removed (its network extension stays listed but doesn't run), `tailscaled` 1.106.5 running as `sh.brew.tailscale`, signed in as `alexs-homelab` with the old IP, so DNS is unchanged; exit node re-advertised; lab names and SSH reachable over the tailnet. Verified by the 2026-12-13 01:40 authrestart: `tailscaled` was Running 14 s after boot with nobody touching it (same IP, exit node still advertised, key expiry disabled), and the lab names, SSH, `lucy`-started media apps (runs = 1, 384 torrents) and Docker all came back.
- [x] 2026-12-13: log rotation (`newsyslog/homelab.conf`, 10 MB × 3) and a CI workflow (shellcheck, plutil, compose, `nginx -t`). Installed on the host 2026-12-13; `sudo newsyslog -nv` would rotate the Prowlarr, Seerr and Sonarr logs and nginx's access/error logs, and signals nginx via its pid file (853, the launchd-run master). launchd jobs keep writing to the rotated `.0` until they restart, so Seerr's and the *arrs' stdout (the only big ones, and duplicates of their own rotated logs) is no longer logged.
- [ ] Tighten `_dmarc.alexyoung.io` from `p=none` (added 2026-12-13 for Email Sending) to `p=reject` once nothing but Fastmail and Cloudflare sends as the domain.
- [ ] 1337x fails with Cloudflare error 1006 (Proton exit IP banned; FlareSolverr can't solve bans). Long-term option: exclude `Prowlarr.app` and `Docker.app` from Proton via its (experimental) macOS split tunneling, keeping qBittorrent pinned to `10.2.0.2`.
- [ ] qBittorrent opens its main window at launch (no Dock icon). `General\StartMinimized=true` set in `~/.config/qBittorrent/qBittorrent.ini` 2026-11-17: the window still shows. The app has only Qt's `cocoa` platform plugin built in, so `-platform offscreen` isn't an option either. The only fix is `qbittorrent-nox` (no macOS build or Homebrew formula: source build or Docker); set aside 2026-11-17.
- [x] 2026-12-13: qBittorrent's Local Peer Discovery and UPnP turned off. Both were LAN-only, but LPD announced torrents to the home network and UPnP asked the router for a port mapping that does nothing behind the VPN. Its only UDP socket is now on `10.2.0.2`.
- [x] `init.sh` re-run safety: an earlier version wiped `/opt/seerr/config` (restored from a local APFS snapshot on 2026-11-15). It now skips existing installs, and the stray nested bundles from old runs were deleted 2026-11-16 (apps re-signed ad hoc).
- [x] nginx has no `default_server`: unknown hosts fall through to the first vhost (FlareSolverr). Add a catch-all returning 444. Done 2026-11-16 (`return 444` + `ssl_reject_handshake`).
- [x] `homepage.conf` proxies to `localhost:3000`, which nginx tries as `[::1]` first; Homepage only binds `127.0.0.1`, so every request logs a refused connection before falling back. Use `127.0.0.1:3000`. Done 2026-11-16.
- [x] 2026-11-16: blank Plex Web page over https. nginx temp dirs were owned by `nobody` (from a root-run nginx in March), so large responses were truncated and failed the page's integrity checks. Removed the empty dirs; nginx recreated them as the user.

- [x] 2026-11-17 hardening: launchd `KeepAlive` on crash; Plex self-update off (it had relaunched outside launchd); nginx passes WebSockets and sets proxy headers once; Seerr pinned to `v3.5.2`; qBittorrent Web UI on localhost; *arr login skipped for tailnet clients.

### 6. Deferred options (2026-11-16)
Researched, not started. Pick up from here.

**Public Seerr** — not needed (decided 2026-12-15): Seerr stays tailnet-only. Kept for reference.
- **Recommended: Cloudflare Tunnel.** `cloudflared` as a launchd job dials out to Cloudflare; no open ports, home IP stays hidden, works behind CGNAT, free. Token stored outside the repo like the DNS token; public hostname → `http://localhost:5055` (skip nginx).
- Hostname must be one level deep (`seerr.alexyoung.io`, `requests.alexyoung.io`): the free Universal SSL cert covers `*.alexyoung.io`, not `seerr.lab.alexyoung.io` (that needs Advanced Certificate Manager, ~$10/mo). `seerr.lab` keeps working on the tailnet unchanged.
- Optional Cloudflare Access in front (email code / Google); Seerr already has its own Plex login.
- Rejected: Tailscale Funnel (only `*.ts.net` names), router port forward (exposes home IP), VPS proxy (another machine).
- Plex stays private; if ever needed, use Plex Remote Access (Cloudflare's terms forbid video streaming through a tunnel).

**`*.lab.alexyoung.io` on home Wi-Fi (off the tailnet)** — not needed (decided 2026-12-15): every device that uses the lab names is on the tailnet. Kept for reference. The allow list below was still needed on its own (nginx listens on `*:443`, so a LAN device sending a lab name to `192.168.1.161` reached the admin apps without a login): added 2026-12-15 to the radarr, sonarr, prowlarr, qbittorrent and flaresolverr vhosts, with `::1` and Tailscale's IPv6 range `fd7a:115c:a1e0::/48`.
- The names resolve to the Tailscale IP, so they fail off-tailnet. Devices need `192.168.1.161` instead (reserve it via DHCP); nginx and the wildcard cert work unchanged.
- **Recommended: router DNS override** for `lab.alexyoung.io` + `*.lab.alexyoung.io` → `192.168.1.161`, if the router supports wildcards.
- **Prerequisite:** today the tailnet is the only guard on the admin apps (Radarr, Sonarr, Prowlarr and qBittorrent skip login for requests from nginx). Before LAN devices can reach nginx, add an allow list to the admin vhosts (radarr, sonarr, prowlarr, qbittorrent, flaresolverr): `allow 127.0.0.1; allow 100.64.0.0/10; deny all;`. Seerr and Homepage stay open to the LAN. Plex apps on the LAN already find the server through plex.tv.
- Otherwise: a local DNS server (dnsmasq / AdGuard Home / Pi-hole; brings back what was retired and becomes a single point of failure for home DNS), or Tailscale for household members / node sharing for friends.
- Rejected: separate public names like `*.home.alexyoung.io` → private IP (two names per service; some routers block private IPs in public DNS answers).
- Devices with their own DNS (VPNs, iCloud Private Relay, browser DNS-over-HTTPS) ignore a router override. This Mac uses `10.2.0.1` (likely a VPN's DNS).

**LAN exposure of app ports**
- 2026-11-17: qBittorrent, Radarr, Sonarr and Prowlarr bind `127.0.0.1` (only via nginx and Homepage; verified unreachable on `192.168.1.161`). FlareSolverr publishes `8191` on `127.0.0.1` only, and Seerr listens on `127.0.0.1:5055` via `HOST` in its plist (both 2026-11-17). Still on all interfaces: Plex (expected for local clients).
- Fix: block incoming connections per app in the macOS firewall, or bind each app to localhost where it supports that. Plex on the LAN is expected (local clients discover it).

### 7. Separate downloads from the library (planned 2026-12-13; waiting on a second 4 TB drive)
**Problem.** qBittorrent's save path, the Sonarr/Radarr root folder and both Plex libraries are all `/Volumes/Lucy/Torrents`. So Plex lists each seeding download beside its imported copy, a torrent whose top folder matches a series folder lands inside it and Sonarr refuses to import it ("Import path is mapped to a series folder": White Lotus S03), and the *arrs warn about downloading into a root folder.

**Facts (2026-12-13 inventory).**
- Lucy is exFAT: no hardlinks, so every import is a full copy and anything still seeding is stored twice. 4 TB, 1.4 TB free; torrents total 1.7 TB (1.5 TB of it uncategorized, added by hand before the *arrs).
- Lucy is a LaCie Rugged USB-C (spinning disk) and is only ever plugged into this Mac. exFAT was never a deliberate choice (likely the factory format); it also has no journal and gave bogus device ctimes that broke `lucy attach`'s first late-mount check (§5).
- qBittorrent pauses every torrent at ratio 1 (`max_ratio_act` = pause); Sonarr and Radarr have "Remove Completed" on, so they then remove their category's torrents with data. Hand-added torrents (no category) just stay paused.
- Sonarr: 35 series. Radarr: 143 movies. Plex: 143 movies, 805 episodes.
- Plex items whose only file is a raw download (unknown to Sonarr/Radarr): 8 movies (Belle, Code 3, Coming to America, Flow, Forrest Gump, Spider-Man: Far from Home and No Way Home, Stephen Curry: Underrated) and 336 episodes across 32 shows (Andor, The Mandalorian, Shōgun, Severance, The Last of Us, Bad Batch…): ~607 GB in 187 torrents. One file (Andor S01E10) has no torrent.
- Listed twice in Plex (library copy + raw download): 15 movies, 119 episodes.
- Torrents saved straight into a series folder: The Bear S1–S3 (`The Bear/Season N`), White Lotus S03 (top folder `The White Lotus`).
- White Lotus S03 is watchable: Sonarr's disk scan adopted the 8 files in place on 2026-12-01 (subfolder `The.White.Lotus.S03.Complete.1080p.WEBRip.AAC5.1.x265-RxB/`), Plex lists 8 episodes, Seerr shows Available. The torrent (ratio 0.21) still seeds from inside the series folder, so removing it with its data deletes S03 from the library. 2026-12-13: its category was cleared (was `sonarr`), so Sonarr no longer tracks it and won't remove it with data at ratio 1; the 8 stale `importPending` queue entries went with it, and Sonarr still has all 8 S03 episode files. Never remove this torrent with its data.

**Goal.** Separate download and library folders, keep seeding, one copy of each file. That needs **hardlinks**, so Lucy must leave exFAT. Decided 2026-12-13: change nothing on Lucy until a second 4 TB drive arrives (there's no room to reformat in place: macOS can't resize exFAT and the internal disk has 227 GB free).

**Target.** Lucy reformatted as **Mac OS Extended (Journaled)**, GPT, still named `Lucy` so no path changes. Not APFS: copy-on-write plus random-order torrent writes fragment a spinning disk. qBittorrent stays on `/Volumes/Lucy/Torrents`; the library moves to `/Volumes/Lucy/Media/{TV,Movies}` (Sonarr/Radarr root folders, Plex libraries). Same volume, so Sonarr/Radarr imports become hardlinks ("Use Hardlinks instead of Copy" is on by default) and library moves are renames. Removing a finished torrent then deletes only its download name.

**Second drive: RAID or backup (to decide).**
| Option | Protects against | Doesn't | Notes |
|---|---|---|---|
| **AppleRAID mirror** (RAID 1, `diskutil appleRAID`) of the two USB drives | One drive dying, with no downtime | Deletions and corruption (mirrored instantly), e.g. an *arr removing a torrent with its data | 4 TB usable. Needs no third drive: `diskutil appleRAID enable mirror` converts a JHFS+ volume in place into an unpaired mirror, `add member` attaches the second disk and rebuilds. Both disks on USB: unplug one and the set runs degraded, then fully rebuilds. Little built-in monitoring: add a `diskutil appleRAID list` check to the alerts (§8). |
| **Nightly backup** to the second drive (rsync or Carbon Copy Cloner, launchd) | Drive death, deletions, corruption, a bad migration | Downtime while restoring (hours) | 4 TB holds the 2.4 TB in use. Also takes the `state.sh` backups. Media can be re-downloaded, so losing a day of changes is cheap. |
| 2-bay enclosure with hardware RAID 1 | Drive death; shows up as one disk | Deletions | Needs two bare drives and a third place for the data during setup. Tied to the enclosure's controller. |
| RAID 0 / concat (8 TB) | Nothing | Either disk failing loses everything | Rejected. |

Leaning backup over mirror: the realistic risks here are deletions and botched moves, which a mirror copies instantly.

**Steps (with the new drive).**
1. `./state.sh backup` (app databases, for rollback).
2. Format the new drive as Mac OS Extended (Journaled). Quit the media apps (`lucy eject`'s quit steps, without ejecting), `rsync -a` Lucy onto it (keeps mtimes, so qBittorrent's resume data still matches), and verify with `rsync -anc` before touching Lucy. ~4–5 h each way over USB.
3. Reformat Lucy (Mac OS Extended (Journaled), named `Lucy`). Then either copy everything back (backup option) or, for a mirror, mount the new drive as `Lucy`, `appleRAID enable mirror` it, and `add member` the erased old disk. `lucy attach`, check qBittorrent for errored torrents (Force recheck those), Plex sees its libraries (re-grant external volume access if macOS asks).
4. The Bear S1–S3 and White Lotus S03: their torrents save into series folders, so step 5 would move files out from under them. Remove the torrents keeping files (White Lotus is already out of Sonarr's hands) and Rescan Series, or re-add them later pointed at a hardlinked copy.
5. Add `Media/TV` and `Media/Movies` as root folders; Sonarr/Radarr mass editor → change root folder with move.
6. Add the 32 shows and 8 movies to Sonarr/Radarr and Manual Import their raw files as **Hardlink**: they keep seeding with no extra space.
7. Dedupe what's already stored twice (15 movies, 119 episodes): `jdupes -r Torrents Media` (Homebrew) to list, then `-L` to replace identical files with hardlinks.
8. Plex: turn off "Empty trash automatically", repoint TV Shows and Movies from `Torrents` to `Media/TV` and `Media/Movies`, scan, check a watched item kept its state, empty trash, turn the setting back on.
9. Seerr: Plex full scan and availability sync; spot-check items.
10. Seeding: with hardlinks it costs no space, so consider raising qBittorrent's ratio 1 limit or giving the *arr categories their own.
11. Document the layout and that Torrents and Media must share a volume in `.claude/CLAUDE.md`; mirror or backup job in `init.sh`/launchd as chosen.

**Not chosen.** Staying on exFAT with Copy imports plus seeding limits (two copies only while seeding): workable without a drive, but exFAT offers nothing here. Wiping Lucy and re-downloading: 2.4 TB over the VPN, and old releases may have no seeders.

### 8. Next, in order (reviewed 2026-12-15)
1. Scheduled `state.sh backup` (daily launchd job, keeping the last N). Writes to Lucy for now; the second drive (§7) is a better target once it exists. Pair with an off-site copy (§10).
2. §7, separate downloads from the library. Blocked on buying a second 4 TB drive; decide mirror vs backup first.
3. ~~Install log rotation on the host (§5).~~ Done 2026-12-13.
4. Quick checks: DMARC `p=reject` (§5). (The qBittorrent window was checked: it still shows, see §5.)
5. Per-job failure alerts: the heartbeat only catches the whole Mac going down, so a lego renewal that keeps failing goes unnoticed until the cert expires. Try Uptime Kuma before writing anything custom (§10).
6. Fewer hand-managed versions (§9): Seerr to Docker, then Dependabot for `compose.yaml`.
7. Deferred: 1337x split tunneling (§5).
8. Not needed (decided 2026-12-15): public Seerr, lab names on home Wi-Fi (§6). Access stays tailnet-only.

### 9. Updates: let package managers own versions (reviewed 2026-12-15)
Goal: manage fewer versions by hand. Prefer Homebrew (the Brewfile pins nothing, so `brew outdated` is the "falling behind" signal) and Docker images with a bot bumping tags. Replaces the earlier idea of Renovate. Checked with `brew info` and the GitHub API by the Bazarr session.

| Component | Today | Move? | Decision |
|---|---|---|---|
| Radarr, Sonarr, Prowlarr | arm64 downloads in `init.sh` | No: Homebrew casks disabled | Keep; they update themselves. |
| qBittorrent | pinned dmg | No: cask disabled | Keep; the one hand pin left, checked by hand. |
| Plex | plex.tv zip + checksum | Possible: `plex-media-server` cask (active, `auto_updates`) | Optional, small gain: updates need `brew upgrade --greedy plex-media-server`, and self-update stays off (it relaunches outside launchd). |
| **Seerr** | source build in `/opt/seerr`, node@22, plist | Yes: official image `ghcr.io/seerr-team/seerr` (no formula, no release binaries) | **Do it.** Publish `127.0.0.1:5055`, bind-mount `/opt/seerr/config`, point Seerr's Plex/Radarr/Sonarr hosts at `host.docker.internal`; drop node@22, the pnpm install, the build and the plist; update `state.sh`, `init.sh`, README. |
| FlareSolverr, Homepage (+ Seerr) | pinned tags in `compose.yaml` | Already Docker | Add Dependabot (`docker-compose` ecosystem): built into GitHub, no extra account. |
| Bazarr | — | Homebrew formula (bottled) | Done 2026-12-15: plist runs `main.py` directly with `--no-update`, not `brew services` (root, always on, ignores Lucy). |

Stays native, never Docker: anything that writes media on Lucy (Plex, the *arrs, qBittorrent, Bazarr), since a bind mount of `/Volumes/Lucy` blocks `lucy eject`; and Plex, which gets no VideoToolbox hardware transcoding in Docker Desktop's VM.

### 10. Ideas (2026-12-15, not decided)
Common in similar setups and missing here, best first.
1. **Off-site state backup.** `state.sh` archives sit next to the Mac (Lucy, later the second drive): theft, fire or a surge loses media and databases together. `restic` (Homebrew) to encrypted object storage (e.g. Backblaze B2); app state is small, so cost is negligible. Media is re-downloadable; watch history, *arr libraries and settings aren't. Fold into §8.1.
2. **Uptime Kuma** (Docker, `compose.yaml`): HTTP checks per service, alerts by email/push, and TLS expiry monitoring, which catches failing lego renewals. Covers most of §8.5 off the shelf; the heartbeat still covers the whole Mac going down.
3. **App notifications** (Radarr/Sonarr/Prowlarr/Seerr → Settings → Connect, e.g. ntfy or Pushover, same channel as 2): failed downloads/imports, health warnings (disabled indexer, missing root folder), new requests. Would have surfaced the 1337x ban and the White Lotus import sooner.
   Shape for 2 and 3 together: Uptime Kuma checks, **ntfy** delivers, Homepage shows. Homepage can't be the hub: it only pulls live numbers (Prowlarr failed grabs, Sonarr/Radarr wanted and queued, Seerr pending and issues, `siteMonitor` dots, an Uptime Kuma widget), and can't receive webhooks, keep event history or push. ntfy (Docker, `compose.yaml` on `127.0.0.1`, vhost `ntfy.lab.alexyoung.io` with the admin allow list; the phone is on the tailnet) has a phone app and a web inbox with history. Sonarr, Radarr and Prowlarr have a native ntfy connection, Uptime Kuma too, Seerr at least a webhook. iOS push needs `upstream-base-url: https://ntfy.sh`, which forwards only a hashed message ID to Apple, not the content. Simpler alternative: public ntfy.sh with an unguessable topic, at the cost of alert text passing through a third party. Keep the heartbeat on email: ntfy runs on this Mac and is down when the Mac is. Homepage gets an ntfy tile (the inbox) next to the Uptime Kuma widget.
4. **Drive health and free space**: Lucy is one spinning disk, 1.4 TB free, unmonitored. SMART often doesn't pass through USB on macOS; a free-space check is a one-liner. Matters more with §7's second drive.
5. **Unpackerr** (Docker): extracts `.rar` releases the *arrs can't import. Only if stuck rar imports show up.
6. **Tautulli** (Plex stats) and **Recyclarr** (TRaSH quality profiles synced into the *arrs). Recyclarr would replace the deliberate "seeders decide, no custom formats" ranking (`CLAUDE.md`), so only if quality starts to matter more than availability.

## Open questions
- None. The Plex wrapper script (`plex.sh`) was removed 2026-11-17; the plist runs the app binary directly. If Plex loses access to `/Volumes/Lucy` after a reload, suspect TCC (external volume access) and restore the wrapper or grant Full Disk Access.
