#!/bin/sh
# Builds and runs the album cover menu check as a Mac Catalyst program. SRC may point at a copy of tweak/Sources.
set -eu
SRC=${SRC:-$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)}
cd "$(dirname "$0")"
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Werror -I "$SRC" \
    check.m "$SRC/Redesigned/Album/AlbumCoverMenu.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework CoreGraphics -framework PhotosUI -framework UniformTypeIdentifiers -o "$OUT/album-cover-menu-check"
"$OUT/album-cover-menu-check"
