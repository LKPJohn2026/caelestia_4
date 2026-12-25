#!/usr/bin/env node
// caelestia4: tests for services/ai/turn.js. Usage: tools/tests/ai-turn/run.sh
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const file = path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai/turn.js");
const text = fs.readFileSync(file, "utf8");
const names = ["newTurn", "matchesApproval", "noteUsage", "taint", "mayContinue", "stop", "summary", "chatTainted", "messageTaint", "TAINT_REASONS"];
const T = new Function(text.replace(/^\.pragma library\s*/, "") + `\nreturn { ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);

// ---- the file itself: a .pragma library with no imports, in JS that Qt's QML engine runs too
assert.ok(text.startsWith(".pragma library\n"), "turn.js starts with .pragma library");
assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(text), "turn.js imports nothing");
assert.ok(!/\(\?<[=!]/.test(text), "no lookbehind");
assert.ok(!/\bclass\b|\b\d+n\b|catch\s*\{/.test(text.replace(/\/\/.*$/gm, "")), "no class, BigInt or bare catch");
ok("turn.js is a pure library");

// ---- newTurn
{
    const s = T.newTurn({ maxSteps: 8, maxTokens: 0 });
    assert.deepStrictEqual(s, { steps: 0, tokens: 0, chars: 0, tainted: false, taintReasons: [], stopped: "",
        estimated: false, limits: { maxSteps: 8, maxTokens: 0 } });
    const other = T.newTurn({ maxSteps: 8, maxTokens: 0 });
    T.taint(other, "search");
    assert.deepStrictEqual(s.taintReasons, [], "two turns share nothing");
    ok("newTurn");
}

// A pending flag or a copy of a saved card cannot authorize a decision. Check identity before taint.
{
    const chat = {}, turn = T.newTurn(null), message = { functionPending: true };
    const binding = { chat, turn, message };
    assert.ok(T.matchesApproval(binding, chat, turn, message));
    assert.ok(!T.matchesApproval(null, chat, turn, message));
    assert.ok(!T.matchesApproval(binding, {}, turn, message));
    assert.ok(!T.matchesApproval(binding, chat, turn, { ...message }));
    const next = T.newTurn(null);
    assert.ok(!T.matchesApproval(binding, chat, next, message));
    T.taint(next, "web");
    assert.ok(!T.matchesApproval(binding, chat, next, message));
    message.functionPending = false;
    assert.ok(!T.matchesApproval(binding, chat, turn, message));
    message.functionPending = true;
    T.stop(turn, "user");
    assert.ok(!T.matchesApproval(binding, chat, turn, message));
    ok("approval belongs to one live card, chat and turn");
}

// ---- step cap
{
    const limits = { maxSteps: 3, maxTokens: 0 };
    const s = T.newTurn(limits);
    for (let i = 1; i <= 3; i++) {
        assert.deepStrictEqual(T.mayContinue(s, limits), { ok: true, why: "" });
        assert.strictEqual(s.steps, i);
    }
    assert.deepStrictEqual(T.mayContinue(s, limits), { ok: false, why: "steps" });
    assert.deepStrictEqual(T.mayContinue(s, limits), { ok: false, why: "steps" }, "asked again: the same answer");
    assert.strictEqual(s.steps, 3, "a refused step is not counted");
    assert.strictEqual(s.stopped, "", "a cap does not mark the turn stopped by itself");
    // the limits in force now win over the ones the turn started with
    assert.deepStrictEqual(T.mayContinue(s, { maxSteps: 4, maxTokens: 0 }), { ok: true, why: "" });
    assert.deepStrictEqual(T.mayContinue(s, { maxSteps: 2, maxTokens: 0 }), { ok: false, why: "steps" });
    // left out: the ones it started with
    assert.deepStrictEqual(T.mayContinue(T.newTurn({ maxSteps: 1 })), { ok: true, why: "" });
    const one = T.newTurn({ maxSteps: 1 });
    T.mayContinue(one);
    assert.deepStrictEqual(T.mayContinue(one), { ok: false, why: "steps" });
    // 0 = no limit
    const free = T.newTurn({ maxSteps: 0, maxTokens: 0 });
    for (let i = 0; i < 500; i++)
        assert.strictEqual(T.mayContinue(free, { maxSteps: 0, maxTokens: 0 }).ok, true);
    assert.strictEqual(free.steps, 500);
    ok("step cap");
}

// ---- limits that can't be read: the step cap stays on (8), the token budget is off
{
    for (const bad of [undefined, null, {}, "x", 5, [], { maxSteps: "many" }, { maxSteps: -1 }, { maxSteps: NaN },
        { maxSteps: null }, { maxSteps: true }, { maxSteps: "" }, { maxSteps: Infinity }, { maxSteps: {} }]) {
        const s = T.newTurn(bad);
        assert.deepStrictEqual(s.limits, { maxSteps: 8, maxTokens: 0 }, JSON.stringify(bad));
        let n = 0;
        while (T.mayContinue(s, bad === undefined || bad === null ? {} : bad).ok && n < 100) n++;
        assert.strictEqual(n, 8, "8 steps with limits " + JSON.stringify(bad));
    }
    assert.deepStrictEqual(T.newTurn({ maxSteps: "3", maxTokens: "100" }).limits, { maxSteps: 3, maxTokens: 100 });
    assert.deepStrictEqual(T.newTurn({ maxSteps: 2.9, maxTokens: -5 }).limits, { maxSteps: 2, maxTokens: 0 });
    ok("unreadable limits keep the step cap");
}

// ---- token budget, with reported usage
{
    const limits = { maxSteps: 0, maxTokens: 1000 };
    const s = T.newTurn(limits);
    T.noteUsage(s, { input: 300, output: 100, total: 400 }, 380);
    assert.strictEqual(s.tokens, 400);
    assert.strictEqual(s.chars, 380, "characters are summed as well");
    assert.strictEqual(s.estimated, false);
    assert.strictEqual(T.mayContinue(s, limits).ok, true);
    T.noteUsage(s, { input: 450, output: 149 }, 20);
    assert.strictEqual(s.tokens, 999);
    assert.strictEqual(T.mayContinue(s, limits).ok, true, "one token under the budget");
    T.noteUsage(s, { input: 1, output: 0, total: 1 }, 0);
    assert.deepStrictEqual(T.mayContinue(s, limits), { ok: false, why: "budget" });
    assert.strictEqual(s.steps, 2);
    assert.deepStrictEqual(T.mayContinue(s, { maxSteps: 0, maxTokens: 0 }), { ok: true, why: "" }, "budget off");
    // both caps reached: steps is named first
    assert.deepStrictEqual(T.mayContinue(s, { maxSteps: 3, maxTokens: 1000 }), { ok: false, why: "steps" });
    ok("token budget");
}

// ---- what counts as reported usage
{
    const add = (usage, len) => T.noteUsage(T.newTurn({}), usage, len);
    assert.strictEqual(add({ input: 10, output: 20, total: 30 }, 4000).tokens, 30);
    assert.strictEqual(add({ input: 10, output: 20, total: -1 }, 4000).tokens, 30, "no total");
    assert.strictEqual(add({ input: 11, output: 335, total: 346 }, 0).tokens, 346);
    assert.strictEqual(add({ input: 10, output: 20, total: 50 }, 0).tokens, 50, "a total above input + output (thinking)");
    assert.strictEqual(add({ input: -1, output: -1, total: 70 }, 4000).tokens, 70, "only a total");
    assert.strictEqual(add({ input: 40, output: -1, total: -1 }, 4000).tokens, 40, "only the input");
    assert.strictEqual(add({ input: -1, output: 9, total: 60 }, 4000).tokens, 60);
    assert.strictEqual(add({ input: 0, output: 0, total: 0 }, 4000).tokens, 0, "a reported zero is not estimated");
    assert.strictEqual(add({ input: 0, output: 0, total: 0 }, 4000).estimated, false);
    ok("reported usage");
}

// ---- the estimate when the provider reports nothing: characters / 4, rounded up
{
    const none = [undefined, null, {}, { input: -1, output: -1, total: -1 }, { input: null, output: undefined },
        { input: "x", output: NaN, total: Infinity }, "usage", 7, { input: true, output: false }, { input: "", output: "" }];
    for (const usage of none) {
        const s = T.noteUsage(T.newTurn({}), usage, 401);
        assert.strictEqual(s.tokens, 101, "estimate with usage " + JSON.stringify(usage));
        assert.strictEqual(s.chars, 401);
        assert.strictEqual(s.estimated, true);
    }
    const est = len => T.noteUsage(T.newTurn({}), null, len).tokens;
    assert.deepStrictEqual([0, 1, 3, 4, 5, 8, 9].map(est), [0, 1, 1, 1, 2, 2, 3]);
    for (const bad of [undefined, null, -5, NaN, "abc", {}, Infinity])
        assert.strictEqual(est(bad), 0, "a length that is not one adds nothing");
    assert.strictEqual(est("12"), 3);
    assert.strictEqual(est(10.7), 3, "a fraction is cut: 10 characters");

    // mixed in one turn: both are summed, and the budget ends a turn on a server that never reports
    const limits = { maxSteps: 0, maxTokens: 500 };
    const s = T.newTurn(limits);
    T.noteUsage(s, { input: 100, output: 50, total: 150 }, 200);
    T.noteUsage(s, { input: -1, output: -1, total: -1 }, 1000);
    assert.strictEqual(s.tokens, 400);
    assert.strictEqual(s.chars, 1200);
    assert.strictEqual(s.estimated, true);
    assert.strictEqual(T.mayContinue(s, limits).ok, true);
    T.noteUsage(s, undefined, 400);
    assert.deepStrictEqual(T.mayContinue(s, limits), { ok: false, why: "budget" });
    assert.strictEqual(T.noteUsage(s, undefined, 0), s, "returns the state");
    ok("estimate fallback");
}

// ---- taint stays
{
    assert.deepStrictEqual(T.TAINT_REASONS, ["search", "command-output", "attachment", "web", "loaded-chat",
                                             "notification", "crash-log", "clipboard", "selection"]);
    const limits = { maxSteps: 5, maxTokens: 0 };
    const s = T.newTurn(limits);
    assert.strictEqual(s.tainted, false);
    T.taint(s, "command-output");
    assert.strictEqual(s.tainted, true);
    assert.deepStrictEqual(s.taintReasons, ["command-output"]);
    T.taint(s, "command-output");
    T.taint(s, "search");
    assert.deepStrictEqual(s.taintReasons, ["command-output", "search"], "each reason once, in order");
    // nothing a turn does afterwards clears it
    T.mayContinue(s, limits);
    T.noteUsage(s, { input: 1, output: 1 }, 8);
    T.noteUsage(s, null, 8);
    T.stop(s, "user");
    T.mayContinue(s, limits);
    T.summary(s);
    assert.strictEqual(s.tainted, true);
    assert.deepStrictEqual(s.taintReasons, ["command-output", "search"]);
    assert.ok(!Object.keys(T).some(k => /untaint|clear|reset/i.test(k)), "no way to clear it");
    for (const r of T.TAINT_REASONS) {
        const t = T.taint(T.newTurn({}), r);
        assert.deepStrictEqual([t.tainted, t.taintReasons], [true, [r]]);
    }
    // a reason outside the list taints all the same
    for (const r of [undefined, null, "", "nonsense", 3, {}, "__proto__"]) {
        const t = T.taint(T.newTurn({}), r);
        assert.deepStrictEqual([t.tainted, t.taintReasons], [true, ["web"]], String(r));
    }
    ok("taint");
}

// ---- stop
{
    const limits = { maxSteps: 0, maxTokens: 0 };
    const s = T.newTurn(limits);
    assert.strictEqual(T.mayContinue(s, limits).ok, true);
    assert.strictEqual(T.stop(s, "user"), s);
    assert.strictEqual(s.stopped, "user");
    assert.deepStrictEqual(T.mayContinue(s, limits), { ok: false, why: "stopped" });
    assert.strictEqual(s.steps, 1, "no step counted after a stop");
    T.stop(s, "budget");
    assert.strictEqual(s.stopped, "user", "the first reason stays");
    for (const why of [undefined, null, "", 0, {}]) {
        const t = T.stop(T.newTurn(limits), why);
        assert.strictEqual(t.stopped, "stopped");
        assert.deepStrictEqual(T.mayContinue(t, limits), { ok: false, why: "stopped" });
    }
    // stopped wins over the caps
    const capped = T.newTurn({ maxSteps: 1, maxTokens: 0 });
    T.mayContinue(capped);
    T.stop(capped, "steps");
    assert.deepStrictEqual(T.mayContinue(capped), { ok: false, why: "stopped" });
    // a state that can't be read never continues, and nothing throws on it
    for (const bad of [undefined, null, "state", 4, [], {}, { steps: "x", tokens: 0, stopped: "" },
        { steps: 0, tokens: -3, stopped: "" }, { steps: 0, tokens: 0 }, { steps: 0, tokens: 0, stopped: false }]) {
        assert.deepStrictEqual(T.mayContinue(bad, limits), { ok: false, why: "stopped" }, JSON.stringify(bad));
        T.noteUsage(bad, null, 5);
        T.taint(bad, "web");
        T.stop(bad, "user");
    }
    ok("stop");
}

// ---- summary
{
    const s = T.newTurn({ maxSteps: 8, maxTokens: 0 });
    T.mayContinue(s);
    T.mayContinue(s);
    T.noteUsage(s, { input: 20, output: 5, total: 25 }, 30);
    T.taint(s, "attachment");
    const sum = T.summary(s);
    assert.deepStrictEqual(sum, { steps: 2, tokens: 25, chars: 30, estimated: false, tainted: true,
        taintReasons: ["attachment"], stopped: "" });
    sum.taintReasons.push("x");
    sum.steps = 99;
    assert.deepStrictEqual([s.steps, s.taintReasons], [2, ["attachment"]], "a copy");
    T.stop(s, "user");
    T.noteUsage(s, null, 4);
    assert.deepStrictEqual(T.summary(s), { steps: 2, tokens: 26, chars: 34, estimated: true, tainted: true,
        taintReasons: ["attachment"], stopped: "user" });
    assert.deepStrictEqual(T.summary(null), { steps: 0, tokens: 0, chars: 0, estimated: false, tainted: false,
        taintReasons: [], stopped: "stopped" });
    ok("summary");
}

// ---- chatTainted, over chats shaped as chatToJson saves them
{
    const saved = (role, rawContent, extra) => Object.assign({ role, rawContent, fileMimeType: "", fileUri: "",
        localFilePath: "", model: "m", thinking: false, done: true, annotations: [], annotationSources: [],
        functionName: "", functionCall: undefined, functionResponse: "", visibleToUser: true, providerSteps: [] }, extra);
    // chatToJson goes through JSON: undefined fields are dropped
    const chat = (...messages) => JSON.parse(JSON.stringify(messages));
    const call = (name, args) => saved("assistant", `\n\n[[ Function: ${name}(${JSON.stringify(args)}) ]]\n`,
        { functionName: name, functionCall: { name, args } });
    const result = (name, output) => saved("user", `[[ Output of ${name} ]]`, { functionName: name, functionResponse: output });

    const plain = chat(saved("user", "hi"), saved("assistant", "Hello."), saved("interface", "Model set"));
    const cases = [
        ["no chat yet", [], false, ""],
        ["plain talk", plain, false, ""],
        ["search annotations", chat(saved("user", "news?"), saved("assistant", "Here.", {
            annotations: [{ type: "url_citation", text: "Here", url: "https://example.org" }],
            annotationSources: [{ type: "url_citation", text: "example.org", url: "https://example.org" }] })), true, "search"],
        ["search sources only", chat(saved("assistant", "Here.", { annotationSources: [{ url: "https://example.org" }] })), true, "search"],
        ["a command ran", chat(saved("user", "disk?"), call("run_shell_command", { command: "df -h" }),
            result("run_shell_command", "Filesystem\n\n[[ Command exited with code 0 (0) ]]\n")), true, "command-output"],
        ["a command asked for, not run", chat(saved("user", "disk?"), call("run_shell_command", { command: "df -h" })), false, ""],
        ["a command approved, no output yet", chat(call("run_shell_command", { command: "sleep 9" }), result("run_shell_command", "")), false, ""],
        // "rejected" is translated text, so it can't be told from output: it counts
        ["a command rejected", chat(call("run_shell_command", { command: "df" }), result("run_shell_command", "Command rejected by user")), true, "command-output"],
        ["the config read", chat(call("get_shell_config", {}), result("get_shell_config", "{\"bar\":{}}")), false, ""],
        ["the config set", chat(call("set_shell_config", { key: "bar.bottom", value: "true" }), result("set_shell_config", "Set `bar.bottom` to `true`")), false, ""],
        ["a note saved", chat(call("save_note", { text: "x" }), result("save_note", "Saved")), false, ""],
        ["search mode switched", chat(call("switch_to_search_mode", {}), result("switch_to_search_mode", "Switched to search mode")), false, ""],
        ["a result of a function not known", chat(result("fetch_page", "<html>")), true, "command-output"],
        ["a result with no name", chat(saved("user", "[[ Output ]]", { functionResponse: "text" })), true, "command-output"],
        ["a result named only in its call", chat(saved("user", "x", { functionCall: { name: "get_shell_config" }, functionResponse: "{}" })), false, ""],
        ["a result with a name that is not text", chat(saved("user", "x", { functionName: ["get_shell_config"], functionResponse: "{}" })), true, "command-output"],
        ["an attached file", chat(saved("user", "what is this?"), saved("assistant", "A cat.", {
            fileMimeType: "image/png", fileUri: "https://generativelanguage.googleapis.com/v1beta/files/abc", localFilePath: "/tmp/cat.png" })), true, "attachment"],
        ["a local file only", chat(saved("assistant", "A cat.", { localFilePath: "/tmp/cat.png" })), true, "attachment"],
        ["interactions: thought, text, call", chat(saved("assistant", "ok", { providerSteps: [
            { type: "thought", signature: "c2ln", summary: [{ type: "text", text: "hm" }] },
            { type: "model_output", content: [{ type: "text", text: "ok" }] },
            { type: "function_call", id: "c1", name: "get_shell_config", arguments: {} }] })), false, ""],
        ["interactions: a search step", chat(saved("assistant", "ok", { providerSteps: [
            { type: "google_search_call", arguments: { queries: ["q"] } },
            { type: "google_search_result", result: [{ url: "https://example.org" }] },
            { type: "model_output", content: [{ type: "text", text: "ok" }] }] })), true, "search"],
        ["interactions: cited text", chat(saved("assistant", "ok", { providerSteps: [
            { type: "model_output", content: [{ type: "text", text: "ok", annotations: [{ type: "url_citation", url: "https://example.org" }] }] }] })), true, "search"],
        ["interactions: a URL read", chat(saved("assistant", "ok", { providerSteps: [{ type: "url_context_result", result: [] }] })), true, "web"],
        ["interactions: a step with no type", chat(saved("assistant", "ok", { providerSteps: [{}] })), true, "web"],
        ["interactions: steps that are not a list", chat(saved("assistant", "ok", { providerSteps: "steps" })), true, "web"],
        ["tainted early, plain after", chat(result("run_shell_command", "out"), ...plain, ...plain), true, "command-output"],
        ["a message that is not one", [null], true, "web"],
        ["a message that is text", ["hello"], true, "web"],
        // the live messages hold the queries too (they are not saved)
        ["search queries", [Object.assign(saved("assistant", "x"), { searchQueries: ["q"] })], true, "search"],
        // an older chat, saved before some fields existed
        ["an older chat", [{ role: "user", rawContent: "hi" }, { role: "assistant", rawContent: "yo", annotations: null }], false, ""],
    ];
    for (const [name, messages, tainted, reason] of cases) {
        assert.strictEqual(T.chatTainted(messages), tainted, name);
        const first = messages.map(T.messageTaint).find(r => r !== "") ?? "";
        assert.strictEqual(first, reason, name + ": reason");
        assert.ok(reason === "" || T.TAINT_REASONS.includes(reason));
    }
    // what the shell wrote itself as a tool result (a refusal, "not run") is not content from outside
    assert.strictEqual(T.messageTaint({ role: "user", functionName: "run_shell_command", functionResponse: "Refused by your rules", shellNote: true }), "");
    for (const not of [false, undefined, "true", 1])
        assert.strictEqual(T.messageTaint({ role: "user", functionName: "run_shell_command", functionResponse: "out", shellNote: not }), "command-output");
    assert.strictEqual(T.messageTaint({ role: "user", functionName: "run_shell_command", functionResponse: "x", shellNote: true, localFilePath: "/a" }), "attachment");
    // QML gives a list that came from a saved chat back as an array-like object, not an array
    const like = (...items) => Object.assign({}, items, { length: items.length });
    assert.strictEqual(T.messageTaint({ role: "assistant", rawContent: "x", annotations: like(), annotationSources: like(), providerSteps: like() }), "");
    assert.strictEqual(T.messageTaint({ role: "assistant", providerSteps: like({ type: "thought" }, { type: "model_output", content: like({ type: "text", text: "x" }) }) }), "");
    assert.strictEqual(T.messageTaint({ role: "assistant", providerSteps: like({ type: "google_search_result" }) }), "search");
    assert.strictEqual(T.messageTaint({ role: "assistant", providerSteps: like({ type: "model_output", content: like({ annotations: like({ url: "u" }) }) }) }), "search");
    assert.strictEqual(T.messageTaint({ role: "assistant", annotationSources: like({ uri: "https://example.com" }) }), "search");
    assert.strictEqual(T.messageTaint({ role: "assistant", providerSteps: like({ type: "url_context_result" }) }), "web");
    assert.strictEqual(T.chatTainted(undefined), false, "no chat");
    assert.strictEqual(T.chatTainted(null), false, "no chat");
    for (const bad of ["[]", 3, {}, { length: 0 }, true])
        assert.strictEqual(T.chatTainted(bad), true, "not a list: " + JSON.stringify(bad));
    // the test's own field list is the one Ai.qml saves
    const ai = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/services/Ai.qml"), "utf8");
    const body = ai.slice(ai.indexOf("function chatToJson()"), ai.indexOf("FileView", ai.indexOf("function chatToJson()")));
    for (const field of ["annotations", "annotationSources", "fileMimeType", "fileUri", "localFilePath", "functionName",
        "functionCall", "functionResponse", "providerSteps"])
        assert.ok(body.includes(`"${field}": message.${field}`), "chatToJson saves " + field);
    ok("chatTainted");
}

// ---- a turn from start to end, as Ai.qml drives it
{
    const limits = { maxSteps: 2, maxTokens: 0 };
    const s = T.newTurn(limits);
    if (T.chatTainted([{ role: "user", rawContent: "x", functionName: "run_shell_command", functionResponse: "out" }]))
        T.taint(s, "loaded-chat");
    T.noteUsage(s, { input: 50, output: 10, total: 60 }, 40); // first reply: a command call
    T.taint(s, "command-output");
    assert.strictEqual(T.mayContinue(s, limits).ok, true);
    T.noteUsage(s, null, 80);
    assert.strictEqual(T.mayContinue(s, limits).ok, true);
    T.noteUsage(s, null, 80);
    const last = T.mayContinue(s, limits);
    assert.deepStrictEqual(last, { ok: false, why: "steps" });
    T.stop(s, last.why);
    assert.deepStrictEqual(T.summary(s), { steps: 2, tokens: 100, chars: 200, estimated: true, tainted: true,
        taintReasons: ["loaded-chat", "command-output"], stopped: "steps" });
    assert.deepStrictEqual(T.newTurn(limits).tainted, false, "the next turn starts clean (the caller taints it from the chat)");
    ok("a whole turn");
}
