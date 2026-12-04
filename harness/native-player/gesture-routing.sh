#!/bin/sh
set -eu
cd "$(dirname "$0")"
src=$(cd ../../tweak/Sources && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${1:-$src/Shared/Gestures/Gestures.x}" > "$out/Gestures.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios26.0-macabi" -isysroot "$sdk" \
    -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" -fobjc-arc \
    -Wall -Werror -I"$src" -I"$src/Shared/Gestures" "$out/Gestures.m" gesture-routing.m \
    -framework Foundation -framework UIKit -o "$out/check"
"$out/check"
