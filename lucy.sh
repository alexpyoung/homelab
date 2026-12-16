#!/usr/bin/env bash
# The media apps need the Lucy drive, which can mount after login, so their launchd jobs don't start at load:
#   lucy attach  if Lucy is mounted, start whichever media app isn't running
#                (launchctl/com.homelab.lucy.plist runs this at login and whenever /Volumes changes)
#   lucy eject   quit Plex and qBittorrent cleanly (they keep files open on Lucy), then eject it
# launchd's KeepAlive only restarts a crash, so a clean quit leaves an app stopped while Lucy is out.

readonly VOLUME=/Volumes/Lucy
# Started by attach; the first two are also quit by eject.
readonly APPS=(plex qbittorrent radarr sonarr bazarr)
readonly EJECT_APPS=(plex qbittorrent)

binary() {
  case $1 in
    plex) echo "/Applications/Plex Media Server.app/Contents/MacOS/Plex Media Server" ;;
    qbittorrent) echo "/Applications/qBittorrent.app/Contents/MacOS/qBittorrent" ;;
    radarr) echo "/Applications/Radarr.app/Contents/MacOS/Radarr" ;;
    sonarr) echo "/Applications/Sonarr.app/Contents/MacOS/Sonarr" ;;
    # Run by the Homebrew venv's Python, which macOS shows as the framework's Python.app binary.
    bazarr) echo "[^ ]+/Python -u /opt/homebrew/opt/bazarr/libexec/bazarr/main\\.py" ;;
  esac
}

# By binary path (a regex) rather than launchd job: Plex can also be running outside launchd.
pid_of() {
  pgrep -f "^$(binary "$1")( |$)" | head -n 1
}

mounted() {
  mount | grep -q " on $VOLUME ("
}

quit() {
  case $1 in
    # Plex ignores SIGTERM.
    plex) osascript -e 'tell application id "com.plexapp.plexmediaserver" to quit' ;;
    # The Web API skips the "torrents are active" exit prompt; localhost needs no login.
    qbittorrent) curl -fsS -X POST http://127.0.0.1:8080/api/v2/app/shutdown ;;
  esac || return
  local i
  for ((i = 0; i < 120; i++)); do
    [[ -z $(pid_of "$1") ]] && echo "Quit $1" && return 0
    sleep 1
  done
  echo "$1 did not quit within 120s" >&2
  return 1
}

start() {
  launchctl kickstart "gui/$(id -u)/com.homelab.$1" && echo "Started $1"
}

eject() {
  if ! mounted; then
    echo "$VOLUME is not mounted" >&2
    return 1
  fi
  local app
  for app in "${EJECT_APPS[@]}"; do
    if [[ -n $(pid_of "$app") ]]; then
      quit "$app" || return 1
    fi
  done
  diskutil eject "$VOLUME" && return 0
  echo "Still open on $VOLUME (run 'lucy attach' to start the apps again):" >&2
  lsof -- "$VOLUME" >&2
  return 1
}

attach() {
  if ! mounted; then
    echo "$VOLUME is not mounted yet; the media apps start when it is" >&2
    return 1
  fi
  local app
  for app in "${APPS[@]}"; do
    if [[ -z $(pid_of "$app") ]]; then
      start "$app"
    fi
  done
}

main() {
  case $1 in
    eject) eject ;;
    attach) attach ;;
    *)
      echo "usage: lucy eject|attach" >&2
      return 2
      ;;
  esac
}

main "$@"
