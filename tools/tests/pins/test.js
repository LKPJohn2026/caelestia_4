#!/usr/bin/env node
// caelestia4: pins.js on made-up pictures and screens. Prints "ok: ..." lines; exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const src = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/shot/pins.js"), "utf8");
assert.ok(src.startsWith(".pragma library\n"), "pins.js is a .pragma library");
const P = new Function(src.replace(/^\.pragma library\s*/, "")
    + "\nreturn { MAX, add, remove, raise, covered, zoomAt, nextFade, fadeBy, onScreen, clampTo, centred, barPlace, dump, parse };")();
const ok = name => console.log("ok: " + name);
const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-6, `${a} is not ${b}`);
const pin = more => ({ pinId: 1, file: "a.png", pxW: 400, pxH: 200, w: 400, h: 200, x: 100, y: 50, zoom: 1, fade: 1, through: false, ...more });
const ids = list => list.map(p => p.pinId).join("");

// Three pins over each other, from the bottom: 1 at (100, 50), 2 at (300, 50), 3 at (300, 150)
const pile = [pin(), pin({ pinId: 2, x: 300 }), pin({ pinId: 3, x: 300, y: 150, w: 200, h: 100, zoom: 2 })];
const top = (x, y, list = pile) => list.filter(p => x >= p.x && y >= p.y && x < p.x + p.w * p.zoom && y < p.y + p.h * p.zoom && !P.covered(list, p.pinId, x, y)).map(p => p.pinId);
assert.deepStrictEqual([top(120, 60), top(310, 60), top(310, 160), top(690, 340)], [[1], [2], [3], [3]]);
assert.deepStrictEqual(top(310, 160, [pile[0], pile[1], { ...pile[2], through: true }]).filter(id => id !== 3), [2]);
ok("where pins overlap one of them takes a click, the one on top, but none that lets clicks through");

// The point of the picture under the pointer, as a part of its width and height
const under = (p, x, y) => [(x - p.x) / (p.w * p.zoom), (y - p.y) / (p.h * p.zoom)];
for (const factor of [1.1, 0.9, 3, 0.2]) {
    let p = pin({ x: -30.5, y: 12.25, zoom: 0.8 });
    const [gx, gy] = [57, 100];
    const before = under(p, gx, gy);
    p = { ...p, ...P.zoomAt(p, factor, gx, gy) };
    near(under(p, gx, gy)[0], before[0]);
    near(under(p, gx, gy)[1], before[1]);
}
ok("zooming keeps the point under the pointer");
assert.strictEqual(P.zoomAt(pin(), 100, 0, 0).zoom, 5);
near(P.zoomAt(pin(), 0.001, 0, 0).zoom, 32 / 200);
near(P.zoomAt(pin({ w: 4000, h: 2000 }), 0.001, 0, 0).zoom, 0.1);
near(P.zoomAt(pin({ w: 90, h: 12 }), 0.5, 0, 0).zoom, 1);
near(P.zoomAt(pin({ w: 90, h: 12, zoom: 3 }), 1 / 3, 0, 0).zoom, 1);
const still = P.zoomAt(pin({ zoom: 5 }), 2, 300, 100);
assert.deepStrictEqual([still.x, still.y], [100, 50]);
ok("not above 5, not below 0.1 or 32 px, but never forced above its own size; at a limit it doesn't move");

assert.deepStrictEqual([1, 0.75, 0.5, 0.25, 0.6, 0.15].map(P.nextFade), [0.75, 0.5, 0.25, 1, 0.5, 1]);
assert.strictEqual(P.fadeBy(0.2, -0.1), 0.15);
assert.strictEqual(P.fadeBy(0.98, 0.05), 1);
assert.strictEqual(P.fadeBy(0.75, -0.05), 0.7);
ok("fade steps and limits");

const three = [pin({ pinId: 1 }), pin({ pinId: 2 }), pin({ pinId: 3 })];
assert.strictEqual(ids(P.raise(three, 1)), "231");
assert.strictEqual(P.raise(three, 3), three);
assert.strictEqual(P.raise(three, 9), three);
assert.strictEqual(ids(P.remove(three, 2)), "13");
assert.strictEqual(ids(three), "123");
let full = [];
for (let i = 0; i < 30; i++)
    full = P.add(full, pin({ pinId: i }));
assert.strictEqual(full.length, P.MAX);
assert.strictEqual(P.MAX, 20);
ok("the order after bringing one to the front, closing one, and a full list");

