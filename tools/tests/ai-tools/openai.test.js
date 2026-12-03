#!/usr/bin/env node
// caelestia4: tests for services/ai/openaiTools.js (streamed tool calls in the OpenAI chat-completions format and the
// history sent back). fixtures/ollama-*.sse are streams recorded from a local Ollama (their first lines say how);
// the other sequences are shaped like OpenAI's own stream and the variants other servers send.
// Usage: tools/tests/ai-tools/run.sh
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const src = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai/openaiTools.js"), "utf8").replace(/^\.pragma library\s*/, "");
const O = new Function(src + "\nreturn { NOT_RUN, NO_RESULT, newAccumulator, feed, hasCalls, finish, toFunctionCall, errorText, historyMessages, citations };")();
let n = 0;
const ok = name => { n++; console.log(`ok: ${name}`); };

// The chunks of a recorded SSE stream, read the way OpenAiApiStrategy reads its lines
function chunks(file) {
    const out = [];
    for (const line of fs.readFileSync(path.join(__dirname, "fixtures", file), "utf8").split("\n")) {
        let data = line.trim();
        if (data.startsWith("data:")) data = data.slice(5).trim();
        if (!data || data.startsWith(":") || data === "[DONE]") continue;
        out.push(JSON.parse(data));
    }
    return out;
}
// Feeds every chunk's choices[0].delta, as the strategy does; a usage chunk has no choice at all
function run(list) {
    const acc = O.newAccumulator();
    for (const c of list) O.feed(acc, c.choices[0]?.delta);
    return acc;
}
const delta = tool_calls => ({ choices: [{ index: 0, delta: { tool_calls } }] });

// 1. Recorded: one call, whole in one chunk, after reasoning chunks; then finish_reason and a usage chunk
{
    const list = chunks("ollama-one-call.sse");
    assert.deepStrictEqual(list[list.length - 1].choices, [], "the usage chunk has an empty choices list");
    assert.strictEqual(list[list.length - 1].usage.total_tokens, 401);
    assert.strictEqual(list[list.length - 2].choices[0].finish_reason, "tool_calls");
    const acc = O.newAccumulator();
    const seen = list.map(c => O.feed(acc, c.choices[0]?.delta));
    assert.deepStrictEqual(seen, [false, false, false, true, false, false], "only the tool chunk counts as one");
    assert.ok(O.hasCalls(acc));
    assert.deepStrictEqual(O.finish(acc), [{
        id: "call_ljunc1ff", name: "get_weather", args: { city: "Paris", unit: "celsius" },
        raw: "{\"city\":\"Paris\",\"unit\":\"celsius\"}", index: 0
    }]);
    assert.deepStrictEqual(O.toFunctionCall(O.finish(acc)), { name: "get_weather", args: { city: "Paris", unit: "celsius" }, id: "call_ljunc1ff" });
    ok("recorded Ollama stream: one whole call");
}

// 2. Recorded: two calls in one reply, one chunk each, by index. The first is acted on, the second is kept for
// the history, where it answers "not run"
{
    const calls = O.finish(run(chunks("ollama-two-calls.sse")));
    assert.deepStrictEqual(calls, [
        { id: "call_6rue7c6k", name: "get_weather", args: { city: "Paris" }, raw: "{\"city\":\"Paris\"}", index: 0 },
        { id: "call_m8l7bs66", name: "get_weather", args: { city: "Tokyo" }, raw: "{\"city\":\"Tokyo\"}", index: 1 }
    ]);
    const fc = O.toFunctionCall(calls);
    assert.deepStrictEqual(fc, {
        name: "get_weather", args: { city: "Paris" }, id: "call_6rue7c6k",
        others: [{ id: "call_m8l7bs66", name: "get_weather", args: { city: "Tokyo" } }]
    });
    const history = O.historyMessages([
        { role: "user", rawContent: "Paris and Tokyo?" },
        { role: "assistant", rawContent: "", functionName: "", functionCall: fc },
        { role: "user", rawContent: "[[ Output of get_weather ]]", functionName: "get_weather", functionResponse: "18 C" },
        { role: "assistant", rawContent: "18 C in Paris." }
    ]);
    assert.deepStrictEqual(history, [
        { role: "user", content: "Paris and Tokyo?" },
        { role: "assistant", content: "", tool_calls: [
            { id: "call_6rue7c6k", type: "function", function: { name: "get_weather", arguments: "{\"city\":\"Paris\"}" } },
            { id: "call_m8l7bs66", type: "function", function: { name: "get_weather", arguments: "{\"city\":\"Tokyo\"}" } }
        ] },
        { role: "tool", tool_call_id: "call_6rue7c6k", content: "18 C" },
        { role: "tool", tool_call_id: "call_m8l7bs66", content: "not run: one call per reply" },
        { role: "assistant", content: "18 C in Paris." }
    ]);
    assert.strictEqual(O.NOT_RUN, "not run: one call per reply");
    ok("recorded Ollama stream: two calls by index, the second answered \"not run\"");
}

