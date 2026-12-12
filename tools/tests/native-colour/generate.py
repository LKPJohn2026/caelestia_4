#!/usr/bin/env python3
"""Regenerates the fixtures and expected.json for tools/tests/native-colour.

Every image is synthetic (gradients, noise, drawn text), so nothing here comes from a real screen or wallpaper.
expected.json holds what the pipeline ScreenTextOverlay.qml ran before ColourSampler gives for each rect:

    magick <img> +repage -crop WxH+X+Y png:- | scripts/images/text-color-venv.sh

CI has no cv2, so the file is committed and run.sh only checks the native side against it.

Needs: the shell's Python venv (numpy, opencv, Pillow; the one $ILLOGICAL_IMPULSE_VIRTUAL_ENV names) and magick.
Run it with that venv's python, isolated:
    "$(eval echo "$ILLOGICAL_IMPULSE_VIRTUAL_ENV")/bin/python" -I tools/tests/native-colour/generate.py
    ... generate.py --big OUT.png OUT-rects.json WIDTH HEIGHT   # a large synthetic image and 30 rects, timing only
"""

import json
import math
import os
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
TEXT_COLOR = REPO / "dots/.config/quickshell/ii/scripts/images/text-color-venv.sh"
FIXTURES = HERE / "fixtures"
NAN = float("nan")

WORDS = ["Quarterly", "notes", "Lorem ipsum", "dolor sit", "amet 42", "Wxyz", "translation", "Settings", "OK"]


def font(size):
    # Pillow's bundled default font (FreeType when available): no system font, so the drawing is reproducible
    try:
        return ImageFont.load_default(size)
    except TypeError:
        return ImageFont.load_default()


def h_gradient(w, h, left, right):
    t = np.linspace(0.0, 1.0, w)[None, :, None]
    a = np.array(left, float)[None, None, :]
    b = np.array(right, float)[None, None, :]
    return np.repeat(a + (b - a) * t, h, axis=0)


def draw_lines(img, lines, colour, size, start=(8, 6), step=None, stroke=0, stroke_colour=None):
    d = ImageDraw.Draw(img)
    f = font(size)
    x, y = start
    for line in lines:
        d.text((x, y), line, fill=colour, font=f, stroke_width=stroke, stroke_fill=stroke_colour)
        y += step or size + 6


