#!/usr/bin/env bash
# Keep qBittorrent bound to Proton VPN's tunnel interface, so torrent traffic (trackers included) stops when the VPN is down.
# Binding by address alone still let tracker announces out over Wi-Fi; binding by interface name doesn't, but the
# tunnel's utunN number changes across reboots and reconnects. launchctl/com.homelab.qbittorrent-vpn.plist runs this
# every 30 seconds. While the VPN is down it changes nothing: qBittorrent stays bound to a missing interface, offline.

readonly VPN_ADDRESS=10.2.0.2 # Proton VPN's WireGuard tunnel address
readonly API=http://127.0.0.1:8080/api/v2

vpn_interface() {
    local iface
    for iface in $(ifconfig -l); do
        [[ $iface == utun* ]] && ifconfig "$iface" | grep -q "inet $VPN_ADDRESS " && { echo "$iface"; return; }
    done
}

main() {
    local iface current
    iface=$(vpn_interface)
    [[ $iface ]] || exit 0
    # qBittorrent may not be running (it waits for Lucy); try again next time.
    current=$(curl -fsS --max-time 5 "$API/app/preferences" 2>/dev/null |
        plutil -extract current_network_interface raw -o - -) || exit 0
    [[ $current == "$iface" ]] && exit 0
    curl -fsS --max-time 5 "$API/app/setPreferences" --data-urlencode \
        "json={\"current_network_interface\":\"$iface\",\"current_interface_address\":\"$VPN_ADDRESS\"}" || exit 1
    echo "$(date '+%F %T') bound qBittorrent to $iface (was ${current:-any})"
}

main "$@"
