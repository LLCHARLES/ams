#!/bin/sh
# SGLosslessEngine.m's capture under AddressSanitizer, as a Mac Catalyst tool (capture-race.m); no simulator.
# ENGINE=<file> runs the same checks against another engine. ONLY_GUARD=1 selects the historical
# capture-fill-only check for engines predating capture quiescence and epoch-aware fill.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d /tmp/lossless-capture-race.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
MAIN=$HERE/capture-race.m
ONLY=
if [ -n "${ENGINE:-}" ]; then
    sed "s#../../tweak/Sources/Shared/Lossless/SGLosslessEngine.m#$ENGINE#" "$MAIN" > "$OUT/capture-race.m"
    MAIN=$OUT/capture-race.m
fi
if [ "${ONLY_GUARD:-0}" = 1 ]; then ONLY=-DONLY_GUARD; fi
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O1 -fsanitize=address -fno-omit-frame-pointer \
    -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$HERE" -I"$SRC" -I"$SRC/Shared/Lossless" -I"$SRC/Shared/Player" -Wall -Wno-unused-function $ONLY \
    "$MAIN" "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGDataRoot.m" \
    -framework UIKit -framework Foundation -framework AudioToolbox -framework Accelerate -o "$OUT/capture-race"
for rate in 44100 96000; do
    python3 - "$rate" "$OUT/input.wav" <<'PY'
import struct, sys, wave
rate = int(sys.argv[1])
with wave.open(sys.argv[2], 'wb') as wav:
    wav.setparams((2, 2, rate, 0, 'NONE', ''))
    wav.writeframes(b''.join(struct.pack('<hh', (i*8191 % 20011)-10000, (i*631 % 10009)-5000)*16
                             for i in range(rate*32//16)))
PY
    ffmpeg -v error -i "$OUT/input.wav" "$OUT/$rate.flac"
done
ffmpeg -v error -f lavfi -i anullsrc=r=44100:cl=stereo -t 32 "$OUT/silent.flac"
"$OUT/capture-race" "$OUT"
