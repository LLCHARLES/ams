#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-cards.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Player/PlayerCards.x" > "$OUT/PlayerCards.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Redesigned/Player" \
    "$HERE/cards-check.m" "$OUT/PlayerCards.m" "$SRC/Core/SGViewTree.m" -framework UIKit \
    -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$OUT/check"
"$OUT/check"
