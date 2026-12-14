#!/usr/bin/env node
// caelestia4: tests for services/ai/OpenAiApiStrategy.qml as Ai.qml drives it: its functions are cut out of the QML
// file and run here with openaiTools.js, against the streams recorded from a local Ollama (fixtures/). A reply's
// tool call is reported only once the reply is whole; the next request answers it with role "tool" and its id; usage
// is asked for and read (also from the chunk whose choices list is empty).
// Usage: tools/tests/ai-tools/run.sh
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const AI = path.join(__dirname, "../../../dots/.config/quickshell/ii/services/ai");
const lib = fs.readFileSync(path.join(AI, "openaiTools.js"), "utf8").replace(/^\.pragma library\s*/, "");
const OpenAiTools = new Function(lib + "\nreturn { newAccumulator, feed, hasCalls, finish, toFunctionCall, errorText, historyMessages, NOT_RUN, NO_RESULT, citations };")();
const qml = fs.readFileSync(path.join(AI, "OpenAiApiStrategy.qml"), "utf8");
let n = 0;
const ok = name => { n++; console.log(`ok: ${name}`); };

// The text of `function <name>(...) { ... }` in a QML file, without its type annotations
function extractFunction(src, name) {
    const m = new RegExp(`^( *)function ${name}\\(`, "m").exec(src);
    assert.ok(m, `function ${name} not found`);
    const end = src.indexOf(`\n${m[1]}}\n`, m.index);
    assert.ok(end > 0, `end of ${name} not found`);
    return src.slice(m.index, end + m[1].length + 2)
        .replace(/^( *function \w+\()([^)]*)\)\s*(:\s*\w+\s*)?\{/, (_, a, params) =>
            a + params.split(",").map(p => p.replace(/:\s*[\w<>]+/, "")).join(",") + ") {");
}
// One strategy object: its two properties are variables the functions share
const strategy = () => new Function("OpenAiTools", "console",
    "let isReasoning = false; let toolCalls = OpenAiTools.newAccumulator();\n"
    + ["buildRequestData", "parseResponseLine", "onRequestFinished", "reset"].map(f => extractFunction(qml, f)).join("\n")
    + "\nreturn { buildRequestData, parseResponseLine, onRequestFinished, reset };")(OpenAiTools, { log: () => {} });
const lines = file => fs.readFileSync(path.join(__dirname, "fixtures", file), "utf8").split("\n").filter(l => l.length > 0);
// What Ai.qml's requester does with a reply: every line through parseResponseLine, then onRequestFinished
function reply(S, file) {
    S.reset();
    const message = { role: "assistant", content: "", rawContent: "" };
    const seen = { calls: [], usage: null, finished: 0 };
    for (const line of lines(file)) {
        const r = S.parseResponseLine(line, message);
        if (r.functionCall) seen.calls.push(r.functionCall);
        if (r.tokenUsage) seen.usage = r.tokenUsage;
        if (r.finished) seen.finished++;
    }
    const end = S.onRequestFinished(message);
    return { message, seen, end };
}

{
    const S = strategy();
    const { message, seen, end } = reply(S, "ollama-one-call.sse");
    assert.deepStrictEqual(seen.calls, [], "a call was reported while the reply was still coming in");
    assert.strictEqual(seen.finished, 1);
    assert.ok(seen.usage && seen.usage.input > 0 && seen.usage.output > 0 && seen.usage.total === seen.usage.input + seen.usage.output);
    const call = end.deferredFunctionCall;
    assert.ok(call && call.name === "get_weather" && typeof call.id === "string" && call.id.length > 0 && !call.error);
    assert.strictEqual(typeof call.args.city, "string");
    assert.ok(!message.content.includes("data:") && !message.content.includes("tool_calls"), "raw stream text in the chat: " + message.content);
    assert.strictEqual((message.content.match(/<think>/g) || []).length, (message.content.match(/<\/think>/g) || []).length, "an open think block");
    // a second reply on the same strategy starts clean
    const again = reply(S, "ollama-one-call.sse");
    assert.deepStrictEqual(again.end.deferredFunctionCall, call);
    S.reset();
    assert.deepStrictEqual(S.onRequestFinished({ content: "", rawContent: "" }), {});
    ok("a recorded reply: the call is reported once, after the stream, with usage");
}