// Two screens side by side, the second one with another scale, so another size and a lower top
const left = { x: 0, y: 0, w: 1920, h: 1080 };
const right = { x: 1920, y: 200, w: 1280, h: 720 };
assert.ok(P.onScreen(pin(), left) && !P.onScreen(pin(), right));
const across = pin({ x: 1800, y: 300 });
assert.ok(P.onScreen(across, left) && P.onScreen(across, right));
assert.ok(!P.onScreen(pin({ x: 1920, y: 300 }), left));
ok("which screens a picture is on");
assert.deepStrictEqual(P.clampTo(across, [left, right]), { x: 1800, y: 300 });
assert.deepStrictEqual(P.clampTo(pin({ x: 1920 - 48 }), [left]), { x: 1872, y: 50 });
assert.deepStrictEqual(P.clampTo(pin({ x: 2500, y: 300 }), [left]), { x: 1872, y: 300 });
assert.deepStrictEqual(P.clampTo(pin({ x: -900, y: -900 }), [left, right]), { x: 48 - 400, y: 48 - 200 });
assert.deepStrictEqual(P.clampTo(pin({ x: 5000, y: 5000 }), [left, right]), { x: 3200 - 48, y: 920 - 48 });
assert.deepStrictEqual(P.clampTo(pin({ x: 3000, y: 300, zoom: 0.16 }), [left]), { x: 1920 - 48, y: 300 });
assert.deepStrictEqual(P.clampTo(pin({ x: 3000, y: 10, w: 20, h: 20 }), [left]), { x: 1900, y: 10 });
assert.deepStrictEqual(P.clampTo(pin({ x: 5000 }), []), { x: 5000, y: 50 });
ok("48 px stay on a screen, after one has gone too; with no screen nothing moves");

assert.deepStrictEqual(P.centred({ w: 400, h: 200 }, right), { zoom: 1, x: 1920 + 440, y: 200 + 260 });
const big = P.centred({ w: 2560, h: 1440 }, right);
near(big.zoom, 0.45);
near(big.x, 1920 + 64);
ok("a picture without a place: in the middle, at most 90 % of the screen");

const screen = { x: 0, y: 0, w: 1000, h: 600 };
assert.deepStrictEqual(P.barPlace({ x: 100, y: 100, w: 400, h: 300 }, 200, 80, screen), { x: 200, y: 320, inside: true });
assert.deepStrictEqual(P.barPlace({ x: 100, y: 100, w: 40, h: 30 }, 200, 80, screen), { x: 20, y: 130, inside: false });
assert.strictEqual(P.barPlace({ x: 100, y: 550, w: 40, h: 30 }, 200, 80, screen).y, 470);
for (const p of [[-350, 100, 400, 300], [950, 100, 400, 300], [100, 550, 400, 300], [100, -290, 400, 300], [-5, -5, 1010, 610], [990, 590, 30, 30], [0, 0, 30, 600]]) {
    const at = P.barPlace({ x: p[0], y: p[1], w: p[2], h: p[3] }, 200, 80, screen);
    assert.ok(at.x >= 0 && at.x + 200 <= 1000 && at.y >= 0 && at.y + 80 <= 600, `${p}: ${JSON.stringify(at)}`);
}
ok("the buttons: in the picture, else under or above it, always on the screen");

const kept = [pin({ file: "a.png", x: -1.5, fade: 0.7, zoom: 2 }), pin({ file: "b.png", through: true })];
const back = P.parse(P.dump(kept, true));
assert.strictEqual(back.hidden, true);
assert.deepStrictEqual(back.pins.map(p => ({ pinId: 1, ...p })), kept);
ok("what is saved comes back");
for (const text of ["", "{", "null", "[]", "7", "{\"pins\": 3}", "{\"pins\": {\"length\": 2}}", "{\"hidden\": true}"])
    assert.deepStrictEqual(P.parse(text), { hidden: false, pins: [] });
const raw = (key, value) => P.parse(JSON.stringify({ pins: [{ ...pin(), [key]: value }] }));
assert.strictEqual(raw("file", "ok-1_2.png").pins.length, 1);
for (const file of ["../a.png", "/etc/a.png", "a/b.png", "a.png\n", "a b.png", "$(x).png", "a.jpg", "", null, 5, ["a.png"]])
    assert.strictEqual(raw("file", file).pins.length, 0, String(file));
for (const [key, value] of [["x", null], ["x", "1"], ["y", 1e9], ["w", 0], ["h", -5], ["w", 1e9], ["zoom", 0], ["zoom", 50], ["fade", 0], ["fade", 2], ["pxW", 1.5], ["pxH", 0]])
    assert.strictEqual(raw(key, value).pins.length, 0, `${key} ${value}`);
assert.strictEqual(P.parse('{"pins": [{"file": "a.png", "x": NaN}]}').pins.length, 0);
assert.strictEqual(P.parse('{"pins": [null, 3, "x", []]}').pins.length, 0);
assert.strictEqual(raw("through", "yes").pins[0].through, false);
assert.strictEqual(P.parse(JSON.stringify({ pins: Array.from({ length: 1000 }, (_, i) => pin({ file: `${i}.png` })) })).pins.length, 20);
assert.strictEqual(P.parse(JSON.stringify({ pins: [pin(), pin()] })).pins.length, 1);
ok("a damaged or hostile file gives valid pins only: plain names, numbers in range, at most 20, each file once");
