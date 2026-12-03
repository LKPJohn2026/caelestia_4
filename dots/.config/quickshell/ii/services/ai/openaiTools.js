.pragma library
// caelestia4: tool calls in the OpenAI chat-completions format (Ollama's /v1/chat/completions, OpenRouter, LM Studio
// and other OpenAI-style servers). Pure functions, no QML, so tools/tests/ai-tools/openai.test.js can load this file
// in node. Used by OpenAiApiStrategy.qml.
//
// A streamed reply carries its calls in choices[0].delta.tool_calls, as fragments joined by `index`: the id and
// function.name come first, function.arguments is a JSON string that may come in pieces (OpenAI) or whole in one
// chunk (Ollama 0.40 sends one whole call per chunk). Some servers send the arguments as an object, leave the id
// out, or give every call index 0. Nothing here runs anything: finish() only says what was asked, and marks what
// can't be read so the caller tells the model instead of running a guess.

// What the model is told about a second call in one reply: the chat runs one call per reply
const NOT_RUN = "not run: one call per reply";
// What stands in for a result that was never recorded (a chat stopped or saved while a call waited)
const NO_RESULT = "not run";

function newAccumulator() {
    return { calls: [] };
}

function isPlainObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
}

// The call a fragment belongs to. By index when there is one, unless that call already has another id (servers that
// number every call 0); with no index, a fragment that names an id or a function starts a call and a bare one
// continues the last.
function slotFor(acc, tc) {
    const calls = acc.calls;
    const id = typeof tc.id === "string" ? tc.id : "";
    const index = Number(tc.index);
    const hasIndex = tc.index !== undefined && tc.index !== null && tc.index !== "" && isFinite(index);
    if (hasIndex) {
        for (let i = calls.length - 1; i >= 0; i--) {
            if (calls[i].index !== index) continue;
            if (id.length > 0 && calls[i].id.length > 0 && calls[i].id !== id) break;
            return calls[i];
        }
    } else {
        if (id.length > 0) {
            for (let i = calls.length - 1; i >= 0; i--)
                if (calls[i].id === id) return calls[i];
        }
        const name = tc.function && typeof tc.function.name === "string" ? tc.function.name : "";
        if (id.length === 0 && name.length === 0 && calls.length > 0) return calls[calls.length - 1];
    }
    const call = { index: hasIndex ? index : calls.length, id: "", name: "", raw: "", obj: null, badArgs: false };
    calls.push(call);
    return call;
}

// delta: choices[0].delta of one chunk (Ollama's native message object has the same tool_calls field). Returns true
// when the chunk held a part of a tool call.
function feed(acc, delta) {
    const list = delta ? delta.tool_calls : null;
    if (!Array.isArray(list)) return false;
    let seen = false;
    for (const tc of list) {
        if (!isPlainObject(tc)) continue;
        seen = true;
        const call = slotFor(acc, tc);
        if (typeof tc.id === "string" && tc.id.length > 0 && call.id.length === 0) call.id = tc.id;
        const fn = isPlainObject(tc.function) ? tc.function : {};
        if (typeof fn.name === "string" && fn.name.length > 0) {
            // Whole in the first fragment; a server that repeats it in every fragment must not double it
            if (call.name.length === 0) call.name = fn.name;
            else if (call.name !== fn.name) call.name += fn.name;
        }
        const a = fn.arguments;
        if (typeof a === "string") call.raw += a;
        else if (isPlainObject(a)) call.obj = a;
        else if (a !== undefined && a !== null) call.badArgs = true;
    }
    return seen;
}

function hasCalls(acc) {
    return acc.calls.length > 0;
}