{
    const S = strategy();
    const { end } = reply(S, "ollama-two-calls.sse");
    const call = end.deferredFunctionCall;
    assert.ok(call.name === "get_weather" && call.args.city === "Paris" && call.others.length === 1 && call.others[0].args.city === "Tokyo");
    // the next request, as Ai.qml builds it: the assistant message keeps the call, the output message follows
    const chat = [
        { role: "user", rawContent: "weather?" },
        { role: "assistant", rawContent: "", functionCall: call, functionName: "" },
        { role: "user", rawContent: "[[ Output of get_weather ]]", functionName: "get_weather", functionResponse: "18 C, clear" },
    ];
    const tools = [{ type: "function", function: { name: "get_weather", description: "d", parameters: { type: "object", properties: {} } } }];
    const data = S.buildRequestData({ model: "qwen3.5:2b", extraParams: {} }, chat, "SYSTEM", 0.5, tools, "");
    assert.deepStrictEqual(data.messages[0], { role: "system", content: "SYSTEM" });
    assert.deepStrictEqual(data.messages.slice(1).map(m => m.role), ["user", "assistant", "tool", "tool"]);
    assert.deepStrictEqual(data.messages[2].tool_calls.map(c => c.id), [call.id, call.others[0].id]);
    assert.deepStrictEqual(data.messages[3], { role: "tool", tool_call_id: call.id, content: "18 C, clear" });
    assert.deepStrictEqual(data.messages[4], { role: "tool", tool_call_id: call.others[0].id, content: OpenAiTools.NOT_RUN });
    assert.deepStrictEqual(data.stream_options, { include_usage: true });
    assert.ok(data.stream === true && data.tools === tools && data.model === "qwen3.5:2b");
    // a loaded chat: QML gives the call's list of other calls back as an array-like object, not an array
    const loaded = [chat[0], { role: "assistant", rawContent: "", functionCall: { name: call.name, args: call.args, id: call.id,
                     others: { 0: call.others[0], length: 1 } } }, chat[2]];
    assert.deepStrictEqual(S.buildRequestData({ model: "m", extraParams: {} }, loaded, "S", 1, tools, "").messages, data.messages.map((m, i) => i === 0 ? { role: "system", content: "S" } : m));
    // no tools: the key is left out (strict servers refuse an empty list); extraParams still win
    const plain = S.buildRequestData({ model: "m", extraParams: { stream_options: null, top_p: 0.9 } }, chat.slice(0, 1), "S", 1, [], "");
    assert.ok(!("tools" in plain) && plain.stream_options === null && plain.top_p === 0.9);
    ok("the next request answers each call by its id; usage is asked for");
}

