#!/usr/bin/env python3
"""caelestia4: the shape and the main colours of every wallpaper, for the filters of the wallpaper selector
(modules/caelestia/adapters/WallpaperLibrary.qml starts it when the selector opens).

  echo '["/path/a.jpg", ...]' | python3 -I wallpaper-index.py

Reads a JSON list of files and brings ~/.cache/caelestia4/wallpaper-index.json up to date with it:
  {"version": 1, "walls": {path: {"m": mtime in ns, "b": bytes, "w": width, "h": height, "c": ["blue", "teal"]}}}
A file that hasn't changed is not opened again, and one that isn't in the list any more is dropped. The shapes come
first (a second for 2000 pictures) and are saved; the colours follow, saved now and then, so the filters fill in while it
works and a run that is stopped loses little. "e": 1 marks a file that can't be read (and every SVG, which has no size of
its own): it isn't tried again until it changes.
It runs at the lowest priority, one at a time (a second one leaves at once), and uses no network. The result holds
paths, sizes and colour names only.
Exit: 0 done, or another one is at work; 2 no list on stdin; 3 no Pillow (package python-pillow).
"""
import colorsys
import fcntl
import json
import os
import re
import subprocess
import sys
import warnings

VERSION = 1
SAVE_EVERY = 100 # files, while the colours are read
VIDEO = re.compile(r"\.(mp4|webm|mkv|avi|mov)$", re.I)
VIDEO_SECONDS = 20 # for each command on one video: a broken one must not hold up the rest

# What counts as which colour. The hue in degrees where each name starts; red goes on from 345 through 0
HUES = [(15, "orange"), (45, "yellow"), (70, "green"), (160, "teal"), (195, "blue"), (255, "purple"), (290, "pink"), (345, "red")]
SATURATION, VALUE = 0.2, 0.15 # below either a pixel has no colour to speak of
COLOURED = 0.08 # with a smaller part of the picture in colour it is a grey one
SECOND = 0.25 # a second colour needs this part of all the colour there is


def hue_name(degrees):
    name = "red"
    for start, colour in HUES:
        if degrees >= start:
            name = colour
    return name


def colour_names(pixels):
    """The one or two main colours of a list of (r, g, b), strongest first; ["grey"] when there is hardly any."""
    weights, coloured = {}, 0
    for r, g, b in pixels:
        hue, saturation, value = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        if saturation <= SATURATION or value <= VALUE:
            continue
        coloured += 1
        name = hue_name(hue * 360)
        weights[name] = weights.get(name, 0) + saturation * value
    if not pixels or coloured < COLOURED * len(pixels):
        return ["grey"]
    top = sorted(weights, key=lambda n: -weights[n])[:2]
    return [n for n in top if n == top[0] or weights[n] >= SECOND * sum(weights.values())]


def tool(*command):
    return subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          timeout=VIDEO_SECONDS, check=True).stdout


def video_size(path):
    stream = json.loads(tool("ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                             "stream=width,height:stream_side_data=rotation", "-of", "json", path))["streams"][0]
    size = int(stream["width"]), int(stream["height"])
    turned = any(int(float(d.get("rotation", 0))) % 180 for d in stream.get("side_data_list", []))
    return size[::-1] if turned else size


def video_pixels(path):
    # The first frame, as the colours of the desktop come from it too (switchwall.sh)
    raw = tool("ffmpeg", "-v", "error", "-nostdin", "-threads", "1", "-i", path, "-frames:v", "1",
               "-vf", "scale=32:32", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1")
    if len(raw) != 32 * 32 * 3:
        raise ValueError("no frame")
    return list(zip(raw[0::3], raw[1::3], raw[2::3]))


def image_size(Image, path):
    with Image.open(path) as im:
        width, height = im.size
        # A photo stored on its side. Only where it is in the file's head: asking a PNG for it reads the whole picture
        if im.format in ("JPEG", "MPO", "WEBP", "AVIF") and im.getexif().get(0x0112) in (5, 6, 7, 8):
            width, height = height, width
    return width, height


def image_pixels(Image, path):
    with Image.open(path) as im:
        im.draft("RGB", (64, 64)) # a JPEG is decoded small right away, which is most of the time saved
        im.thumbnail((32, 32))
        rgba = im.convert("RGBA").tobytes()
    # what can't be seen has no colour
    return [(rgba[i], rgba[i + 1], rgba[i + 2]) for i in range(0, len(rgba), 4) if rgba[i + 3] > 127]


def read_index(path):
    try:
        with open(path, encoding="utf-8") as f:
            index = json.load(f)
        if index["version"] == VERSION and isinstance(index["walls"], dict):
            return index["walls"]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return {}


def save(path, walls):
    # The lock is held, so nobody else writes this one; a kill leaves the last whole file
    with open(path + ".tmp", "w", encoding="utf-8") as f:
        json.dump({"version": VERSION, "walls": walls}, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(path + ".tmp", path)


def main():
    try:
        paths = [p for p in json.load(sys.stdin) if isinstance(p, str)]
    except (ValueError, TypeError):
        print("wallpaper-index: a JSON list of files is needed on stdin", file=sys.stderr)
        return 2
    try:
        from PIL import Image
    except ImportError:
        print("wallpaper-index: Pillow is missing (package python-pillow)", file=sys.stderr)
        return 3
    os.nice(19)
    folder = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "caelestia4")
    os.makedirs(folder, exist_ok=True)
    target = os.path.join(folder, "wallpaper-index.json")
    lock = open(os.path.join(folder, "wallpaper-index.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0

    # Pillow refuses a picture this large, in case it is a trap that fills the memory. Its size alone is harmless to
    # read, so such a one gets a shape but no colour
    limit = Image.MAX_IMAGE_PIXELS
    Image.MAX_IMAGE_PIXELS = None
    warnings.simplefilter("ignore")

    before, walls, changed = read_index(target), {}, False
    for path in paths:
        try:
            stat = os.stat(path)
        except (OSError, ValueError):
            continue
        entry = before.get(path)
        if not isinstance(entry, dict) or (entry.get("m"), entry.get("b")) != (stat.st_mtime_ns, stat.st_size):
            entry, changed = {"m": stat.st_mtime_ns, "b": stat.st_size}, True
            try:
                if path.lower().endswith(".svg"):
                    raise ValueError("no pixels")
                entry["w"], entry["h"] = video_size(path) if VIDEO.search(path) else image_size(Image, path)
                if entry["w"] * entry["h"] > limit:
                    entry["c"] = []
            except Exception: # a damaged file can raise anything in there, and must not stop the others
                entry["e"] = 1
        walls[path] = entry
    if changed or walls.keys() != before.keys():
        save(target, walls)

    waiting = [p for p, entry in walls.items() if "c" not in entry and "e" not in entry]
    for done, path in enumerate(waiting, 1):
        try:
            walls[path]["c"] = colour_names(video_pixels(path) if VIDEO.search(path) else image_pixels(Image, path))
        except Exception:
            walls[path]["e"] = 1 # its shape is known all the same
        if done % SAVE_EVERY == 0 or done == len(waiting):
            save(target, walls)
    return 0


if __name__ == "__main__":
    sys.exit(main())
