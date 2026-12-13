#!/usr/bin/env bash
# Recover after a network outage: clear the indexer and download client backoffs, then search for anything still missing.
# Prowlarr goes first: while it backs off it answers Sonarr and Radarr with HTTP 429, and they disable the indexer for 24h.
# Safe to re-run: Test All only re-enables what passes, and the missing searches skip anything already grabbed.

readonly APP_SUPPORT="$HOME/Library/Application Support"

# name|url|api version|config.xml|missing search command
readonly APPS=(
    "Prowlarr|http://localhost:9696|v1|$APP_SUPPORT/Prowlarr/config.xml|"
    "Sonarr|http://localhost:8989|v3|$HOME/.config/Sonarr/config.xml|MissingEpisodeSearch"
    "Radarr|http://localhost:7878|v3|$APP_SUPPORT/Radarr/config.xml|MissingMoviesSearch"
)

# Prints one line per tested item: "ok <name>" or "FAIL <name>: <reason>".
test_all() {
    local -r base=$1 key=$2 kind=$3
    local names results
    names=$(curl -fsS -H "X-Api-Key: $key" "$base/$kind") || return 1
    # Test All answers 400 when anything fails, with the results in the body.
    results=$(curl -sS -X POST -H "X-Api-Key: $key" "$base/$kind/testall") || return 1
    jq -r --argjson names "$names" '
        ($names | map({key: (.id | tostring), value: .name}) | from_entries) as $byId
        | .[] | if .isValid then "    ok   \($byId[.id | tostring])"
          else "    FAIL \($byId[.id | tostring]): \(.validationFailures | map(.errorMessage) | join("; "))" end
    ' <<<"$results"
}

main() {
    cd "$(dirname "$0")" || exit 1
    local status=0 entry name url version config search key base
    for entry in "${APPS[@]}"; do
        IFS='|' read -r name url version config search <<<"$entry"
        base="$url/api/$version"
        key=$(sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' "$config")
        echo "$name"
        if ! curl -fsS -o /dev/null -H "X-Api-Key: $key" "$base/system/status"; then
            echo "    not reachable, skipped"
            status=1
            continue
        fi
        echo "  indexers"
        test_all "$base" "$key" indexer || status=1
        if [[ $search ]]; then
            echo "  download clients"
            test_all "$base" "$key" downloadclient || status=1
            if curl -fsS -o /dev/null -X POST -H "X-Api-Key: $key" -H 'Content-Type: application/json' \
                -d "{\"name\": \"$search\"}" "$base/command"; then
                echo "  queued $search"
            else
                status=1
            fi
        fi
    done
    return "$status"
}

main "$@"
