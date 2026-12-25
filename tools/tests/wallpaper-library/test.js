#!/usr/bin/env node
// caelestia4: wallpaperlib.js on made-up wallpapers, and the wiring in the QML that uses it. Prints "ok: ..." lines;
// exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const II = path.join(__dirname, "../../../dots/.config/quickshell/ii");
const read = f => fs.readFileSync(path.join(II, f), "utf8");
const src = read("modules/caelestia/adapters/wallpaperlib.js");
assert.ok(src.startsWith(".pragma library\n"), "wallpaperlib.js is a .pragma library");
// QML's JavaScript engine (V4) lacks some newer Array methods: none of them here
const code = src.split("\n").filter(l => !/^\s*\/\//.test(l)).join("\n");
for (const m of ["flatMap", ".flat(", ".at(", "findLast", "toSorted", "structuredClone", "??=", "Math.random", "Date.now", "new Date"])
    assert.ok(!code.includes(m), `wallpaperlib.js uses ${m}`);
const names = [...src.matchAll(/^function (\w+)\(/gm)].map(m => m[1]);
const L = new Function(src.replace(/^\.pragma library\s*/, "") + `\nreturn { ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);

// ---- Random
assert.ok(L.isInside("/a/Walls/x.png", "/a/Walls") && L.isInside("/a/Walls/b/x.png", "/a/Walls/"));
assert.ok(!L.isInside("/a/Walls2/x.png", "/a/Walls") && !L.isInside("/a/Walls", "/a/Walls") && !L.isInside("/a", "") && !L.isInside("", "/a"));
ok("a folder's limits: /a/Walls2 isn't inside /a/Walls");

const W = "/a/Walls";
const library = ["/a/Walls/1.png", "/a/Walls/sea/2.png", "/a/Walls/sea/deep/3.mp4", "/a/Walls/presets/x/4.png", "/a/Walls/seaside/5.png"];
const pool = (folder, shown, searching) => L.randomPool(folder, W, library, shown ?? ["shown"], !!searching);
assert.deepStrictEqual(pool(W), [library[0], library[1], library[2], library[4]]);
assert.deepStrictEqual(pool(W + "/"), pool(W));
ok("in the wallpaper folder: every file under it, without the presets' own");
assert.deepStrictEqual(pool(W + "/sea"), [library[1], library[2]]);
assert.deepStrictEqual(pool(W + "/presets"), [library[3]]);
assert.deepStrictEqual(pool(W + "/presets/x"), [library[3]]);
ok("in a folder of it: that one and the ones in it, the presets' too when the user is there");
assert.deepStrictEqual(pool("/b"), ["shown"]);
assert.deepStrictEqual(pool(""), ["shown"]);
assert.deepStrictEqual(pool("/a/Walls2"), ["shown"]);
assert.deepStrictEqual(pool(W, ["match"], true), ["match"]);
assert.deepStrictEqual(pool(W + "/empty"), ["shown"]);
assert.deepStrictEqual(L.randomPool(W, W, [], [], false), []);
ok("elsewhere, with a search or before the library is read: the files shown");

for (const r of [0, 0.3, 0.5, 0.99, 1])
    assert.notStrictEqual(L.pick(["/1", "/2", "/3"], "/2", r), "/2");
assert.deepStrictEqual([0, 0.5, 0.999].map(r => L.pick(["/1", "/2", "/3", "/4"], "/2", r)), ["/1", "/3", "/4"]);
assert.strictEqual(L.pick(["/1"], "/1", 0.5), "/1");
assert.strictEqual(L.pick([], "/1", 0.5), "");
ok("not the one that is on when there is another; nothing from nothing");
assert.ok(L.samePicture("/w/a-dark.png", "/w/a-light.png") && L.samePicture("/w/a.png", "/w/a-dark.png") && L.samePicture("/w/a.png", "/w/a.png"));
assert.ok(!L.samePicture("/w/a-dark/b.png", "/w/a/b.png") && !L.samePicture("/w/a.png", "/w/a.jpg") && !L.samePicture("", "") && !L.samePicture("/w/a.png", ""));
ok("-dark and -light are the same picture");

// ---- The selector's filters
const part = f => L.libraryPart(f, W, library);
assert.deepStrictEqual(part(W + "/sea"), [library[1], library[2]]);
assert.deepStrictEqual(part(W + "/presets/x"), [library[3]]);
assert.deepStrictEqual(part("/b"), [library[0], library[1], library[2], library[4]]);
assert.deepStrictEqual(part("/a/Walls2"), part("/b"));
ok("filters look in the folder shown and below it; from a folder elsewhere, in the whole library");

assert.deepStrictEqual([[89, 100], [90, 100], [110, 100], [111, 100], [210, 100], [211, 100]].map(s => L.shapeOf(...s)),
    ["portrait", "square", "square", "landscape", "landscape", "ultrawide"]);
ok("shapes at their limits");
const mon = { width: 2000, height: 1000, transform: 0 };
assert.strictEqual(L.ratioOf(mon), 2);
assert.strictEqual(L.ratioOf({ ...mon, transform: 1 }), 0.5);
assert.strictEqual(L.ratioOf({ ...mon, transform: 7 }), 0.5);
assert.strictEqual(L.ratioOf({ ...mon, transform: 6 }), 2);
assert.strictEqual(L.ratioOf({ width: 2000, height: 1000 }), 2); // a Quickshell screen, already as it stands
assert.deepStrictEqual([null, undefined, {}, { width: 1, height: 0 }].map(L.ratioOf), [0, 0, 0, 0]);
ok("a turned monitor's shape");
assert.ok(L.likeScreen(2000, 1000, 2) && L.likeScreen(1810, 1000, 2) && L.likeScreen(2190, 1000, 2));
assert.ok(!L.likeScreen(1790, 1000, 2) && !L.likeScreen(2210, 1000, 2) && !L.likeScreen(1000, 2000, 2) && !L.likeScreen(2000, 1000, 0));
ok("like the screen: within a tenth");

const entry = { w: 2000, h: 1000, c: ["blue", "teal"] };
const m = (filter, e = entry, ratio = 2) => L.matches("sea/Big Wave.png", e, filter, ratio);
assert.ok(m({}) && m({ shape: "", colour: "", text: "" }) && m({}, null));
assert.ok(m({ shape: "landscape" }) && !m({ shape: "square" }) && m({ shape: "screen" }) && !m({ shape: "screen" }, entry, 0.5));
assert.ok(m({ colour: "teal" }) && m({ colour: "blue" }) && !m({ colour: "red" }));
assert.ok(m({ text: "wave" }) && m({ text: " WAVE  sea " }) && !m({ text: "wave sand" }));
assert.ok(m({ shape: "screen", colour: "blue", text: "big" }) && !m({ shape: "screen", colour: "red", text: "big" }) &&
    !m({ shape: "square", colour: "blue", text: "big" }) && !m({ shape: "screen", colour: "blue", text: "small" }));
ok("every filter that is on has to match");
assert.ok(!m({ shape: "landscape" }, null) && !m({ colour: "blue" }, null) && !m({ shape: "screen" }, { e: 1 }) && !m({ colour: "blue" }, { w: 2000, h: 1000 }));
ok("one that isn't read yet, or can't be, has no shape and no colour");
assert.ok(L.filtering({ favourites: true }) && L.filtering({ shape: "square" }) && L.filtering({ colour: "red" }) && !L.filtering({ shape: "", colour: "" }) && !L.filtering({}));
ok("a search alone is no filter");

// While the index is read, more and more files match: as the selector does it, on a list of its own
const refilled = (shown, now, row) => {
    const c = L.refill(shown, now, row), model = [...shown];
    c.gone.forEach(i => model.splice(i, 1));
    model.push(...c.added);
    assert.deepStrictEqual(model, c.list);
    assert.deepStrictEqual([...model].sort(), [...now].sort());
    return [model.join(""), c.row];
};
assert.deepStrictEqual(refilled(["b", "d"], ["a", "b", "c", "d"], 1), ["bdac", 1]);
assert.deepStrictEqual(refilled([], ["a", "b"], 0), ["ab", 0]);
ok("new matches come after the tiles there: the highlighted one, and the one under the pointer, stay where they are");
assert.deepStrictEqual(refilled(["a", "b", "c", "d"], ["d", "b"], 3), ["bd", 1]);
assert.deepStrictEqual(refilled(["a", "b", "c"], ["a", "c"], 1), ["ac", 1]);
assert.deepStrictEqual(refilled(["a", "b", "c"], ["a", "b"], 2), ["ab", 1]);
assert.deepStrictEqual(refilled(["a"], [], 0), ["", 0]);
ok("one that matches no more leaves the highlight on its file, or on what took its place");

// ---- Favourites
const hearts = Object.freeze(["/w/b.png", "/gone/c.png"]);
assert.deepStrictEqual(L.toggled(hearts, "/w/a.png"), ["/w/a.png", "/w/b.png", "/gone/c.png"]);
assert.deepStrictEqual(L.toggled(hearts, "/gone/c.png"), ["/w/b.png"]);
assert.deepStrictEqual(L.toggled(L.toggled(hearts, "/w/a.png"), "/w/a.png"), hearts);
assert.deepStrictEqual(L.toggled({ length: 1, 0: "/w/b.png" }, "/w/a.png"), ["/w/a.png", "/w/b.png"]); // a Qt list is no array
assert.deepStrictEqual([L.toggled([], ""), L.toggled(["/a"], "")], [[], ["/a"]]);
assert.ok(L.toggled(hearts, "") !== hearts);
ok("a heart adds at the front or takes away, in a new list");
const library_ = read("modules/caelestia/adapters/WallpaperLibrary.qml");
assert.strictEqual((library_.match(/wallpaper\.favourites = /g) ?? []).length, 1);
assert.ok(/!E4C\.Persistent\.ready\)\s*return;\s*E4C\.Persistent\.states\.wallpaper\.favourites = Lib\.toggled\(favourites, path\)/.test(library_));
assert.ok(library_.includes("shownFavourites: favourites.filter(p => !missingFavourites.includes(p))"));
ok("a favourite whose file is gone isn't shown, and only a heart ever takes one off the list");

const selector = read("modules/caelestia/wallpaperSelector/WallpaperSelector.qml");
assert.ok(/WallpaperLib\.refill\(panel\.foundPaths, paths, grid\.current\)/.test(selector) && (selector.match(/found\.clear\(\)/g) ?? []).length === 2);
assert.ok(/if \(asked !== panel\.foundFor\) \{[^}]*found\.clear\(\)/.test(selector) && /onCountChanged: \{\s+if \(!panel\.filtering\)\s+current = 0;/.test(selector));
ok("the selector starts at the first tile only for another filter, search or folder");
assert.ok(selector.includes("model: panel.filtering ? found : E4.Wallpapers.folderModel"));
ok("without a filter the grid is the folder, as before");
const colours = [...selector.matchAll(/name: "(\w+)",\s+sample: "#/g)].map(c => c[1]);
const script = read("scripts/caelestia4/wallpaper-index.py");
const made = new Set([...script.slice(script.indexOf("HUES ="), script.indexOf("]", script.indexOf("HUES ="))).matchAll(/"(\w+)"/g)].map(c => c[1]));
assert.deepStrictEqual([...colours].sort(), [...made, "grey"].sort());
ok("the colours to click are the ones the index has");
const callers = [];
const qml = dir => fs.readdirSync(path.join(II, dir), { withFileTypes: true }).forEach(f => {
    const name = path.join(dir, f.name);
    if (f.isDirectory())
        qml(name);
    else if (f.name.endsWith(".qml") && read(name).includes("WallpaperLibrary.want()"))
        callers.push(name);
});
["modules", "services", "panelFamilies"].forEach(qml);
assert.deepStrictEqual(callers.sort(), ["modules/caelestia/wallpaperSelector/WallpaperSelector.qml", "services/WallpaperShuffle.qml"]);
ok("the wallpapers are read only for the selector and for a change that is due");

// ---- The wallpaper that changes by itself. Every time and every random number here is made up
const min = 60000, t0 = 1e12;
assert.strictEqual(L.nextDelay(t0, 30, t0), 30 * min);
assert.strictEqual(L.nextDelay(t0, 30, t0 + 12 * min), 18 * min);
assert.strictEqual(L.nextDelay(t0, 30, t0 + 30 * min - 1), 1000);
assert.strictEqual(L.nextDelay(t0, 30, t0 + 999 * min), 1000);
assert.strictEqual(L.nextDelay(t0, 30, t0 - 999 * min), 30 * min);
assert.deepStrictEqual([1, 99999, undefined, "x"].map(n => L.nextDelay(t0, n, t0) / min), [5, 1440, 30, 30]);
ok("the time left: after a pick, after a restart, overdue, with the clock set back, within 5 min and a day");

const order = ["locked", "gameMode", "fullscreen", "picking", "presetApplying", "presetOwns", "ownVideo", "ownWorkspaces", "away", "nothing"];
const all = Object.fromEntries(order.map(h => [h, true]));
for (const h of order) {
    assert.strictEqual(L.holdReason({ [h]: true }), h);
    assert.strictEqual(L.holdReason(all), h);
    all[h] = false;
}
assert.strictEqual(L.holdReason(all), "");
ok("each reason to wait, in their order, and none");

const idx = {
    "/a/Walls/1.png": { w: 2000, h: 1000 },
    "/a/Walls/sea/2.png": { w: 1000, h: 2000 },
    "/a/Walls/seaside/5.png": { w: 1000, h: 1000 },
};
const from = o => L.shufflePool({ favourites: false, favouriteList: ["/b/f.mp4", "/a/Walls/sea/2.png"], library, walls: W, sameShape: false, index: {}, ratio: 2, ...o });
assert.deepStrictEqual(from({}), [library[0], library[1], library[4]]);
ok("the folder: its stills and those below it, no videos, not the presets' own");
assert.deepStrictEqual(from({ index: idx }), [library[0], library[4]]);
assert.deepStrictEqual(from({ index: idx, ratio: 0.5 }), [library[1], library[4]]);
assert.deepStrictEqual(from({ index: idx, ratio: 0 }), [library[0], library[1], library[4]]);
ok("a picture that stands isn't for a screen that lies, nor the other way round");
assert.deepStrictEqual(from({ index: idx, sameShape: true }), [library[0]]);
assert.deepStrictEqual(from({ index: { [library[0]]: { w: 1000, h: 1000 } }, sameShape: true }), [library[1], library[4]]);
ok("only the screen's shape; one that hasn't been read yet may come");
assert.deepStrictEqual(from({ library: ["/a/Walls/bad.png", "/a/Walls/v.svg", "/a/Walls/a\nb.png"], index: { "/a/Walls/bad.png": { e: 1 }, "/a/Walls/v.svg": { e: 1 } } }), ["/a/Walls/v.svg"]);
ok("no damaged picture, and no name switchwall.sh refuses");
assert.deepStrictEqual(from({ favourites: true, index: idx }), ["/b/f.mp4", "/a/Walls/sea/2.png"]);
assert.deepStrictEqual(from({ favourites: true, index: idx, sameShape: true }), ["/b/f.mp4"]);
ok("favourites: all of them, videos too, unless the shape counts");

const many = Array.from({ length: 30 }, (_, i) => `/w/${i}.png`);
let seed = 7;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
let on = "/w/0.png", past = [];
for (let i = 0; i < 300; i++) {
    const ones = L.nextOnes(many, on, past, rnd);
    assert.strictEqual(ones.length, 10);
    assert.strictEqual(new Set(ones).size, 10);
    assert.ok(!ones.includes(on) && !ones.some(p => past.slice(-15).includes(p)));
    on = ones[0];
    past = [...past, on].slice(-50);
}
assert.ok(new Set(past).size > 20);
ok("300 changes among 30: never one of the last 15");
assert.deepStrictEqual(L.nextOnes(["/1"], "/1", [], () => 0), []);
assert.deepStrictEqual(L.nextOnes([], "/1", ["/1"], () => 0), []);
assert.deepStrictEqual(L.nextOnes(["/1", "/2"], "/1", ["/2", "/1"], () => 0.999), ["/2"]);
assert.deepStrictEqual(L.nextOnes(["/1", "/2"], "/2", ["/1", "/2"], () => 1), ["/1"]);
assert.deepStrictEqual(L.nextOnes(["/a-dark.png", "/b.png"], "/a-light.png", [], () => 0), ["/b.png"]);
ok("one or none to pick from: nothing; of two, the other");

const shuffle = read("services/WallpaperShuffle.qml");
const block = (text, start) => text.slice(text.indexOf(start), text.indexOf("\n    }\n", text.indexOf(start)));
assert.ok(/readonly property string holdReason: due \? /.test(shuffle) && /readonly property var pool: due \? candidates\(\) : \[\]/.test(shuffle));
assert.ok(/id: wait\n\n\s+onTriggered: root\.due = true\n/.test(shuffle) && !/repeat:/.test(shuffle));
assert.ok(/wait\.stop\(\);\n\s+if \(!enabled\)\n\s+return;/.test(block(shuffle, "function schedule()")) && (shuffle.match(/wait\.start\(\)/g) ?? []).length === 1);
assert.ok(shuffle.includes('running: root.due && root.holdReason === "" && !pickProc.running') && shuffle.includes("enabled: root.enabled"));
ok("the timer runs once and only while it is on; what it waits for is looked at only when a change is due");
assert.ok(/function onResumed\(\): void \{\s+if \(root\.enabled && !root\.due\)\s+root\.schedule\(\);\s+\}\s+\}?\s*target: CS\.SessionManager/.test(shuffle));
ok("after a sleep, in which the timer stood still, the time is worked out again");
assert.ok(/property JsonObject wallpaperShuffle: JsonObject \{\s+property bool enable: false\n/.test(read("modules/common/Config.qml")));
ok("off by default");
const adapter = read("modules/caelestia/adapters/Wallpapers.qml");
assert.ok(!block(adapter, "function setShared(").includes("assignToFocusedWorkspace") && block(adapter, "function setShared(").includes("sharedPending = path"));
assert.ok(/if \(!WallpaperLib\.samePicture\(sharedPending, end4Current\)\)\s+assignToFocusedWorkspace\(end4Current, true\);\s+sharedPending = "";/.test(adapter));
assert.ok(shuffle.includes("CA.Wallpapers.setShared(") && !shuffle.includes("setWallpaper("));
ok("a workspace's own wallpaper is never given away");

// ---- How the shell uses it
const walls = read("services/Wallpapers.qml");
const random = walls.slice(walls.indexOf("function randomFromCurrentFolder("), walls.indexOf("id: validateDirProc"));
assert.ok(/if \(!folderModel\.get\(i, "fileIsDir"\)\)\s*shown\.push/.test(random), "folders are left out");
assert.ok(random.includes("WallpaperLib.randomPool(") && random.includes("WallpaperLib.pick(") && /if \(!filePath\) return;/.test(random));
ok("randomFromCurrentFolder() never draws a folder");

console.log("wallpaper-library tests: OK");
