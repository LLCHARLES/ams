"""Run the rail-tail mutations on a booted iPhone simulator."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CASES = {
    "anchor-before-mounted-update": (
        [("if (mountedRail((UISlider *)self, rail)) placeRestingRail((UISlider *)self, rail);",
          "if (mountedRail((UISlider *)self, rail)) { anchorTail(rail, receiverModel((UISlider *)self, rail)); "
          "rail.modelUpdate = SGRRestingModel; placeRestingRail((UISlider *)self, rail); }")],
        "remounted tail cannot start a detached sample after replay"),
    "fraction-retirement": (
        [("rail.sampleRetired && sameTailSample(rail, model)) return;",
          "rail.sampleRetired && rail.sample.position / rail.sample.duration == model.position / model.duration) return;")],
        "resume at the paused position advances"),
    "native-during-apply": (
        [("if (rail.modelUpdate == SGRApplyingModel) return;", "")],
        "duplicate pending apply keeps the extrapolated cut before the queue turn"),
    "generation-after-reanchor": (
        [("if (rail.inputGeneration == generation) return NO;",
          "if (rail.inputGeneration != generation && !isfinite(rail.sampleTime)) { anchorTail(rail, receiverModel(slider, rail)); rail.inputGeneration = generation; }\n"
          "    if (rail.inputGeneration == generation) return NO;")],
        "foreground cannot reanchor the sample from before a hidden seek"),
    "native-eligibility": (
        [("fabsf((float)model.duration - (float)model.position)", "fabsf((float)model.duration - slider.value)")],
        "intermediate tail pixel before layout"),
    "changed-maximum-only": (
        [("scheduleRestingRail((UISlider *)self);",
          "if (value != ((UISlider *)self).maximumValue) scheduleRestingRail((UISlider *)self);")],
        "intermediate tail pixel before layout"),
    "queued-model": (
        [("if (rail.modelUpdate == SGRApplyingModel) rail.modelUpdate = SGRRestingModel;",
          "if (rail.modelUpdate == SGRApplyingModel) { rail.sample = model; rail.modelUpdate = SGRRestingModel; }")],
        "equal-length incoming model wins pending paint"),
    "largest-share": (
        [("BOOL rtl = reversedRail(slider);", "if (split.source == SGRModelSplit && track.size.width > 0) "
          "share = MAX(share, rail.fill.bounds.size.width/track.size.width);\n    BOOL rtl = reversedRail(slider);")],
        "intermediate tail pixel before layout"),
    "ignore-advancing": (
        [("BOOL advancing = !model.isBuffering &&", "BOOL advancing =")],
        "buffering stops extrapolation even with a rate"),
    "no-clamp": (
        [("MIN(position, model.duration) / model.duration", "position / model.duration")],
        "elapsed past maximum stays full"),
    "keep-link-on-reset": (
        [("SGRSliderModel920 model) {\n    [rail stopTail];", "SGRSliderModel920 model) {")],
        "old link survived a receiver model reset"),
    "suspend-on-inactive": (
        [("@[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification,",
          "@[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification,"),
         ("if ([note.name isEqual:UIApplicationDidEnterBackgroundNotification]) _appBackground = YES;",
          "if ([note.name isEqual:UIApplicationWillResignActiveNotification] || [note.name isEqual:UIApplicationDidEnterBackgroundNotification]) _appBackground = YES;")],
        "inactive visible rail keeps advancing"),
}

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
parser.add_argument("--only", choices=CASES, action="append")
args = parser.parse_args()
with tempfile.TemporaryDirectory(prefix="rail-mutations-") as temp:
    work = Path(temp)
    sources = work / "tweak/Sources"
    shutil.copytree(ROOT / "tweak/Sources", sources)
    (work / "NativeDownloads").symlink_to(ROOT / "NativeDownloads", target_is_directory=True)
    target = sources / "Redesigned/Player/PlayerControls.x"
    pristine = target.read_text()
    env = dict(os.environ, SRC=str(sources), OUT=str(work / "build"), PLAYER_INCREMENTAL="1",
               SIMCTL_CHILD_HARNESS_SCENARIO="rail-tail", SIMCTL_CHILD_HARNESS_NO_ARTWORK="1")
    for name in args.only or CASES:
        edits, symptom = CASES[name]
        text = pristine
        for old, new in edits:
            if text.count(old) != 1:
                sys.exit(f"{name}: mutation site is not unique: {old}")
            text = text.replace(old, new)
        target.write_text(text)
        subprocess.run(["sh", HERE / "build.sh"], env=env, check=True)
        subprocess.run(["xcrun", "simctl", "install", args.udid, work / "build/PlayerHarness.app"], check=True)
        run = subprocess.run([sys.executable, HERE.parent / "sim-launch.py", args.udid, "com.vojta.playerharness"],
                             env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if run.returncode != 1 or not any(symptom in line and ("-- WRONG" in line or "[harness] FAIL " in line)
                                           for line in run.stdout.splitlines()):
            sys.exit(f"{name}: expected {symptom!r}, got status {run.returncode}\n{run.stdout}")
        print(f"{name}: caught by {symptom}", flush=True)
