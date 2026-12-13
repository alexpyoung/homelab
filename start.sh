#!/usr/bin/env bash

main() {
    cd "$(dirname "$0")" || exit 1
    docker compose up -d
    local -r domain="gui/$(id -u)"
    for plist in ./launchctl/*.plist; do
        local service
        service=$(plutil -extract Label raw -o - "$plist")
        local job="$domain/$service"
        if launchctl print "$job" &>/dev/null; then
            launchctl kickstart -k "$job" && echo "Restarting $service"
        else
            launchctl bootstrap "$domain" "$plist" && echo "Starting $service"
        fi
    done
    # Bootstrapping doesn't start the media apps (no RunAtLoad); lucy starts them if Lucy is mounted.
    ./lucy.sh attach
}

main "$@"