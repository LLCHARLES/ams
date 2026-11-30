"""Run on a fresh booted portrait iPhone 17 with PlayerHarness installed: python3 motion-mirror-check.py UDID"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from PIL import Image


device = sys.argv[1]
launch = Path(__file__).resolve().parents[1] / "sim-launch.py"
device_tmp = subprocess.check_output(["xcrun", "simctl", "getenv", device, "TMPDIR"], text=True).strip()
with tempfile.TemporaryDirectory(dir=device_tmp) as tmp:
    clip, shot = (Path(tmp) / name for name in ("edge.mp4", "mirror.png"))
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "color=c=blue:s=360x480:r=30:d=3,drawbox=x=0:y=445:w=360:h=35:color=white:t=fill",
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", str(clip)], check=True)
    env = dict(os.environ, SIMCTL_CHILD_HARNESS_SCENARIO="motion-mirror",
               SIMCTL_CHILD_HARNESS_CANVAS_FILE=str(clip), SIMCTL_CHILD_HARNESS_MIRROR_SHOT=str(shot))
    row = None
    with subprocess.Popen([sys.executable, launch, "--live", device, "com.vojta.playerharness"],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env) as app:
        try:
            for line in app.stdout:
                print(line, end="", flush=True)
                if "[harness] mirror sample row " in line:
                    row = int(line.split()[-1])
                    subprocess.run(["xcrun", "simctl", "io", device, "screenshot", str(shot)], check=True)
            if app.wait() or row is None:
                sys.exit("mirror harness did not complete the capture")
        finally:
            if app.poll() is None:
                app.terminate()
    screen = Image.open(shot).convert("RGB")
    width = screen.width
    for edge, inside in [(0, width // 32), (width - 1, width - 1 - width // 32)]:
        expected = screen.getpixel((inside, row))
        actual = screen.getpixel((edge, row))
        # The white stripe's reflection is light, not the blue veil or an empty black frame.
        if min(expected) <= 127:
            sys.exit(f"missing bright mirrored stripe at ({inside}, {row}): {expected}")
        if max(abs(a - b) for a, b in zip(actual, expected)) > 3:  # allow display dithering
            sys.exit(f"mirror edge ({edge}, {row}) is {actual}, interior is {expected}")
    print("PASS: blurred mirror fills both screen edges")
