from pathlib import Path
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
cases = [
    ("tweak/Sources/Redesigned/Player/PlayerConnectVolume.x",
     "uint64_t generation = atomic_fetch_add_explicit(&sg_providerIngress, 1, memory_order_relaxed) + 1;\n    id aggregator = %orig;",
     "id aggregator = %orig;\n    uint64_t generation = atomic_fetch_add_explicit(&sg_providerIngress, 1, memory_order_relaxed) + 1;",
     "CONNECT_SOURCE", "harness/player/route-check.sh", 'SGRRemoteConnectEntity() == replacement && [glyph.symbol isEqual:@"ipad"]'),
    ("tweak/Sources/Shared/Player/SpeedPitch.x",
     "uint64_t generation = atomic_load(&output->formatIngress);",
     "if (output == music()) invalidateDSPLocked();\n    uint64_t generation = atomic_load(&output->formatIngress);",
     "SPEED_SOURCE", "harness/song-audio/restore-check.sh", "state.playbackSpeed == 1.5 && fabs(state.position-audible)"),
    ("tweak/Sources/Redesigned/Player/PlayerConnectVolume.x",
     "if (generation < sg_installedProvider) return;", "",
     "CONNECT_SOURCE", "harness/player/route-check.sh", 'SGRRemoteConnectEntity() == replacement && [glyph.symbol isEqual:@"ipad"]'),
    ("tweak/Sources/Shared/Player/SpeedPitch.x",
     "closeDSP();\n    if (action == Seek)", "if (action != SpeedEdit) closeDSP();\n    if (action == Seek)",
     "SPEED_SOURCE", "harness/song-audio/restore-check.sh", "decoded-start == 1024 && lane[0] == .25f"),
    ("tweak/Sources/Redesigned/Player/PlayerConnectVolume.x",
     "if (aggregator != sg_aggregator) return;", "sg_aggregator = aggregator;",
     "CONNECT_SOURCE", "harness/player/route-check.sh", 'SGRRemoteConnectEntity() == replacement && [glyph.symbol isEqual:@"ipad"]'),
    ("tweak/Sources/Shared/Player/SpeedPitchSongs.m",
     "_globalSpeed ?: _holdBase ?: @(SGPlayerSpeed())", "_globalSpeed ?: @(SGPlayerSpeed())",
     "SONGS_DIR", "harness/song-audio/restore-check.sh", 'dictionaryForKey:SGKeySpeedPitchBaseline][@"speed"] isEqual:@1.25'),
    ("tweak/Sources/Shared/Player/SpeedPitchSongs.m",
     "if (_pendingSpeed) _globalSpeed = nil;", "if (_globalSpeed) _pendingSpeed = nil;",
     "SONGS_DIR", "harness/song-audio/restore-check.sh", "SGPlayerSpeed() == rate && state.playbackSpeed == rate"),
    ("tweak/Sources/Redesigned/Player/PlayerFooter.x",
     "generation != sg_routeGeneration || !sg_routeOwner.window", "!sg_routeOwner.window",
     "FOOTER_SOURCE", "harness/player/route-check.sh", '[glyph.symbol isEqual:@"homepod.fill"]'),
]
for path, before, after, key, harness, failure in cases:
    with tempfile.TemporaryDirectory() as d:
        source = root / path
        text = source.read_text()
        if text.count(before) != 1:
            raise SystemExit(f"Mutation target is not unique in {path}")
        mutant = Path(d) / source.name
        mutant.write_text(text.replace(before, after))
        result = subprocess.run(["sh", root / harness], env={**os.environ, key: d if key == "SONGS_DIR" else str(mutant)},
                                capture_output=True, text=True)
        if result.returncode != 1 or "[harness] FAIL " not in result.stderr or failure not in result.stderr:
            raise SystemExit(f"Wrong outcome for {path}: {result.returncode}\n{result.stdout}{result.stderr}")
        print(f"KILLED {path}: {failure}")
