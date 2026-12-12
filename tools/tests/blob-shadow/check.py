#!/usr/bin/env python3
"""Checks the blob-shadow render test's PNGs (run.sh renders them; stdlib only, run with python3 -I).

Scenes: A new SDF shadow, B old layer + MultiEffect, B85 B at opacity 0.85, C A with shadow alpha 0.35, D A in a plain
layer at opacity 0.85, E shadow off, F A changed to alpha 0.35 after it was drawn (equals C); optionally base/B and base/E rendered with main's plugin. Distances are measured
from the analytic shapes in layout.json (canvas coordinates, logical px, scale 1). Tolerances: U3's measured noise
floor (0.026 on straight edges) plus 8-bit quantisation. Prints "ok: ..." per check, or "FAIL: ..." with the worst
pixel (canvas coordinates), the expected and the actual alpha and the scene; exits 1 when any check failed.
"""
import argparse
import json
import math
import os
import struct
import sys
import zlib

STEP = 1.0 / 255.0
SURFACE = (0x30, 0x70, 0xC0)
REACH = 16.0
SMOOTHING = 20.0


def read_png(path):
    """8-bit RGBA or RGB non-interlaced PNG -> (w, h, rows of [r, g, b, a] tuples as flat lists)."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path}: not a PNG")
    pos, idat, w = 8, [], None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            w, h, depth, ctype, _, _, interlace = struct.unpack(">IIBBBBB", body)
            if depth != 8 or ctype not in (2, 6) or interlace:
                raise ValueError(f"{path}: unsupported PNG (depth {depth}, type {ctype}, interlace {interlace})")
            bpp = 4 if ctype == 6 else 3
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    raw = zlib.decompress(b"".join(idat))
    stride = w * bpp
    prev = bytearray(stride)
    px = []
    i = 0
    for _ in range(h):
        ft = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if ft == 1:
                line[x] = (line[x] + a) & 255
            elif ft == 2:
                line[x] = (line[x] + b) & 255
            elif ft == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 255
            elif ft == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        if bpp == 3:
            row = bytearray()
            for x in range(w):
                row += line[x * 3:x * 3 + 3] + b"\xff"
            px.append(row)
        else:
            px.append(line)
        prev = line
    return w, h, px


class Img:
    def __init__(self, name, path):
        self.name = name
        self.w, self.h, self.px = read_png(path)

    def a(self, x, y):
        return self.px[y][x * 4 + 3] / 255.0

    def rgba(self, x, y):
        return tuple(self.px[y][x * 4:x * 4 + 4])


def sd_round_box(px, py, cx, cy, hw, hh, r):
    """Signed distance to a box with per-corner radii r = (tr, br, bl, tl), y down (as in blob.frag)."""
    qx, qy = px - cx, py - cy
    if qx > 0:
        rr = r[1] if qy > 0 else r[0]
    else:
        rr = r[2] if qy > 0 else r[3]
    dx, dy = abs(qx) - hw + rr, abs(qy) - hh + rr
    return min(max(dx, dy), 0.0) + math.hypot(max(dx, 0.0), max(dy, 0.0)) - rr


class Layout:
    def __init__(self, path):
        with open(path) as f:
            j = json.load(f)
        self.w, self.h = int(j["w"]), int(j["h"])
        fr = j["frame"]
        ins = fr["inset"]
        self.frame = (self.w / 2, self.h / 2, self.w / 2 - ins, self.h / 2 - ins, fr["radius"])
        self.rects = {}
        for r in j["rects"]:
            self.rects[r["name"]] = (r["x"] + r["w"] / 2, r["y"] + r["h"] / 2, r["w"] / 2, r["h"] / 2, tuple(r["r"]))

    def dists(self, x, y):
        """[(distance, shape name)] for the pixel centre, nearest first; the frame is 'frame'."""
        px, py = x + 0.5, y + 0.5
        cx, cy, hw, hh, rad = self.frame
        out = [(-sd_round_box(px, py, cx, cy, hw, hh, (rad,) * 4), "frame")]
        for name, (cx, cy, hw, hh, r) in self.rects.items():
            out.append((sd_round_box(px, py, cx, cy, hw, hh, r), name))
        out.sort()
        return out

    def region(self, x, y, d):
        """'multi' (gap or junction: a second shape within reach + 1.5 x smoothing, since a junction's smooth-min
        fillet reaches up to the smoothing radius out of the corner), 'corner' (convex rect corner), 'concave' (the
        frame's inner corners) or 'edge'."""
        if d[1][0] < REACH + 1.5 * SMOOTHING:
            return "multi"
        dist, name = d[0]
        px, py = x + 0.5, y + 0.5
        if name == "frame":
            cx, cy, hw, hh, rad = self.frame
            qx, qy = abs(px - cx) - hw, abs(py - cy) - hh
            return "concave" if qx > -rad - 2 and qy > -rad - 2 else "edge"
        cx, cy, hw, hh, r = self.rects[name]
        qx, qy = abs(px - cx) - hw, abs(py - cy) - hh
        rr = max(r)
        return "corner" if qx > -rr and qy > -rr else "edge"


class Report:
    def __init__(self):
        self.failed = False

    def result(self, label, worst, tol, info=""):
        """worst = (excess, x, y, expected, actual, scene) or None when no pixel was tested."""
        if worst is None:
            print(f"FAIL: {label}: no pixels tested")
            self.failed = True
        elif worst[0] > tol:
            _, x, y, exp, act, scene = worst
            print(f"FAIL: {label}: worst at ({x},{y}) in {scene}: expected {exp:.4f}, got {act:.4f} (tolerance {tol})")
            self.failed = True
        else:
            _, x, y, exp, act, scene = worst
            print(f"ok: {label} (worst |delta| {worst[0]:.4f} at ({x},{y}), tolerance {tol}){info}")


def worse(cur, cand):
    return cand if cur is None or cand[0] > cur[0] else cur


def load_expected(path):
    rows = []
    with open(path) as f:
        next(f)
        for line in f:
            d, a = line.strip().split(",")
            rows.append((float(d), float(a)))
    return rows


def interp(rows, d):
    for (d0, a0), (d1, a1) in zip(rows, rows[1:]):
        if d0 <= d <= d1:
            return a0 + (a1 - a0) * (d - d0) / (d1 - d0)
    return rows[-1][1]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--png", required=True)
    ap.add_argument("--base")
    ap.add_argument("--expected", required=True)
    args = ap.parse_args()

    L = Layout(os.path.join(args.png, "layout.json"))
    S = {n: Img(n, os.path.join(args.png, n + ".png")) for n in ("A", "B", "B85", "C", "D", "E")}
    for img in S.values():
        if (img.w, img.h) != (L.w, L.h):
            print(f"FAIL: {img.name}.png is {img.w}x{img.h}, the layout is {L.w}x{L.h}")
            return 1
    A, B, B85, C, D, E = (S[n] for n in ("A", "B", "B85", "C", "D", "E"))
    rep = Report()

    # Per-pixel geometry, computed once
    geo = [[L.dists(x, y) for x in range(L.w)] for y in range(L.h)]

    # 1. Straight-edge profile of the free rect against the measured MultiEffect profile. From d = 1.5: the blob's own
    # AA ramp is 2 px wide (smoothstep(-fwidth, fwidth)), so at d = 0.5 the fill itself adds ~0.16 that the measured
    # (1 px AA) Rectangle did not have; check 2 covers d = 0.5 against the same blobs under MultiEffect
    exp_rows = load_expected(args.expected)
    cx, cy, hw, hh, _ = L.rects["free"]
    worst = None
    for k in range(1, 15):
        d = k + 0.5
        for off in (-2, -1, 0, 1, 2):
            pts = [(int(cx + hw + d), int(cy) + off), (int(cx - hw - d), int(cy) + off),
                   (int(cx) + off, int(cy + hh + d)), (int(cx) + off, int(cy - hh - d))]
            for x, y in pts:
                e = interp(exp_rows, d)
                worst = worse(worst, (abs(A.a(x, y) - e), x, y, e, A.a(x, y), "A"))
    rep.result("1 edge profile of A vs measured MultiEffect, d 1.5..14.5", worst, 0.035)

    # 2. A against B per pixel, by region, wherever the fill is absent (E alpha 0, so d >= ~1). One-sided
    # (A <= B + 0.05; a double shadow would break it) in gaps, seams and junctions and at the frame's concave inner
    # corners: there MultiEffect adds the blur of both edges while the SDF shadow follows the nearest one, so A is
    # lighter (the lightest delta is printed). The fill's own AA ring (0 < E < 1, both sides of the edge) is compared
    # separately, a little looser: the fill there is main's (each node keeps its old quad and old rect list for the
    # fill), but the shadow under a partial fill is weighted (1-c)^2 and MultiEffect's blur of a junction's two edges
    # is heavier than the nearest-edge shadow (one-sided in junctions). A node blending its partial fill where it did
    # not before (on the area its quad grew by the reach) would make A darker by up to ~0.19 and fail it
    tol2 = {"edge": 0.04, "corner": 0.10, "concave": 0.05, "multi": 0.05, "ring": 0.06}
    one_sided = ("concave", "multi")
    labels = {"edge": "straight edges", "corner": "convex corners", "concave": "frame inner corners (one-sided)",
              "multi": "gaps/seams/junctions (one-sided)", "ring": "the fill's AA ring (0 < E < 1; one-sided in junctions)"}

    # Lower bound for the one-sided regions (and the ring, which is one-sided in junctions): the one-sided test only
    # catches a double shadow, so without a floor a smooth loss of the junction or gap shadow would pass. The floors
    # sit a little past the measured worst (multi -0.102 at the excluded pair's frame fillet, ring -0.098, concave
    # -0.051), scaled by the layer opacity for the translucent scene
    floor2 = {"concave": -0.08, "multi": -0.12, "ring": -0.12}

    def compare(new, ref, tag, k=1.0):
        w2 = {r: None for r in tol2}
        low = {r: 0.0 for r in tol2}
        lowat = {r: None for r in tol2}
        for y in range(L.h):
            for x in range(L.w):
                d = geo[y][x]
                e = E.a(x, y)
                ring = 0 < e < 1 and d[0][0] > -2.0
                if not ring and (d[0][0] < 0.5 or e > 0):
                    continue
                under = L.region(x, y, d)
                reg = "ring" if ring else under
                an, ar = new.a(x, y), ref.a(x, y)
                if an - ar < low[reg]:
                    low[reg] = an - ar
                    lowat[reg] = (x, y, ar, an)
                dev = an - ar if under in one_sided else abs(an - ar)
                w2[reg] = worse(w2[reg], (dev, x, y, ar, an, new.name))
        for reg, w in w2.items():
            rep.result(f"2{tag} {new.name} vs {ref.name}, {labels[reg]}", w, tol2[reg],
                       f"; most negative A-B {low[reg]:+.4f}")
        for reg, fl in floor2.items():
            fl *= k
            if lowat[reg] is None:
                # nothing lighter than the reference in this region: the floor holds trivially
                print(f"ok: 2{tag} {new.name} vs {ref.name}, {labels[reg]}: no lighter pixel (floor {fl:+.4f})")
                continue
            x, y, ar, an = lowat[reg]
            # excess over the floor; 0 when the most negative delta stays above it
            rep.result(f"2{tag} {new.name} vs {ref.name}, {labels[reg]}: lightest delta {low[reg]:+.4f} vs floor "
                       f"{fl:+.4f}", (max(0.0, fl - low[reg]), x, y, ar, an, new.name), 0.0)

    compare(A, B, "")

    # Ownership boundaries: a node disagreement shows as a one-pixel hole or a double shadow. Everywhere outside the
    # fill (d >= 2, so the AA ramp's curvature is out), no pixel may differ from the mean of its 4 neighbours by more
    # than 0.03 (the profile's own second difference is <= 0.014 there); on scanlines across the rect/frame, rect/rect
    # and junction boundaries, no step between neighbours > 0.06 (d >= 3, past the steep start of the profile)
    def spikes(img):
        worst = None
        for y in range(1, L.h - 1):
            for x in range(1, L.w - 1):
                if any(geo[yy][xx][0][0] < 2.0 or E.a(xx, yy) > 0 for xx, yy in
                       ((x, y), (x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))):
                    continue
                m = (img.a(x - 1, y) + img.a(x + 1, y) + img.a(x, y - 1) + img.a(x, y + 1)) / 4
                worst = worse(worst, (abs(img.a(x, y) - m), x, y, m, img.a(x, y), img.name))
        return worst

    def steps(img):
        worst = None
        fx, fy, fhw, fhh, _ = L.rects["free"]
        p1, p2 = L.rects["pair1"], L.rects["pair2"]
        t = L.rects["touch"]
        ex = L.rects["exA"]
        bottom = int(L.frame[1] + L.frame[3])  # the frame's inner bottom edge
        right = int(L.frame[0] + L.frame[2])
        lines = [("h", int(fy), 0, int(fx - fhw)),  # free rect left edge to the frame
                 ("v", int(fx), 0, int(fy - fhh)),  # free rect top edge to the frame
                 ("h", int(p1[1]), int(p1[0] + p1[2]), int(p2[0] - p2[2])),  # between the pair
                 ("h", int(p1[1] + p1[3] + 8), int(p1[0]), int(p2[0])),  # below the pair, across the midline
                 ("h", bottom - 6, int(t[0] - t[2]) - 40, int(t[0] - t[2])),  # rect/frame junction, left of touch
                 ("h", bottom - 6, int(t[0] + t[2]), int(t[0] + t[2]) + 40),  # and right of it
                 ("v", right - 6, int(ex[1] - ex[3]) - 40, int(ex[1] - ex[3])),  # above exA, along the right frame
                 ("h", int(ex[1] + ex[3]) - 3, int(p2[0]), L.w - 1),  # into the excluded pair's seam
                 ("h", int(ex[1] + ex[3]) + 2, int(p2[0]), L.w - 1)]
        for kind, fixed, a0, a1 in lines:
            for t0 in range(max(0, a0), a1):
                x0, y0, x1, y1 = (t0, fixed, t0 + 1, fixed) if kind == "h" else (fixed, t0, fixed, t0 + 1)
                if min(geo[y0][x0][0][0], geo[y1][x1][0][0]) < 3.0 or E.a(x0, y0) > 0 or E.a(x1, y1) > 0:
                    continue
                worst = worse(worst, (abs(img.a(x1, y1) - img.a(x0, y0)), x1, y1, img.a(x0, y0), img.a(x1, y1), img.name))
        return worst

    for img in (A, D):
        rep.result(f"2 {img.name}: no one-pixel hole or double shadow outside the fill", spikes(img), 0.03)
        rep.result(f"2 {img.name}: no step across ownership boundaries", steps(img), 0.06)

    # 3. Nothing past the reach
    for img in (A, C, D):
        worst = None
        for y in range(L.h):
            for x in range(L.w):
                if geo[y][x][0][0] >= 17.0 and E.a(x, y) == 0:
                    worst = worse(worst, (img.a(x, y), x, y, 0.0, img.a(x, y), img.name))
        rep.result(f"3 {img.name} alpha <= 1/255 at d >= 17", worst, STEP + 1e-6)

    # 4. Inside (>= 2 px deep): the surface exactly, the shadow hidden, A == E
    wa = we = None
    for y in range(L.h):
        for x in range(L.w):
            if geo[y][x][0][0] > -2.0:
                continue
            r, g, b, a = A.rgba(x, y)
            dev = max(abs(r - SURFACE[0]), abs(g - SURFACE[1]), abs(b - SURFACE[2]), 255 - a) / 255.0
            wa = worse(wa, (dev, x, y, 1.0, a / 255.0, "A"))
            dev = max(abs(p - q) for p, q in zip(A.rgba(x, y), E.rgba(x, y))) / 255.0
            we = worse(we, (dev, x, y, E.a(x, y), A.a(x, y), "A"))
    rep.result("4 A inside is the surface colour (shadow hidden)", wa, STEP + 1e-6)
    rep.result("4 A inside equals E inside", we, STEP + 1e-6)
    if args.base:
        for n in ("E", "B"):
            mine, base = S[n], Img("base/" + n, os.path.join(args.base, n + ".png"))
            worst = None
            for y in range(L.h):
                for x in range(L.w):
                    dev = max(abs(p - q) for p, q in zip(mine.rgba(x, y), base.rgba(x, y))) / 255.0
                    worst = worse(worst, (dev, x, y, base.a(x, y), mine.a(x, y), n))
            rep.result(f"4 {n} equals main's render (disabled path is the old shader)", worst, STEP + 1e-6)

    # 5. C (shadow alpha 0.35) is 0.35 x A outside. Outside = no fill in E, the AA ramp excluded
    def scaled(img, ref, k, tol, label):
        worst = None
        for y in range(L.h):
            for x in range(L.w):
                if geo[y][x][0][0] < 1.5 or E.a(x, y) > 0:
                    continue
                e = k * ref.a(x, y)
                worst = worse(worst, (abs(img.a(x, y) - e), x, y, e, img.a(x, y), img.name))
        rep.result(label, worst, tol)

    scaled(C, A, 0.35, 0.02, "5 C outside = 0.35 x A outside")
    # F reached alpha 0.35 through a colour-only update (no re-polish): the same pixels as C
    F = Img("F", os.path.join(args.png, "F.png"))
    worst = None
    for y in range(L.h):
        for x in range(L.w):
            dev = max(abs(p - q) for p, q in zip(F.rgba(x, y), C.rgba(x, y))) / 255.0
            worst = worse(worst, (dev, x, y, C.a(x, y), F.a(x, y), "F"))
    rep.result("5 F (alpha changed after drawing) equals C", worst, STEP + 1e-6)

    # 6. D: inside 0.85 x surface, no darkening; outside 0.85 x A; D vs B85 like check 2
    worst = None
    for y in range(L.h):
        for x in range(L.w):
            if geo[y][x][0][0] > -2.0:
                continue
            r, g, b, a = D.rgba(x, y)  # straight (non-premultiplied) in the PNG
            # the colour against E's (the fill without a shadow, equal to main's): main's own fill has 1/255 dips where
            # two nodes' edges meet inside a shape (the frame's inner edge through a panel), and the layer's 0.85
            # composite can round such a dip one more step, in main's B85 as well
            er, eg, eb, _ = E.rgba(x, y)
            dev = max(abs(a / 255.0 - 0.85), max(abs(r - er), abs(g - eg), abs(b - eb)) / 255.0)
            worst = worse(worst, (dev, x, y, 0.85, a / 255.0, "D"))
    rep.result("6 D inside = 0.85 x surface (E's colour), no darkening", worst, 1.5 * STEP)
    scaled(D, A, 0.85, 0.03, "6 D outside = 0.85 x A outside")
    compare(D, B85, " (translucent)", 0.85)

    # 7. E: no shadow anywhere: every pixel with alpha lies within the fill's AA ramp
    near = [[False] * L.w for _ in range(L.h)]
    for y in range(L.h):
        for x in range(L.w):
            if E.a(x, y) >= 0.5:
                for yy in range(max(0, y - 2), min(L.h, y + 3)):
                    for xx in range(max(0, x - 2), min(L.w, x + 3)):
                        near[yy][xx] = True
    worst = None
    for y in range(L.h):
        for x in range(L.w):
            if not near[y][x]:
                worst = worse(worst, (E.a(x, y), x, y, 0.0, E.a(x, y), "E"))
    rep.result("7 E has no shadow (alpha 0 beyond the AA ramp)", worst, 0.0)

    return 1 if rep.failed else 0


if __name__ == "__main__":
    sys.exit(main())
