#!/usr/bin/env node
// caelestia4: tests for services/acp/present.js and static checks of the agent backend's QML (AcpClient.qml,
// AcpPermissionBox.qml, the hooks in AiChat.qml and AiMessage.qml). Usage: tools/tests/acp-client/run.sh
// The client itself runs against the stub agent in Quickshell in tools/tests/acp-loop.
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("assert");
const { spawnSync } = require("child_process");
const II = path.join(__dirname, "../../../dots/.config/quickshell/ii");
const read = p => fs.readFileSync(path.join(II, p), "utf8");
const lib = (p, names) => new Function(read(p).replace(/^\.pragma library$/m, "") + `\nreturn { ${names.join(", ")} };`)();
const text = read("services/acp/present.js");
const P = lib("services/acp/present.js", ["agentArgv", "expandHome", "relayArgv", "lineCapKiB", "agentConfig", "agentNames", "sameRecipient",
    "label", "usageText", "roleFor", "partFor", "toolText", "messageContent", "toolDone", "approvalText", "readSessions",
    "sessionsText", "privateWriteArgv", "promptFits", "kibOf", "newTaints"]);
const Safety = lib("services/ai/safety.js", ["breakFences", "capOutput", "canFence"]);
const ok = name => console.log("ok: " + name);
const deps = { breakFences: Safety.breakFences, capOutput: Safety.capOutput, limit: 400 };
const words = {
    kinds: { execute: "Runs a command", other: "Uses a tool", edit: "Edits a file" },
    statuses: { pending: "waiting", completed: "done", failed: "failed", cancelled: "stopped" },
    plan: "Plan", notes: { stopped: "Stopped." }
};
const HOME = "/home/u";

