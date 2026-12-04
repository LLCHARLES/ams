#!/bin/sh
# search-pull-check.m in both looks and both languages, on a simulator of its own: ./search-pull-check.sh <udid>
# (after build.sh). Each run exits 0 with "search pull PASS" or nonzero at its first failed check.
set -e
UDID=${1:?usage: search-pull-check.sh <udid>}
APP=${OUT:-$(dirname "$0")/build}/ModSettingsHarness.app
xcrun simctl install "$UDID" "$APP"
for look in redesign native; do
    for language in "en 1" "ko 2"; do
        set -- $language
        setup=$([ "$look" = redesign ] && echo redesign || true)
        echo "== $look $1"
        log=$(xcrun simctl launch --console-pty --terminate-running-process "$UDID" com.retrine.modsettingsharness \
            -AppleLanguages "($1)" -spotifyglass.language "$2" $setup search-pull 2>&1) || { printf '%s\n' "$log"; exit 1; }
        printf '%s\n' "$log" | grep '\[harness\]'
        echo "$log" | grep -q 'search pull PASS'
    done
done
