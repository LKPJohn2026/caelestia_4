#!/usr/bin/env node
// caelestia4: adapters/games.js: which windows BackgroundMute.qml takes for games; and that GamesAwake.qml switches
// Hyprland's rule. Prints "ok: ..." lines; exits
// non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const ii = path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia");
const src = fs.readFileSync(path.join(ii, "adapters/games.js"), "utf8");
assert.ok(src.startsWith(".pragma library\n"), "games.js is a .pragma library");
const G = new Function(src.replace(/^\.pragma library\s*/, "") + "\nreturn { isGame };")();
const regex = /^(steam_app_\d+|gamescope)$/;
const check = (win, want, name) => {
    assert.strictEqual(G.isGame(win, regex), want, name);
    console.log("ok: " + name);
};

check({ class: "steam_app_440", tags: [] }, true, "the pattern matches the class");
check({ class: "dota2", tags: ["game"] }, true, "the tag a dispatcher added (native Steam games)");
check({ class: "Minecraft 1.21.4", tags: ["x", "game*"] }, true, "the tag a window rule added (Minecraft)");
check({ class: "foobar2000.exe", tags: ["game*"] }, false, "a Windows program under Wine isn't one by its tag alone");
check({ class: "Chat.EXE", tags: ["game*"] }, false, "nor in capitals");
assert.strictEqual(G.isGame({ class: "eldenring.exe", tags: ["game*"] }, /^(steam_app_\d+|eldenring\.exe)$/), true);
console.log("ok: but the pattern can name it");
check({ class: "dota2", tags: { length: 1, 0: "game" } }, true, "tags as a Qt list");
check({ class: "firefox", tags: ["gamer", "gamer*", "my game"] }, false, "other tags don't count");
check({ class: "firefox", tags: [] }, false, "no tags");
check({ class: "steam_app_440" }, true, "a window without the tags field, by its class");
check({ class: "firefox" }, false, "a window without the tags field");
check({ class: "firefox", tags: "game" }, false, "only a list of tags counts");
check({ tags: ["game"] }, true, "a window without a class");
check(null, false, "no window");

const mute = fs.readFileSync(path.join(ii, "BackgroundMute.qml"), "utf8");
assert.ok(/gamePids: windows\.filter\(w => Games\.isGame\(w, root\.classRegex\)\)/.test(mute), "BackgroundMute.qml asks games.js");
console.log("ok: BackgroundMute.qml asks games.js");

const awake = fs.readFileSync(path.join(ii, "GamesAwake.qml"), "utf8");
const family = fs.readFileSync(path.join(ii, "../../panelFamilies/CaelestiaFamily.qml"), "utf8");
assert.ok(/^\s*PanelLoader \{ component: GamesAwake \{\} \}/m.test(family), "CaelestiaFamily.qml loads GamesAwake.qml");
const sent = awake.match(/extras\.message\(.*\)/g);
assert.deepStrictEqual(sent, ['extras.message(`eval if GAMING and GAMING.set_keep_awake then GAMING.set_keep_awake(${root.wanted ? "true" : "false"}) end`)'],
    "GamesAwake.qml sends Hyprland one of two fixed texts");
assert.ok(/wanted:.*games\.keepAwake && !.*lock\.useHyprlock/.test(awake), "not with Hyprlock");
assert.ok(/onWantedChanged: apply\(\)/.test(awake), "a changed setting counts at once");
assert.ok(/function onConfigReloaded\(\): void \{\s*if \(root\.wanted\)\s*root\.apply\(\);/.test(awake), "again after a reload of Hyprland's config");
console.log("ok: GamesAwake.qml switches the rule, also after a reload, and not with Hyprlock");