// 3. OpenAI's shape: id and name first with empty arguments, then the arguments in pieces (index only)
{
    const acc = run([
        { choices: [{ index: 0, delta: { role: "assistant", content: null, tool_calls: [{ index: 0, id: "call_abc", type: "function", function: { name: "run_shell_command", arguments: "" } }] } }] },
        delta([{ index: 0, function: { arguments: "{\"com" } }]),
        delta([{ index: 0, function: { arguments: "mand\": \"ls " } }]),
        delta([{ index: 0, function: { arguments: "-la \\\"my dir\\\"\"}" } }]),
        { choices: [{ index: 0, delta: {}, finish_reason: "tool_calls" }] },
        { choices: [], usage: { prompt_tokens: 1, completion_tokens: 2, total_tokens: 3 } }
    ]);
    assert.deepStrictEqual(O.finish(acc), [{
        id: "call_abc", name: "run_shell_command", args: { command: "ls -la \"my dir\"" },
        raw: "{\"command\": \"ls -la \\\"my dir\\\"\"}", index: 0
    }]);
    ok("fragmented arguments are joined before they are parsed");
}

// 4. Two calls whose fragments interleave by index, both in one chunk at times
{
    const acc = run([
        delta([{ index: 0, id: "a", type: "function", function: { name: "get_shell_config", arguments: "" } },
               { index: 1, id: "b", type: "function", function: { name: "run_shell_command", arguments: "{\"comma" } }]),
        delta([{ index: 1, function: { arguments: "nd\":\"date\"}" } }]),
        delta([{ index: 0, function: { arguments: "{}" } }])
    ]);
    assert.deepStrictEqual(O.finish(acc).map(c => [c.id, c.name, c.args]),
        [["a", "get_shell_config", {}], ["b", "run_shell_command", { command: "date" }]]);
    ok("interleaved fragments go to their own call");
}

// 5. Arguments already an object (some Ollama versions and its native /api/chat message), and no arguments at all
{
    const acc = O.newAccumulator();
    assert.ok(O.feed(acc, { tool_calls: [{ id: "c1", function: { index: 0, name: "set_shell_config", arguments: { key: "bar.bottom", value: true } } }] }));
    assert.deepStrictEqual(O.finish(acc), [{
        id: "c1", name: "set_shell_config", args: { key: "bar.bottom", value: true }, raw: "{\"key\":\"bar.bottom\",\"value\":true}", index: 0
    }]);
    for (const args of [undefined, "", "  ", "{}", null]) {
        const calls = O.finish(run([delta([{ index: 0, id: "c2", function: { name: "get_shell_config", arguments: args } }])]));
        assert.deepStrictEqual([calls[0].args, calls[0].error], [{}, undefined], `arguments ${JSON.stringify(args)}`);
    }
    // A JSON string that holds the JSON object (encoded twice) is read; one that holds anything else is not
    const twice = O.finish(run([delta([{ index: 0, id: "c3", function: { name: "run_shell_command", arguments: JSON.stringify("{\"command\":\"pwd\"}") } }])]));
    assert.deepStrictEqual([twice[0].args, twice[0].error], [{ command: "pwd" }, undefined]);
    ok("arguments as an object, missing, empty, or encoded twice");
}