// The arguments as an object, or an error. No arguments at all is {} (a tool with no parameters). A JSON string
// that holds JSON (some models encode twice) is read once more. Anything that is not an object is an error.
function parseArguments(call) {
    if (call.badArgs) return { error: "the arguments are not a JSON object" };
    if (call.raw.length > 0 && call.obj) return { error: "the arguments came both as text and as an object" };
    if (call.obj) return { args: call.obj };
    const text = call.raw.trim();
    if (text.length === 0) return { args: {} };
    let value;
    try {
        value = JSON.parse(text);
        if (typeof value === "string") value = JSON.parse(value);
    } catch (e) {
        return { error: "the arguments are not valid JSON" };
    }
    if (!isPlainObject(value)) return { error: "the arguments are not a JSON object" };
    return { args: value };
}

// -> [{ id, name, args, raw, index }] in the order the calls were opened. args is the parsed object; raw is the
// arguments text as it came. A call that can't be read has `error` set and args null: report it, never run it.
// A missing id becomes call_<position>, so the result can still name its call.
function finish(acc) {
    const out = [];
    for (let i = 0; i < acc.calls.length; i++) {
        const c = acc.calls[i];
        const parsed = parseArguments(c);
        const call = {
            "id": c.id.length > 0 ? c.id : `call_${i}`,
            "name": c.name,
            "args": parsed.error ? null : parsed.args,
            "raw": c.raw.length > 0 ? c.raw : (c.obj ? JSON.stringify(c.obj) : ""),
            "index": c.index
        };
        if (c.name.length === 0) call.error = "the call names no function";
        else if (parsed.error) call.error = parsed.error;
        out.push(call);
    }
    return out;
}

// finish()'s list as the chat keeps it: the first call is the one that is acted on, in the shape Ai.qml's
// takeFunctionCall takes ({ name, args, id }), with the rest of the reply's calls in `others` so the history can
// answer each of them. `error` is passed on (args is then {}, and the caller reports errorText instead of
// running). null when the reply held no call.
function toFunctionCall(calls) {
    if (!Array.isArray(calls) || calls.length === 0) return null;
    const first = calls[0];
    const call = { "name": first.name, "args": first.error ? {} : first.args, "id": first.id };
    if (first.error) call.error = first.error;
    if (calls.length > 1) call.others = calls.slice(1).map(c => ({ "id": c.id, "name": c.name, "args": c.error ? {} : c.args }));
    return call;
}

// What goes back to the model as the result of a call that could not be read
function errorText(call) {
    const raw = String(call.raw ?? "");
    const shown = raw.length > 200 ? raw.slice(0, 200) + "..." : raw;
    return `Error: ${call.error || "the call could not be read"}. Nothing was run.` + (shown.length > 0 ? ` Received: ${shown}` : "");
}

// ---------------------------------------------------------------- history

function wireCall(id, name, args) {
    return { "id": id, "type": "function", "function": { "name": name, "arguments": JSON.stringify(isPlainObject(args) ? args : {}) } };
}

// A list as a JS array: also from the array-like object a QML var property gives back for a list of a loaded chat
// (Array.isArray is false for that one)
function listOf(v) {
    if (Array.isArray(v)) return v;
    const out = [];
    if (v !== null && typeof v === "object" && typeof v.length === "number")
        for (let i = 0; i < v.length; i++) out.push(v[i]);
    return out;
}

// The function a saved assistant message asks for, or null. functionCall is { name, args, id, others } from this
// file, { name, args } from the Gemini strategies, or only a name (Mistral); functionName alone also counts.
function callOf(message) {
    const fc = message.functionCall;
    const name = isPlainObject(fc) && typeof fc.name === "string" && fc.name.length > 0 ? fc.name
        : typeof fc === "string" && fc.length > 0 ? fc
        : (typeof message.functionName === "string" ? message.functionName : "");
    if (name.length === 0) return null;
    const obj = isPlainObject(fc) ? fc : {};
    return {
        "id": typeof obj.id === "string" && obj.id.length > 0 ? obj.id : "",
        "name": name,
        "args": obj.args,
        "others": listOf(obj.others).filter(isPlainObject)
    };
}

