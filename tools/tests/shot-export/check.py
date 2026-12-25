#!/usr/bin/env python3
"""caelestia4: the pictures of tools/tests/shot-export: `check.py make DIR` writes them, `check.py read DIR` compares what
shell.qml exported. All are binary PPM files (P6), read here byte by byte."""
import pathlib
import random
import re
import sys

W, H = 160, 120
CROP = (20, 10, 100, 80)  # shell.qml has the same
HIDDEN = (30, 20, 41, 31)  # in the crop: what 30.4, 20.6, 40.2, 30.1 touches
COLOURS = [(10, 20, 30), (200, 180, 160), (90, 90, 200), (250, 240, 10)]
GREY = (128, 128, 128)
RED = (229, 57, 53)


def write(path, w, h, pixels):
    path.write_bytes(b"P6\n%d %d\n255\n" % (w, h) + b"".join(bytes(p) for p in pixels))


def read(path):
    data = path.read_bytes()
    head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
    w, h = int(head[1]), int(head[2])
    body = data[head.end():]
    assert len(body) == w * h * 3, f"{path.name}: {len(body)} bytes for {w}x{h}"
    return w, h, [tuple(body[i:i + 3]) for i in range(0, len(body), 3)]


def inside(x, y, rect=HIDDEN):
    return rect[0] <= x < rect[0] + rect[2] and rect[1] <= y < rect[1] + rect[3]


def make(d):
    # Noise: any resampling or a shift of one pixel shows
    rng = random.Random(4)
    one = [tuple(rng.randrange(256) for _ in range(3)) for _ in range(W * H)]
    # The same but for what will be hidden
    two = [tuple(rng.randrange(256) for _ in range(3)) if inside(i % W - CROP[0], i // W - CROP[1]) else p for i, p in enumerate(one)]
    write(d / "one.ppm", W, H, one)
    write(d / "two.ppm", W, H, two)


fails = 0


def check(ok, what):
    global fails
    print(("ok: " if ok else "FAIL: ") + what)
    fails += not ok


def compare(d):
    out = d / "out"
    _, _, one = read(d / "one.ppm")
    cx, cy, cw, ch = CROP
    crop = [one[(y + cy) * W + x + cx] for y in range(ch) for x in range(cw)]
    for name in ("plain-1", "plain-1.5", "plain-1.25", "plain-2"):
        check(read(out / f"{name}.ppm") == (cw, ch, crop), f"nothing drawn: the same bytes ({name})")

    def hidden(name, colours, what):
        w, h, got = read(out / f"{name}.ppm")
        check((w, h) == (cw, ch), f"{what}: the same size")
        cover = [got[y * w + x] for y in range(h) for x in range(w) if inside(x, y)]
        check(set(cover) <= set(colours) if colours else len(set(cover)) <= 4, f"{what}: only its own colours in the rectangle")
        check(all(got[i] == crop[i] for i in range(w * h) if not inside(i % w, i // w)), f"{what}: nothing else has changed")
        return cover

    # The proof: two pictures that differ only in what is hidden can't be told apart afterwards
    check(read(d / "one.ppm") != read(d / "two.ppm"), "the two pictures differ")
    for scale in ("1", "1.5"):
        cover = hidden(f"hide-one-{scale}", COLOURS, f"hide, scale {scale}")
        check(len(set(cover)) == 4, "all four of them")
        check((out / f"hide-one-{scale}.ppm").read_bytes() == (out / f"hide-two-{scale}.ppm").read_bytes(),
              "two pictures that differ only under it give the same file")
    hidden("hide-early", [GREY], "hide, before its colours are there")
    cover = hidden("hide-late", None, "hide, with the colours of the rectangle")
    check(set(cover) != {GREY}, "which came")

    _, _, box = read(out / "drawn.ppm")
    at = lambda x, y: box[y * cw + x]
    check(at(60, 11) == RED and at(41, 30) == RED and at(60, 40) == crop[40 * cw + 60], "a box: its line, not its middle")
    check(at(85, 60) == RED, "an arrow: its line")
    mark = at(50, 70)
    under = crop[70 * cw + 50]
    check(mark != under and mark != RED and all(abs(m - (u * .6 + r * .4)) <= 2 for m, u, r in zip(mark, under, RED)), "the highlighter lets the picture through")
    check(at(5, 5) == RED, "a pen line")

    _, _, more = read(out / "words.ppm")
    area = lambda x0, y0, x1, y1: [more[y * cw + x] for y in range(y0, y1) for x in range(x0, x1)]
    old = lambda x0, y0, x1, y1: [crop[y * cw + x] for y in range(y0, y1) for x in range(x0, x1)]
    check(more[20 * cw + 8] == RED and area(12, 10, 29, 30).count((255, 255, 255)) > 5, "a numbered step: a circle with something white in it")
    check(area(45, 40, 95, 65).count(RED) > 20 and area(0, 45, 40, 80) == old(0, 45, 40, 80), "a text: only where it is")

    # What the editor gave to the clipboard, to a file and to a pin
    for name in ("copied", "saved", "pinned", "redrawn"):
        w, h, got = read(out / f"{name}.ppm")
        check((w, h) == (cw, ch) and got != crop and got.count(RED) > 20, f"{name}: with the drawing, not the picture alone")


d = pathlib.Path(sys.argv[2])
if sys.argv[1] == "make":
    make(d)
else:
    try:
        compare(d)
    except (OSError, AssertionError, TypeError) as e:
        check(False, f"{type(e).__name__}: {e}")
    sys.exit(1 if fails else 0)