// 6. What can't be read is an error with no arguments, never a guess
{
    const bad = [
        ["{\"command\": \"ls\"", "the arguments are not valid JSON"],      // cut off
        ["{command: ls}", "the arguments are not valid JSON"],
        ["{\"command\":\"ls\"}{\"command\":\"rm -rf ~\"}", "the arguments are not valid JSON"], // two objects run together
        ["[\"ls\"]", "the arguments are not a JSON object"],
        ["\"ls\"", "the arguments are not valid JSON"],                    // a string that is not JSON inside
        ["null", "the arguments are not a JSON object"],
        ["42", "the arguments are not a JSON object"],
        [["ls"], "the arguments are not a JSON object"],                   // not a string, not an object
        [7, "the arguments are not a JSON object"]
    ];
    for (const [args, error] of bad) {
        const calls = O.finish(run([delta([{ index: 0, id: "x", function: { name: "run_shell_command", arguments: args } }])]));
        assert.strictEqual(calls.length, 1);
        assert.strictEqual(calls[0].error, error, JSON.stringify(args));
        assert.strictEqual(calls[0].args, null, JSON.stringify(args));
        const fc = O.toFunctionCall(calls);
        assert.deepStrictEqual([fc.name, fc.args, fc.error], ["run_shell_command", {}, error]);
    }
    // Text and an object for the same call: which one would run is unclear
    const both = O.finish(run([delta([{ index: 0, id: "x", function: { name: "f", arguments: "{\"a\":1}" } }]), delta([{ index: 0, function: { arguments: { a: 2 } } }])]));
    assert.strictEqual(both[0].args, null);
    assert.ok(both[0].error);
    // No name
    const anon = O.finish(run([delta([{ index: 0, id: "x", function: { arguments: "{}" } }])]));
    assert.strictEqual(anon[0].error, "the call names no function");
    // The text for the model says nothing ran and shows a bounded piece of what came
    const cut = O.finish(run([delta([{ index: 0, id: "x", function: { name: "f", arguments: "{\"a\": \"" + "y".repeat(500) } }])]))[0];
    const text = O.errorText(cut);
    assert.ok(text.startsWith("Error: the arguments are not valid JSON. Nothing was run. Received: {\"a\": \"yyy"));
    assert.ok(text.length < 300 && text.endsWith("..."));
    assert.strictEqual(O.errorText({ error: "the call names no function", raw: "" }), "Error: the call names no function. Nothing was run.");
    ok("bad JSON, non-object arguments and a missing name are errors with args null");
}

// 7. No id: one is made up so the result can name its call; no index: an id or a name starts a call
{
    const noId = O.finish(run([
        delta([{ index: 0, type: "function", function: { name: "get_shell_config", arguments: "{}" } }]),
        delta([{ index: 1, type: "function", function: { name: "run_shell_command", arguments: "{\"command\":\"id\"}" } }])
    ]));
    assert.deepStrictEqual(noId.map(c => [c.id, c.name]), [["call_0", "get_shell_config"], ["call_1", "run_shell_command"]]);
    const noIndex = O.finish(run([
        delta([{ id: "p", function: { name: "run_shell_command", arguments: "{\"comm" } }]),
        delta([{ function: { arguments: "and\":\"id\"}" } }]),
        delta([{ id: "p", function: { arguments: "" } }]),
        delta([{ id: "q", function: { name: "get_shell_config" } }]),
        delta([{ function: { name: "get_shell_config", arguments: {} } }])
    ]));
    assert.deepStrictEqual(noIndex.map(c => [c.id, c.name, c.args, c.index]),
        [["p", "run_shell_command", { command: "id" }, 0], ["q", "get_shell_config", {}, 1], ["call_2", "get_shell_config", {}, 2]]);
    // Servers that number every call 0: another id is another call, and later fragments go to the newest
    const allZero = O.finish(run([
        delta([{ index: 0, id: "a", function: { name: "f", arguments: "{\"n\":1}" } }]),
        delta([{ index: 0, id: "b", function: { name: "g", arguments: "{\"n\"" } }]),
        delta([{ index: 0, function: { arguments: ":2}" } }])
    ]));
    assert.deepStrictEqual(allZero.map(c => [c.id, c.name, c.args]), [["a", "f", { n: 1 }], ["b", "g", { n: 2 }]]);
    // A name repeated in every fragment is not doubled; a name in pieces is joined
    const names = O.finish(run([
        delta([{ index: 0, id: "a", function: { name: "get_shell_config", arguments: "" } }]),
        delta([{ index: 0, id: "a", function: { name: "get_shell_config", arguments: "{}" } }]),
        delta([{ index: 1, id: "b", function: { name: "run_shell" } }]),
        delta([{ index: 1, function: { name: "_command", arguments: "{}" } }])
    ]));
    assert.deepStrictEqual(names.map(c => c.name), ["get_shell_config", "run_shell_command"]);
    ok("no id, no index, every index 0, repeated names");
}

// 8. Chunks with nothing for us, and odd entries, change nothing
{
    const acc = O.newAccumulator();
    for (const d of [undefined, null, {}, { content: "hi" }, { tool_calls: null }, { tool_calls: "x" }, { tool_calls: [] }, { tool_calls: [null, "x", 3, []] }])
        assert.strictEqual(O.feed(acc, d), false);
    assert.strictEqual(O.hasCalls(acc), false);
    assert.deepStrictEqual(O.finish(acc), []);
    assert.strictEqual(O.toFunctionCall([]), null);
    assert.strictEqual(O.toFunctionCall(undefined), null);
    ok("a reply with no call gives none");
}

