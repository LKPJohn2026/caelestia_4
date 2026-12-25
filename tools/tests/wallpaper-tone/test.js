#!/usr/bin/env node
// caelestia4: wallpaperTone.js on made-up brightness maps. Prints "ok: ..." lines; exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const II = path.join(__dirname, "../../../dots/.config/quickshell/ii");
const src = fs.readFileSync(path.join(II, "services/wallpaperTone.js"), "utf8");
assert.ok(src.startsWith(".pragma library\n"), "wallpaperTone.js is a .pragma library");
const Tone = new Function(src.replace(/^\.pragma library\s*/, "")
    + "\nreturn { TARGET, luminance, hslLuminance, contrast, patch, hides, hidesOne, over, sideFor, ink, keepOrInk };")();
const ok = name => console.log("ok: " + name);
const near = (a, b, by) => assert.ok(Math.abs(a - b) <= (by ?? 1e-9), `${a} is not ${b}`);

// A map from f(column, row), as shares of the picture (the middle of the cell)
const map = (width, height, cols, rows, f) => {
    const grid = { width, height, cols, rows, mean: [], low: [], high: [] };
    for (let r = 0; r < rows; r++)
        for (let c = 0; c < cols; c++) {
            const v = f((c + 0.5) / cols, (r + 0.5) / rows);
            grid.mean.push(v); grid.low.push(v); grid.high.push(v);
        }
    return grid;
};
const even = v => ({ mean: v, low: v, high: v, typical: v });
// what patch() gives, against that (typical goes through a logarithm and back)
const isEven = (p, v) => { for (const k of ["mean", "low", "high", "typical"]) near(p[k], v); };
const START = { light: 0.8, dark: 0.12 }; // AbstractBackgroundWidget.qml's

// ---- Brightness and contrast
near(Tone.contrast(Tone.luminance(0, 0, 0), Tone.luminance(1, 1, 1)), 21);
near(Tone.contrast(Tone.luminance(1, 1, 1), Tone.luminance(0, 0, 0)), 21);
near(Tone.contrast(0.3, 0.3), 1);
near(Tone.contrast(1, Tone.luminance(0x76 / 255, 0x76 / 255, 0x76 / 255)), 4.54, 0.005); // WCAG's well-known grey
near(Tone.contrast(1, Tone.luminance(1, 0, 0)), 4, 0.002);
near(Tone.contrast(1, Tone.luminance(0, 0, 1)), 8.59, 0.005);
ok("contrast of known pairs");
near(Tone.hslLuminance(1 / 6, 1, 0.5), Tone.luminance(1, 1, 0));
near(Tone.hslLuminance(2 / 3, 1, 0.5), Tone.luminance(0, 0, 1));
near(Tone.hslLuminance(0, 0.5, 0.25), Tone.luminance(0.375, 0.125, 0.125));
near(Tone.hslLuminance(-1, 0, 0.4), Tone.luminance(0.4, 0.4, 0.4)); // Qt gives a grey the hue -1
ok("hue, saturation and lightness to luminance");

// ---- What is under a rectangle. A square picture, left half black, right half white
const halves = map(100, 100, 64, 64, x => x < 0.5 ? 0 : 1);
let p = Tone.patch(halves, 200, 100, 0, 0, 100, 100); // a box twice as wide: cropped at the top and bottom
isEven(p, 0);
isEven(Tone.patch(halves, 200, 100, 100, 0, 100, 100), 1);
p = Tone.patch(halves, 200, 100, 50, 20, 100, 50);
near(p.mean, 0.5); near(p.low, 0); near(p.high, 1);
p = Tone.patch(halves, 200, 100, 75, 20, 100, 50); // a quarter on the black
near(p.mean, 0.75);
ok("a box wider than the picture");
const stacked = map(100, 100, 64, 64, (x, y) => y < 0.25 ? 1 : x < 0.5 ? 0 : 0.5);
// a box 100 x 200: the picture is drawn at 200 x 200, its middle 100 shows; the white strip is the top 50
isEven(Tone.patch(stacked, 100, 200, 0, 0, 100, 50), 1);
isEven(Tone.patch(stacked, 100, 200, 0, 50, 50, 150), 0);
isEven(Tone.patch(stacked, 100, 200, 50, 50, 50, 150), 0.5);
const thirds = map(300, 100, 63, 21, x => x < 1 / 3 ? 0 : x < 2 / 3 ? 0.5 : 1);
isEven(Tone.patch(thirds, 100, 100, 0, 0, 100, 100), 0.5);
ok("a box taller than the picture, and a wide picture: only the middle shows");
isEven(Tone.patch(halves, 200, 100, -500, 0, 100, 100), 0);
isEven(Tone.patch(halves, 200, 100, 150, 50, 900, 900), 1);
isEven(Tone.patch(halves, 200, 100, 150, 50, 0, 0), 1);
isEven(Tone.patch(halves, 200, 100, 200, 100, 0, 0), 1);
ok("a rectangle past the edge, or without a size");
assert.strictEqual(Tone.patch(null, 200, 100, 0, 0, 10, 10), null);
assert.strictEqual(Tone.patch(undefined, 200, 100, 0, 0, 10, 10), null);
assert.strictEqual(Tone.patch(halves, 0, 100, 0, 0, 10, 10), null);
assert.strictEqual(Tone.patch(halves, 200, 100, NaN, 0, 10, 10), null);
ok("no map, no box or no place yet: null");
const stars = map(100, 100, 50, 50, (x, y) => x > 0.95 && y > 0.5 ? 1 : 0.01);
p = Tone.patch(stars, 100, 100, 0, 0, 100, 100);
near(p.high, 0.01);
assert.ok(p.mean > 0.02);
ok("a small bright corner doesn't make the patch a mixed one");

