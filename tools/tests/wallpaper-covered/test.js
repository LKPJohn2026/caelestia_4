#!/usr/bin/env node
// caelestia4: coverage.js (usableArea, coveredFraction, windowBox) on made-up monitors and windows, and the wiring in
// Hypr.qml / Wallpapers.qml. Prints "ok: ..." lines; exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const II = path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/adapters");
const read = f => fs.readFileSync(path.join(II, f), "utf8");
const src = read("coverage.js");
assert.ok(src.startsWith(".pragma library\n"), "coverage.js is a .pragma library");
// QML's JavaScript engine (V4) lacks some newer Array methods: none of them here
for (const m of ["flatMap", ".flat(", ".at(", "findLast", "toSorted", "structuredClone"])
    assert.ok(!src.split("\n").filter(l => !/^\s*\/\//.test(l)).join("\n").includes(m), `coverage.js uses ${m}`);
const C = new Function(src.replace(/^\.pragma library\s*/, "") + "\nreturn { usableArea, coveredFraction, windowBox };")();
const ok = name => console.log("ok: " + name);
const near = (a, b) => Math.abs(a - b) < 1e-9;

// a made-up 2000x1000 monitor at scale 1, a 50 px bar on the left
const mon = { x: 0, y: 0, width: 2000, height: 1000, scale: 1, transform: 0, reserved: [50, 0, 0, 0] };
const area = C.usableArea(mon);
assert.deepStrictEqual(area, { x: 50, y: 0, w: 1950, h: 1000 });
ok("usable area leaves out the reserved bar");
assert.deepStrictEqual(C.usableArea({ ...mon, scale: 2, reserved: [0, 0, 0, 0] }), { x: 0, y: 0, w: 1000, h: 500 });
ok("scale divides the pixel size");
assert.deepStrictEqual(C.usableArea({ ...mon, transform: 1, reserved: [0, 0, 0, 0] }), { x: 0, y: 0, w: 1000, h: 2000 });
ok("a monitor turned 90 degrees swaps its sides");
assert.strictEqual(C.usableArea({ ...mon, scale: 0 }), null);
assert.strictEqual(C.usableArea(null), null);
ok("no usable area without a box");

const gap = 5;
const left = { x: 50 + gap, y: gap, w: 975 - 2 * gap, h: 1000 - 2 * gap };
const right = { x: 50 + 975 + gap, y: gap, w: 975 - 2 * gap, h: 1000 - 2 * gap };
const two = C.coveredFraction(area, [left, right]);
assert.ok(two >= 0.9 && two < 1, `two tiles side by side cover ${two}`);
ok(`two tiles side by side with 5 px gaps cover ${(two * 100).toFixed(1)}% (>= 90%)`);
const one = C.coveredFraction(area, [{ x: 50 + gap, y: gap, w: 1950 - 2 * gap, h: 1000 - 2 * gap }]);
assert.ok(one >= 0.9, "a lone tile covers");
ok("a lone tile (or a maximized window) covers");
const small = C.coveredFraction(area, [{ x: 600, y: 300, w: 800, h: 400 }]);
assert.ok(near(small, (800 * 400) / (1950 * 1000)) && small < 0.9);
ok("a small floating window doesn't");
assert.ok(near(C.coveredFraction(area, [left, left, left]), C.coveredFraction(area, [left])));
ok("overlapping windows count once");
assert.ok(near(C.coveredFraction(area, [{ x: -500, y: -500, w: 5000, h: 5000 }]), 1));
ok("a window bigger than the screen is clipped to it (1)");
assert.strictEqual(C.coveredFraction(area, [{ x: 3000, y: 0, w: 500, h: 500 }]), 0);
assert.strictEqual(C.coveredFraction(area, []), 0);
assert.strictEqual(C.coveredFraction(null, [left]), 0);
ok("windows elsewhere, none, or no area: 0");
// an L of three windows leaving a hole in the corner
const lShape = C.coveredFraction(area, [
    { x: 50, y: 0, w: 1950, h: 500 }, { x: 50, y: 500, w: 975, h: 500 }]);
assert.ok(near(lShape, 0.75));
ok("an L shape leaving a quarter: 75%");

assert.deepStrictEqual(C.windowBox({ at: [10, 20], size: [300, 400], mapped: true, hidden: false }), { x: 10, y: 20, w: 300, h: 400 });
// as the shell sees lastIpcObject's lists: Qt sequences, with a length and indexes but not JS arrays
const seq = (...v) => { const o = { length: v.length }; v.forEach((x, i) => { o[i] = x; }); return o; };
assert.ok(!Array.isArray(seq(1, 2)));
assert.deepStrictEqual(C.windowBox({ at: seq(10, 20), size: seq(300, 400) }), { x: 10, y: 20, w: 300, h: 400 });
assert.deepStrictEqual(C.usableArea({ ...mon, reserved: seq(50, 0, 0, 0) }), area);
ok("lists that are Qt sequences, not JS arrays, are read too");
assert.strictEqual(C.windowBox({ at: [0, 0], size: [10, 10], hidden: true }), null);
assert.strictEqual(C.windowBox({ at: [0, 0], size: [10, 10], mapped: false }), null);
assert.strictEqual(C.windowBox({}), null);
ok("windowBox: a drawn window's box; a hidden group tab, an unmapped window or no geometry: none");

const hypr = read("Hypr.qml"), walls = read("Wallpapers.qml");
assert.ok(/^import "coverage\.js" as Coverage$/m.test(hypr));
assert.ok(/function wallpaperCovered\(mon: HyprlandMonitor\): bool/.test(hypr));
assert.ok(/hasFullscreenWindow\(mon\)/.test(hypr.slice(hypr.indexOf("function wallpaperCovered"))));
assert.ok(/coveredThreshold: 0\.9/.test(hypr));
ok("Hypr.wallpaperCovered: fullscreen, or 90% covered (coverage.js)");
assert.ok(walls.includes("return Hypr.wallpaperCovered(Hypr.monitorFor(modelData));"));
ok("the auto-pause uses it per screen");