// ---- the file itself
assert.ok(text.startsWith(".pragma library\n"));
assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(text), "present.js imports nothing");
assert.ok(!/\(\?<[=!]/.test(text), "no lookbehind");
const code = text.replace(/\/\/.*$/gm, "");
assert.ok(!/\b(Date|Math\.random|setTimeout|console)\b/.test(code), "no clock, randomness or log");
assert.ok(!/[\u2028\u2029\u200b-\u200f]/.test(text), "no raw separator or invisible characters in the source");
ok("present.js is a pure library");

// ---- the agent's argv: split on white space, ~ is home, nothing else expanded, no shell
assert.deepStrictEqual(P.agentArgv("~/.local/share/x/bin/agent --flag  value", HOME), ["/home/u/.local/share/x/bin/agent", "--flag", "value"]);
assert.deepStrictEqual(P.agentArgv("  /usr/bin/env python3 -I ~/a.py  ", HOME), ["/usr/bin/env", "python3", "-I", "/home/u/a.py"]);
assert.deepStrictEqual(P.agentArgv("agent $(touch /tmp/x) `id` ${HOME} ~other/x a~/b", HOME), ["agent", "$(touch", "/tmp/x)", "`id`", "${HOME}", "~other/x", "a~/b"]);
assert.deepStrictEqual(P.agentArgv("~", HOME + "/"), ["/home/u"]);
for (const bad of ["", "   ", null, undefined, 3, "a\0b", Array(65).fill("w").join(" ")]) assert.strictEqual(P.agentArgv(bad, HOME), null, String(bad));
assert.deepStrictEqual(P.agentArgv("~/a", ""), ["~/a"], "no home: left as it is");
ok("the agent's command is split into argv with ~ only, no shell");

// ---- the relay's argv around it
const argv = P.relayArgv("/ii/scripts/caelestia4/acp-relay.py", 4096, ["/a/agent", "-x"]);
// timeout's own KILL (6 s) comes after the relay's KILL of the agent's group (1.5 s) and the client's KILL (4 s): the
// relay is never killed before it has ended what the agent started (tools/tests/acp-relay runs that order for real)
assert.deepStrictEqual(argv, ["timeout", "--kill-after=6", "365d", "/usr/bin/env", "python3", "-I", "/ii/scripts/caelestia4/acp-relay.py",
    "--max-line", String(4096 * 1024), "--", "/a/agent", "-x"]);
assert.strictEqual(P.relayArgv("/r.py", 100, ["a"])[8], String(256 * 1024), "at least 256 KiB");
assert.strictEqual(P.relayArgv("/r.py", 1e9, ["a"])[8], String(65536 * 1024), "at most 64 MiB");
for (const v of [0, -5, "x", null, undefined, NaN]) assert.strictEqual(P.lineCapKiB(v), 4096, String(v));
assert.strictEqual(P.relayArgv("relative.py", 4096, ["a"]), null);
assert.strictEqual(P.relayArgv("/r.py", 4096, []), null);
assert.ok(P.relayArgv("/r.py", 4096, ["a"]).every(w => typeof w === "string"));
ok("the relay's argv: timeout's own group, the line cap clamped, -- before the agent");

// ---- a prompt the relay's cap could not carry back on a load is refused (1 KiB kept for the replay's fields)
assert.deepStrictEqual(P.promptFits(255 * 1024, 256), { ok: true, bytes: 255 * 1024, cap: 256 * 1024 });
assert.strictEqual(P.promptFits(255 * 1024 + 1, 256).ok, false);
assert.strictEqual(P.promptFits(300 * 1024, 100).ok, false, "the cap clamped to 256 KiB as the relay's argv is");
assert.strictEqual(P.promptFits(4000 * 1024, undefined).ok, true, "the default 4096 KiB");
for (const bad of [NaN, -1, "5", null, undefined, Infinity]) assert.strictEqual(P.promptFits(bad, 256).ok, false, String(bad));
assert.deepStrictEqual([P.kibOf(0), P.kibOf(1), P.kibOf(1024), P.kibOf(1025)], [0, 1, 1, 2]);
ok("promptFits: a prompt longer than the line cap less 1 KiB is refused; sizes in KiB rounded up");

// ---- the taint reasons a chat names, each once
assert.deepStrictEqual(P.newTaints([], ["loaded-chat"]), ["loaded-chat"]);
assert.deepStrictEqual(P.newTaints(["loaded-chat"], ["loaded-chat", "web"]), ["web"]);
assert.deepStrictEqual(P.newTaints(["web", "loaded-chat"], ["loaded-chat", "web"]), []);
assert.deepStrictEqual(P.newTaints(null, ["web", "web", 3, "mcp"]), ["web", "mcp"]);
assert.deepStrictEqual(P.newTaints({ 0: "web", length: 1 }, { 0: "web", 1: "search", length: 2 }), ["search"], "lists as QML hands them over");
ok("newTaints: the reasons not yet named in the chat");

// ---- which agent, and whether the AI policy allows it
const agents = [
    { name: "Claude", command: "~/c/agent", cwd: "", startMode: "default", local: false, login: "L", install: "I" },
    { name: "Local", command: "/usr/bin/local-agent", cwd: "~/proj", local: true },
    { name: "Rel", command: "x", cwd: "proj", startMode: "" },
    { name: "Empty", command: "  " }
];
const listLike = { 0: agents[0], 1: agents[1], length: 2 }; // a list<var> as QML hands it over
let c = P.agentConfig(agents, "Claude", 1, HOME);
assert.ok(c.ok);
assert.deepStrictEqual(c.agent, { name: "Claude", argv: ["/home/u/c/agent"], cwd: "", startMode: "default", login: "L", install: "I", local: false });
assert.ok(P.sameRecipient(c.agent, { ...c.agent, login: "changed" }));
for (const entry of [null, { ...c.agent, name: "Other" }, { ...c.agent, local: true },
        { ...c.agent, argv: ["other"] }, { ...c.agent, cwd: "/other" }])
    assert.ok(!P.sameRecipient(c.agent, entry), "changed or removed recipient");
assert.strictEqual(P.agentConfig(listLike, "Local", 1, HOME).agent.cwd, "/home/u/proj");
assert.strictEqual(P.agentConfig(agents, "Rel", 1, HOME).agent.cwd, "", "a relative folder is not used");
assert.strictEqual(P.agentConfig(agents, "Rel", 1, HOME).agent.startMode, "default");
assert.strictEqual(P.agentConfig(agents, "Claude", 0, HOME).why, "policy-off");
assert.strictEqual(P.agentConfig(agents, "Claude", 2, HOME).why, "local-only", "local models only: an agent not marked local is refused");
assert.ok(P.agentConfig(agents, "Local", 2, HOME).ok, "one marked local is allowed");
assert.strictEqual(P.agentConfig([{ name: "S", command: "a", local: "true" }], "S", 2, HOME).why, "local-only", "only true counts");
assert.strictEqual(P.agentConfig(agents, "Nope", 1, HOME).why, "missing");
assert.strictEqual(P.agentConfig(agents, "Empty", 1, HOME).why, "no-command");
assert.strictEqual(P.agentConfig(null, "Claude", 1, HOME).why, "missing");
assert.deepStrictEqual(P.agentNames([...agents, null, { name: "" }, { command: "x" }]), ["Claude", "Local", "Rel", "Empty"]);
ok("the agent from ai.acp.agents; policies.ai 0 and 2 (not local) refuse it");

// ---- labels and the usage
assert.strictEqual(P.label("  Auto\n\tmode\u200b\u202e x  "), "Auto mode x");
assert.strictEqual(P.label("x".repeat(100)).length, 60);
assert.strictEqual(P.label(null), "");
assert.strictEqual(P.usageText({ used: 42007, size: 1000000 }), "4%");
assert.strictEqual(P.usageText({ used: 2e6, size: 1e6 }), "100%");
for (const u of [null, {}, { used: 5, size: 0 }, { used: -1, size: 10 }]) assert.strictEqual(P.usageText(u), "");
ok("labels are one short line; the context used as a percent");

// ---- messages
assert.deepStrictEqual(["user", "agent", "thought", "tool", "plan", "note", "boss", undefined].map(P.partFor),
    ["question", "answer", "thought", "tool", "plan", "note", "", ""], "what a message is does not follow its role");
assert.deepStrictEqual(["user", "agent", "thought", "tool", "plan", "note"].map(P.roleFor),
    ["user", "assistant", "assistant", "assistant", "assistant", "interface"]);
const thought = P.messageContent({ kind: "thought", text: "a ```\n</think><think> b" }, null, words, deps);
assert.ok(thought.startsWith("<think>\n") && thought.endsWith("\n</think>"));
assert.strictEqual((thought.match(/<\/think>/gi) ?? []).length, 1, "the thought can't close its block");
assert.ok(!thought.includes("```"), "nor open a fence");
assert.strictEqual(P.messageContent({ kind: "agent", text: "**hi** ```x```" }, null, words, deps), "**hi** ```x```", "agent text as it is (MessageTextBlock sanitises it)");
assert.strictEqual(P.messageContent({ kind: "note", note: "stopped", text: "Stopped" }, null, words, deps), "Stopped.");
assert.strictEqual(P.messageContent({ kind: "note", note: "other", text: "agent words" }, null, words, deps), "", "a note shows only our words");
const plan = P.messageContent({ kind: "plan", text: "[ ] a\n[x] ```b" }, null, words, deps);
assert.ok(plan.startsWith("**Plan**\n\n```\n") && plan.split("```").length === 3, "the plan in one fence");

const fences = s => (s.match(/^```/gm) ?? []).length;
const tool = { toolCallId: "t1", title: "rm x ``` </think>", kind: "execute", status: "failed", rawInput: { command: "rm x" },
    rawOutput: "User refused permission to run tool", content: [] };
let t = P.toolText(tool, words, deps);
assert.ok(t.startsWith("**Runs a command** · failed\n\n"), t);
assert.strictEqual(fences(t) % 2, 0);
assert.strictEqual(fences(t), 6, "title, input and output: three fences, none closed early");
assert.ok(t.includes('"command": "rm x"') && t.includes("User refused permission"));
assert.ok(!/<\/think>/.test(t), "the title can't close a think block");
t = P.toolText({ ...tool, kind: "nonsense", status: "in_progress", rawInput: {}, rawOutput: null, title: "",
    content: [{ type: "content", content: { type: "text", text: "```console\nout\n```" } },
              { type: "diff", path: "/w/f.txt", oldText: "a", newText: "b\nc" },
              { type: "terminal", terminalId: "x" }, { type: "content", content: { type: "image", data: "x" } }] }, words, deps);
assert.ok(t.startsWith("**Uses a tool**\n\n"), "an unknown kind is the general word, an unknown status none: " + t.slice(0, 40));
assert.ok(t.includes("```diff\n--- /w/f.txt\n+++ /w/f.txt\n-a\n+b\n+c\n```"));
assert.ok(t.includes("[terminal output not shown]") && t.includes("[content not shown]"));
assert.ok(!t.includes('"{}"') && !t.includes("```json"), "an empty input is left out");
assert.strictEqual(fences(t), 8);
t = P.toolText({ ...tool, rawOutput: "o".repeat(5000) }, words, { ...deps, limit: 400 });
assert.ok(t.length < 1500, "the output is cut to ai.toolOutputLimit: " + t.length);
t = P.toolText({ ...tool, rawOutput: "o".repeat(300000) }, words, { ...deps, limit: 0 });
assert.ok(t.length < 210000, "0 (all) still keeps at most 200000 characters");
t = P.toolText({ ...tool, rawOutput: { stdout: "x", code: 0 } }, words, deps);
assert.ok(t.includes('"stdout": "x"'), "a structured output as JSON");
t = P.toolText({ ...tool, rawInput: { command: "x".repeat(9000) } }, words, deps);
assert.ok(t.length < 6000, "the input is cut");
assert.strictEqual(P.messageContent({ kind: "tool", toolCallId: "t1" }, tool, words, deps), P.toolText(tool, words, deps));
assert.ok(P.toolDone({ status: "completed" }) && P.toolDone({ status: "failed" }) && P.toolDone({ status: "cancelled" }));
assert.ok(!P.toolDone({ status: "pending" }) && !P.toolDone(null));
ok("message text: thoughts and tool records fenced with breakFences, our words around them");

// ---- files
const approval = JSON.parse(P.approvalText({ toolCallId: "toolu_1", id: "e4:bar.position", value: "bottom" }, 1700000000999));
assert.deepStrictEqual(approval, { id: "e4:bar.position", value: "bottom", expires: 1700000000 + 120 });
assert.strictEqual(P.approvalText(null, 0), "");
const data = { current: { agent: "Claude", sessionId: "s-1", cwd: "/w" }, sessions: [{ agent: "Claude", sessionId: "s-1", cwd: "/w", title: "T", updatedAt: "x" }] };
assert.deepStrictEqual(P.readSessions(P.sessionsText(data)), { version: 1, ...data });
for (const bad of ["", "{", "[]", '{"version": 2, "sessions": [1]}', null])
    assert.deepStrictEqual(P.readSessions(bad), { version: 1, current: null, sessions: [] }, String(bad));
assert.strictEqual(P.readSessions('{"version": 1, "current": {"agent": 1}}').current, null);
assert.strictEqual(P.readSessions('{"version": 1, "sessions": {}}').sessions.length, 0);

// The private write, run for real in a temporary folder: 0700 folder, 0600 file, the text as given, nothing run
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "acp-client-"));
try {
    const marker = path.join(tmp, "pwned");
    const target = path.join(tmp, "a dir", "sub $(touch " + marker + ")", "f'x\".json");
    const body = `{"t": "$(touch ${marker}) \`touch ${marker}\` ; rm -rf / '\\"\n%s %n"}`;
    const w = P.privateWriteArgv(target, body);
    assert.strictEqual(w[0], "/bin/sh");
    assert.ok(!w[2].includes(target) && !w[2].includes(body), "values are arguments, not script text");
    const r = spawnSync(w[0], w.slice(1), { env: { PATH: "/usr/bin:/bin" } });
    assert.strictEqual(r.status, 0, String(r.stderr));
    assert.strictEqual(fs.readFileSync(target, "utf8"), body);
    assert.strictEqual(fs.statSync(target).mode & 0o777, 0o600);
    assert.strictEqual(fs.statSync(path.dirname(target)).mode & 0o777, 0o700);
    assert.ok(!fs.existsSync(marker), "nothing in the path or text ran");
    assert.deepStrictEqual(fs.readdirSync(path.dirname(target)), [path.basename(target)], "no temporary file left");
    // Written again: replaced whole
    const again = P.privateWriteArgv(target, "2");
    assert.strictEqual(spawnSync(again[0], again.slice(1)).status, 0);
    assert.strictEqual(fs.readFileSync(target, "utf8"), "2");
} finally {
    fs.rmSync(tmp, { recursive: true, force: true });
}
for (const bad of [["rel/x", "t"], ["/a\0b", "t"], ["/a", "t\0"], [null, "t"]]) assert.strictEqual(P.privateWriteArgv(...bad), null);
ok("the session index and the approval token: read back, private, nothing in them runs");

