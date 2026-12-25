#!/usr/bin/env node
// caelestia4: tests for Phase 3 part H: the bar's agent / computer-use / dictation icons (agentStatus.js), the five key
// binds in the repo's keybinds.lua as Nexus reads and remaps them, and the wiring pins of KeybindBridge.qml,
// StatusIcons.qml and popouts/Privacy.qml. Offline. Usage: tools/tests/agent-binds/run.sh
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const cp = require("child_process");

const ROOT = path.join(__dirname, "../../..");
const II = path.join(ROOT, "dots/.config/quickshell/ii");
const read = p => fs.readFileSync(path.join(II, p), "utf8");
function loadJs(p, names) {
    return new Function(read(p).replace(/^\.pragma library\s*/, "") + `\nreturn { ${names.join(", ")} };`)();
}
const A = loadJs("modules/caelestia/bar/components/agentStatus.js", ["indicator", "privacyShown", "bindName", "reviews"]);
let n = 0;
const ok = name => { n++; console.log("ok: " + name); };
const code = text => text.split("\n").filter(l => !/^\s*\/\//.test(l)).join("\n"); // comment lines out

// ---- agentStatus.js: a .pragma library with no imports, in the Phase 1 JS subset
{
    const text = read("modules/caelestia/bar/components/agentStatus.js");
    assert.ok(text.startsWith(".pragma library\n"));
    assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(text), "imports nothing");
    assert.ok(!/\bclass\b|=>|\blet\b|\bconst\b|`/.test(code(text)), "ES5 only (var, function)");
    assert.ok(text.split("\n").every(l => l.length <= 120), "lines of at most 120 columns");
    ok("agentStatus.js is a pure library");
}

// ---- indicator: what the privacy group shows
{
    const none = A.indicator({});
    assert.deepStrictEqual(none, { dictation: "", busy: false, hands: false, handsActive: false, shown: false });
    assert.deepStrictEqual(A.indicator(undefined), none);
    assert.deepStrictEqual(A.indicator(null), none);
    ok("nothing on: nothing shown");

    // Dictation: any recording the daemon makes (ours or not), only with dictation on
    const dict = st => A.indicator({ dictationEnabled: true, daemonState: st });
    assert.strictEqual(dict("recording").dictation, "mic");
    assert.strictEqual(dict("streaming").dictation, "mic");
    assert.strictEqual(dict("transcribing").dictation, "graphic_eq");
    for (const st of ["idle", "unknown", "stopped", "", undefined, "RECORDING"])
        assert.strictEqual(dict(st).dictation, "", String(st));
    assert.strictEqual(dict("recording").shown, true);
    assert.strictEqual(A.indicator({ dictationEnabled: false, daemonState: "recording" }).dictation, "");
    assert.strictEqual(A.indicator({ dictationEnabled: "yes", daemonState: "recording" }).dictation, "");
    ok("dictation: mic while recording or streaming, graphic_eq while transcribing, nothing when off");

    // The busy icon follows ai.acp.barIndicator (on when unset)
    assert.strictEqual(A.indicator({ busy: true }).busy, true);
    assert.strictEqual(A.indicator({ busy: true, barIndicator: true }).busy, true);
    assert.strictEqual(A.indicator({ busy: true, barIndicator: false }).busy, false);
    assert.strictEqual(A.indicator({ busy: true, barIndicator: false }).shown, false);
    assert.strictEqual(A.indicator({ busy: false }).busy, false);
    assert.strictEqual(A.indicator({ busy: 1 }).busy, false);
    ok("busy: smart_toy while the agent works, hidden by barIndicator false");

    // The hands icon: whatever barIndicator says; pulsing only while a computer-use call runs
    const h = A.indicator({ barIndicator: false, hands: { present: true, active: false } });
    assert.strictEqual(h.hands, true);
    assert.strictEqual(h.handsActive, false);
    assert.strictEqual(h.shown, true);
    const ha = A.indicator({ barIndicator: false, hands: { present: true, active: true } });
    assert.strictEqual(ha.handsActive, true);
    assert.strictEqual(A.indicator({ hands: { present: false, active: true } }).handsActive, false);
    assert.strictEqual(A.indicator({ hands: { present: false, active: true } }).shown, false);
    assert.strictEqual(A.indicator({ hands: { present: "true" } }).hands, false);
    assert.strictEqual(A.indicator({ hands: null }).hands, false);
    ok("hands: pan_tool while the agent has computer-use tools, not hidden by barIndicator; pulse while active");

    const ind = A.indicator({ busy: true });
    assert.strictEqual(A.privacyShown(false, false, ind), true);
    assert.strictEqual(A.privacyShown(false, false, none), false);
    assert.strictEqual(A.privacyShown(true, false, none), true);
    assert.strictEqual(A.privacyShown(false, true, none), true);
    assert.strictEqual(A.privacyShown(false, false, null), false);
    ok("the privacy group collapses only when the mic, screen capture, agent and dictation are all off");
}

// ---- bindName: the panic key's live keys for the tooltip
{
    const fb = "Super+Shift+Esc";
    const bind = (modmask, key, extra) => Object.assign({ modmask: modmask, submap: "", key: key, keycode: 0,
        release: false, dispatcher: "global", arg: "quickshell:agentPanic", description: "" }, extra || {});
    assert.strictEqual(A.bindName([bind(65, "Escape")], "agentPanic", fb), "Super+Shift+Esc");
    assert.strictEqual(A.bindName([bind(12, "p")], "agentPanic", fb), "Ctrl+Alt+P");
    assert.strictEqual(A.bindName([bind(64 + 4 + 8 + 1, "F12")], "agentPanic", fb), "Super+Ctrl+Alt+Shift+F12");
    assert.strictEqual(A.bindName([bind(64, "", { keycode: 9 })], "agentPanic", fb), "Super+code:9");
    // the exec twin and other globals are not it; a bind outside a submap wins over one in a submap
    const list = [
        { modmask: 65, submap: "", key: "Escape", dispatcher: "exec", arg: "x agent-panic.py" },
        bind(65, "Escape", { arg: "quickshell:agentPanicX" }),
        bind(64, "F1", { submap: "nexus-capture" }),
        bind(64, "F2", { release: true }),
        bind(64, "F3"),
    ];
    assert.strictEqual(A.bindName(list, "agentPanic", fb), "Super+F3");
    assert.strictEqual(A.bindName([bind(64, "F3"), bind(64, "F1", { submap: "vm" })], "agentPanic", fb), "Super+F3");
    assert.strictEqual(A.bindName([bind(64, "F1", { submap: "vm" })], "agentPanic", fb), "Super+F1");
    for (const bad of [undefined, null, {}, "[]", [], [null, 3, "x"], [bind(64, "")], [bind(64, "x".repeat(41))]])
        assert.strictEqual(A.bindName(bad, "agentPanic", fb), fb, JSON.stringify(bad));
    // The shape Hyprland's Lua config gives (`hyprctl binds -j` on Hyprland 0.57, keys copied, values made up): the
    // dispatcher "HL.Dispatcher(global)" and an opaque number for arg, so the bind is known by its description
    const live = (modmask, key, description, extra) => Object.assign({ locked: true, mouse: false, release: false,
        repeat: false, longPress: false, non_consuming: false, auto_consuming: false, has_description: true,
        modmask: modmask, submap: "", submap_universal: "true", key: key, keycode: 0, catch_all: false,
        description: description, allow_input_capture: false, dispatcher: "HL.Dispatcher(global)", arg: "57" },
        extra || {});
    const panicText = "Shell: Stop the agent, its computer-use tools and running reviews";
    assert.strictEqual(A.bindName([live(68, "Escape", panicText)], "agentPanic", fb), "Super+Ctrl+Esc",
        "remapped to Super+Ctrl+Escape: the live keys, by the description");
    assert.strictEqual(A.bindName([live(64, "F5", "Shell: Toggle bar"), live(65, "x", panicText, { release: true }),
        live(68, "Escape", panicText, { dispatcher: "HL.Dispatcher(exec)" })], "agentPanic", fb), fb,
        "another global, a release bind and an exec twin are not it");
    assert.strictEqual(A.bindName([live(4, "d", "Shell: Dictate into the assistant", { arg: "12" })],
        "assistantDictate", "Super+Ctrl+D"), "Ctrl+D");
    assert.strictEqual(A.bindName([live(4, "d", panicText, { arg: "quickshell:other" })], "agentPanic", fb), fb,
        "a named arg must be the global's own name");
    ok("bindName: the live keys of the global (remapped too), the fallback when not bound or unreadable");
}

// ---- keybinds.lua as Nexus reads it (nexus-keybinds.py list, on a copy, in a made-up home)
const TMP = process.env.AGENT_BINDS_TMP;
assert.ok(TMP && fs.existsSync(TMP), "run through run.sh");
const hypr = path.join(TMP, "hypr");
cp.execFileSync("cp", ["-r", path.join(ROOT, "dots/.config/hypr"), hypr]);
const nexus = path.join(II, "scripts/caelestia4/nexus-keybinds.py");
const nk = (...args) => JSON.parse(cp.execFileSync("python3", ["-I", nexus, "--hypr", hypr, ...args],
                                                  { encoding: "utf8" }) || "null");
const dumpRaw = () => JSON.parse(cp.execFileSync("lua", [path.join(II, "scripts/caelestia4/nexus-keybinds-dump.lua"),
                                                       hypr], { encoding: "utf8" }));
const customBefore = fs.readFileSync(path.join(hypr, "custom/keybinds.lua"), "utf8");
{
    const listed = nk("list");
    assert.deepStrictEqual(listed.errors, [], "the config loads in the dump");
    const by = global => listed.shortcuts.filter(s => s.action?.name === "global" && s.action.args?.["1"] === global);
    const want = [
        ["quickshell:assistantAgent", "SUPER + CTRL + A", "Open the agent", 1],
        ["quickshell:assistantTerminal", "SUPER + CTRL + SHIFT + A", "Continue the agent's session in a terminal", 1],
        ["quickshell:assistantDictate", "SUPER + CTRL + D", "Dictate into the assistant", 1],
        ["quickshell:assistantSelection", "SUPER + CTRL + E", "Ask about the selected text", 1],
        ["quickshell:agentPanic", "SUPER + SHIFT + Escape", "Stop the agent, its computer-use tools and running reviews", 2],
    ];
    for (const [g, keys, title, count] of want) {
        const found = by(g);
        assert.strictEqual(found.length, 1, g);
        const s = found[0];
        assert.strictEqual(s.keys, keys, g);
        assert.strictEqual(s.title, title, g);
        assert.strictEqual(s.category, "Shell", g);
        assert.strictEqual(s.source, "default", g);
        assert.strictEqual(s.submap, "", g);
        assert.strictEqual(s.count, count, g);
        assert.strictEqual(s.conflict, undefined, g + " has keys of its own");
        assert.strictEqual(s.hidden, false, g);
        assert.strictEqual(s.locked, g === "quickshell:agentPanic", g);
        assert.strictEqual(s.universal, g === "quickshell:agentPanic", g);
    }
    ok("the five shortcuts: their keys, Shell titles (cheatsheet, Nexus), no conflict; the panic key locked and in " +
       "every submap");

    // The panic pair, line by line: the global and its exec twin, both locked and in every submap
    const raw = dumpRaw().binds.filter(b => b.keys === "SUPER + SHIFT + Escape");
    assert.strictEqual(raw.length, 2);
    const glob = raw.find(b => b.action.name === "global");
    const exec = raw.find(b => b.action.name === "exec_cmd");
    assert.ok(glob && exec);
    assert.deepStrictEqual(glob.opts, { locked: true, submap_universal: true,
                                       description: "Shell: Stop the agent, its computer-use tools and running reviews" });
    assert.deepStrictEqual(exec.opts, { locked: true, submap_universal: true });
    assert.strictEqual(exec.action.args["1"],
        "/usr/bin/env python3 -I $HOME/.config/quickshell/$qsConfig/scripts/caelestia4/agent-panic.py");
    assert.ok(!/qs -c|TEST_ALIVE|\|\|/.test(exec.action.args["1"]), "no qsIsAlive guard: it runs with a stuck shell");
    assert.ok(fs.existsSync(path.join(II, "scripts/caelestia4/agent-panic.py")), "the script it runs exists");
    ok("the panic key: the global and the exec twin (python3 -I agent-panic.py, no arguments, no guard)");

    // The binds that were there stay as they were
    const keep = [["SUPER + A", "quickshell:sidebarLeftToggle"],
                  ["SUPER + ALT + A", "quickshell:sidebarLeftToggleDetach"],
                  ["SUPER + SHIFT + A", "quickshell:regionSearch"], ["CTRL + SHIFT + Escape", null],
                  ["CTRL + SHIFT + ALT + Escape", null], ["CTRL + SUPER + SHIFT + D", "quickshell:toggleLightDark"]];
    const norm = k => k.toUpperCase().split("+").map(x => x.trim()).sort().join("+");
    for (const [keys, g] of keep) {
        const s = listed.shortcuts.find(x => norm(x.keys) === norm(keys) && x.submap === "");
        assert.ok(s, keys);
        if (g !== null) assert.strictEqual(s.action.args["1"], g, keys);
        assert.ok(!/assistant|agentPanic/.test(JSON.stringify(s.action)), keys);
    }
    ok("Super+A, Super+Alt+A, Super+Shift+A, Ctrl+Shift+Esc, Ctrl+Shift+Alt+Esc and Super+Ctrl+Shift+D unchanged");

    // Nexus moves the pair together: a remap of the panic key gives both binds the new keys
    const panicId = by("quickshell:agentPanic")[0].id;
    const free = "SUPER + CTRL + ALT + Escape";
    assert.ok(!listed.shortcuts.some(s => norm(s.keys) === norm(free)), "the new keys are free");
    cp.execFileSync("python3", ["-I", nexus, "--hypr", hypr, "remap", panicId, free], { encoding: "utf8" });
    const after = nk("list").shortcuts.filter(s => s.action?.args?.["1"] === "quickshell:agentPanic");
    assert.strictEqual(after.length, 1);
    assert.strictEqual(after[0].currentKeys, free);
    assert.strictEqual(after[0].count, 2, "the exec twin moved with it");
    assert.strictEqual(fs.readFileSync(path.join(hypr, "custom/keybinds.lua"), "utf8"), customBefore,
                       "custom/keybinds.lua is never written");
    ok("a remap in Nexus moves the panic pair together, and never writes custom/keybinds.lua");
}

// ---- agentStatus.js reviews(): running reviews and waiting requests, counted apart
{
    const att = ended => ({ attempt: "a", ended });
    const snap = (live, cards, extra) => ({ attempts: [...Array(live).fill(0).map(() => att("")), att("stopped"), att("finished")].concat(extra || []),
        cards: Array(cards).fill(0).map((_, i) => ({ decision: "d" + i })) });
    for (const [live, cards] of [[0, 0], [2, 0], [1, 2], [0, 1]]) {
        const s1 = snap(live, cards), frozen = JSON.stringify(s1);
        const r1 = A.reviews(true, s1), r2 = A.reviews(true, s1);
        assert.deepStrictEqual(r1, { active: live, waiting: cards, shown: live + cards > 0 });
        assert.deepStrictEqual(r1, r2);
        assert.strictEqual(JSON.stringify(s1), frozen, "the snapshot is not changed");
        assert.deepStrictEqual(A.reviews(false, s1), { active: 0, waiting: 0, shown: false }, "Review off: nothing, whatever the snapshot");
    }
    for (const bad of [null, undefined, {}, { attempts: "x", cards: 3 }, { attempts: [null, 1, "a"], cards: [] }, []])
        assert.deepStrictEqual(A.reviews(true, bad), { active: 0, waiting: 0, shown: false });
    assert.ok(!("total" in A.reviews(true, snap(1, 2))), "never one sum");
    ok("reviews(): active and waiting are counted apart, ended attempts are not active, Review off shows nothing");
}

// ---- KeybindBridge.qml: the five shortcuts, the hand-off connection and the `assistant` IPC target (pins; they run
// for real in tools/tests/agent-binds-loop)
// The { } block that opens at or after index i
function blockAt(text, i) {
    let depth = 0;
    for (let j = text.indexOf("{", i); j < text.length; j++) {
        if (text[j] === "{") depth++;
        else if (text[j] === "}" && --depth === 0) return text.slice(i, j + 1);
    }
    throw new Error("unclosed block at " + i);
}
const blocks = (text, opener) => {
    const out = [];
    for (let i = text.indexOf(opener); i >= 0; i = text.indexOf(opener, i + 1)) out.push(blockAt(text, i));
    return out;
};
{
    const text = code(read("modules/caelestia/KeybindBridge.qml"));
    const sc = {};
    for (const b of blocks(text, "GlobalShortcut {")) sc[/name: "([^"]+)"/.exec(b)[1]] = b;
    const handlers = b => [...b.matchAll(/^\s*(on\w+): (.*)$/gm)].map(m => m[1] + " " + m[2].trim()).sort();
    assert.deepStrictEqual(handlers(sc.assistantAgent), ["onPressed root.openAgent()"]);
    assert.deepStrictEqual(handlers(sc.assistantTerminal), ["onPressed root.terminalHandoff()"]);
    assert.deepStrictEqual(handlers(sc.assistantDictate),
                           ["onPressed root.dictatePressed()", "onReleased root.dictateReleased()"]);
    assert.deepStrictEqual(handlers(sc.assistantSelection), ["onPressed root.askSelection()"]);
    assert.deepStrictEqual(handlers(sc.agentPanic), ["onPressed root.panicKey()"]);
    const fn = name => blockAt(text, text.indexOf(`function ${name}(`));
    assert.ok(/E4Acp\.AcpClient\.panic\(false\);/.test(fn("panicKey")),
              "the key passes false: the exec twin runs the script");
    assert.ok(!/panic\(true\)/.test(fn("panicKey")));
    assert.ok(/E4Acp\.AcpClient\.handOffToTerminal\(true\)/.test(fn("terminalHandoff")));
    ok("the five shortcuts call their functions; the panic key calls panic(false)");

    const ipc = blocks(text, "IpcHandler {").filter(b => /target: "assistant"/.test(b));
    assert.strictEqual(ipc.length, 1, "one assistant target");
    const fns = [...ipc[0].matchAll(/function (\w+)\(/g)].map(m => m[1]);
    assert.deepStrictEqual(fns, ["agent", "panic", "reviews"], "agent, panic and reviews: no dictate, no terminal (C18)");
    // reviews() only shows a page: it goes through openReviews, which sets the page before the drawer opens and
    // touches neither the backend nor the agent
    assert.ok(/function reviews\(\): void \{\s*root\.openReviews\(\);\s*\}/.test(ipc[0]));
    const openReviews = fn("openReviews");
    assert.ok(/if \(!root\.aiAllowed\)\s*return;\s*if \(!E4Team\.TeamController\.showReviews\(\)\)\s*return;\s*root\.assistant\(true\);/.test(openReviews));
    assert.ok(!/backend|AcpClient|Dictation|AssistantHandoff|focusTimer/.test(openReviews), "openReviews touches nothing of Single");
    assert.ok(/function panic\(\): void \{\s*E4Acp\.AcpClient\.panic\(true\);\s*\}/.test(ipc[0]),
              "IPC panic runs the script");
    assert.ok(!/Dictation|handOffToTerminal|[sS]election|property/.test(ipc[0]));
    ok("IPC target assistant: exactly agent(), panic() and reviews(); panic(true)");

    const conn = blocks(text, "Connections {").filter(b => /target: E4S\.AssistantHandoff/.test(b));
    assert.strictEqual(conn.length, 1);
    assert.ok(/function onOpenRequested\(\): void \{\s*if \(!root\.aiAllowed\)\s*return;/.test(conn[0]));
    assert.ok(/\n\s*root\.assistant\(true\);\s*\}\s*target:/.test(conn[0]));
    ok("a staged hand-off opens the sidebar (while AI is allowed)");

    // policies.ai 0 (no AI): the agent keys and the IPC agent() do nothing; only the panic key is not gated
    assert.ok(/readonly property bool aiAllowed: \(E4C\.Config\.options\?\.policies\?\.ai \?\? 1\) !== 0/.test(text));
    for (const name of ["openAgent", "terminalHandoff", "dictatePressed", "askSelection"])
        assert.ok(/^\w+\([^)]*\): void \{\s*if \(!root\.aiAllowed\)\s*return;/.test(fn(name).replace(/^function /, "")),
                  name + " returns first while AI is off");
    assert.ok(/if \(root\.aiAllowed && E4S\.Dictation\.enabled/.test(fn("dictateReleased")));
    assert.ok(!/aiAllowed/.test(fn("panicKey")) && !/aiAllowed/.test(ipc[0]), "stopping is never gated");
    assert.ok(/function agent\(\): void \{\s*root\.openAgent\(\);\s*\}/.test(ipc[0]), "IPC agent() goes through openAgent");
    ok("AI off (policies.ai 0): the agent keys, IPC agent() and a hand-off do nothing; panic is never gated");
}

// ---- StatusIcons.qml and popouts/Privacy.qml read agentStatus.js, and AcpClient / Dictation only once in use
for (const f of ["modules/caelestia/bar/components/StatusIcons.qml", "modules/caelestia/bar/popouts/Privacy.qml"]) {
    const text = code(read(f));
    assert.ok(/import "(\.\.\/components\/)?agentStatus\.js" as AgentStatus/.test(text), f);
    assert.ok(/readonly property var agentInd: AgentStatus\.indicator\(/.test(text), f);
    // every read of AcpClient or Dictation is behind the option that says it is in use
    const reads = [...text.matchAll(/^.*\bE4(Acp\.AcpClient|S\.Dictation)\b.*$/gm)].map(m => m[0].trim());
    assert.ok(reads.length >= 3, f);
    for (const line of reads)
        assert.ok(/root\.acpInUse (&&|\?) E4Acp\.AcpClient\.(busy|hands)\b/.test(line) ||
                  /root\.dictationOn \? E4S\.Dictation\.daemonState\b/.test(line), f + ": " + line);
    assert.ok(new RegExp(/acpInUse: aiOptions\.backend === "acp" \|\| /.source
        + /\(aiOptions\.acp\?\.computerUse \?\? false\)\s*\|\| E4Root\.GlobalStates\.agentStarted/.source).test(text),
        f + ": also once the agent was started (/backend builtin does not stop its turn)");
    assert.ok(/"barIndicator": root\.aiOptions\.acp\?\.barIndicator \?\? true/.test(text), f);
    assert.ok(!/\.(ensureStarted|start|toggle|panic|handOffToTerminal|sendUserMessage)\(/.test(
        text.replace(/AgentStatus\.\w+\(|Qt\.\w+\(/g, "")), f + " starts nothing");
}
{
    const text = code(read("modules/caelestia/bar/components/StatusIcons.qml"));
    assert.ok(/if \(entry\.id === "privacy"\) \/\/ caelestia4\s*return !root\.privacyShown;/.test(text));
    assert.ok(/implicitHeight: root\.privacyShown \? privacyCol\.implicitHeight : 0/.test(text));
    assert.ok(/privacyShown: AgentStatus\.privacyShown\(root\.micInUse, root\.screenCaptured, root\.agentInd\)/
        .test(text));
    const icons = blocks(text, "MaterialIcon {");
    const icon = name => icons.filter(b => b.includes(`text: "${name}"`) || b.includes(`|| "${name}"`));
    assert.ok(/visible: root\.agentInd\.busy\b/.test(icon("smart_toy")[0]));
    const hands = icon("pan_tool")[0];
    assert.ok(/visible: root\.agentInd\.hands\n/.test(hands) && /m3error/.test(hands));
    // caelestia4: pulsing through CappedPulse (time-limited; tools/tests/capped-pulse)
    assert.ok(/CappedPulse \{[^}]*target: handsIcon[^}]*active: root\.agentInd\.handsActive/.test(hands));
    assert.ok(/visible: root\.agentInd\.dictation !== ""/.test(icon("mic").find(b => /agentInd/.test(b))));
    ok("the bar: the group shows the agent, its computer-use tools and dictation, and reads them only when in use");

    // Reviews in the bar: two numbers, read only with Review on; the click sets the page before it opens the drawer
    assert.ok(/reviewInd: AgentStatus\.reviews\(root\.reviewOn,\s*root\.reviewOn && E4Team\.TeamController\.changes >= 0 \? E4Team\.TeamController\.snapshot\(\) : null\)/.test(text));
    assert.ok(/visible: root\.reviewInd\.waiting > 0\s*text: String\(root\.reviewInd\.waiting\)/.test(text) && /visible: root\.reviewInd\.active > 0\s*text: String\(root\.reviewInd\.active\)/.test(text));
    assert.ok(/onTapped: if \(E4Team\.TeamController\.showReviews\(\)\) E4Root\.GlobalStates\.sidebarLeftOpen = true/.test(text));
    // ai.review.barCounts (Nexus: Show reviews in the bar) off hides them: only an explicit false does, so an older
    // config without the key keeps showing them
    assert.ok(/readonly property bool reviewOn: \(aiOptions\.review\?\.enabled \?\? false\) && aiOptions\.review\?\.barCounts !== false\n/.test(text));
    assert.ok(!/TeamController\.(decide|cancel|start|plan|importReply|panic)\(/.test(text), "the bar answers and starts nothing");
    ok("the bar: review counts are two numbers, and a click only opens the list");

    const pop = code(read("modules/caelestia/bar/popouts/Privacy.qml"));
    assert.ok(/AgentStatus\.bindName\(E4S\.HyprlandKeybinds\.keybinds, "agentPanic", "Super\+Shift\+Esc"\)/.test(pop));
    assert.ok(/\(root\.agentInd\.busy \|\| root\.agentInd\.hands\)\s*\?/.test(pop),
              "the binds are read only when shown");
    assert.ok(/Tr\.tr\("%1 stops it"\)\.arg\(root\.panicKeys\)/.test(pop));
    assert.ok(/!root\.agentInd\.shown/.test(pop), "the empty line only when nothing is on");
    ok("the popout: what it is and the panic key's live keys");
}

console.log(`agent-binds: ${n} checks`);