// 9. History: one call and its result; content kept; arguments always a JSON string
{
    const call = { name: "run_shell_command", args: { command: "uname -r" }, id: "call_1" };
    const one = O.historyMessages({ role: "assistant", rawContent: "Let me look.", functionName: "", functionCall: call });
    assert.deepStrictEqual(one, [
        { role: "assistant", content: "Let me look.", tool_calls: [{ id: "call_1", type: "function", function: { name: "run_shell_command", arguments: "{\"command\":\"uname -r\"}" } }] },
        { role: "tool", tool_call_id: "call_1", content: "not run" }
    ], "a call with no recorded output still gets its tool message");
    assert.strictEqual(typeof one[0].tool_calls[0].function.arguments, "string");

    const chat = [
        { role: "user", rawContent: "Which kernel?", functionName: "" },
        { role: "assistant", rawContent: "Let me look.", functionName: "", functionCall: call },
        { role: "user", rawContent: "[[ Output of run_shell_command ]]\n\n<think>\n7.0\n</think>", functionName: "run_shell_command", functionResponse: "7.0\n" },
        { role: "assistant", rawContent: "7.0", functionName: "" },
        { role: "user", rawContent: "Thanks", functionName: "" }
    ];
    assert.deepStrictEqual(O.historyMessages(chat), [
        { role: "user", content: "Which kernel?" },
        one[0],
        { role: "tool", tool_call_id: "call_1", content: "7.0\n" },
        { role: "assistant", content: "7.0" },
        { role: "user", content: "Thanks" }
    ]);
    // An empty result still answers; a result with no call before it (an old chat) stays a user message
    const empty = O.historyMessages([chat[1], { role: "user", rawContent: "[[ Output ]]", functionName: "run_shell_command", functionResponse: "" }]);
    assert.deepStrictEqual(empty[1], { role: "tool", tool_call_id: "call_1", content: "(no output)" });
    const orphan = O.historyMessages([chat[0], chat[2], chat[2]]);
    assert.deepStrictEqual(orphan.map(m => m.role), ["user", "user", "user"]);
    assert.strictEqual(orphan[1].content, chat[2].rawContent);
    // A call left open by a new user message (stopped turn): closed before the user message
    const stopped = O.historyMessages([chat[1], chat[4]]);
    assert.deepStrictEqual(stopped.map(m => [m.role, m.tool_call_id]), [["assistant", undefined], ["tool", "call_1"], ["user", undefined]]);
    assert.strictEqual(stopped[1].content, O.NO_RESULT);
    ok("history: assistant tool_calls, then role tool with the call's id");
}

// 10. History from the other strategies' messages and from broken data: ids made up, every call answered once
{
    const mixed = [
        { role: "assistant", rawContent: "a", functionName: "get_shell_config", functionCall: { name: "get_shell_config", args: {} } }, // Gemini: no id
        { role: "user", rawContent: "o1", functionName: "get_shell_config", functionResponse: "{}" },
        { role: "assistant", rawContent: "b", functionName: "run_shell_command", functionCall: "run_shell_command" },               // Mistral: only a name
        { role: "user", rawContent: "o2", functionName: "run_shell_command", functionResponse: "done" },
        { role: "assistant", rawContent: "c", functionName: "", functionCall: { name: "f", args: null, id: "same", error: "x", others: [{ id: "same", name: "g", args: [1] }, { name: "h" }, null, "junk"] } },
        { role: "interface", rawContent: "note" },
        null
    ];
    const out = O.historyMessages(mixed);
    assert.deepStrictEqual(out.map(m => m.role), ["assistant", "tool", "assistant", "tool", "assistant", "tool", "tool", "tool", "interface"]);
    assert.deepStrictEqual([out[0].tool_calls[0].id, out[1].tool_call_id], ["call_h0", "call_h0"]);
    assert.deepStrictEqual([out[2].tool_calls[0].id, out[3].tool_call_id, out[2].tool_calls[0].function.arguments], ["call_h1", "call_h1", "{}"]);
    const ids = out[4].tool_calls.map(c => c.id);
    assert.strictEqual(new Set(ids).size, 3, "ids differ inside one message");
    assert.deepStrictEqual(out.slice(5, 8).map(m => m.tool_call_id), ids);
    assert.deepStrictEqual(out.slice(5, 8).map(m => m.content), ["not run", O.NOT_RUN, O.NOT_RUN]);
    assert.deepStrictEqual(out[4].tool_calls.map(c => c.function.arguments), ["{}", "{}", "{}"]);
    // Every tool_calls id has exactly one tool message, directly after its assistant message
    for (let i = 0; i < out.length; i++) {
        if (!out[i].tool_calls) continue;
        out[i].tool_calls.forEach((c, k) => assert.deepStrictEqual([out[i + 1 + k].role, out[i + 1 + k].tool_call_id], ["tool", c.id]));
    }
    assert.deepStrictEqual(O.historyMessages([]), []);
    assert.deepStrictEqual(O.historyMessages(undefined), []);
    ok("history: calls without ids, a name-only call, duplicate ids, junk");
}