// messages: the chat's AiMessageData-like objects in order (role, rawContent, functionName, functionCall,
// functionResponse), or one of them. Returns the messages of an OpenAI-format request (without the system one):
//   an assistant message with a call -> { role: "assistant", content, tool_calls: [{ id, type: "function",
//     function: { name, arguments: string } }] }
//   the output message that follows  -> { role: "tool", tool_call_id, content }
// Every tool_calls entry gets exactly one tool message right after it, which strict servers require: the calls
// that were not acted on answer NOT_RUN, a call with no recorded output answers NO_RESULT. An output message with
// no call before it (an old chat) stays a user message, as it was sent before.
function historyMessages(messages) {
    const list = Array.isArray(messages) ? messages : (messages ? [messages] : []);
    const out = [];
    let open = null; // the acted-on call of the last assistant message, until its output comes
    let made = 0;

    function close(content) {
        if (!open) return;
        out.push({ "role": "tool", "tool_call_id": open.id, "content": content });
        for (const other of open.rest)
            out.push({ "role": "tool", "tool_call_id": other.id, "content": NOT_RUN });
        open = null;
    }

    for (const m of list) {
        if (!m) continue;
        const isOutput = m.role === "user" && typeof m.functionName === "string" && m.functionName.length > 0;
        if (isOutput && open) {
            const text = typeof m.functionResponse === "string" && m.functionResponse.length > 0 ? m.functionResponse : "(no output)";
            close(text);
            continue;
        }
        close(NO_RESULT);
        const call = m.role === "assistant" ? callOf(m) : null;
        if (!call) {
            out.push({ "role": m.role, "content": m.rawContent ?? "" });
            continue;
        }
        const used = {};
        const calls = [{ id: call.id, name: call.name, args: call.args }]
            .concat(call.others.map(o => ({ id: typeof o.id === "string" ? o.id : "", name: typeof o.name === "string" ? o.name : "", args: o.args })));
        for (const c of calls) {
            // Ids must be there and differ inside one message; the counter keeps made-up ones apart across the request
            if (c.id.length === 0 || used[c.id]) c.id = `call_h${made++}`;
            used[c.id] = true;
        }
        out.push({
            "role": "assistant",
            "content": m.rawContent ?? "",
            "tool_calls": calls.map(c => wireCall(c.id, c.name, c.args))
        });
        open = { id: calls[0].id, rest: calls.slice(1) };
    }
    close(NO_RESULT);
    return out;
}

// The sources a reply cites, from one parsed stream chunk (or a whole reply): url_citation annotations on the delta or
// the message (OpenAI's search models), a top-level citations list of addresses (Perplexity, OpenRouter's :online
// models), and search_results [{ title, url }] at the top, on the delta or on the message (Perplexity's current field,
// which replaced citations: a reply may carry only that one). In the shape the chat shows them (as the Gemini strategy writes annotationSources): [{ type, text, url }].
// A reply that has them read the web, so its chat counts as holding content from outside (turn.js messageTaint)
function citations(chunk) {
    const out = [];
    if (!isPlainObject(chunk)) return out;
    const choice = Array.isArray(chunk.choices) && isPlainObject(chunk.choices[0]) ? chunk.choices[0] : {};
    const lists = [choice.delta?.annotations, choice.message?.annotations, chunk.message?.annotations];
    for (const list of lists) {
        if (!Array.isArray(list)) continue;
        for (const a of list) {
            if (!isPlainObject(a)) continue;
            const c = isPlainObject(a.url_citation) ? a.url_citation : a;
            out.push({ "type": "url_citation", "text": typeof c.title === "string" ? c.title : "", "url": typeof c.url === "string" ? c.url : "" });
        }
    }
    const addresses = [chunk.citations, chunk.search_results, choice.delta?.search_results, choice.message?.search_results,
                       chunk.message?.search_results];
    for (const list of addresses) {
        if (!Array.isArray(list)) continue;
        for (const c of list) {
            const url = typeof c === "string" ? c : (isPlainObject(c) && typeof c.url === "string" ? c.url : "");
            out.push({ "type": "url_citation", "text": isPlainObject(c) && typeof c.title === "string" ? c.title : "", "url": url });
        }
    }
    return out;
}
