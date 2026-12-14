// caelestia4: load the same pure helpers as the shell, without Qt.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
function read(file) {
    return fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/services/team", file), "utf8");
}
function load(file, names) {
    const text = read(file);
    assert.match(text, /^\.pragma library\n/);
    assert.doesNotMatch(text, /\b(import|require|Qt|Quickshell|fetch|XMLHttpRequest|Process)\b/);
    return new Function(text.slice(text.indexOf("\n")) + "\nreturn { " + names + " };")();
}
const P = load("policy.js", "update, refusal");
const profiles = load("profiles.js", "list");
for (const ai of [0, undefined, null, -1, 3, "1"])
    assert.equal(P.refusal(P.update(null, ai, true), 1), "ai-off");
for (const review of [0, false, undefined, "true"])
    assert.equal(P.refusal(P.update(null, 1, review), 1), "review-off");
const first = P.update(null, 1, true);
assert.equal(P.update(first, 1, true), first);
for (const next of [P.update(first, 0, true), P.update(first, 2, true), P.update(first, 1, false)]) {
    assert.ok(P.refusal(next, first.revision));
    const back = P.update(next, 1, true);
    assert.equal(P.refusal(back, first.revision), "policy-changed");
    assert.equal(P.refusal(back, back.revision), "");
}
assert.equal(P.refusal(P.update(null, 2, true), 1), "");
console.log("ok: off, local-only and stale revisions including switching back");
const copy = profiles.list();
copy[0].permissions.push("write");
copy[1].revision++;
assert.deepEqual(profiles.list(), ["fake-a", "fake-b"].map(providerId => ({
    providerId, revision: 1, transport: "fake", locality: "local", permissions: ["read-brief"]
})));
console.log("ok: two independent, local profiles with only the simulated brief permission");
const controller = read("TeamController.qml").replace(/\/\/.*$/gm, "");
assert.doesNotMatch(controller, /\b(Ai|AcpClient|AssistantHandoff|draft|Process|FileView|Socket|XMLHttpRequest|fetch|IpcHandler|WorkerScript)\b|Quickshell\.|Qt\./);
console.log("ok: controller has no Single, clipboard, process, network or file APIs");
