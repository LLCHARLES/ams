#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src="$here/../../tweak/Sources"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
for name in Lossless LosslessQuality; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Shared/Lossless/$name.x" > "$out/$name.inc"
done
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -g -fsanitize=address \
    -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I"$out" -I"$src" -I"$src/Shared/Lossless" -Wno-objc-property-implementation \
    "$here/coordinator.m" -framework UIKit -framework Foundation -o "$out/check"
"$out/check"
