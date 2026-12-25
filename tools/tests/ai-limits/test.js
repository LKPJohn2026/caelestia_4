#!/usr/bin/env node
// caelestia4: see run.sh. Prints "ok: ..." lines; exits non-zero on the first failure
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const src = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/adapters/ailimits.js"), "utf8");
assert.ok(src.startsWith(".pragma library\n"), "ailimits.js is a .pragma library");
const names = [...src.matchAll(/^function (\w+)/gm)].map(m => m[1]);
const L = new Function(src.replace(/^\.pragma library$/m, "") + `\nreturn { ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);
const NOW = 1800000000; // s
const win = (key, percent, resetsAt, minutes, label) => ({ key, minutes: minutes ?? 300, label: label ?? "", percent, resetsAt: resetsAt ?? null });

assert.deepStrictEqual([0, 74, 75, 89, 90, 100].map(L.level), ["ok", "ok", "warn", "warn", "high", "high"]);
ok("a warning from 75 %, high from 90 %");

const some = [win("a", 40, NOW + 60), win("b", 95, NOW - 1), win("c", 60, null), win("d", 10, NOW + 30)];
assert.strictEqual(L.worst(some, NOW), 60);
assert.deepStrictEqual(L.live(some, NOW).map(w => w.key), ["a", "c", "d"]);
assert.strictEqual(L.nextReset(some, NOW), NOW + 30);
assert.strictEqual(L.worst([], NOW), -1);
assert.strictEqual(L.worst([win("b", 95, NOW)], NOW), -1);
assert.strictEqual(L.nextReset([win("c", 60, null)], NOW), 0);
ok("the highest of the windows still running: one that has reset says nothing");

const h = 3600;
assert.strictEqual(L.pace(win("a", 0, NOW + 5 * h), NOW), 0);
assert.strictEqual(L.pace(win("a", 0, NOW + 2.5 * h), NOW), 0.5);
assert.strictEqual(L.pace(win("a", 0, NOW), NOW), 1);
assert.strictEqual(L.pace(win("a", 0, NOW + 9 * h), NOW), 0);
assert.strictEqual(L.pace(win("a", 0, null), NOW), null);
assert.strictEqual(L.pace({ ...win("a", 0, NOW + h), minutes: null }, NOW), null);
ok("how much of a window is over: at its start, middle and end, and unknown");

const M = 60000, T = NOW * 1000;
assert.strictEqual(L.wait(T, T, 0, 15, 30000), 15 * M);
assert.strictEqual(L.wait(T, T - 5 * M, 0, 15, 30000), 10 * M);
assert.strictEqual(L.wait(T, T - 60 * M, 0, 15, 30000), 30000);
assert.strictEqual(L.wait(T, 0, 0, 15, 30000), 30000);
assert.strictEqual(L.wait(T, T + 999 * M, 0, 15, 30000), 30000);
assert.deepStrictEqual([1, 2, 3, 4, 99].map(n => L.wait(T, T, n, 15, 0) / M), [30, 60, 120, 120, 120]);
assert.strictEqual(L.wait(T, T, 5, 120, 0), 120 * M);
ok("asked again after the time set, twice that after each failure, 2 hours at most, never at once");

const good = { windows: some, checkedMs: T, error: "", failures: 0 };
assert.deepStrictEqual(L.after(good, { error: "timeout", windows: [] }, T + M), { windows: some, checkedMs: T, error: "timeout", failures: 1 });
assert.deepStrictEqual(L.after({ ...good, failures: 3 }, { error: "", windows: [some[0]] }, T + M), { windows: [some[0]], checkedMs: T + M, error: "", failures: 0 });
for (const error of ["notInstalled", "notSignedIn"])
  assert.deepStrictEqual(L.after(good, { error, windows: [] }, T + M), { windows: [], checkedMs: 0, error, failures: 1 });
ok("a failure keeps the last numbers with their time; signed out or gone, there are none");
const none = { error: "unsupported", windows: [] };
const once = L.after(good, none, T + M);
assert.deepStrictEqual(once, { windows: some, checkedMs: T, error: "unsupported", failures: 1 });
assert.deepStrictEqual(L.after(once, none, T + 2 * M), { windows: [], checkedMs: 0, error: "unsupported", failures: 2 });
ok("no limits reported once keeps the last numbers too, twice in a row they go");

assert.deepStrictEqual(L.parse('{"error": "", "windows": [{"percent": 3}, {"percent": "4"}, null]}'), { error: "", windows: [{ percent: 3 }] });
for (const bad of ["", "null", "7", "{", '{"error": ""}', '{"windows": []}', '{"error": 0, "windows": []}'])
  assert.deepStrictEqual(L.parse(bad), { error: "failed", windows: [] });
ok("anything but the script's line is a failure");

const told = L.fromAcp({ fiveHour: { utilization: 0.294, resetsAt: NOW + h, status: "" }, sevenDay: { utilization: 1.2, resetsAt: null } });
assert.deepStrictEqual(told, [win("session", 29, NOW + h), win("weekly_all", 100, null, 10080)]);
assert.deepStrictEqual(L.fromAcp(null), []);
assert.deepStrictEqual(L.fromAcp({ fiveHour: null, sevenDay: null }), []);
const own = win("weekly_scoped:2", 5, null, 10080, "Fable");
assert.deepStrictEqual(L.merge([win("session", 1), own], told), [told[0], own, told[1]]);
ok("what a chat tells takes the place of the same windows; a model's own limit stays");
// The names above are the ones the script gives
const script = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/scripts/caelestia4/ai-limits.py"), "utf8");
assert.ok(script.includes('CLAUDE_MINUTES = {"session": 300, "weekly_all": 10080,'));
