#!/bin/sh
set -eu
cd "$(dirname "$0")"
src=$(cd ../../tweak/Sources && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Redesigned/Player/PlayerFree.x" > "$out/PlayerFree.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios26.0-macabi" -isysroot "$sdk" \
    -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" -fobjc-arc \
    -Wall -Werror -I"$src" free-mode-check.m "$out/PlayerFree.m" -framework Foundation -framework UIKit -o "$out/check"
"$out/check"
MODE=1 "$out/check"
INCOMPLETE=1 "$out/check"
NATIVE=1 MODE=1 "$out/check"