// ---- The ink
const reached = (ink, h, s, patch) => {
    const l = Tone.hslLuminance(h, s, ink.lightness);
    return ink.side === "light" ? (l + 0.05) / (patch.high + 0.05) : (patch.low + 0.05) / (l + 0.05);
};
for (const [h, s] of [[0.6, 0.8], [1 / 6, 1], [2 / 3, 1], [0, 1], [-1, 0]])
    for (let i = 0; i <= 100; i++) {
        const ink = Tone.ink(h, s, START, even(i / 100), Tone.TARGET, "");
        assert.strictEqual(ink.halo, false, `halo on an even ${i / 100}`);
        assert.ok(reached(ink, h, s, even(i / 100)) >= 4.5, `hue ${h} on ${i / 100}: ${JSON.stringify(ink)}`);
    }
ok("every even background gets an ink with 4.5, whatever the hue");
assert.deepStrictEqual(Tone.ink(0.6, 0.8, START, even(0.01), Tone.TARGET, ""), { side: "light", lightness: 0.8, halo: false });
assert.deepStrictEqual(Tone.ink(0.6, 0.8, START, even(0.9), Tone.TARGET, ""), { side: "dark", lightness: 0.12, halo: false });
ok("a dark or bright background: the lightness text always had");
let ink = Tone.ink(2 / 3, 1, START, even(0.13), Tone.TARGET, "");
assert.ok(ink.lightness > 0.8 && ink.lightness < 1);
near(reached(ink, 2 / 3, 1, even(0.13)), 4.5, 0.03);
ok("in between: only as far as it has to go");
const board = map(100, 100, 50, 50, (x, y) => (Math.floor(x * 50) + Math.floor(y * 50)) % 2);
ink = Tone.ink(0.6, 0.8, START, Tone.patch(board, 100, 100, 10, 10, 50, 50), Tone.TARGET, "");
assert.ok(ink.halo && (ink.lightness === 0 || ink.lightness === 1), JSON.stringify(ink));
ok("a checkerboard: black or white, and it asks for a halo");

const mostly = share => Tone.patch(map(100, 100, 50, 50, x => x < share ? 0.01 : 0.9), 100, 100, 0, 0, 100, 100);
assert.strictEqual(Tone.ink(0.6, 0.8, START, mostly(0.7), Tone.TARGET, "").side, "light");
assert.strictEqual(Tone.ink(0.6, 0.8, START, mostly(0.3), Tone.TARGET, "").side, "dark");
assert.ok(mostly(0.7).mean > 0.18 && Tone.ink(0.6, 0.8, START, mostly(0.7), Tone.TARGET, "").halo);
ok("too mixed: the side that is right for most of it");

// The fault this replaced: the ink was chosen for the calmest corner of the picture, not for the place of the widget
const window_ = map(1600, 900, 64, 36, (x, y) => x > 0.6 && y < 0.4 ? 1 : 0.005);
const onWhite = Tone.ink(0.6, 0.8, START, Tone.patch(window_, 1920, 1080, 1300, 50, 400, 200), Tone.TARGET, "");
const onDark = Tone.ink(0.6, 0.8, START, Tone.patch(window_, 1920, 1080, 100, 700, 400, 200), Tone.TARGET, "");
assert.strictEqual(onWhite.side, "dark");
assert.strictEqual(onDark.side, "light");
ok("a dark picture with a white block: dark ink on the block, light ink beside it");

// Dragged over the brightness where both do equally well (0.179)
for (const v of [0.17, 0.179, 0.19]) {
    assert.strictEqual(Tone.sideFor(even(v), "light"), "light");
    assert.strictEqual(Tone.sideFor(even(v), "dark"), "dark");
}
assert.strictEqual(Tone.sideFor(even(0.17), ""), "light");
assert.strictEqual(Tone.sideFor(even(0.19), ""), "dark");
assert.strictEqual(Tone.sideFor(even(0.3), "light"), "dark");
assert.strictEqual(Tone.sideFor(even(0.1), "dark"), "light");
ok("text being dragged keeps its side until the other is clearly better");

