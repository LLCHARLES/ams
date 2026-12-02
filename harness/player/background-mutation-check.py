"""Restore each old background defect in a private source copy; require its specific simulator assertion."""
import argparse
import os
import plistlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid", help="booted simulator")
parser.add_argument("clip", type=Path, help="portrait fixture from settings-clip.m")
args = parser.parse_args()
mutations = [
    ("cold-still", "PlayerMotion.x", "    sg_videos = [NSHashTable weakObjectsHashTable];",
     "    if (SGRPlayerArtworkBackground() < SGRPlayerBackgroundFluid) return;\n    sg_videos = [NSHashTable weakObjectsHashTable];",
     "SGRHarnessMotionTickets().count > 0"),
    ("cold-still", "PlayerField.x", "    SGRPlayerConfigureField(sg_field, withoutClip);",
     "    if (SGRPlayerBackground() >= SGRPlayerBackgroundFluid) SGRPlayerConfigureField(sg_field, withoutClip);",
     "!field.fluid && field.flows == colors && !SGRPlayerMotionShowing()"),
    ("cold-still", "PlayerField.x", "    SGRPlayerBackdropLaidOut(sg_field);",
     "",
     "SGRPlayerBackdropShowing() && field.backdropCovered && fieldCovered()"),
    ("sheet-photo-sound", "PlayerMotion.x", "    if (!SGPlayerMenuOffersAnimatedArtwork()) return;",
     "    if (!SGPlayerMenuOffersAnimatedArtwork() || on == SGPlayerMenuAnimatedArtwork()) return;",
     "photo publication replaced Animated with Photo"),
]
with tempfile.TemporaryDirectory(prefix="background-mutations-") as work:
    sources = Path(work) / "tweak/Sources"
    shutil.copytree(here.parents[1] / "tweak/Sources", sources)
    (Path(work) / "NativeDownloads").symlink_to(here.parents[1] / "NativeDownloads", target_is_directory=True)
    out = Path(work) / "build"
    for scenario, filename, old, new, assertion in mutations:
        target = sources / "Redesigned/Player" / filename
        text = target.read_text()
        if text.count(old) != 1:
            sys.exit(f"Mutation site not unique: {filename}: {old}")
        broken = text.replace(old, new)
        if old.strip() == "SGRPlayerBackdropLaidOut(sg_field);":
            layout = "    reconcileField(NO);"
            if broken.count(layout) != 1:
                sys.exit("Player layout reconciliation not unique")
            broken = broken.replace(layout, old + "\n" + layout)
        target.write_text(broken)
        subprocess.run(["sh", here / "build.sh"], check=True,
                       env=dict(os.environ, SRC=str(sources), OUT=str(out), PLAYER_INCREMENTAL="1"))
        app = out / "PlayerHarness.app"
        info = app / "Info.plist"
        plist = plistlib.loads(info.read_bytes())
        bundle = plist["CFBundleIdentifier"] + ".background-mutant"
        plist["CFBundleIdentifier"] = bundle
        info.write_bytes(plistlib.dumps(plist))
        subprocess.run(["xcrun", "simctl", "install", args.udid, app], check=True)
        try:
            run = subprocess.run([sys.executable, here.parent / "sim-launch.py", args.udid, bundle],
                                 env=dict(os.environ, SIMCTL_CHILD_HARNESS_SCENARIO=scenario,
                                          SIMCTL_CHILD_HARNESS_CANVAS_FILE=str(args.clip.resolve())),
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        finally:
            subprocess.run(["xcrun", "simctl", "uninstall", args.udid, bundle], check=True)
        if run.returncode != 1 or not any("[harness] FAIL" in line and assertion in line for line in run.stdout.splitlines()):
            sys.exit(f"Expected assertion not reached: {assertion}\n{run.stdout}")
        print(f"Caught {filename}: {assertion}", flush=True)
        target.write_text(text)
