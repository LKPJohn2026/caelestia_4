#!/usr/bin/env node
// caelestia4: strip.js on made-up monitors and windows, and the tile and window geometry of Overview.qml and
// OverviewWindow.qml with it. Prints "ok: ..." lines; exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const DIR = path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/overview");
const read = f => fs.readFileSync(path.join(DIR, f), "utf8");
const src = read("strip.js");
assert.ok(src.startsWith(".pragma library\n"), "strip.js is a .pragma library");
const Strip = new Function(src.replace(/^\.pragma library\s*/, "") + "\nreturn { fit, top };")();
const ok = name => console.log("ok: " + name);
const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-6, `${a} is not ${b}`);

const area = { x: 0, y: 0, w: 1000, h: 500 };
const win = (x, w, more) => ({ x, y: 10, w, h: 480, floating: false, ...more });
const own = { x: 0, width: 1000, wide: false };

assert.deepStrictEqual(Strip.fit(area, []), own);
assert.deepStrictEqual(Strip.fit(area, [win(5, 490), win(505, 490)]), own);
ok("windows on the screen, or none: the monitor's own range");
assert.deepStrictEqual(Strip.fit(area, [win(-2, 1004)]), own);
ok("2 px over the edge are a border, not a column");
assert.deepStrictEqual(Strip.fit(area, [win(5, 490), win(1005, 490)]), { x: 0, width: 1495, wide: true });
assert.deepStrictEqual(Strip.fit(area, [win(-700, 400), win(5, 490)]), { x: -700, width: 1700, wide: true });
assert.deepStrictEqual(Strip.fit(area, [win(-700, 400), win(5, 490), win(1005, 490)]), { x: -700, width: 2195, wide: true });
ok("columns past the right, the left and both edges are in it");
assert.deepStrictEqual(Strip.fit(area, [win(5, 490), win(900, 600, { floating: true })]), own);
ok("a floating window half off the screen changes nothing");
assert.deepStrictEqual(Strip.fit(area, [win(0, 1000), { x: -100000, y: -100000, w: 1, h: 1, floating: false }]), own);
ok("nor does a window Hyprland has parked far away");
const second = { x: 1706.6666666666667, y: 300, w: 1234.5678, h: 500 };
assert.deepStrictEqual(Strip.fit(second, [win(1710, 600, { y: 310 })]), { x: second.x, width: second.w, wide: false });
assert.deepStrictEqual(Strip.fit(second, [win(1200, 500, { y: 310 })]).x, 1200);
ok("a monitor that doesn't start at 0, with a fractional scale: exactly its own box, and a strip beside it");

// ---- The expressions of the two QML files
const line = (text, re) => {
    const m = text.match(re);
    assert.ok(m, `not found: ${re}`);
    return m[1];
};
const overview = read("Overview.qml");
const item = read("OverviewWindow.qml");
const run = (expr, scope) => new Function("s", `with (s) return (${expr});`)(scope);
const block = (name, end) => line(overview, new RegExp(`\\n {32}readonly property var ${name}: ([\\s\\S]*?${end})\\n(?= {32}\\S)`));

function tile(monitors, wins, screenMon, scale) {
    const E4 = { HyprlandData: { monitors } };
    const logical = m => m.transform % 2 ? [m.height / m.scale, m.width / m.scale] : [m.width / m.scale, m.height / m.scale];
    const [logicalW, logicalH] = screenMon ? logical(screenMon) : [1000, 500];
    const s = { E4, Strip, wins, win: { monData: screenMon, logicalW, logicalH, tileW: Math.round(logicalW * scale) } };
    s.monData = run(block("monData", "win\\.monData"), s);
    s.area = run(block("area", "\\n {32}\\}"), s);
    s.strip = run(block("strip", "\\}\\)\\)\\)"), s);
    s.ratio = run(line(overview, /readonly property real ratio: (.*)\n/), s);
    s.tile = { width: s.win.tileW, height: Math.round(logicalH * scale), monData: s.monData, area: s.area, strip: s.strip, ratio: s.ratio };
    return wins.map(winData => {
        const w = { winData, tileWidth: s.tile.width, tileHeight: s.tile.height };
        for (const p of ["monData", "ratio", "originX", "offsetY"])
            w[p] = run(line(overview, new RegExp(`\\n {44}${p}: (.*)\\n`)), s);
        w.monY = run(line(item, /readonly property real monY: (.*)\n/), w);
        for (const p of ["width", "height", "x", "y"])
            w[p] = run(line(item, new RegExp(`\\n    ${p}: (.*)\\n`)), w);
        return { x: w.x, y: w.y, width: w.width, height: w.height };
    });
}
// Where they were before there were strips
function before(monitors, wins, screenMon, scale) {
    const wide = m => (m.transform % 2 ? m.height : m.width) / m.scale;
    const high = m => (m.transform % 2 ? m.width : m.height) / m.scale;
    const [tw, th] = [Math.round(wide(screenMon) * scale), Math.round(high(screenMon) * scale)];
    return wins.map(w => {
        const m = monitors.find(m => m.id === w.monitor) ?? screenMon;
        const r = tw / wide(m);
        const width = Math.max(8, Math.min(tw, w.size[0] * r));
        const height = Math.max(8, Math.min(th, w.size[1] * r));
        return { x: Math.max(0, Math.min(tw - width, (w.at[0] - m.x) * r)), y: Math.max(0, Math.min(th - height, (w.at[1] - m.y) * r)), width, height };
    });
}
const mons = [{ id: 0, x: 0, y: 0, width: 2000, height: 1111, scale: 1.5, transform: 0 },
    { id: 1, x: 1333, y: 77, width: 1600, height: 900, scale: 1, transform: 1 }];
const w = (monitor, x, y, ww, h, floating) => ({ monitor, at: [x, y], size: [ww, h], floating: !!floating });
for (const [name, wins] of [
    ["tiled", [w(0, 55, 5, 600, 730), w(0, 663, 5, 665, 361), w(0, 663, 374, 665, 361)]],
    ["maximized, and a floating one half off the screen", [w(0, 55, 5, 1273, 730), w(0, 1200, 600, 500, 400, true)]],
    ["on the other, turned monitor", [w(1, 1338, 82, 890, 780), w(1, 1338, 870, 890, 800)]],
    ["on a monitor that is gone", [w(7, 5, 5, 600, 700)]]])
    for (const screen of mons)
        assert.deepStrictEqual(tile(mons, wins, screen, 0.15), before(mons, wins, screen, 0.15), name);
ok("a workspace that fits its screen: every window exactly where it was");

const strip = [w(0, -600, 5, 650, 730), w(0, 55, 5, 650, 730), w(0, 710, 5, 650, 730), w(0, 1365, 5, 650, 730)];
const shown = tile(mons, strip, mons[0], 0.15);
near(shown[0].x, 0);
near(shown[3].x + shown[3].width, 200);
for (let i = 0; i < 4; i++) {
    near(shown[i].width, shown[0].width);
    near(shown[i].width / shown[i].height, 650 / 730);
    if (i) assert.ok(shown[i].x >= shown[i - 1].x + shown[i - 1].width, "columns lie on each other");
}
ok("a strip: every column, whole, in its shape and order, none on top of another");
const [t, h] = [shown[0].y, shown[0].height];
assert.ok(t > 20 && Math.abs(t + h / 2 - 111 / 2) < 2, "not in the middle of the tile");
ok("and in the middle of the tile's height");
assert.ok(tile([], [w(0, 5, 5, 600, 480)], null, 0.15).every(r => Object.values(r).every(Number.isFinite)));
ok("no monitor known yet: still numbers");