// ---- Colours of their own
assert.deepStrictEqual(Tone.keepOrInk(0.6, 0.8, 0.77, even(0.02), 4.5), { keep: true, side: "light", lightness: 0.77, halo: false });
assert.deepStrictEqual(Tone.keepOrInk(0.6, 0.8, 0.3, even(0.95), 4.5), { keep: true, side: "dark", lightness: 0.3, halo: false });
ok("a colour that can be read stays exactly as it is");
ink = Tone.keepOrInk(0.6, 0.8, 0.77, even(0.9), 4.5);
assert.ok(!ink.keep && ink.side === "dark" && ink.lightness < 0.77 && ink.lightness > 0.12, JSON.stringify(ink));
near(reached(ink, 0.6, 0.8, even(0.9)), 4.5, 0.05);
assert.ok(Tone.keepOrInk(0.6, 0.8, 0.77, { mean: 0.5, low: 0, high: 1, typical: 0.2 }, 4.5).halo);
ok("one that can't changes just enough");

// ---- Through a card
for (const k of ["mean", "low", "high", "typical"])
    near(Tone.over(even(0.5), 0.02, 0)[k], 0.5, 1e-6);
near(Tone.over({ mean: 0.5, low: 0, high: 1, typical: 0.2 }, 0.02, 1).high, 0.02, 1e-6);
// white behind a black card of 70 %: the screen shows the grey 0.3
near(Tone.over(even(1), 0, 0.7).mean, Tone.luminance(0.3, 0.3, 0.3), 1e-6);
ok("a see-through card in front of the picture");

// ---- Something in front of the text (the clock behind the wallpaper's subject, services/SubjectCut.qml): on the left
// 0.4 of the picture, in cells of another size than the map's
const cover = (width, height, f) => ({ width, height, cols: 32, rows: 32, cells: map(width, height, 32, 32, f).mean });
const left = cover(1600, 900, x => x < 0.4 ? 100 : 0);
near(Tone.hides(left, 160, 90, 0, 0, 160, 90), 0.4, 0.02);
near(Tone.hides(left, 160, 90, 32, 20, 64, 40), 0.5, 0.03);
near(Tone.hides(left, 160, 90, 100, 20, 60, 40), 0);
near(Tone.hides(left, 100, 100, 0, 0, 50, 100), (0.4 - 0.21875) / (0.5 - 0.21875), 0.05); // the picture's sides cut off
near(Tone.hides(null, 160, 90, 0, 0, 160, 90), 0);
ok("the share of a clock that the subject would hide");

const dusk = map(1600, 900, 64, 36, x => x < 0.4 ? 0.002 : 0.9);
p = Tone.patch(dusk, 160, 90, 32, 20, 64, 40);
assert.ok(Tone.ink(0.6, 0.8, START, p, Tone.TARGET, "").halo, "both parts seen: too mixed");
p = Tone.patch(dusk, 160, 90, 32, 20, 64, 40, left);
isEven(p, 0.9);
ink = Tone.ink(0.6, 0.8, START, p, Tone.TARGET, "");
assert.ok(ink.side === "dark" && !ink.halo, JSON.stringify(ink));
ok("what is hidden doesn't count for the ink");
// a cell it only touches holds the brightness of both
isEven(Tone.patch(map(1600, 900, 64, 36, x => x < 0.45 ? 0.002 : 0.9), 160, 90, 32, 20, 64, 40, cover(1600, 900, x => x < 0.4 ? 100 : x < 0.46 ? 20 : 0)), 0.9);
// hidden as good as whole: all of it counts, as without
assert.deepStrictEqual(Tone.patch(dusk, 160, 90, 32, 20, 64, 40, cover(1600, 900, () => 100)), Tone.patch(dusk, 160, 90, 32, 20, 64, 40));
ok("a cell it touches doesn't either, unless nothing would be left");

// ---- What a cover can hide of one digit of a time
near(Tone.hidesOne(left, 160, 90, 24, 20, 80, 40, 5), 1, 0.001); // the first two of five, though it is half of them all
near(Tone.hidesOne(left, 160, 90, 60, 20, 80, 40, 5), 0.3125); // the start of the first, to the end of the cells it covers
near(Tone.hidesOne(left, 160, 90, 80, 20, 60, 40, 5), 0);
near(Tone.hidesOne(cover(1600, 900, (x, y) => y > 0.5 ? 100 : 0), 160, 90, 40, 20, 80, 40, 5), 0.375, 0.02); // from below
// a digit much smaller than a cell of the grid can be gone altogether where a third of the cell is covered
near(Tone.hidesOne(cover(1600, 900, () => 33), 160, 90, 41, 21, 1, 1, 1), 1);
near(Tone.hidesOne(cover(1600, 900, () => 0), 160, 90, 41, 21, 1, 1, 1), 0);
near(Tone.hidesOne(left, 160, 90, -50, 20, 40, 40, 2), 0); // beside the screen
near(Tone.hidesOne(null, 160, 90, 0, 0, 160, 90, 5), 0);
ok("the most the subject can hide of one digit");
