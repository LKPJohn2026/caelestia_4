#!/usr/bin/env node
// caelestia4: sessioncommands.js (kindOf, isPlain, toList, questions, verdict): which session commands are a power-off or a restart, read as
// Caelestia's SessionManager::exec reads them. Prints "ok: ..." lines; exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const src = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/adapters/sessioncommands.js"), "utf8");
assert.ok(src.startsWith(".pragma library\n"), "sessioncommands.js is a .pragma library");
const code = src.split("\n").filter(l => !/^\s*\/\//.test(l)).join("\n");
for (const m of ["flatMap", ".flat(", ".at(", "Array.isArray", "??="])
    assert.ok(!code.includes(m), `sessioncommands.js uses ${m}`);
const S = new Function(src.replace(/^\.pragma library\s*/, "") + "\nreturn { kindOf, isPlain, toList, questions, verdict };")();
const ok = name => console.log("ok: " + name);

const cases = [
    [["poweroff"], "poweroff"],
    [["reboot"], "reboot"],
    [["systemctl", "poweroff"], "poweroff"],
    [["loginctl", "reboot"], "reboot"],
    [["systemctl", "power-off"], "poweroff"],
    [["Power_Off"], "poweroff"],
    [["systemctl", "poweroff", "-i"], ""],
    [["systemctl", "reboot", "--firmware-setup"], ""],
    [["suspend"], ""],
    [["systemctl", "suspend"], ""],
    [["loginctl", "terminate-user", ""], ""],
    [[], ""],
];
for (const [cmd, want] of cases)
    assert.strictEqual(S.kindOf(cmd), want, JSON.stringify(cmd));
ok("kindOf: bare, systemctl and loginctl forms; custom forms and other actions are not a power-off");
assert.strictEqual(S.kindOf(null), "");
assert.strictEqual(S.kindOf(undefined), "");
ok("kindOf: nothing given");
// A Qt sequence is array-like, not an Array
const seq = { length: 2, 0: "systemctl", 1: "reboot" };
assert.strictEqual(S.kindOf(seq), "reboot");
assert.deepStrictEqual(S.toList(seq), ["systemctl", "reboot"]);
ok("an array-like Qt sequence reads the same");
assert.strictEqual(S.isPlain(["systemctl", "poweroff"]), true);
assert.strictEqual(S.isPlain(["reboot"]), true);
assert.strictEqual(S.isPlain(["systemctl", "reboot", "--firmware-setup"]), false);
assert.strictEqual(S.isPlain(["suspend"]), false);
ok("isPlain: only the plain power action");
const firmware = ["systemctl", "reboot", "--firmware-setup"];
assert.deepStrictEqual(S.questions("poweroff", ["poweroff"]), ["CanPowerOff"]);
assert.deepStrictEqual(S.questions("reboot", ["systemctl", "reboot"]), ["CanReboot"]);
assert.deepStrictEqual(S.questions("reboot", firmware), ["CanReboot", "CanRebootToFirmwareSetup"]);
ok("questions: what logind is asked; the firmware restart is a restart too");
for (const [said, want] of [['s "yes"\n', ""], ['s "challenge"\n', ""], ["", ""], ['s "na"\n', "na"], ['s "no"\n', "no"],
    ['s "yes"\ns "na"\n', "na"], ['s "no"\ns "yes"\n', "no"], ['s "inhibited"\n', "inhibited"],
    ['s "inhibited"\ns "na"\n', "na"], ['s "inhibitor-blocked"\n', "blocked"], ['s "challenge-inhibitor-blocked"\n', "blocked"]])
    assert.strictEqual(S.verdict(said), want, JSON.stringify(said));
ok("verdict: every answer logind documents (systemd 263), and none");