{
    // Arguments that are not JSON: passed on with the error and the text to send back, nothing to run
    const S = strategy();
    S.reset();
    const message = { content: "", rawContent: "" };
    const chunk = delta => "data: " + JSON.stringify({ choices: [{ index: 0, delta }] });
    S.parseResponseLine(chunk({ tool_calls: [{ index: 0, id: "call_a", function: { name: "run_shell_command", arguments: "{\"command\": \"rm -rf" } }] }), message);
    S.parseResponseLine("data: " + JSON.stringify({ choices: [], usage: { prompt_tokens: 5, completion_tokens: 7, total_tokens: 12 } }), message);
    assert.deepStrictEqual(S.parseResponseLine("data: [DONE]", message), { finished: true });
    const call = S.onRequestFinished(message).deferredFunctionCall;
    assert.ok(call.error === "the arguments are not valid JSON" && call.name === "run_shell_command" && call.id === "call_a");
    assert.deepStrictEqual(call.args, {});
    assert.ok(call.errorText.startsWith("Error: the arguments are not valid JSON. Nothing was run.") && call.errorText.includes("rm -rf"));
    // fragments, with reasoning before them: joined, and the think block is closed
    S.reset();
    const m2 = { content: "", rawContent: "" };
    S.parseResponseLine(chunk({ reasoning: "let me look" }), m2);
    S.parseResponseLine(chunk({ tool_calls: [{ index: 0, id: "call_b", function: { name: "run_shell_command", arguments: "{\"comm" } }] }), m2);
    S.parseResponseLine(chunk({ tool_calls: [{ index: 0, function: { arguments: "and\": \"uname -r\"}" } }] }), m2);
    const c2 = S.onRequestFinished(m2).deferredFunctionCall;
    assert.deepStrictEqual(c2, { name: "run_shell_command", args: { command: "uname -r" }, id: "call_b" });
    assert.ok(m2.content.includes("<think>") && m2.content.trim().endsWith("</think>"), m2.content);
    // a plain reply, an error body, comments and blank lines
    S.reset();
    const m3 = { content: "", rawContent: "" };
    assert.deepStrictEqual(S.parseResponseLine("", m3), {});
    assert.deepStrictEqual(S.parseResponseLine(": keep-alive", m3), {});
    S.parseResponseLine(chunk({ content: "Hello" }), m3);
    S.parseResponseLine(chunk({ content: " there" }), m3);
    assert.strictEqual(m3.rawContent, "Hello there");
    assert.deepStrictEqual(S.onRequestFinished(m3), {});
    const m4 = { content: "", rawContent: "" };
    assert.deepStrictEqual(S.parseResponseLine(JSON.stringify({ error: { message: "model not found" } }), m4), { finished: true, failed: true });
    assert.strictEqual(m4.content, "**Error**: model not found");
    // The provider's end reason is kept on the message, every one of them: a cut is still there after "stop"
    const m5 = { content: "", rawContent: "" };
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: { content: "half" }, finish_reason: null }] }), m5);
    assert.strictEqual(m5.endReasons, undefined, "no reason yet");
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: {}, finish_reason: "length" }] }), m5);
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: {}, finish_reason: "stop" }] }), m5);
    S.parseResponseLine(JSON.stringify({ choices: [], usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 } }), m5);
    assert.deepStrictEqual(m5.endReasons, ["length", "stop"]);
    const m6 = { content: "", rawContent: "" };
    S.parseResponseLine(JSON.stringify({ message: { content: "local" }, done: true, done_reason: "length", choices: [] }), m6);
    assert.deepStrictEqual(m6.endReasons, ["length"], "a local model's done_reason");
    const m7 = { content: "", rawContent: "" };
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: {}, finish_reason: "stop" }], done_reason: "length" }), m7);
    assert.deepStrictEqual(m7.endReasons, ["stop", "length"], "both reasons of one line are kept");
    // A line that is not JSON is shown as it came, and reported: its text is not an answer
    // Reasoning is shown, but it is not answer text: only content that is not blank is (Ai.qml's outcome needs it)
    const m9 = { content: "", rawContent: "" };
    S.reset();
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: { reasoning: "The user is" } }] }), m9);
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: { content: "" }, finish_reason: "stop" }] }), m9);
    assert.ok(m9.content.includes("The user is") && m9.sawAnswer !== true, "a reply of reasoning only has no answer text");
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: { content: " \n" } }] }), m9);
    assert.ok(m9.sawAnswer !== true, "blank content is no answer text");
    S.parseResponseLine(JSON.stringify({ choices: [{ index: 0, delta: { content: "42" } }] }), m9);
    assert.strictEqual(m9.sawAnswer, true);
    // Mistral: content as a list of chunks. The text of each kind is taken, never the list itself
    const M = new Function("console", "let isReasoning = false;\n"
        + extractFunction(fs.readFileSync(path.join(AI, "MistralApiStrategy.qml"), "utf8"), "parseResponseLine")
        + "\nreturn { parseResponseLine };")({ log: () => {} });
    const ma = { content: "", rawContent: "" };
    const mline = (content, finish) => "data: " + JSON.stringify({ choices: [{ index: 0, delta: { content }, finish_reason: finish ?? null }] });
    M.parseResponseLine(mline([{ type: "thinking", thinking: [{ type: "text", text: "Let me think" }] }]), ma);
    assert.ok(ma.content.includes("<think>") && ma.content.includes("Let me think") && ma.sawAnswer !== true, "thinking only: " + ma.content);
    M.parseResponseLine(mline([{ type: "thinking", thinking: [{ type: "text", text: " more" }] }, { type: "text", text: "First" }]), ma);
    M.parseResponseLine(mline(" rest", "stop"), ma);
    assert.ok(!ma.content.includes("[object Object]") && /Let me think more\s+<\/think>\s+First rest$/.test(ma.content), ma.content);
    assert.strictEqual(ma.sawAnswer, true);
    assert.deepStrictEqual(ma.endReasons, ["stop"]);
    const mb = { content: "", rawContent: "" };
    M.parseResponseLine(mline([{ type: "thinking", thinking: [{ type: "text", text: "only this" }] }]), mb);
    M.parseResponseLine(mline("", "stop"), mb);
    assert.ok(mb.sawAnswer !== true, "Mistral: a reply of thinking only has no answer text");
    const m8 = { content: "", rawContent: "" };
    assert.deepStrictEqual(S.parseResponseLine("data: {", m8), { failed: true });
    assert.strictEqual(m8.content, "data: {");
    ok("unreadable arguments are passed on as an error; fragments are joined; plain replies and errors as before");
}

{
    // Sources a reply cites go into annotationSources (shown under the reply; they taint the chat), each address once
    const S = strategy();
    S.reset();
    const message = { content: "", rawContent: "", annotationSources: [] };
    const line = o => "data: " + JSON.stringify(o);
    S.parseResponseLine(line({ choices: [{ delta: { content: "It is ", annotations: [{ type: "url_citation", url_citation: { url: "https://a.example", title: "A" } }] } }],
                               citations: ["https://a.example", "https://b.example"] }), message);
    S.parseResponseLine(line({ choices: [{ delta: { content: "sunny" } }], citations: ["https://a.example", "https://b.example"] }), message);
    assert.strictEqual(message.content, "It is sunny");
    assert.deepStrictEqual(message.annotationSources.map(a => a.url), ["https://a.example", "https://b.example"]);
    assert.strictEqual(message.annotationSources[0].text, "A");
    // a reply with none keeps the list as it was
    const plain = { content: "", rawContent: "", annotationSources: [] };
    S.parseResponseLine(line({ choices: [{ delta: { content: "hi" } }] }), plain);
    assert.deepStrictEqual(plain.annotationSources, []);
    ok("cited sources are kept, each once");
}

console.log(`OpenAiApiStrategy.qml: ${n} checks passed`);