// ---- static checks of the QML
const client = read("services/acp/AcpClient.qml");
const box = read("modules/caelestia/assistant/aiChat/AcpPermissionBox.qml");
const msg = read("modules/caelestia/assistant/aiChat/AiMessage.qml");
const chat = read("modules/caelestia/assistant/AiChat.qml");
const config = read("modules/common/Config.qml");
const strip = s => s.replace(/^\s*\/\/.*$/gm, "");

// The client: the relay's argv from present.js, stdin open, no shell around the agent, the group ended on reload
assert.ok(/^pragma Singleton$/m.test(client) && /import "acp\.js" as Acp/.test(client) && /import "present\.js" as Present/.test(client));
assert.ok(/Present\.relayArgv\(root\.relayPath, [^\n]*found\.agent\.argv\)/.test(client));
assert.ok(/id: agentProc\n\s*stdinEnabled: true/.test(client));
assert.ok(!/"(ba)?sh", "-c"[^\n]*agent/i.test(client) && !/execDetached\([^\n]*argv/.test(client), "the agent is never run through a shell");
assert.ok(/Component\.onDestruction:[\s\S]*execDetached\(\["kill", "-TERM", "--", `-\$\{root\.agentPid\}`\]\)/.test(client));
assert.ok(/if \(root\.procAlive && root\.agentPid > 1\) Quickshell\.execDetached\(\["kill", "-KILL"/.test(client), "KILL only while ours still runs");
assert.ok(/Acp\.initializeParams\(/.test(client) && !/clientCapabilities/.test(client), "the capabilities come from acp.js ({})");
assert.ok(/Acp\.textPrompt\(root\.sess\.id, text\)/.test(client), "prompts are text only");
// Nothing is approved by itself: answerPermission is called by the box alone; the one automatic answer is a deny
// rule's reject_once (acp.js denyMatch)
assert.ok(!/approveCommand|rejectCommand/.test(client + box), "names the built-in approval box's checks would catch");
const answers = strip(client).match(/Acp\.answerPermission\(/g) ?? [];
assert.strictEqual(answers.length, 3, "answerPermission: the click, a deny rule's refusal, a computer-use refusal");
// The computer-use refusal answers only the reject_once option acp.js handsRefusal names (never an allow)
assert.ok(/const r = Acp\.handsRefusal\(s, key, root\.screenLocked\);\n\s*if \(r === null\) continue;\n[^\n]*\n\s*const line = Acp\.answerPermission\(s, key, r\.optionId, s\.permissions\[key\]\.at, false, root\.screenLocked\);/.test(client));
assert.ok(/const match = Acp\.denyMatch\(view, root\.commandRules, Safety\.ruleDecision\);[\s\S]{0,200}Acp\.answerPermission\(root\.sess, out\.key, match\.optionId, view\.at\)/.test(client));
assert.ok(!/Timer \{[^}]*answerPermission/.test(client), "no timer answers a request");
// The approval token before the answer, only from acp.js approvalFor (our settings tool, an allow click)
assert.ok(/const approval = Acp\.approvalFor\(root\.sess, key, optionId\);\n\s*const line = Acp\.answerPermission\(root\.sess, key, optionId, at, approval !== null, root\.screenLocked\);/.test(client));
// The locked screen reaches the box's view and the click (acp.js refuses a computer-use allow while locked)
assert.ok(/readonly property bool screenLocked: GlobalStates\.screenLocked \|\| root\.hyprlockUp\n/.test(client),
    "any lock: the shell's own and Hyprlock");
// Hyprlock never sets screenLocked: the shell's lock() marks its start, and a running hyprlock of this user is looked
// for (not only one the shell started) while computer use is on or a computer-use box is held
{
    const lock = read("modules/common/panels/lock/LockScreen.qml");
    const hyprlock = lock.slice(lock.indexOf("if (Config.options.lock.useHyprlock) {"));
    const mark = hyprlock.indexOf("GlobalStates.hyprlockAt = Date.now();");
    assert.ok(mark > 0 && mark < hyprlock.indexOf("hyprlock-guard.sh") && mark < hyprlock.indexOf("return;"),
        "the shell's Hyprlock path marks its start before it runs hyprlock-guard.sh");
    assert.ok(/property real hyprlockAt: 0\n/.test(read("GlobalStates.qml")));
    assert.ok(/readonly property string lockProgram: "hyprlock"\n/.test(client));
    assert.ok(client.includes("readonly property bool lockWatch: ((Config.options?.ai?.acp?.computerUse ?? false) "
        + "=== true\n        && (root.status === \"starting\" || root.status === \"ready\")) || root.handsBoxHeld\n"),
        "watched while an agent with computer use on runs or a computer-use box is held");
    assert.ok(/running: root\.lockWatch\n/.test(client), "polled only while watched: never with no agent");
    assert.ok(/onLockWatchChanged: if \(!root\.lockWatch\) root\.hyprlockUp = false\n/.test(client),
        "nothing kept while not watched");
    assert.ok(client.includes(`command: ["sh", "-c", 'pgrep -r R,S,D,T,t,W,P,I -u "$(id -u)" -x -- "$1"; s=$?; `
        + `[ "$s" -ne 2 ] && exit "$s"; '\n            + 'exec pgrep -u "$(id -u)" -x -- "$1"', "sh", root.lockProgram]`),
        "this user's live process by its exact name (a zombie is not a lock), plain pgrep when -r is unknown");
    assert.ok(/function onHyprlockAtChanged\(\) \{\n\s*if \(root\.lockWatch\) root\.hyprlockUp = true;/
        .test(client));
    assert.ok(/root\.handsBoxHeld = s !== null && Acp\.handsHeld\(s\);/.test(client));
    assert.ok(/onScreenLockedChanged: \{\n\s*if \(!root\.screenLocked\) return;\n\s*root\.refuseHands\(\);/
        .test(client), "a lock refuses the held box; an unlock does nothing");
}
assert.ok(/Acp\.permissionView\(root\.sess, key, undefined, root\.screenLocked\)/.test(client));
// A breach stops the agent and blocks the hands servers; the panic is one per 3 s, and runs agent-panic.py only when
// asked (the bind's exec twin runs it itself), by argv under python3 -I
assert.ok(/\} else if \(e\.op === "breach"\) \{\n\s*root\.onBreach\(e\.toolCallId\);\n\s*return;/.test(client));
{
    const i = client.indexOf("    function onBreach(");
    const body = client.slice(i, client.indexOf("\n    }\n", i));
    assert.ok(/root\.cancelTurn\(\);\n\s*root\.stopAgent\(\);\n\s*root\.handsBlocked = true;/.test(body), "a breach stops and blocks");
    assert.ok(/execDetached\(\["notify-send", "-a", "caelestia4", "-u", "critical"/.test(body), "a breach notifies");
}
{
    const i = client.indexOf("    function panic(runScript: bool): bool {");
    const body = client.slice(i, client.indexOf("\n    }\n", i));
    assert.ok(i > 0 && /if \(now - root\.panicAt < 3000\) return false;/.test(body), "one panic per 3 s");
    assert.ok(/root\.cancelTurn\(\);\n\s*root\.stopAgent\(\);\n\s*Ai\.stopTurn\(\);/.test(body), "the panic stops both");
    assert.ok(/root\.handsBlocked = true;/.test(body));
    assert.ok(/if \(runScript\) Quickshell\.execDetached\(\["\/usr\/bin\/env", "python3", "-I", root\.panicScriptPath\]\);/.test(body));
    assert.ok(!/answerPermission|allow/.test(body.replace(/allow them again/, "")), "the panic answers nothing but cancelled");
}
assert.strictEqual((strip(client).match(/panicScriptPath\]/g) ?? []).length, 1, "agent-panic.py is run in one place");
assert.ok(/const path = `\$\{root\.approvalsDir\}\/\$\{approval\.toolCallId\}\.json`;\n\s*root\.writePrivate\(path, Present\.approvalText\(approval, Date\.now\(\)\), "",/.test(client));
// A click names the request the box showed (key, at); the held allow goes only while that request is still held
assert.ok(/function answerPermission\(message, optionId: string, key, at\): bool \{\n\s*if \(root\.sess === null \|\| typeof key !== "string" \|\| key === "" \|\| root\.permissionKeyOf\(message\) !== key\) return false;\n\s*if \(root\.sess\.permissions\[key\]\.at !== at\) return false;/.test(client));
assert.ok(/const line = root\.stillHeld\(r\) \? Acp\.releaseAnswer\(root\.sess, r\.key, r\.at\) : null;/.test(client));
assert.ok(/return root\.sess !== null && root\.sess === r\.sess && root\.conn === r\.conn && Acp\.holdsTool\(root\.sess, r\.tool\);/.test(client));
// The AI policy on every use, and its change watched
assert.ok(/readonly property int aiPolicy: Config\.options\?\.policies\?\.ai \?\? 1\n\s*onAiPolicyChanged:/.test(client));
for (const fn of ["function sendUserMessage(", "function loadSession(", "function openSession("]) {
    const body = client.slice(client.indexOf(fn), client.indexOf("\n    }\n", client.indexOf(fn)));
    assert.ok(/root\.policyRefusal\(\)/.test(body), fn + " asks the policy");
}
// Logs: no params, no text, no stderr
for (const l of client.split("\n").filter(l => /console\.(log|warn|error)/.test(l)))
    assert.ok(!/params|msg|text|line\b|res\b|error\.message/.test(l.replace(/"[^"]*"/g, "").replace(/`[^`$]*`/g, "")), "a log line with agent data: " + l.trim());
assert.ok(/stderr: SplitParser \{\n\s*onRead: line => \{\}/.test(client), "the relay's stderr is not logged");
// Agent text goes through breakFences in fences and <think> (present.js), errors in a fence
assert.ok(/"breakFences": Safety\.breakFences/.test(client) && /Safety\.breakFences\(text\)/.test(client));
assert.ok(!/functionPending/.test(client), "functionPending (the built-in approval box) is never set on agent messages");
// Idle means nothing from the user: a line from the agent never restarts the idle stop; our requests (not a guard's),
// a turn's end and a session made ready do. The stop says so in the chat
const fnBody = name => {
    const i = client.indexOf(`    function ${name}(`);
    return client.slice(i, client.indexOf("\n    }\n", i));
};
assert.ok(!/idleStop\.restart\(\)/.test(strip(fnBody("onLine"))), "a line from the agent does not restart the idle stop");
assert.ok(/if \(purpose !== "startMode"\) idleStop\.restart\(\);/.test(fnBody("sendRequest")));
assert.ok(/idleStop\.restart\(\)/.test(fnBody("setupDone")) && /idleStop\.restart\(\)/.test(fnBody("onPromptResult")));
{
    const idle = client.slice(client.indexOf("id: idleStop"), client.indexOf("Component.onDestruction"));
    assert.ok(/if \(root\.isBusyNow\(\)\) \{\n\s*idleStop\.restart\(\);\n\s*return;/.test(idle), "never into a turn or an open question");
    assert.ok(/\n\s*root\.addMessage\(Translation\.tr\("The agent was stopped after %1 minutes with nothing to do[^\n]*\n[^\n]*\n\s*root\.stopAgent\(\);/.test(idle), "the idle stop's line");
}
// Signed out at a prompt: the agent is stopped (the next message starts it with the new login), its line kept
assert.ok(/r\.notice === "auth"\)\n\s*root\.addMessage\(Translation\.tr\("The agent is not signed in\. %1"\)/.test(fnBody("onPromptResult")));
assert.ok(/if \(r\.notice === "auth"\) \{[^}]*root\.stopAgent\(\);\n\s*return;/.test(fnBody("onPromptResult")), "signed out: stopped");
// ... and when that start loads the stored session (which clears the chat), a line says the message was not answered
assert.ok(/if \(root\.sess !== null && root\.sessionsData\.current\?\.sessionId === root\.sess\.id\)\n\s*root\.notesAfterStart = \[\.\.\.root\.notesAfterStart, Translation\.tr\("Your last message was not answered[^\n]*\n\s*root\.stopAgent\(\);/.test(fnBody("onPromptResult")), "signed out: a note for after the load");
// A prompt too long for the cap is refused before anything is sent or shown as the user's
{
    const send = fnBody("sendUserMessage");
    const check = send.indexOf("Present.promptFits(Acp.promptLineBytes(root.conn,");
    assert.ok(check > 0 && check < send.indexOf("root.queuedText = text;") && check < send.indexOf('root.addLocalMessage(text, "user")'));
    assert.ok(/if \(!fits\.ok\) \{\n\s*root\.addMessage\(Translation\.tr\("Not sent: this message can take up to %1 KiB[^\n]*\n[^\n]*\n\s*return false;/.test(send));
}
// Content from outside: a line in the chat once per reason, named again after a load (the chat is cleared)
assert.ok(/root\.showTaint\(\);/.test(fnBody("syncState")) && /Present\.newTaints\(root\.taintShown, root\.sess\.taintReasons\)/.test(fnBody("showTaint")));
assert.ok(/root\.taintShown = \[\];/.test(fnBody("clearTranscript")));
// None while a session is opened (a load names its reasons in one line once set up) or about to be replaced
assert.ok(/if \(root\.sess === null \|\| root\.discardTurn \|\| root\.wantNew \|\| root\.setupPending\) return;/.test(fnBody("showTaint")));
ok("AcpClient.qml: the relay, no shell, the group ended, answers only from a click or a deny rule, no agent data logged");
ok("AcpClient.qml: idle counts from the user, the idle stop and signing out stop the agent with a line, a prompt past the cap refused, taint named");

// The box: plain text from the request, one button per option sending that option
assert.ok(/textFormat: TextEdit\.PlainText/.test(box) && /readOnly: true/.test(box) && /WrapAnywhere/.test(box));
assert.ok(/Safety\.visibleText\(root\.view\?\.inputText \?\? ""\)/.test(box));
assert.ok(/readonly property var view: AcpClient\.pendingPermission\(root\.messageData\)/.test(box));
assert.ok(!/messageData\??\.(content|rawContent)/.test(box), "the box reads the reply's text");
assert.ok(/label\.textFormat: Text\.PlainText/.test(box), "an option's name shows as plain text");
assert.ok(/onClicked: root\.answer\(optionButton\.modelData\.optionId\)/.test(box));
assert.ok(/if \(!root\.view \|\| Date\.now\(\) - root\.shownAt < 500\)\n\s*return;\n\s*AcpClient\.answerPermission\(root\.messageData, optionId, root\.view\.key, root\.view\.at\);/.test(box),
    "a click names the request on show, and none within 500 ms of it changing");
assert.ok(/onViewSigChanged: root\.shownAt = Date\.now\(\)/.test(box));
assert.ok(/enabled: optionButton\.modelData\.allowed/.test(box), "an option acp.js does not allow can't be clicked");
assert.ok(!/forceActiveFocus|focus: true|Timer/.test(box), "no button focused, no timer");
assert.ok(!/textFormat: Text\.(RichText|StyledText|MarkdownText|AutoText)/.test(box));
ok("AcpPermissionBox.qml: the request as plain text, one button per option");

// The hooks, with every pin of tools/tests/ai-safety kept
assert.ok(/active: root\.messageData\?\.functionPending/.test(msg));
assert.ok(/active: root\.service !== Ai && AcpClient\.pendingPermission\(root\.messageData\) !== null/.test(msg));
assert.ok(/readonly property var modelEntry: root\.service\?\.models\?\.\[root\.messageData\?\.model\]/.test(msg));
assert.ok(!/Ai\.models\[/.test(msg), "the header looks a model up safely");
assert.ok(/visible: messageData\?\.role === 'assistant' && root\.service === Ai/.test(msg), "no regenerate with an agent");
assert.ok(/icon: Ai\.stoppable \? "stop" : "arrow_upward"/.test(chat) && /if \(Ai\.stoppable\) \{\n\s*Ai\.stopTurn\(\);\n\s*return;/.test(chat));
assert.ok(/taken = Ai\.sendUserMessage\(inputText\);/.test(chat));
assert.ok(/icon: root\.acpMode && AcpClient\.busy \? "stop" : "arrow_upward"/.test(chat) && /if \(AcpClient\.busy\) \{\n\s*AcpClient\.stopTurn\(\);\n\s*return;/.test(chat));
assert.ok(/readonly property bool acpMode: Config\.options\.ai\.backend === "acp"/.test(chat));
// Switching to the built-in assistant stops a turn the agent still runs (its Stop button and box would be hidden)
assert.ok(/onAcpModeChanged: \{\n\s*if \(root\.acpMode\)\n\s*AcpClient\.ensureStarted\(\);\n\s*else if \(AcpClient\.busy\)[^\n]*\n\s*AcpClient\.stopTurn\(\);/.test(chat));
assert.ok(/readonly property var chat: acpMode \? AcpClient : Ai/.test(chat));
assert.ok(/values: root\.chat\.messageIDs\.filter/.test(chat) && /service: root\.chat/.test(chat) && /root\.chat\.clearMessages\(\)/.test(chat));
// handleInput: the agent branch before the pinned line, the agent's own commands after //
const handle = chat.slice(chat.indexOf("function handleInput("), chat.indexOf("Process {", chat.indexOf("function handleInput(")));
assert.ok(handle.indexOf("AcpClient.sendUserMessage(inputText)") < handle.indexOf("taken = Ai.sendUserMessage(inputText);"));
assert.ok(/inputText\.startsWith\(root\.commandPrefix \+ root\.commandPrefix\)/.test(handle));
// handleInput run with an agent: text and //cmd go to AcpClient, our commands run, the built-in assistant is not used
{
    const re = /^( *)function handleInput\(/m;
    const m = re.exec(chat);
    const end = chat.indexOf(`\n${m[1]}}\n`, m.index);
    const fn = chat.slice(m.index, end + m[1].length + 2).replace(/\): bool \{/, ") {");
    const handleInput = new Function("root", "Ai", "AcpClient", "messageListView", "Translation", fn + "\nreturn handleInput;");
    const sent = [], notes = [], ran = [];
    const acp = { sendUserMessage: t => { sent.push(t); return t !== "busy"; }, addMessage: t => notes.push(t), interfaceRole: "interface" };
    const ai = { sendUserMessage: () => { throw new Error("the built-in assistant was used"); }, addMessage: () => { throw new Error("Ai"); } };
    const r = { acpMode: true, commandPrefix: "/", allCommands: [], acpCommands: [{ name: "mode", execute: a => ran.push(a) }] };
    const run = t => handleInput(r, ai, acp, { positionViewAtEnd: () => {} }, { tr: x => x })(t);
    assert.strictEqual(run("hello"), true);
    assert.strictEqual(run("busy"), false, "not taken: the caller keeps the text");
    assert.strictEqual(run("//compact now"), true);
    assert.strictEqual(run("/mode plan"), true);
    assert.strictEqual(run("/nope"), true);
    assert.deepStrictEqual(sent, ["hello", "busy", "/compact now"]);
    assert.deepStrictEqual(ran, [["plan"]]);
    assert.deepStrictEqual(notes, ["Unknown command: nope"]);
}
// Commands with an agent: every built-in one is there (as a "not with an agent" line or its own)
const acpNames = ["backend", "agent", "mode", "model", "option", "new", "load", "stop", "clear", "attach", "key", "temp", "tool", "prompt", "save", "notes"];
for (const n of acpNames) assert.ok(new RegExp(`name: "${n}"|"${n}"`).test(chat.slice(chat.indexOf("property var acpCommands"))), n);
assert.ok(!/["']\w*bypass\w*["']/i.test(chat), "no mode is named in the sidebar");
// The session's title beside the agent's status, elided, plain text, only with the agent
{
    const status = chat.slice(chat.indexOf("id: statusRowLayout"), chat.indexOf("ScrollEdgeFade {", chat.indexOf("id: statusRowLayout")));
    const item = /StatusItem \{\n\s*visible: root\.acpMode && AcpClient\.sessionTitle !== ""\n\s*icon: "chat"\n\s*statusText: root\.acpMode \? AcpClient\.sessionTitle : ""\n\s*textMaxWidth: \d+\n/.exec(status);
    assert.ok(item !== null, "the title's StatusItem");
    assert.ok(status.indexOf("AcpClient.sessionTitle") > status.indexOf("statusText: root.acpMode ? AcpClient.agentName"), "after the agent's status");
    assert.ok(!/description:[^\n]*sessionTitle/.test(status), "the title is not in the tooltip (it reads markup)");
    const comp = chat.slice(chat.indexOf("component StatusItem:"), chat.indexOf("component StatusSeparator:"));
    assert.ok(/Layout\.maximumWidth: statusItem\.textMaxWidth/.test(comp) && /elide: Text\.ElideRight/.test(comp) && /textFormat: Text\.PlainText/.test(comp));
}
ok("AiChat.qml and AiMessage.qml: the backend switch, with the built-in pins kept");

// No mode that skips the questions is ever named in the agent's files (acp.js finds them by BYPASS_RE)
for (const f of ["services/acp/AcpClient.qml", "services/acp/present.js", "modules/caelestia/assistant/aiChat/AcpPermissionBox.qml"])
    assert.ok(!/bypassPermissions/.test(read(f)), f);

// The options: new behaviour off by default, every key under ai.* (protected from the model and the agent's tools)
assert.ok(/property string backend: "builtin"/.test(config));
const acpBlock = config.slice(config.indexOf("property JsonObject acp: JsonObject {"));
assert.ok(/property bool shellTools: true/.test(acpBlock) && /property int maxLineKiB: 4096/.test(acpBlock));
assert.ok(!/key|token|secret|password/i.test(acpBlock.slice(0, acpBlock.indexOf("property int maxLineKiB")).replace(/\/\/[^\n]*/g, "")),
    "no key or token in the agent's options");
const E4 = lib("modules/caelestia/nexus/registry/E4Defaults.js", ["defaults"]).defaults;
assert.strictEqual(E4["ai.backend"], "builtin");
assert.strictEqual(E4["ai.acp.agents"][0].command, "~/.local/share/caelestia4/acp/claude/node_modules/.bin/claude-agent-acp");
assert.ok(P.agentConfig(E4["ai.acp.agents"], E4["ai.acp.agent"], 1, HOME).ok, "the default agent is usable");
assert.strictEqual(P.agentConfig(E4["ai.acp.agents"], E4["ai.acp.agent"], 2, HOME).why, "local-only");
const catalogue = JSON.parse(read("scripts/caelestia4/settings-catalogue.json"));
const entries = Array.isArray(catalogue) ? catalogue : (catalogue.entries ?? Object.values(catalogue));
const ids = JSON.stringify(entries);
for (const id of ["e4:ai.backend", "e4:ai.acp.agent", "e4:ai.acp.agents", "e4:ai.acp.shellTools", "e4:ai.acp.maxLineKiB"])
    assert.ok(ids.includes(`"${id}"`), id + " in the settings catalogue");
// Every sidebar string of the agent backend has its Vietnamese text
const vi = JSON.parse(read("translations/vi_VN.json"));
for (const src of [client, box, chat, msg])
    for (const m of src.matchAll(/Translation\.tr\(\s*"((?:[^"\\]|\\.)*)"/g)) {
        const s = JSON.parse('"' + m[1] + '"');
        assert.ok(vi[s] !== undefined, "no Vietnamese for: " + s);
    }
ok("the options, the catalogue and the Vietnamese strings");
