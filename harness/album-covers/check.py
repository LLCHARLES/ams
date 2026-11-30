"""Compile and exercise the production store and media encoder on Mac Catalyst."""
import json
from pathlib import Path
import platform
import plistlib
import shutil
import signal
import subprocess
import tempfile
import uuid

src = Path(__file__).resolve().parents[2] / "tweak/Sources"
art = src / "Shared/AnimatedArtwork"


def run(*args, **kw):
    return subprocess.run(args, check=True, timeout=60, **kw)


def main(out):
    sdk = run("xcrun", "--sdk", "macosx", "--show-sdk-path", capture_output=True, text=True).stdout.strip()
    cc = ["xcrun", "clang", "-target", platform.machine() + "-apple-ios17.0-macabi", "-isysroot", sdk,
          "-iframework", sdk + "/System/iOSSupport/System/Library/Frameworks", "-fobjc-arc",
          "-Wno-deprecated-declarations", "-I", src]
    subprocess.run([*cc, "-Drename=fixtureRename", "-Dlink=fixtureLink", "-DSGCoverEncode=fixtureEncode", "-c", art / "SGAlbumCovers.m", "-o", out/"store.o"], check=True)
    exe = out / "check"
    subprocess.run([*cc, Path(__file__).with_name("check.m"), out/"store.o", art/"SGCoverMedia.m", art/"SGMotionClip.m",
        art/"SGMotionTicket.m", src/"Shared/AdBlock/Protobuf.m", "-framework", "UIKit", "-framework", "Foundation",
        "-framework", "AVFoundation", "-framework", "ImageIO", "-framework", "CoreGraphics", "-framework", "CoreMedia",
        "-framework", "CoreVideo", "-framework", "UniformTypeIdentifiers", "-o", exe], check=True)
    ff = ["ffmpeg", "-nostdin", "-v", "error"]
    image, movie = out/"image.png", out/"movie.mp4"
    run(*ff, "-f", "lavfi", "-i", "color=red:s=48x96", "-frames:v", "1", image)
    run(*ff, "-f", "lavfi", "-i", "color=red:s=192x96:r=1:d=34,drawbox=x=96:y=0:w=96:h=96:color=blue:t=fill,drawbox=x=0:y=0:w=96:h=48:color=lime:t=fill",
        "-f", "lavfi", "-i", "sine=d=34", "-c:v", "libx264", "-c:a", "aac", movie)
    run(*ff, "-display_rotation", "90", "-display_hflip", "-i", movie, "-c", "copy", out/"rotated.mp4")
    run(*ff, "-f", "lavfi", "-i", "color=white:s=64x1024:r=1:d=1", "-pix_fmt", "yuv420p10le", "-c:v", "libx265",
        "-x265-params", "log-level=error", "-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc",
        "-tag:v", "hvc1", out/"hdr.mp4")
    home = out/"home"
    home.mkdir()
    for source, w, h, seconds in [(image, 48, 96, 3), (out/"rotated.mp4", 64, 128, 30), (out/"hdr.mp4", 8, 128, 1)]:
        result = out/(source.stem + "-result.mp4")
        run(exe, home, "encode", source, result)
        data = json.loads(run("ffprobe", "-v", "error", "-show_streams", "-of", "json", result, capture_output=True).stdout)
        stream, = data["streams"]
        assert (stream["codec_name"], stream["width"], stream["height"], float(stream["duration"])) == ("h264", w, h, seconds), stream
        assert stream["color_transfer"] == "bt709" and stream["color_primaries"] == "bt709" and not stream.get("side_data_list"), stream
        if source.stem == "rotated":
            def quadrants(path):
                buf = run(*ff, "-i", path, "-frames:v", "1", "-vf", "format=rgb24,scale=2:4:flags=neighbor", "-f", "rawvideo", "-pix_fmt", "rgb24",
                          "-", capture_output=True).stdout
                return tuple(max(range(3), key=buf[i:i+3].__getitem__) for i in range(0, len(buf), 3))
            reference = quadrants(source)
            assert quadrants(result) == reference and len(set(reference)) == 3
    run(exe, home, "lease", image)
    for mode in ("cancel", "replace", "clear"):
        run(exe, home, mode, image)
    seed = out/"seed"
    seed.mkdir()
    run(exe, seed, "photo", image)
    folder = seed/"Covers"
    key = "spotify:album:0000000000000000000001"

    def current(base):
        return plistlib.loads((base/"choices.plist").read_bytes()).get(key, {}).get("revision")

    original = current(folder)
    invalid = out/"invalid.png"
    invalid.write_bytes(b"not an image")
    run(exe, seed, "invalid", invalid)
    run(exe, seed, "recover", image, original+".mp4")
    for action in ("photo", "remove"):
        stages = ["manifest-pending", "manifest-published"]
        if action == "photo":
            stages[:0] = ["input-secured", "encoding", "master-ready"]
        for stage in stages:
            sandbox = out/(action+"-"+stage)
            shutil.copytree(seed, sandbox)
            base = sandbox/"Covers"
            # Recovery cannot follow or delete links, directories, or unrelated regular files.
            symlink = base/(str(uuid.uuid4()).upper()+".mp4")
            symlink.symlink_to(image)
            (base/"foreign").write_bytes(b"keep")
            directory = base/(str(uuid.uuid4()).upper()+".mp4")
            directory.mkdir()
            status = subprocess.run([exe, sandbox, action, movie if stage == "encoding" else image, stage], timeout=30).returncode
            assert status == -signal.SIGKILL, (action, stage, status)
            rev = current(base)
            if stage == "manifest-published":
                assert (rev is None) if action == "remove" else (rev and rev != original)
            else:
                assert rev == original
            files = [rev+".mp4"] if rev else []
            run(exe, sandbox, "recover", image, *files)
            assert {p.name for p in base.iterdir()} == {"choices.plist", "foreign", symlink.name, directory.name, *files}
            assert symlink.is_symlink() and directory.is_dir()
    (folder/"choices.plist").write_bytes(b"corrupt")
    run(exe, seed, "broken", image)
    for revision in [original, ["not a revision"]]:
        (folder/"choices.plist").write_bytes(plistlib.dumps({key:{"kind":"edition", "storefront":"gb", "id":"123", "revision":revision}}))
        run(exe, seed, "broken", image)
    assert (folder/(original+".mp4")).is_file()
    print("Album covers: media, leases, late callbacks, crash recovery and unreadable manifest passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        main(Path(tmp))
