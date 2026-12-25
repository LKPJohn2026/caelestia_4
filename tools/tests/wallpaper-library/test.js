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

const walls = read("services/Wallpapers.qml");
const random = walls.slice(walls.indexOf("function randomFromCurrentFolder("), walls.indexOf("id: validateDirProc"));
assert.ok(/if \(!folderModel\.get\(i, "fileIsDir"\)\)\s*shown\.push/.test(random), "folders are left out");
assert.ok(random.includes("WallpaperLib.randomPool(") && random.includes("WallpaperLib.pick(") && /if \(!filePath\) return;/.test(random));
ok("randomFromCurrentFolder() never draws a folder");

console.log("wallpaper-library tests: OK");
