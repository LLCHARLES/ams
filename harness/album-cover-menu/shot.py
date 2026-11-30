"""Launch shots.m in one state and take the screenshot it asks for ("[harness] CAPTURE <name> <ack>").

    shot.py <udid> <bundle> <out dir> <state>

Exits 0 once the app says "[harness] PASS shot <state>", 1 on a FAIL line or no verdict in 120 s.
"""
import subprocess
import sys
from pathlib import Path

udid, bundle, out, state = sys.argv[1:]
launch = subprocess.Popen([sys.executable, Path(__file__).resolve().parents[1] / "sim-launch.py", "--live", "--timeout", "120",
                           "--terminate-running-process", udid, bundle, state],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
passed = False
recent = []
for line in launch.stdout:
    recent = (recent + [line.rstrip()])[-40:]
    if "[harness]" not in line:
        continue
    print(line.rstrip(), flush=True)
    words = line.rstrip().split("[harness] CAPTURE ", 1)
    if len(words) == 2:
        name, ack = words[1].split(" ", 1)
        subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", str(Path(out) / (name + ".png"))],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        Path(ack).touch()
    if "[harness] FAIL" in line:
        break
    if "[harness] PASS shot " + state in line:
        passed = True
        break
launch.terminate()
launch.wait()
if not passed:
    print("FAILED: %s; the app's last lines:\n%s" % (state, "\n".join(recent)), flush=True)
sys.exit(0 if passed else 1)
