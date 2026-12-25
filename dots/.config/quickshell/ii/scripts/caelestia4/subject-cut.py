#!/usr/bin/env python3
"""caelestia4: finds the person or object in a wallpaper, so that the desktop clock can stand behind it. The answer is a
mask (white, how much of each pixel is the subject in its alpha) in ~/.cache/caelestia4/subject; index.json says which
mask is whose, or why a picture has none. Everything is worked out on this computer: OpenCV runs a small model (U2Net
Portable), 0.15 s a picture, and each picture is done once.

The model isn't part of this repo. It is fetched from its release on GitHub when the user says yes in Nexus (--get-model),
and only a file with exactly the known size and hash is kept or loaded. Nothing else here uses the network: a picture
without a model is an error (4), never a download.

A model always finds something, also where there is nothing, so its answer goes through judge() first: only a clear
subject of a fitting size is kept. A refusal is remembered as a mask is.

Usage: subject-cut-venv.sh IMAGE...   masks for these (done once, until the picture, the model or VERSION changes). The
                                      KEEP pictures shown last stay in the index, older ones go
       subject-cut.py --check-model   is it there and the right one?
       subject-cut.py --get-model     download it, unless it is there
       subject-cut.py --remove-model  delete it and every mask
The last three need no virtual environment. The setting is background.depth in illogical-impulse's config.json (Nexus >
Wallpaper & style > Desktop > Clock); this script doesn't ask it.

Exit: 0 done (the index says how each picture went), 1 the model couldn't be run at all or a file couldn't be written,
2 wrong usage, 3 the downloaded file isn't the known one (deleted), 4 no model, 5 the download failed"""
import fcntl
import hashlib
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

HOME = os.path.expanduser("~")
MODELS = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share"), "caelestia4/models")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache"), "caelestia4/subject")
INDEX = os.path.join(CACHE, "index.json")
MODEL = os.path.join(MODELS, "u2netp.onnx")
# The release asset of danielgatis/rembg (the model is xuebinqin/U-2-Net's), which OpenCV's own model list names too
MODEL_URL = "https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx"
MODEL_BYTES = 4_574_861
MODEL_SHA256 = "309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8"
FAILED, USAGE, WRONG_FILE, NO_MODEL, NO_DOWNLOAD = 1, 2, 3, 4, 5  # exit codes, see above

VERSION = 1  # goes up when the gate or the way a mask is made changes: every picture is done again then
KEEP = 40  # pictures remembered, those shown last: a mask is some 100 KB
SIDE = 320  # what the model takes: the picture squashed to a square
MASK_SIDE = 1600  # the mask's long side: finer than the model's answer, as its edge is fitted to the picture's
COVER_CELLS = 96  # the mask in the index, this many cells each way, to look up how much of the clock it would hide. A cell has
# to be lower than a digit of the time: with 32 a roof that only touched the digits counted as covering them
VIDEOS = (".mp4", ".webm", ".mkv", ".avi", ".mov", ".gif")

# The gate, set by looking at the model's answers for 45 wallpapers (photos, drawn figures, landscapes, patterns). In the
# model's raw answer, not stretched to 0-1 as others do: that makes a subject up where there is none
SURE = 0.8  # the highest confidence anywhere
SMALLEST, LARGEST = 0.03, 0.60  # the subject's share of the picture
UNSURE = 0.22  # pixels it can't decide on, over the subject's area: figures cut in half had 23 to 27 %
ONE_PIECE = 0.75  # the largest piece's share of the subject


def judge(stats):
    """"" for a subject worth using, or why not: "none", "small", "large" or "busy" (unsure edges, or many pieces).
    stats: highest confidence, area, unsure and largest piece, as run_model gives them"""
    if not stats["highest"] >= SURE or not stats["area"] > 0:  # (this way round a NaN is refused too)
        return "none"
    if not stats["area"] >= SMALLEST:
        return "small"
    if not stats["area"] <= LARGEST:
        return "large"
    if not stats["unsure"] <= UNSURE or not stats["largest"] >= ONE_PIECE:
        return "busy"
    return ""


def right_file(path):
    """The model we know, byte for byte"""
    try:
        if os.path.getsize(path) != MODEL_BYTES:
            return False
        with open(path, "rb") as f:
            return hashlib.sha256(f.read()).hexdigest() == MODEL_SHA256
    except OSError:
        return False


def remove(path):
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def get_model():
    if right_file(MODEL):
        return 0
    os.makedirs(MODELS, exist_ok=True)
    part = MODEL + ".part"
    try:
        remove(part)
        # -q first: no ~/.curlrc. GitHub answers with a redirect to its storage: https there too
        r = subprocess.run(["curl", "-q", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "--max-time", "120",
                            "--max-filesize", "6000000", "-o", part, MODEL_URL], stdin=subprocess.DEVNULL)
        if r.returncode != 0 or not os.path.isfile(part):
            print(f"the download failed (curl: {r.returncode})", file=sys.stderr)
            return NO_DOWNLOAD
        if not right_file(part):
            print("the downloaded file isn't the known one: deleted", file=sys.stderr)
            return WRONG_FILE
        os.replace(part, MODEL)
        return 0
    except OSError as e:  # no curl, or no room
        print(f"the download failed: {e}", file=sys.stderr)
        return NO_DOWNLOAD
    finally:
        remove(part)  # also when stopped half way (SIGTERM, see main)