// 11. Round trip: what the stream gave is what the next request sends back
{
    const fc = O.toFunctionCall(O.finish(run(chunks("ollama-one-call.sse"))));
    const out = O.historyMessages([{ role: "assistant", rawContent: "", functionCall: fc }, { role: "user", rawContent: "x", functionName: "get_weather", functionResponse: "18 C" }]);
    assert.deepStrictEqual(JSON.parse(out[0].tool_calls[0].function.arguments), { city: "Paris", unit: "celsius" });
    assert.deepStrictEqual(out[1], { role: "tool", tool_call_id: "call_ljunc1ff", content: "18 C" });
    ok("round trip from a recorded stream to the next request");
}

// 11b. Sources a reply cites (a model that searches by itself): they make its chat count as holding content from
// outside, so they must be found in each shape servers send
{
    const url = (u, t) => ({ type: "url_citation", text: t ?? "", url: u });
    // OpenAI's search models: url_citation annotations on the delta (stream) or on the message (whole reply)
    assert.deepStrictEqual(O.citations({ choices: [{ delta: { content: "x", annotations: [
        { type: "url_citation", url_citation: { url: "https://a.example", title: "A", start_index: 0, end_index: 1 } }] } }] }),
        [url("https://a.example", "A")]);
    assert.deepStrictEqual(O.citations({ choices: [{ message: { annotations: [{ type: "url_citation", url: "https://b.example", title: "B" }] } }] }),
        [url("https://b.example", "B")]);
    // Perplexity and OpenRouter's :online models: a top-level list of addresses, in every chunk
    assert.deepStrictEqual(O.citations({ choices: [{ delta: { content: "x" } }], citations: ["https://c.example", { url: "https://d.example", title: "D" }] }),
        [url("https://c.example"), url("https://d.example", "D")]);
    // Perplexity's search_results, which replaced citations: at the top, on the delta or on the message. A reply with
    // only these read the web just the same
    assert.deepStrictEqual(O.citations({ choices: [{ delta: { content: "x" } }], search_results: [{ title: "A", url: "https://f.example", date: null }] }),
        [url("https://f.example", "A")]);
    assert.deepStrictEqual(O.citations({ choices: [{ delta: { content: "x", search_results: [{ url: "https://g.example" }] } }] }), [url("https://g.example")]);
    assert.deepStrictEqual(O.citations({ choices: [{ message: { content: "x", search_results: [{ title: "H", url: "https://h.example" }] } }] }),
        [url("https://h.example", "H")]);
    assert.deepStrictEqual(O.citations({ choices: [], search_results: [{ title: "no address" }] }), [url("", "no address")]);
    // Ollama's own reply shape
    assert.deepStrictEqual(O.citations({ message: { content: "x", annotations: [{ url: "https://e.example" }] } }), [url("https://e.example")]);
    // a plain chunk, a usage chunk, junk: none
    for (const none of [{ choices: [{ delta: { content: "x" } }] }, { choices: [], usage: {} }, null, undefined, "x", [], { citations: "x" }, { search_results: "x" }, { search_results: {} },
                        { choices: [{ delta: { annotations: "x" } }] }, { choices: [{ delta: { annotations: [null, 5] } }] }])
        assert.deepStrictEqual(O.citations(none), [], JSON.stringify(none));
    ok("sources a reply cites, in each shape");
}

// 12. The file stays loadable by QML and node alike
{
    const whole = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai/openaiTools.js"), "utf8");
    assert.ok(whole.startsWith(".pragma library\n"));
    assert.ok(!/^\s*(import|export|class)\s/m.test(src), "no imports, exports or classes");
    assert.ok(!/\(\?<[=!]/.test(src), "no lookbehind");
    assert.ok(!/Qt\.|Config\.|Translation\./.test(src), "no QML objects");
    ok("openaiTools.js is a plain .pragma library file");
}

console.log(`openaiTools.js: ${n} checks passed`);