def make_fixtures():
    FIXTURES.mkdir(exist_ok=True)
    rng = np.random.default_rng(20261211)

    # f1: blue-to-teal gradient, dark text and a few strokes
    a = h_gradient(320, 180, (40, 70, 160), (60, 170, 160)).astype(np.uint8)
    img = Image.fromarray(a, "RGB")
    draw_lines(img, ["Quarterly notes", "Lorem ipsum dolor", "sit amet 42"], (10, 15, 30), 22)
    d = ImageDraw.Draw(img)
    d.line((10, 150, 300, 160), fill=(240, 220, 90), width=3)
    d.rectangle((250, 20, 300, 60), outline=(250, 250, 250), width=2)
    img.save(FIXTURES / "f1-gradient.png", optimize=True)

    # f2: solid paper colour, red-brown text (a different byte size than f1: the rewrite case needs that)
    img = Image.new("RGB", (240, 150), (244, 239, 230))
    draw_lines(img, ["Settings", "translation", "OK"], (150, 50, 30), 26)
    img.save(FIXTURES / "f2-solid.png", optimize=True)

    # f3: low-amplitude noise over a vertical gradient, white text with a dark outline
    base = h_gradient(140, 200, (200, 120, 60), (60, 40, 110)).transpose(1, 0, 2)  # 200x140, top to bottom
    noise = rng.integers(-10, 11, size=base.shape)
    a = np.clip(base + noise, 0, 255).astype(np.uint8)
    img = Image.fromarray(a, "RGB")
    draw_lines(img, ["Wxyz", "dolor", "amet"], (255, 255, 255), 30, stroke=2, stroke_colour=(20, 20, 20))
    img.save(FIXTURES / "f3-noisy.png", optimize=True)

    # f4: RGBA with an alpha ramp; fully transparent pixels keep a colour (cv2 drops alpha without blending)
    rgb = h_gradient(180, 120, (220, 40, 90), (30, 200, 120))
    alpha = np.repeat(np.linspace(0, 255, 120)[:, None], 180, axis=1)
    alpha[:, :20] = 0
    a = np.dstack([rgb, alpha]).astype(np.uint8)
    img = Image.fromarray(a, "RGBA")
    draw_lines(img, ["Lorem", "ipsum"], (255, 255, 240, 200), 28, start=(26, 20))
    img.save(FIXTURES / "f4-alpha.png", optimize=True)

    # f5: 16-colour palette PNG
    img = Image.new("RGB", (200, 120), (30, 30, 36))
    d = ImageDraw.Draw(img)
    d.rectangle((0, 60, 200, 120), fill=(200, 210, 230))
    draw_lines(img, ["notes"], (250, 180, 40), 30, start=(10, 10))
    draw_lines(img, ["amet 42"], (40, 60, 120), 30, start=(10, 70))
    img.quantize(colors=16, dither=Image.Dither.NONE).save(FIXTURES / "f5-palette.png", optimize=True)

    # f6: 8-bit greyscale PNG
    a = h_gradient(160, 100, (230,), (90,))[:, :, 0].astype(np.uint8)
    img = Image.fromarray(a, "L")
    draw_lines(img, ["Grey", "text"], 20, 30)
    img.save(FIXTURES / "f6-grey.png", optimize=True)

    # f7: JPEG (4:2:0), warm gradient with dark text
    a = h_gradient(256, 160, (250, 200, 150), (180, 90, 60)).astype(np.uint8)
    img = Image.fromarray(a, "RGB")
    draw_lines(img, ["Lorem ipsum", "translation", "42"], (25, 20, 40), 26)
    img.save(FIXTURES / "f7-photo.jpg", quality=82, subsampling=2)

    # f8: 16-bit RGB PNG whose low bytes vary (cv2 keeps the high byte; Qt alone would round)
    t = np.linspace(0.0, 1.0, 120)[None, :]
    r = np.repeat(1000 + t * 60000, 90, axis=0)
    g = np.repeat(np.linspace(65000, 3000, 90)[:, None], 120, axis=1)
    b = np.full((90, 120), 32895.0) + rng.integers(-200, 201, size=(90, 120))
    a = np.dstack([b, g, r]).astype(np.uint16)  # cv2 writes BGR
    a[30:45, 20:100] = (900, 1200, 64000)
    a[55:62, 10:110] = (65535, 65535, 128)
    cv2.imwrite(str(FIXTURES / "f8-deep16.png"), a)


# Per fixture: x, y, width, height. Covers text boxes, fractional coords, a rect hanging off an edge, one fully
# outside, one touching the far edge only, zero/negative/NaN sizes, a 1x1 and a full-image rect.
RECTS = {
    "f1-gradient.png": [
        (6, 4, 190, 30), (12.7, 40.2, 150.5, 24.6), (8, 60, 140, 30), (0, 0, 320, 180), (5, 5, 1, 1),
        (319, 179, 1, 1), (290, 140, 60, 60), (-10, -10, 60, 40), (-5.5, 20, 30.5, 15.49), (400, 10, 10, 10),
        (320, 0, 10, 10), (10, 10, 0, 20), (10, 10, -5, 20), (NAN, 10, 20, 20), (245, 15, 60, 50),
    ],
    "f2-solid.png": [
        (6, 4, 120, 32), (6, 36, 160, 32), (6, 70, 60, 32), (0, 0, 240, 150), (180, 100, 40, 30),
        (10, 10, 0.4, 20), (10, 10, 0.6, 20), (0, 149, 240, 1),
    ],
    "f3-noisy.png": [
        (6, 4, 100, 36), (6, 40, 110, 36), (0, 0, 200, 140), (120.9, 90.2, 79.5, 49.5), (100, -30, 80, 60),
    ],
    "f4-alpha.png": [
        (24, 18, 110, 34), (0, 0, 20, 120), (0, 0, 180, 120), (10, 80, 160, 30),
    ],
    "f5-palette.png": [
        (6, 6, 110, 40), (6, 66, 150, 40), (0, 0, 200, 120),
    ],
    "f6-grey.png": [
        (6, 4, 80, 34), (0, 0, 160, 100), (120, 60, 80, 80),
    ],
    "f7-photo.jpg": [
        (6, 4, 170, 32), (6, 36, 170, 32), (0, 0, 256, 160), (200, 100, 56, 60),
    ],
    "f8-deep16.png": [
        (10, 20, 100, 35), (0, 0, 120, 90), (5, 50, 110, 20),
    ],
}