def remove_model():
    remove(MODEL)
    remove(MODEL + ".part")
    clear_cache(set())
    return 0


def clear_cache(kept):
    """Everything in the cache goes but these files: masks of nobody, and what a killed run left behind"""
    for name in os.listdir(CACHE):
        full = os.path.join(CACHE, name)
        if name == ".lock" or full in kept:  # (the lock is held just now)
            continue
        if os.path.isdir(full):
            shutil.rmtree(full, ignore_errors=True)
        else:
            remove(full)


def stamp(path):
    st = os.stat(path)
    return {"mtime": st.st_mtime_ns // 1_000_000, "bytes": st.st_size}


def version():
    return f"{VERSION}-{MODEL_SHA256[:12]}"


def load_index():
    try:
        with open(INDEX, encoding="utf-8") as f:
            index = json.load(f)
        if isinstance(index, dict) and isinstance(index.get("walls"), dict):
            return {"walls": {p: e for p, e in index["walls"].items() if isinstance(e, dict)}}
    except (OSError, ValueError):
        pass
    return {"walls": {}}


def save_index(index):
    with tempfile.NamedTemporaryFile("w", dir=CACHE, suffix=".tmp", delete=False, encoding="utf-8") as f:
        json.dump(index, f, separators=(",", ":"))
    os.replace(f.name, INDEX)


def moves(path):
    """A video, or a picture with more than one frame: what stands in front changes. Read from the file's own words, as
    an animated WebP, PNG or AVIF has the name of a still"""
    if path.lower().endswith(VIDEOS):
        return True
    try:
        with open(path, "rb") as f:
            head = f.read(65536)
    except OSError:
        return False  # run_model says why it can't be read
    if head[:4] == b"RIFF" and head[8:16] == b"WEBPVP8X":
        return bool(head[20] & 2) if len(head) > 20 else False  # its animation flag
    if head[:8] == b"\x89PNG\r\n\x1a\n":
        return b"acTL" in head.split(b"IDAT", 1)[0]  # comes before the picture's data
    return head[:4] == b"GIF8" or head[4:12] == b"ftypavis"


_net = None


def load_net():
    """OpenCV with the model in it; called once, before the first picture that needs it"""
    global _net
    if _net is None:
        import cv2
        cv2.setNumThreads(min(4, os.cpu_count() or 1))  # more gain next to nothing, and this runs beside the desktop
        _net = cv2.dnn.readNetFromONNX(MODEL)
    return _net


def read_picture(path):
    """The picture in blue, green, red, turned by its EXIF note as the wallpaper's renderer turns it"""
    import cv2
    picture = cv2.imread(path, cv2.IMREAD_COLOR)
    if picture is None:  # a kind OpenCV doesn't know (JPEG XL, some AVIF)
        with tempfile.TemporaryDirectory(dir=CACHE, prefix="tmp-") as tmp:
            png = os.path.join(tmp, "in.png")
            subprocess.run(["magick", f"{path}[0]", "-auto-orient", "-background", "black", "-flatten", "-depth", "8", png],
                           check=True, timeout=60, stdin=subprocess.DEVNULL)
            picture = cv2.imread(png, cv2.IMREAD_COLOR)
    if picture is None:
        raise ValueError("not a picture")
    return picture


def run_model(path):
    """(the picture, how sure the model is of each pixel, the numbers judge() wants)"""
    import cv2
    import numpy as np
    net = load_net()
    picture = read_picture(path)
    x = cv2.resize(picture, (SIDE, SIDE), interpolation=cv2.INTER_AREA)[:, :, ::-1].astype(np.float32)
    # as it was trained: by the picture's own maximum, then ImageNet's mean and deviation
    x = (x / max(float(x.max()), 1.0) - np.float32([0.485, 0.456, 0.406])) / np.float32([0.229, 0.224, 0.225])
    net.setInput(x.transpose(2, 0, 1)[None].astype(np.float32))
    # seven answers, one for each depth of the net and first the one made of all of them; forward() alone gives another
    sure = net.forward(net.getUnconnectedOutLayersNames())[0][0, 0]
    if not np.isfinite(sure).all():
        raise ValueError("the model gave no answer")
    subject = sure > 0.5
    area = float(subject.mean())
    pieces, _, parts, _ = cv2.connectedComponentsWithStats(subject.astype(np.uint8))
    return picture, sure, {
        "highest": float(sure.max()),
        "area": area,
        "unsure": float(((sure > 0.2) & (sure < 0.8)).mean()) / max(area, 1e-6),
        "largest": float(parts[1:, cv2.CC_STAT_AREA].max()) / float(subject.sum()) if pieces > 1 else 0.0,
    }


def save_mask(picture, sure, dst):
    """Writes the mask, its edge fitted to the picture's; returns how much of each cell it covers, in percent, by rows"""
    import cv2
    import numpy as np
    height, width = picture.shape[:2]
    factor = min(1.0, MASK_SIDE / max(height, width))
    size = (max(1, round(width * factor)), max(1, round(height * factor)))
    guide = cv2.resize(picture, size, interpolation=cv2.INTER_AREA).astype(np.float32) / 255
    mask = cv2.resize(sure, size, interpolation=cv2.INTER_CUBIC).astype(np.float32)
    # What is as good as sure counts as covered, and as good as nothing as free: inside the subject the answer is often
    # only 0.9, and the clock's text showed through it as a shadow of itself
    mask = np.clip((cv2.ximgproc.guidedFilter(guide, mask, 12, 1e-4) - 0.15) / 0.7, 0, 1)
    out = np.full((size[1], size[0], 4), 255, np.uint8)
    out[:, :, 3] = np.round(mask * 255)
    if not cv2.imwrite(dst, out):
        raise OSError(f"{dst} couldn't be written")
    cells = cv2.resize(mask, (COVER_CELLS, COVER_CELLS), interpolation=cv2.INTER_AREA)
    return [int(v) for v in np.round(cells * 100).ravel()]


def cut(path, index):
    """Finds one picture's subject, unless the index has the answer; returns a line for the log"""
    walls = index["walls"]
    source, old = stamp(path), walls.get(path)
    if old and old.get("source") == source and old.get("version") == version() and \
            (not old.get("ok") or os.path.isfile(old.get("mask") or "")):
        old["used"] = time.time()
        return f"{path}: known ({old.get('reason') or 'a subject'})"
    entry = {"source": source, "version": version(), "ok": False, "reason": "", "used": time.time()}
    if moves(path):
        entry["reason"] = "video"
    else:
        load_net()  # not in the try: that the model can't be run at all isn't this picture's fault, to be remembered
        try:
            picture, sure, stats = run_model(path)
            entry.update(height=picture.shape[0], width=picture.shape[1], reason=judge(stats),
                         stats={k: round(v, 3) for k, v in stats.items()})
        except Exception as e:  # OpenCV's own error, magick's, no memory, ...: whatever it was, not on every switch again
            entry.update(reason="unreadable", error=str(e)[-300:])
        if not entry["reason"]:
            # a new name for each version of the picture: the shell loads a mask again only when the name changes
            name = f"{path}|{source['mtime']}|{source['bytes']}|{version()}".encode("utf-8", "surrogateescape")
            dst = os.path.join(CACHE, hashlib.sha1(name).hexdigest()[:16] + ".png")
            part = dst + ".part.png"
            entry.update(cover=save_mask(picture, sure, part), cells=COVER_CELLS, mask=dst, ok=True)
            os.replace(part, dst)
    walls[path] = entry
    return f"{path}: {entry['reason'] or 'a subject'}" + (f" ({entry['error']})" if entry.get("error") else "")


def prune(index):
    """Forgets pictures that are gone and all but the KEEP shown last, with their masks"""
    walls = index["walls"]
    for path in [p for p in walls if not os.path.isfile(p)]:
        del walls[path]
    for path in sorted(walls, key=lambda p: walls[p].get("used", 0), reverse=True)[KEEP:]:
        del walls[path]
    save_index(index)  # before the files go, so that it never names one that isn't there
    clear_cache({INDEX} | {e["mask"] for e in walls.values() if e.get("mask")})


def main(args):
    commands = {"--check-model": lambda: 0 if right_file(MODEL) else NO_MODEL, "--get-model": get_model,
                "--remove-model": remove_model}
    if not args or (args[0].startswith("-") and (args[0] not in commands or len(args) > 1)):
        print(__doc__, file=sys.stderr)
        return USAGE
    sys.stdout.reconfigure(errors="backslashreplace")  # a file's name may not be text
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(FAILED))  # so that the temporary files are cleaned up
    if args[0] == "--check-model":  # (without the lock: it changes nothing, and the page waits for it)
        return commands[args[0]]()
    os.makedirs(CACHE, exist_ok=True)
    with open(os.path.join(CACHE, ".lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)  # one at a time
        if args[0] in commands:
            return commands[args[0]]()
        if not right_file(MODEL):
            print("no model: --get-model downloads it", file=sys.stderr)
            return NO_MODEL
        index = load_index()
        for path in dict.fromkeys(os.path.abspath(a) for a in args):
            if not os.path.isfile(path):
                continue
            print(cut(path, index))
            save_index(index)  # after each: the shell shows each as soon as it is there
        prune(index)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
