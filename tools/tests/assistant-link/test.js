#!/usr/bin/env node
// caelestia4: tests for services/ai/link.js. Usage: tools/tests/assistant-link/run.sh
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const file = path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai/link.js");
const text = fs.readFileSync(file, "utf8");
const names = ["PARTS", "OUTCOMES", "CLEAN_ENDS", "cleanEnd", "entry", "answerLink", "linkValid"];
const L = new Function(text.replace(/^\.pragma library\s*/, "") + `\nreturn { ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);

// ---- the file itself: a .pragma library with no imports, in JS that Qt's QML engine runs too
assert.ok(text.startsWith(".pragma library\n"), "link.js starts with .pragma library");
assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(text), "link.js imports nothing");
assert.ok(!/\(\?<[=!]/.test(text), "no lookbehind");
assert.ok(!/\bclass\b|\b\d+n\b|catch\s*\{|\?\?=|\.flatMap\(/.test(text.replace(/\/\/.*$/gm, "")), "no class, BigInt, bare catch, ??= or flatMap");
ok("link.js is a pure library");

const chat = "chat-1";
const roleOf = part => part === "question" || part === "tool" ? "user" : part === "note" ? "interface" : "assistant";
const e = (id, part, turnId, extra) => Object.assign({ id, role: roleOf(part), part, turnId, outcome: part === "answer" ? "complete" : "",
    revision: 0, done: true }, extra || {});
const why = (list, id, source, c) => L.answerLink(list, id, source === undefined ? "builtin" : source, c === undefined ? chat : c).why;

// ---- entry: only known values pass
{
    assert.deepStrictEqual(L.entry("a", { role: "assistant", part: "answer", turnId: "t1", outcome: "complete", revision: 2, done: true }),
        { id: "a", role: "assistant", part: "answer", turnId: "t1", outcome: "complete", revision: 2, done: true });
    assert.deepStrictEqual(L.entry("a", { role: 3, part: "boss", turnId: 5, outcome: "fine", revision: -1, done: 1 }),
        { id: "a", role: "", part: "", turnId: "", outcome: "", revision: -1, done: false });
    assert.deepStrictEqual(L.entry(7, null), { id: "", role: "", part: "", turnId: "", outcome: "", revision: -1, done: false });
    ok("entry keeps known values only");
}

// ---- cleanEnd: only a clean reason, and only clean reasons
{
    for (const r of ["stop", "STOP", "end_turn", "completed"]) assert.strictEqual(L.cleanEnd([r]), true, r);
    for (const r of ["length", "content_filter", "MAX_TOKENS", "SAFETY", "RECITATION", "model_length", "incomplete",
        "tool_calls", "requires_action", "something-new", "", null, 5])
        assert.strictEqual(L.cleanEnd([r]), false, String(r));
    assert.strictEqual(L.cleanEnd(["length", "stop"]), false, "a cut sticks, whatever follows");
    assert.strictEqual(L.cleanEnd(["stop", "content_filter"]), false);
    assert.strictEqual(L.cleanEnd(["stop", "stop"]), true);
    for (const none of [[], null, undefined, "stop"]) assert.strictEqual(L.cleanEnd(none), false, "no reason given is not clean");
    ok("a reply ended whole only when every reason the provider gave says so");
}

// ---- every provider format hands its end reason to cleanEnd, and Ai.qml asks it
{
    const ai = path.join(__dirname, "../../../dots/.config/quickshell/ii/services");
    const src = f => fs.readFileSync(path.join(ai, f), "utf8");
    assert.ok(/for \(const ended of \[dataJson\.choices\?\.\[0\]\?\.finish_reason, dataJson\.done_reason\]\)/.test(src("ai/OpenAiApiStrategy.qml"))
        && /message\.endReasons = /.test(src("ai/OpenAiApiStrategy.qml")) && /return \{ failed: true \};/.test(src("ai/OpenAiApiStrategy.qml")), "OpenAiApiStrategy");
    assert.ok(/for \(const ended of \[dataJson\.choices\?\.\[0\]\?\.finish_reason, dataJson\.done_reason\]\)/.test(src("ai/MistralApiStrategy.qml"))
        && /message\.endReasons = /.test(src("ai/MistralApiStrategy.qml")) && /return \{ failed: true \};/.test(src("ai/MistralApiStrategy.qml")), "MistralApiStrategy");
    assert.ok(/endReasons \?\? \[\]\)\.concat\(\[String\(dataJson\.candidates\[0\]\.finishReason\)\]\)/.test(src("ai/GeminiApiStrategy.qml")));
    assert.ok(/msg\.endReasons = \(msg\.endReasons \|\| \[\]\)\.concat\(\[ev\.interaction\.status\]\)/.test(src("ai/interactions.js")));
    assert.ok(/requester\.sawEnd && Link\.cleanEnd\(message\.endReasons\) && message\.sawAnswer \? "complete"/.test(src("Ai.qml")));
    assert.ok(/failed = true;/.test(src("ai/GeminiApiStrategy.qml")) && /typeof responseContent === "string"/.test(src("ai/GeminiApiStrategy.qml")),
        "Gemini: an unreadable buffer is a failure, and a candidate with no text adds none");
    // Answer text is counted apart from reasoning, in every strategy; a lost agent message spoils its turn
    for (const f of ["ai/OpenAiApiStrategy.qml", "ai/MistralApiStrategy.qml", "ai/GeminiApiStrategy.qml", "ai/interactions.js"])
        assert.ok(/sawAnswer = true/.test(src(f)), f);
    assert.ok(/Acp\.takeDropped\(root\.conn, p\);\s+\/\/[^\n]*\n\s+if \(root\.turnRunning\(\)\) root\.spoiledTurnId = root\.turnId;/.test(src("acp/AcpClient.qml")));
    // An agent's turn the user stopped stays stopped whatever the agent answers
    assert.ok(/stopReason === "cancelled" \|\| root\.cancelledTurnId === root\.turnId \? "stopped"/.test(src("acp/AcpClient.qml")));
    ok("OpenAI, Mistral, Gemini and Interactions replies record their end reason; a clean one is required");
}

// ---- the plain case, and the two that roles get wrong
{
    const list = [e("q", "question", "t1"), e("a", "answer", "t1")];
    const r = L.answerLink(list, "a", "builtin", chat);
    assert.deepStrictEqual(r, { ok: true, why: "", link: { source: "builtin", chat, turnId: "t1", questionId: "q",
        answerId: "a", questionRev: 0, answerRev: 0, outcome: "complete" } });
    assert.ok(!JSON.stringify(r.link).includes("sky"), "a link holds ids and numbers, no text");
    ok("question and answer of one turn are linked");

    // Built-in: the tool output has the user role and sits right before the final answer
    const tool = [e("q", "question", "t1"), e("s", "answer", "t1", { outcome: "partial" }), e("o", "tool", "t1"),
        e("a", "answer", "t1")];
    assert.strictEqual(L.answerLink(tool, "a", "builtin", chat).link.questionId, "q");
    assert.strictEqual(why(tool, "s"), "not-complete", "the step before the tool call is not an answer to review");
    assert.strictEqual(why(tool, "o"), "not-answer");
    ok("a tool result between them is not taken for the question");

    // ACP: thoughts, plans and tool cards have the assistant role and can come last
    const acp = [e("q", "question", "p3"), e("th", "thought", "p3"), e("pl", "plan", "p3"), e("a", "answer", "p3"),
        e("tc", "tool", "p3"), e("n", "note", "")];
    assert.strictEqual(L.answerLink(acp, "a", "acp", "sess-1#4").link.questionId, "q");
    for (const id of ["th", "pl", "tc", "n", "q"]) assert.strictEqual(why(acp, id, "acp", "sess-1#4"), "not-answer", id);
    ok("thoughts, plans, tools and notes are never the answer");
}

// ---- refusals
{
    const q = e("q", "question", "t1");
    assert.strictEqual(why([q, e("a", "answer", "t1", { outcome: "partial" })], "a"), "not-complete");
    assert.strictEqual(why([q, e("a", "answer", "t1", { outcome: "stopped" })], "a"), "not-complete");
    assert.strictEqual(why([q, e("a", "answer", "t1", { outcome: "error" })], "a"), "not-complete");
    assert.strictEqual(why([q, e("a", "answer", "t1", { outcome: "" })], "a"), "not-complete", "a replayed reply");
    assert.strictEqual(why([q, e("a", "answer", "t1", { done: false })], "a"), "not-done");
    assert.strictEqual(why([q, e("a", "answer", "")], "a"), "no-turn", "an old saved chat has no turn ids");
    ok("partial, stopped, failed, replayed and running replies are refused");

    assert.strictEqual(why([e("a", "answer", "t1")], "a"), "no-question");
    assert.strictEqual(why([e("q0", "question", "t0"), e("a", "answer", "t1")], "a"), "no-question", "another turn's question");
    assert.strictEqual(why([q, e("q2", "question", "t1"), e("a", "answer", "t1")], "a"), "ambiguous-question");
    assert.strictEqual(why([e("a", "answer", "t1"), q], "a"), "question-after-answer");
    assert.strictEqual(why([q, e("a", "answer", "t1"), e("b", "answer", "t1")], "a"), "not-final");
    assert.strictEqual(L.answerLink([q, e("a", "answer", "t1"), e("b", "answer", "t1")], "b", "builtin", chat).ok, true);
    ok("no question, two questions, the wrong order and an earlier reply are refused");

    assert.strictEqual(why([q, e("a", "answer", "t1"), e("a", "answer", "t1")], "a"), "duplicate-id");
    assert.strictEqual(why([q, e("q", "question", "t1"), e("a", "answer", "t1")], "a"), "duplicate-id");
    assert.strictEqual(why([q, e("a", "answer", "t1")], "zz"), "no-answer");
    assert.strictEqual(why([e("__proto__", "question", "t1"), e("__proto__", "answer", "t1")], "__proto__"), "duplicate-id");
    assert.strictEqual(L.answerLink([e("__proto__", "question", "t1"), e("constructor", "answer", "t1")], "constructor", "builtin", chat).ok, true,
        "names every object has are ids like any other");
    ok("an id seen twice (a replay) and an unknown id are refused");

    // What a message is must fit who said it
    assert.strictEqual(why([q, e("a", "answer", "t1", { role: "user" })], "a"), "role-mismatch");
    assert.strictEqual(why([e("q", "question", "t1", { role: "assistant" }), e("a", "answer", "t1")], "a"), "role-mismatch");
    assert.strictEqual(why([e("q", "question", "t1", { role: "" }), e("a", "answer", "t1")], "a"), "role-mismatch");
    ok("an answer that is not the assistant's, or a question that is not the user's, is refused");

    // Anything of the turn still open: the turn is not over
    assert.strictEqual(why([q, e("a", "answer", "t1"), e("tc", "tool", "t1", { done: false })], "a"), "turn-open", "a tool after the reply");
    assert.strictEqual(why([q, e("tc", "tool", "t1", { done: false }), e("a", "answer", "t1")], "a"), "turn-open", "a tool before it");
    assert.strictEqual(L.answerLink([q, e("a", "answer", "t1"), e("tc", "tool", "t2", { done: false })], "a", "builtin", chat).ok, true, "another turn's tool");
    ok("an unfinished tool or reply of the same turn keeps it open");

    const good = [q, e("a", "answer", "t1")];
    assert.strictEqual(why(good, "a", "team"), "bad-input");
    assert.strictEqual(why(good, "", "builtin"), "bad-input");
    assert.strictEqual(why(good, "a", "builtin", null), "bad-input");
    for (const c of [false, true, 0, 7, {}, []]) assert.strictEqual(why(good, "a", "acp", c), "bad-input", "the chat is a non-empty string: " + JSON.stringify(c));
    assert.strictEqual(why(good, "a", "acp", ""), "bad-input");
    assert.strictEqual(why("nope", "a"), "bad-input");
    assert.strictEqual(why([q, null], "a"), "bad-input");
    assert.strictEqual(why([q, { id: "" }], "a"), "bad-input");
    assert.strictEqual(why([q, e("a", "answer", "t1", { revision: -1 })], "a"), "bad-input");
    assert.strictEqual(why([e("q", "question", "t1", { revision: 1.5 }), e("a", "answer", "t1")], "a"), "bad-input");
    ok("bad input is refused, never guessed");
}

// ---- linkValid: what ends a link
{
    const fresh = () => [e("q", "question", "t1"), e("o", "tool", "t1"), e("a", "answer", "t1")];
    const link = L.answerLink(fresh(), "a", "builtin", chat).link;
    assert.strictEqual(L.linkValid(link, fresh(), "builtin", chat), true);
    ok("an unchanged chat keeps the link");

    assert.strictEqual(L.linkValid(link, fresh(), "builtin", "chat-2"), false, "another chat, same ids and text");
    assert.strictEqual(L.linkValid(Object.assign({}, link, { outcome: "partial" }), fresh(), "builtin", chat), false, "a link whose outcome was changed");
    assert.strictEqual(L.linkValid(JSON.parse(JSON.stringify(link)), fresh(), "builtin", chat), true, "a link survives being written out: it is plain data");
    assert.strictEqual(L.linkValid(link, fresh(), "acp", chat), false, "another source");
    assert.strictEqual(L.linkValid(Object.assign({}, link), fresh(), "builtin", chat), true, "a copy of the link, same chat");
    ok("a cleared or loaded chat ends it");

    let l = fresh(); l[0].revision = 1;
    assert.strictEqual(L.linkValid(link, l, "builtin", chat), false, "the question was edited");
    l = fresh(); l[2].revision = 1;
    assert.strictEqual(L.linkValid(link, l, "builtin", chat), false, "the answer was edited");
    assert.strictEqual(L.linkValid(link, fresh().slice(1), "builtin", chat), false, "the question was deleted");
    assert.strictEqual(L.linkValid(link, fresh().slice(0, 2), "builtin", chat), false, "the answer was deleted");
    ok("editing or deleting either end ends it");

    // Regenerate: the answer is removed, the question moves to the new turn and a new answer arrives
    const again = [e("q", "question", "t2"), e("a2", "answer", "t2")];
    assert.strictEqual(L.linkValid(link, again, "builtin", chat), false, "the old answer's id is gone");
    const reused = [e("q", "question", "t2"), e("a", "answer", "t2")];
    assert.strictEqual(L.linkValid(link, reused, "builtin", chat), false, "even with the id used again, the turn differs");
    const running = [e("q", "question", "t2"), e("a2", "answer", "t2", { done: false, outcome: "" })];
    assert.strictEqual(L.answerLink(running, "a2", "builtin", chat).ok, false);
    ok("making the answer again ends it");

    l = fresh(); l.push(e("b", "answer", "t1"));
    assert.strictEqual(L.linkValid(link, l, "builtin", chat), false, "a later reply in the same turn");
    for (const bad of [null, undefined, "link", [], {}]) assert.strictEqual(L.linkValid(bad, fresh(), "builtin", chat), false);
    ok("a later reply and a broken link end it");
}

console.log("all link.js tests passed");
