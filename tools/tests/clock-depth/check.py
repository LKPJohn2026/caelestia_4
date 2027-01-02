#!/usr/bin/env python3
"""caelestia4: the pictures of tools/tests/clock-depth. `check.py make DIR` writes the wallpapers, their masks and the
settings; `check.py read DIR` looks at what shell.qml saved. out/NAME.png is the screen, and out/shots.json has for each
{name, bare, clock: [x, y, w, h], cut, soft, right, card}: the picture of the same wallpaper without a clock, where the clock
is, where the mask ends (x on the screen; -1: the clock has to be whole), where a band of a half after it ends (-1: there
is none), whether the mask is right of there instead of left, and whether the clock has a solid card."""
import json
import struct
import sys
import zlib
from pathlib import Path

W, H = 400, 180  # wider than the screen, so its sides are cut off
BLUE, WHITE, BLACK, GREY = (40, 60, 200), (245, 245, 245), (10, 10, 10), (128, 128, 128)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def write_png(path, channels, rows):
    head = struct.pack(">IIBBBBB", len(rows[0]) // channels, len(rows), 8, {3: 2, 4: 6}[channels], 0, 0, 0)
    raw = b"".join(b"\0" + bytes(row) for row in rows)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def read_png(path):
    """(width, height, the rows' bytes, bytes a pixel): 8 bits a channel, not interlaced, as Qt writes them"""
    data, at, parts = path.read_bytes(), 8, {}
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        parts[kind] = parts.get(kind, b"") + data[at + 8:at + 8 + size]
        at += size + 12
    w, h, depth, kind, _, _, interlaced = struct.unpack(">IIBBBBB", parts[b"IHDR"])
    n = {2: 3, 6: 4}[kind]
    assert depth == 8 and not interlaced, path
    raw, rows, last, line_size = zlib.decompress(parts[b"IDAT"]), [], bytes(w * n), w * n + 1
    for y in range(h):
        method, line = raw[y * line_size], bytearray(raw[y * line_size + 1:(y + 1) * line_size])
        for i in range(len(line) if method else 0):
            a, b, c = line[i - n] if i >= n else 0, last[i], last[i - n] if i >= n else 0
            if method == 4:
                p = a + b - c
                add = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
            else:
                add = a if method == 1 else b if method == 2 else (a + b) // 2
            line[i] = (line[i] + add) & 255
        rows.append(bytes(line))
        last = line
    return w, h, rows, n


def make(d):
    pics, home = d / "pics", d / "home"

    def plain(colour):
        return lambda x, y: colour

    def until(end):
        return lambda x: 255 if x < end else 0

    # name: (its colour by column and row, its mask's alpha by column, or by row for "upper"). shell.qml knows where each
    # mask ends: mostly between two of the 32 cells of its grid
    walls = {
        "half": (plain(BLUE), until(175)),
        "right": (plain(BLUE), lambda x: 255 if x >= 225 else 0),
        "soft": (plain(BLUE), lambda x: 255 if x >= 235 else 128 if x >= 220 else 0),
        "upper": (plain(BLUE), until(90)),
        "most": (plain(BLUE), until(235)),
        "least": (plain(BLUE), until(60)),
        "two": (lambda x, y: BLACK if x < 175 else WHITE, until(175)),
        "stripes": (lambda x, y: BLACK if x < 175 or y // 4 % 2 else WHITE, until(175)),
        "none": (plain(GREY), None),
    }
    index = {}
    for name, (colour, alpha) in walls.items():
        path = pics / f"{name}.png"
        write_png(path, 3, [[v for x in range(W) for v in colour(x, y)] for y in range(H)])
        entry = {"ok": alpha is not None, "reason": "" if alpha else "none", "width": W, "height": H}
        if alpha:
            mask = home / f".cache/caelestia4/subject/{name}.png"
            rows = name == "upper"
            write_png(mask, 4, [[v for x in range(W) for v in (255, 255, 255, alpha(y if rows else x))] for y in range(H)])
            wide = (H if rows else W) / 32
            cells = [round(sum(alpha(x) for x in range(int(c * wide), int((c + 1) * wide))) / len(range(int(c * wide), int((c + 1) * wide))) / 2.55) for c in range(32)]
            entry.update(mask=str(mask), cover=[c for c in cells for _ in cells] if rows else cells * 32, cells=32)
        index[str(path)] = entry
    (pics / "new.png").write_bytes((pics / "none.png").read_bytes())  # one the script fails on
    (d / "index.next").write_text(json.dumps({"walls": index}))  # comes with the script's first run that goes well
    (pics / "film.mp4").write_bytes(b"x")
    # Caelestia's clock with a solid card, in the middle
    (home / ".config/caelestia/shell.json").write_text(json.dumps({"background": {
        "wallpaperTransition": "Crossfade", "desktopClock": {"enabled": False, "position": "middle-center", "scale": 1,
                                                             "background": {"enabled": True, "opacity": 1, "blur": False}}}}))
    # (usePresetLayoutDecided: or the shell would start preset-import.py --settle-layout, whose write can take back a
    # setting this test changes at that moment)
    (home / ".config/illogical-impulse/config.json").write_text(json.dumps({"background": {
        "usePresetLayoutDecided": True,
        "wallpaperPath": str(pics / "none.png"), "wallpaperFit": {"enable": False}, "parallax": {"enableWorkspace": False},
        "widgets": {"clock": {"enable": False, "placementStrategy": "free"}}}, "caelestia": {"desktopWeather": False}}))


failures = 0


def check(ok, what):
    global failures
    print(("ok: " if ok else "FAIL: ") + what)
    failures += not ok


def near(a, b, by):
    return all(abs(i - j) <= by for i, j in zip(a, b))


def read(d):
    try:
        shots = json.loads((d / "out/shots.json").read_text())
    except (OSError, ValueError):
        check(False, "no list of pictures")
        return
    pictures = {}

    def picture(name):
        if name not in pictures:
            pictures[name] = read_png(d / f"out/{name}.png")
        return pictures[name]

    for s in shots:
        (w, h, rows, n), (_, _, bare, m) = picture(s["name"]), picture(s["bare"])
        # (the clock's shadow and soft edge reach a little further than itself)
        x, y, wide, high = s["clock"]
        x0, y0, x1, y1 = max(0, int(x) - 24), max(0, int(y) - 24), min(w, int(x + wide) + 24), min(h, int(y + high) + 24)

        def drawn(left, right):
            """How many pixels between two columns aren't the wallpaper's"""
            columns = range(max(x0, int(left)), min(x1, int(right)))
            return sum(not near(rows[r][c * n:c * n + 3], bare[r][c * m:c * m + 3], 6) for r in range(y0, y1) for c in columns)

        name, cut, soft, right = s["name"], s["cut"], s["soft"], s["right"]
        if cut < 0:
            middle = (x0 + x1) // 2
            check(drawn(x0, middle) > 300 and drawn(middle, x1) > 300, f"{name}: the clock is whole")
            continue
        end = soft if soft > 0 else cut  # from here on nothing is in front of the clock
        gone, there = (drawn(cut + 2, x1), drawn(x0, end - 2)) if right else (drawn(x0, cut - 2), drawn(end + 2, x1))
        check(x0 + 40 < cut < x1 - 40 and gone == 0, f"{name}: no trace of the clock where the subject is ({gone} pixels)")
        check(there > 300, f"{name}: it is there beside it ({there} pixels)")
        if not s["card"]:
            continue
        # the solid card, on a line below the text: the first column (from the mask's side) that has its
        # colour, and what is in the band
        line = int(y + high * 0.95)
        back = tuple(bare[line][int(cut) * m:int(cut) * m + 3])

        def at(column):
            return tuple(rows[line][int(column) * n:int(column) * n + 3])

        card = at(end - 40 if right else end + 40)
        first = next((c for c in (range(x1 - 1, x0 - 1, -1) if right else range(x0, x1)) if near(at(c), card, 8)), -1)
        check(not near(back, card, 30) and abs(first - end) <= 3, f"{name}: the card begins at {first}, and what is in front of it ends at {end:.0f}")
        if soft > 0:
            half = at((cut + soft) / 2)
            check(near(half, [(i + j) / 2 for i, j in zip(back, card)], 6), f"{name}: half of it where the mask is a half ({back}, {half}, {card})")


folder = Path(sys.argv[2])
if sys.argv[1] == "make":
    make(folder)
else:
    read(folder)
sys.exit(1 if failures else 0)
