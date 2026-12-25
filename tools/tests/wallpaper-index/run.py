#!/usr/bin/env python3
"""caelestia4: the index of the wallpapers' shapes and colours (scripts/caelestia4/wallpaper-index.py), on small pictures
made here. Offline, in temporary folders; ffprobe and ffmpeg are stand-ins. Needs Pillow; without it only a note
(CI=true: a failure).

  python3 -I tools/tests/wallpaper-index/run.py
"""
import contextlib
import fcntl
import importlib.util
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
# Never against the real system, also when it is started by hand (tools/ci/sandbox.sh)
if not os.environ.get("C4_SANDBOX"):
    _sandbox = str(HERE.parent.parent / "ci/sandbox.sh")
    os.execv(_sandbox, [_sandbox, sys.executable, "-I", str(Path(__file__).resolve()), *sys.argv[1:]])

SCRIPT = HERE.parent.parent.parent / "dots/.config/quickshell/ii/scripts/caelestia4/wallpaper-index.py"
try:
    from PIL import Image
except ImportError:
    if os.environ.get("CI") == "true":
        print("FAIL: Pillow is not installed (package python-pillow)")
        sys.exit(1)
    print("skip: Pillow is not installed")
    print("wallpaper-index tests: OK")
    sys.exit(0)

spec = importlib.util.spec_from_file_location("wallpaper_index", SCRIPT)
index = importlib.util.module_from_spec(spec)
spec.loader.exec_module(index)
fails = 0


def check(name, got, want):
    global fails
    if got == want:
        print("ok:", name)
    else:
        print(f"FAIL: {name}: got {got!r}, wanted {want!r}")
        fails += 1


def picture(path, size, *parts, **options):
    """parts: (colour, share of the width), left to right."""
    im = Image.new("RGB", size, parts[-1][0])
    x = 0
    for colour, share in parts:
        im.paste(colour, (round(x * size[0]), 0, round((x + share) * size[0]), size[1]))
        x += share
    im.save(path, **options)


def run(paths):
    """main() in this process: its exit code, and every picture it opened."""
    opened, real = [], Image.open
    Image.open = lambda p, *a, **k: (opened.append(p), real(p, *a, **k))[1]
    limit, stdin, nice = Image.MAX_IMAGE_PIXELS, sys.stdin, os.nice
    os.nice = lambda n: 0 # it would stay for the rest of the test
    sys.stdin = io.StringIO(json.dumps(paths))
    try:
        with contextlib.redirect_stderr(io.StringIO()):
            return index.main(), opened
    finally:
        Image.open, Image.MAX_IMAGE_PIXELS, sys.stdin, os.nice = real, limit, stdin, nice