def js_num(v):
    # How a QML template literal prints the number (what ScreenTextOverlay.qml put in the geometry)
    if isinstance(v, float) and math.isnan(v):
        return "NaN"
    if float(v).is_integer():
        return str(int(v))
    return repr(float(v))


def json_num(v):
    if isinstance(v, float) and not math.isfinite(v):
        return str(v).replace("nan", "NaN").replace("inf", "Infinity")
    return v


def api_valid(x, y, w, h):
    # ColourSampler's own rule before any crop: magick would read a 0 width as the full width (and fail on NaN)
    if not all(math.isfinite(v) for v in (x, y, w, h)):
        return False
    return math.floor(w + 0.5) > 0 and math.floor(h + 0.5) > 0


def pipeline(path, x, y, w, h):
    geometry = f"{js_num(w)}x{js_num(h)}+{js_num(x)}+{js_num(y)}"
    cmd = ["bash", "-c", 'magick "$1" +repage -crop "$2" png:- | "$3"', "_", str(path), geometry, str(TEXT_COLOR)]
    p = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if "does not contain image" in p.stderr or p.returncode != 0 or not p.stdout.strip():
        return None
    out = json.loads(p.stdout)
    if "error" in out:
        return None
    return out


def make_expected():
    fixtures = []
    for name, rects in RECTS.items():
        entries = []
        for x, y, w, h in rects:
            e = {"x": json_num(x), "y": json_num(y), "width": json_num(w), "height": json_num(h)}
            res = pipeline(FIXTURES / name, x, y, w, h) if api_valid(x, y, w, h) else None
            if res is None:
                e.update(valid=False, background="", text="")
            else:
                e.update(valid=True, background=res["background"], text=res["text"])
            entries.append(e)
        fixtures.append({"file": name, "rects": entries})
    doc = {
        "note": "Generated by generate.py from magick | text-color-venv.sh; do not edit by hand.",
        "fixtures": fixtures,
    }
    (HERE / "expected.json").write_text(json.dumps(doc, indent=1) + "\n")


def make_big(out_png, out_rects, w, h):
    # A large synthetic page with 30 text lines in a 3x10 grid, for timing only (never committed). The size comes
    # from the command line; it needs room for the grid (about 2500x1400 or more).
    rng = np.random.default_rng(7)
    base = h_gradient(w, h, (30, 34, 48), (70, 90, 120))
    a = np.clip(base + rng.integers(-4, 5, size=base.shape), 0, 255).astype(np.uint8)
    img = Image.fromarray(a, "RGB")
    rects = []
    for i in range(30):
        col, row = i % 3, i // 3
        x, y = 60 + col * 820, 60 + row * 135
        draw_lines(img, [f"{WORDS[i % len(WORDS)]} {i:02d} " * 3], (235, 235, 225), 34, start=(x, y))
        rects.append({"x": x - 6, "y": y - 4, "width": 760, "height": 52})
    img.save(out_png)
    Path(out_rects).write_text(json.dumps(rects))


def main():
    if len(sys.argv) == 6 and sys.argv[1] == "--big":
        make_big(sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5]))
        return
    if not os.environ.get("ILLOGICAL_IMPULSE_VIRTUAL_ENV"):
        sys.exit("ILLOGICAL_IMPULSE_VIRTUAL_ENV is not set (text-color-venv.sh needs it)")
    make_fixtures()
    make_expected()
    for f in sorted(FIXTURES.iterdir()):
        print(f"{f.name}: {f.stat().st_size} bytes")


if __name__ == "__main__":
    main()
