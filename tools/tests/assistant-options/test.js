#!/usr/bin/env node
// caelestia4: tests for the assistant's Phase 3 options (computer use, the usage meter, hand-offs, dictation): their
// defaults in Config.qml, the Nexus rows (registry and Panels > Assistant), and that what reads them agrees.
// Usage: tools/tests/assistant-options/run.sh (from the repo root). Reads files only.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const II = path.join(__dirname, "../../../dots/.config/quickshell/ii");
const read = p => fs.readFileSync(path.join(II, p), "utf8");
const lib = (p, names) => new Function(read(p).replace(/^\.pragma library$/m, "") + `\nreturn { ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);

// ---- the defaults (E4Defaults.js is what Config.qml holds: nexus-coverage --check-defaults pins that in ci-lint).
// Owner decisions (spec, 2026-12-03): crash watch, cost and the busy icon on; computer use and dictation off
// In the page's order
const want = {
    "ai.acp.terminalHandoff": true,
    "ai.acp.barIndicator": true,
    "ai.acp.usage.showLimits": true,
    "ai.acp.usage.showCost": true,
    "ai.acp.computerUse": false,
    "ai.acp.handsServers": [],
    "ai.acp.panicStopsYdotool": true,
    "ai.handoff.notifications": true,
    "ai.handoff.blockApps": ["KeePassXC", "Bitwarden", "1Password", "Proton Pass", "KDE Connect"],
    "ai.handoff.crashes": true,
    "ai.handoff.crashScope": "shell",
    "ai.handoff.crashPollMin": 10,
    "ai.handoff.maxChars": 6000,
    "ai.dictation.enabled": false,
    "ai.dictation.command": "voxtype",
    "ai.dictation.timeoutSec": 120,
    "ai.dictation.maxChars": 4000,
    "ai.dictation.cancelOnClose": true,
    "ai.dictation.holdToTalk": false,
};
const E4 = lib("modules/caelestia/nexus/registry/E4Defaults.js", ["defaults"]).defaults;
for (const k in want) assert.deepStrictEqual(E4[k], want[k], k);
const agent = E4["ai.acp.agents"][0];
assert.strictEqual(agent.name, "Claude");
assert.strictEqual(agent.terminal, "claude --resume {session}", "the default Claude entry can continue in a terminal");
assert.strictEqual(agent.claudeMeta, true, "the default Claude entry sends Claude's session options");
ok("the defaults, with the owner's decisions");

// Every new line in Config.qml is marked as the fork's (end-4's file): on the line or in the comment right above it
const config = read("modules/common/Config.qml");
const lines = config.split("\n");
const aiStart = lines.findIndex(l => /^ {12}property JsonObject ai: JsonObject \{/.test(l));
const aiEnd = lines.findIndex((l, i) => i > aiStart && /^ {12}\}/.test(l));
assert.ok(aiStart > 0 && aiEnd > aiStart);
for (const k in want) {
    const name = k.split(".").pop();
    const parent = k.split(".").slice(-2, -1)[0];
    const pi = lines.findIndex((l, i) => i > aiStart && i < aiEnd && new RegExp(`property JsonObject ${parent}: JsonObject \\{`).test(l));
    assert.ok(pi > 0, "block " + parent);
    const i = lines.findIndex((l, j) => j > pi && j < aiEnd && new RegExp(`^\\s*property [\\w<>]+ ${name}:`).test(l));
    assert.ok(i > 0, k + " in Config.qml's ai block");
    let marked = /\/\/ caelestia4/.test(lines[i]);
    for (let j = i - 1; !marked && j > pi && /^\s*\/\//.test(lines[j]); j--) marked = /caelestia4/.test(lines[j]);
    assert.ok(marked, k + " has a caelestia4 comment");
}
for (const b of ["handoff", "dictation"])
    assert.ok(new RegExp(`property JsonObject ${b}: JsonObject \\{ // caelestia4`).test(config), b + " block marked");
assert.ok(/"terminal": "claude --resume \{session\}",\n\s*"claudeMeta": true\n/.test(config));
ok("Config.qml: each new option is in ai.* and marked");

// What reads an option falls back to the same default when the option is missing (an older config.json)
const files = [];
(function walk(d) {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
        const p = path.join(d, e.name);
        if (e.isDirectory()) walk(p);
        else if (/\.(qml|js)$/.test(e.name)) files.push(p);
    }
})(II);
const fallback = /ai\??\.(acp|handoff|dictation)\??\.([A-Za-z?.]+)\)?\s*\?\?\s*(true|false|"[^"]*"|\d+|\[\])/g;
let seen = 0;
for (const f of files)
    for (const m of fs.readFileSync(f, "utf8").matchAll(fallback)) {
        const key = `ai.${m[1]}.${m[2].replace(/\?/g, "")}`;
        if (!(key in want)) continue;
        assert.deepStrictEqual(JSON.parse(m[3]), want[key], `${path.relative(II, f)}: ${key} ?? ${m[3]}`);
        seen++;
    }
assert.ok(seen >= 12, "the fallbacks were found (" + seen + ")");
ok("every reader's fallback is the default (" + seen + " places)");

// The defaults work with what reads them
const P = lib("services/acp/present.js", ["claudeMetaFor", "terminalArgv"]);
assert.strictEqual(P.claudeMetaFor(agent), true);
assert.strictEqual(P.claudeMetaFor(Object.assign({}, agent, { claudeMeta: false })), false, "the field decides");
const id = "0123abcd-0000-4000-8000-00000000abcd";
assert.deepStrictEqual(P.terminalArgv(agent.terminal, id, "/w").slice(5), ["claude", "--resume", id]);
const H = lib("services/ai/handoff.js", ["blockedApp"]);
for (const a of ["KeePassXC", " keepassxc ", "proton pass", "KDE Connect", "1Password", "Bitwarden"])
    assert.strictEqual(H.blockedApp(a, want["ai.handoff.blockApps"]), true, a);
assert.strictEqual(H.blockedApp("Firefox", want["ai.handoff.blockApps"]), false);
ok("the default agent entry and block list work with present.js and handoff.js");

// ---- the Nexus registry: one entry per option, on Panels > Assistant
const regText = read("modules/caelestia/nexus/registry/RegPanelsB.qml");
const Tr = { mark: s => s, markCtx: s => s };
const GlobalConfig = { launcher: { descriptorFor: () => ({ defaultValue: [] }) } };
const reg = new Function("Tr", "GlobalConfig",
    "return " + regText.slice(regText.indexOf("({"), regText.lastIndexOf("})") + 2))(Tr, GlobalConfig);
const ids = Object.keys(want).map(k => "e4:" + k);
const types = {
    "boolean": "bool", "number": "int", "string": "string", "object": "list"
};
for (const id of ids) {
    const e = reg[id];
    assert.ok(e, id + " has a registry entry");
    assert.strictEqual(e.route, "panels/assistant", id);
    assert.ok(e.title && e.section && Array.isArray(e.keywords) && e.keywords.length > 0, id);
    assert.ok(!e.advanced, id + " is on the page, not in Advanced");
    const t = id === "e4:ai.handoff.crashScope" ? "enum" : types[typeof want[id.slice(3)]];
    assert.strictEqual(e.type, t, id + " type");
}
// The registry order is the page's order, one section after another
const order = Object.keys(reg).filter(id => ids.includes(id));
assert.deepStrictEqual(order, ids, "registry order");
const sections = [...new Set(order.map(id => reg[id].section))];
assert.deepStrictEqual(sections, ["Agent", "Computer use", "Hand-offs", "Dictation"]);
// Ranges and menus (spec Part K)
const range = (id, min, max) => assert.deepStrictEqual([reg[id].min, reg[id].max], [min, max], id);
range("e4:ai.handoff.crashPollMin", 2, 120);
range("e4:ai.handoff.maxChars", 1000, 20000);
range("e4:ai.dictation.timeoutSec", 30, 600);
range("e4:ai.dictation.maxChars", 500, 20000);
for (const k in want)
    if (typeof want[k] === "number") {
        const e = reg["e4:" + k];
        assert.ok(want[k] >= e.min && want[k] <= e.max && (want[k] - e.min) % e.step === 0, k + ": the default is a step");
    }
assert.strictEqual(reg["e4:ai.handoff.crashPollMin"].unit, "min");
assert.strictEqual(reg["e4:ai.dictation.timeoutSec"].unit, "s");
assert.deepStrictEqual(reg["e4:ai.handoff.crashScope"].options.map(o => o.value), ["shell", "units", "all"]);
assert.deepStrictEqual(reg["e4:ai.acp.handsServers"].fields.map(f => [f.key, f.type]),
    [["name", "string"], ["stop", "string"], ["match", "string"]]);
// The rows that only mean something when another is on
const req = id => reg[id].requires ? [reg[id].requires.id, reg[id].requires.value] : null;
assert.deepStrictEqual(req("e4:ai.acp.panicStopsYdotool"), ["e4:ai.acp.computerUse", true]);
assert.deepStrictEqual(req("e4:ai.handoff.blockApps"), ["e4:ai.handoff.notifications", true]);
for (const k of ["crashScope", "crashPollMin"]) assert.deepStrictEqual(req("e4:ai.handoff." + k), ["e4:ai.handoff.crashes", true]);
for (const k of ["command", "timeoutSec", "maxChars", "cancelOnClose", "holdToTalk"])
    assert.deepStrictEqual(req("e4:ai.dictation." + k), ["e4:ai.dictation.enabled", true], k);
for (const id of ["e4:ai.acp.computerUse", "e4:ai.acp.handsServers", "e4:ai.handoff.crashes", "e4:ai.dictation.enabled",
    "e4:ai.handoff.notifications", "e4:ai.handoff.maxChars", "e4:ai.acp.terminalHandoff"])
    assert.strictEqual(req(id), null, id + " is always reachable");
// The agent list's editor shows the new fields, so editing an entry in Nexus keeps them
const fields = reg["e4:ai.acp.agents"].fields.map(f => [f.key, f.type]);
assert.deepStrictEqual(fields.slice(-2), [["terminal", "string"], ["claudeMeta", "bool"]]);
ok("the registry: types, order, sections, ranges, menus and requires");

// The command field's check accepts what Dictation.qml accepts (it also refuses "." and ".." parts at run time)
const dict = read("services/Dictation.qml");
const dm = /function validCommand\(c: string\): bool \{\n\s*return (\/\^.*?\$\/)\.test\(c\)/.exec(dict);
assert.ok(dm, "Dictation.validCommand's pattern");
const serviceRe = new Function("return " + dm[1])();
const nexusRe = new RegExp(reg["e4:ai.dictation.command"].validate);
const samples = ["voxtype", "/usr/bin/voxtype", "/opt/vox-type_1.2/bin/voxtype", "-x", "--help", "voxtype --x", "a b",
    "~/bin/voxtype", "$(id)", "vox;id", "", "bin/voxtype", "/", "voxtype\n", "/usr/bin/-x"];
for (const s of samples) {
    const service = serviceRe.test(s) && !s.startsWith("-");
    assert.strictEqual(nexusRe.test(s), service, JSON.stringify(s));
}
assert.ok(nexusRe.test(want["ai.dictation.command"]));
ok("the dictation command field checks what Dictation.qml checks");

// ---- the page: each option as a row of its type, in registry order, under its section
const page = read("modules/caelestia/nexus/pages/panels/AssistantPanel.qml");
const rowFor = { bool: "ToggleRow", int: "StepperRow", enum: "SelectRow", list: "KeyValueListRow", string: "TextFieldRow" };
const found = [];
let section = "";
for (const m of page.matchAll(/SectionHeader \{\s*text: Tr\.tr\("([^"]+)"\)|(\w+Row) \{\s*setting: "([^"]+)"/g)) {
    if (m[1] !== undefined) { section = m[1]; continue; }
    if (!ids.includes(m[3])) continue;
    found.push(m[3]);
    assert.strictEqual(m[2], rowFor[reg[m[3]].type], m[3] + " row type");
    assert.strictEqual(section, reg[m[3]].section, m[3] + " section");
}
assert.deepStrictEqual(found, ids, "each option once, in registry order");
assert.ok(page.indexOf('SectionHeader {\n            text: Tr.tr("Agent")') < page.indexOf("AdvancedSection {"), "not in Advanced");
// The help lines of the spec, and the dictation status from Dictation.why (shown only while dictation is on)
assert.ok(page.includes('Tr.tr("Only servers you add to your agent. Each action asks you; the panic key Super+Shift+Esc stops them")'));
assert.ok(page.includes('Tr.tr("Install voxtype-bin (AUR), run voxtype setup --download once, then systemctl --user enable --now voxtype. Optional: voxtype config set osd.enabled false and tray.enabled false")'));
assert.ok(/import qs\.services as E4 \/\/ caelestia4: keep/.test(page));
assert.ok(/readonly property string why: E4\.Dictation\.why\n/.test(page));
assert.ok(/visible: dictationStatus\.shown\n/.test(page));
assert.ok(/readonly property bool shown: E4C\.Config\.options\?\.ai\?\.dictation\?\.enabled \?\? false\n/.test(page));
const status = page.slice(page.indexOf("id: dictationStatus"), page.indexOf("AutoLanguage {", page.indexOf("id: dictationStatus")));
// The words map (one entry per why key) and the text read from it, run as written
const wordsText = /readonly property var words: \((\{[\s\S]*?\})\)\n/.exec(status)[1];
const whyText = /readonly property string text: (.*)\n/.exec(status)[1];
const textOf = new Function("why", "Tr", "const words = " + wordsText + ";\nreturn " + whyText);
assert.ok(status.split("\n").every(l => l.length <= 120), "the status lines are at most 120 columns");
const TrT = { tr: s => s };
const keys = { "": "Voxtype is ready", "probing": "Checking Voxtype…", "not-installed": "Voxtype is not installed",
    "daemon-down": "Voxtype is not running: systemctl --user enable --now voxtype",
    "too-old": "This Voxtype is too old: it has no record stop --wait",
    "bad-command": "The command is not a program name or an absolute path" };
for (const k in keys) {
    assert.strictEqual(textOf(k, TrT), keys[k], "why " + JSON.stringify(k));
    if (k !== "") assert.ok(dict.includes(`"${k}"`), "Dictation.qml has the key " + k);
}
// The page never runs Voxtype or anything else: it only reads the service's state
assert.ok(!/Process|execDetached|Quickshell\.exec|voxtype setup|config set osd/.test(page.replace(/Tr\.tr\("Install voxtype-bin[^"]*"\)/, "")));
ok("Panels > Assistant: the rows, their sections, the help lines and the dictation status");