tmp = Path(tempfile.mkdtemp())
try:
    os.environ["XDG_CACHE_HOME"] = str(tmp / "cache")
    target = tmp / "cache/caelestia4/wallpaper-index.json"
    walls = tmp / "walls"
    walls.mkdir()
    red, orange, blue, grey, black = (220, 30, 30), (235, 130, 20), (40, 70, 210), (128, 128, 130), (8, 8, 10)

    def entries():
        return {Path(p).name: e for p, e in json.loads(target.read_text())["walls"].items()}

    def brief(name):
        e = entries().get(name)
        return e and (e.get("w"), e.get("h"), e.get("c"), e.get("e", 0))

    # 1. Shapes and colours
    picture(walls / "red.png", (160, 90), (red, 1))
    picture(walls / "blue.jpg", (90, 160), (blue, 1))
    picture(walls / "grey.png", (100, 100), (grey, 1))
    picture(walls / "half.png", (210, 90), (blue, 0.5), (orange, 0.5))
    picture(walls / "spot.png", (160, 90), (red, 0.05), (black, 0.95))
    picture(walls / "mostly.png", (160, 90), (red, 0.9), (blue, 0.1))
    exif = Image.Exif()
    exif[0x0112] = 6 # a phone's portrait photo: stored on its side
    picture(walls / "phone.jpg", (160, 90), (blue, 1), exif=exif)
    odd = "Ảnh\nnền đẹp.png"
    picture(walls / odd, (160, 90), (red, 1))
    clear = Image.new("RGBA", (100, 50), (255, 0, 0, 0))
    clear.paste((40, 70, 210, 255), (0, 0, 50, 50))
    clear.save(walls / "clear.png")
    (walls / "broken.png").write_bytes(b"\x89PNG\r\n\x1a\nnot really")
    Image.effect_noise((90, 160), 80).convert("RGB").save(walls / "cut.jpg") # noise: nearly all of the file is the picture
    whole = (walls / "cut.jpg").read_bytes()
    (walls / "cut.jpg").write_bytes(whole[:len(whole) // 2])
    (walls / "vector.svg").write_text('<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>')
    files = sorted(str(p) for p in walls.iterdir()) + [str(walls / "gone.png")]
    code, opened = run(files)
    check("exit 0", code, 0)
    check("plain red", brief("red.png"), (160, 90, ["red"], 0))
    check("blue, a portrait", brief("blue.jpg"), (90, 160, ["blue"], 0))
    check("grey", brief("grey.png"), (100, 100, ["grey"], 0))
    check("two colours, half and half", (brief("half.png")[:2], sorted(brief("half.png")[2])), ((210, 90), ["blue", "orange"]))
    check("a small spot of colour in the dark is grey", brief("spot.png"), (160, 90, ["grey"], 0))
    check("a little of a second colour doesn't count", brief("mostly.png"), (160, 90, ["red"], 0))
    check("a photo stored on its side is a portrait", brief("phone.jpg"), (90, 160, ["blue"], 0))
    check("a name with a line break and Vietnamese letters", brief(odd), (160, 90, ["red"], 0))
    check("what is see-through has no colour", brief("clear.png"), (100, 50, ["blue"], 0))
    check("a damaged file is marked", brief("broken.png"), (None, None, None, 1))
    check("one cut off keeps its shape", brief("cut.jpg")[:2] + (brief("cut.jpg")[3],), (90, 160, 1))
    check("an SVG is marked, and not opened", (brief("vector.svg"), str(walls / "vector.svg") in opened), ((None, None, None, 1), False))
    check("a file that isn't there is left out", brief("gone.png"), None)
    check("the hues' names", [index.hue_name(h) for h in (0, 14, 15, 44, 45, 69, 70, 159, 160, 194, 195, 254, 255, 289, 290, 344, 345, 359)],
          ["red", "red", "orange", "orange", "yellow", "yellow", "green", "green", "teal", "teal", "blue", "blue", "purple",
           "purple", "pink", "pink", "red", "red"])

    # 2. Only what changed
    before = target.read_text()
    code, opened = run(files)
    check("a second run opens nothing", (code, opened, target.read_text() == before), (0, [], True))
    picture(walls / "red.png", (90, 90), (orange, 1))
    os.utime(walls / "red.png", ns=(1, 1)) # whatever the clock does, it is another time
    code, opened = run([f for f in files if not f.endswith("grey.png")])
    check("a changed picture is read again, only that one", (set(opened), brief("red.png")), ({str(walls / "red.png")}, (90, 90, ["orange"], 0)))
    check("one that isn't in the list any more is dropped", brief("grey.png"), None)
    for text in ("not json", '{"version": 0, "walls": {"x": {}}}', "[]", '{"version": 1, "walls": {"' + str(walls / "red.png") + '": 5}}'):
        target.write_text(text)
        code, opened = run([str(walls / "red.png")])
        check(f"an index like {text[:24]!r}: made again", (code, brief("red.png")), (0, (90, 90, ["orange"], 0)))
    check("nonsense on stdin", subprocess.run([sys.executable, "-I", SCRIPT], input=b"/a/b.png\n", stderr=subprocess.DEVNULL).returncode, 2)

    # 3. Too large to be decoded: a shape all the same
    limit, Image.MAX_IMAGE_PIXELS = Image.MAX_IMAGE_PIXELS, 1000
    target.unlink()
    run([str(walls / "half.png")])
    Image.MAX_IMAGE_PIXELS = limit
    check("a picture over Pillow's limit: a shape, no colour", brief("half.png"), (210, 90, [], 0))

    # 4. One at a time
    before = target.read_text()
    with open(tmp / "cache/caelestia4/wallpaper-index.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        code, opened = run(files)
    check("while another one works it leaves", (code, opened, target.read_text() == before), (0, [], True))

    # 5. Videos, with stand-ins. The second one's ffmpeg stops the script, as when the shell ends in the middle
    tools = tmp / "bin"
    tools.mkdir()
    frame = tmp / "frame"
    frame.write_bytes(bytes(orange) * 32 * 32)
    (tools / "ffprobe").write_text("""#!/bin/sh
for f; do :; done
case $f in
  *turned*) echo '{"streams": [{"width": 1920, "height": 1080, "side_data_list": [{"rotation": -90}]}]}' ;;
  *bad*) exit 1 ;;
  *) echo '{"streams": [{"width": 1920, "height": 1080}]}' ;;
esac
""")
    (tools / "ffmpeg").write_text(f"""#!/bin/sh
case "$*" in *stop*) kill -TERM $PPID; exit 1 ;; esac
cat '{frame}'
""")
    for t in tools.iterdir():
        t.chmod(0o755)
    os.environ["PATH"] = f"{tools}:{os.environ['PATH']}"
    videos = [walls / n for n in ("clip.MP4", "turned.webm", "bad.mkv")]
    for v in videos:
        v.write_bytes(b"x")
    run([str(v) for v in videos])
    check("a video", brief("clip.MP4"), (1920, 1080, ["orange"], 0))
    check("a video filmed upright", brief("turned.webm"), (1080, 1920, ["orange"], 0))
    check("a video that can't be read", brief("bad.mkv"), (None, None, None, 1))
    (walls / "stop.mp4").write_bytes(b"x")
    target.unlink()
    stopped = subprocess.run([sys.executable, "-I", SCRIPT], input=json.dumps([str(walls / "stop.mp4"), str(walls / "red.png")]).encode())
    check("stopped in the middle: the shapes are there", (stopped.returncode < 0, brief("stop.mp4"), brief("red.png")),
          (True, (1920, 1080, None, 0), (90, 90, None, 0)))
    code, opened = run([str(walls / "red.png")])
    check("the next run goes on with the colours", (code, brief("red.png")), (0, (90, 90, ["orange"], 0)))

    # 6. No Pillow
    for name in [n for n in sys.modules if n == "PIL" or n.startswith("PIL.")]:
        del sys.modules[name]
    sys.modules["PIL"] = None
    code, _ = run(files)
    check("without Pillow: exit 3", code, 3)
finally:
    shutil.rmtree(tmp)

if fails:
    print(f"wallpaper-index tests: {fails} FAILED")
    sys.exit(1)
print("wallpaper-index tests: OK")
