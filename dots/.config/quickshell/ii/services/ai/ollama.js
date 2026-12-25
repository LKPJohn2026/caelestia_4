.pragma library
// caelestia4: what the local Ollama server says about its models: which are installed, which can call tools, and the
// context a loaded one runs with. Pure functions, no QML, so tools/tests/ai-tools/ollama.test.js can load this file
// in node. The text comes from scripts/ai/show-installed-ollama-models.sh and from GET /api/ps.

// Under this many tokens the tool definitions, the prompt and one tool result leave little room for the chat
const MIN_TOOL_CONTEXT = 8192;

// A model name as Ollama writes it (library/name:tag). Anything else is dropped: the name goes into a request and
// into the chat's text
function isModelName(name) {
    return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9._:\/-]{0,199}$/.test(name);
}

// A model whose tag says that Ollama runs it on its own servers ("glm:cloud", "gpt-oss:120b-cloud"): the local server
// only passes the chat on. For names from the `ollama` command or the user's own list, which say nothing else
function cloudName(name) {
    return typeof name === "string" && /:([^:]*-)?cloud$/i.test(name);
}

// text: one JSON array, of { "name", "capabilities": [..] | null } (the HTTP API) or of plain names (the `ollama`
// command, which doesn't say what a model can do). -> [{ name, capabilities: [string] | null }], null = not known;
// with cloud: true for one that runs on another machine (the server names its host, or its tag says so).
// What can't be read gives []
function modelList(text) {
    let data;
    try {
        data = JSON.parse(String(text ?? ""));
    } catch (e) {
        return [];
    }
    if (!Array.isArray(data)) return [];
    const out = [], seen = {};
    for (const item of data) {
        const name = typeof item === "string" ? item : (item !== null && typeof item === "object" ? item.name : undefined);
        if (!isModelName(name) || seen[name] === true) continue;
        seen[name] = true;
        const caps = item !== null && typeof item === "object" && Array.isArray(item.capabilities)
            ? item.capabilities.filter(c => typeof c === "string") : null;
        const model = { "name": name, "capabilities": caps };
        if (cloudName(name) || (item !== null && typeof item === "object" && item.cloud === true)) model.cloud = true;
        out.push(model);
    }
    return out;
}

// Only a model the server says can call tools: not known is no. The list may be a JS array or what a QML var
// property gives back for one (an array-like object, for which Array.isArray is false)
function hasTools(capabilities) {
    if (capabilities === null || typeof capabilities !== "object" || typeof capabilities.length !== "number") return false;
    for (let i = 0; i < capabilities.length; i++)
        if (capabilities[i] === "tools") return true;
    return false;
}

// text: the body of GET /api/ps. -> the context length (tokens) the loaded model runs with, or -1 when it is not
// loaded or the server doesn't say
function contextLength(text, model) {
    let data;
    try {
        data = JSON.parse(String(text ?? ""));
    } catch (e) {
        return -1;
    }
    const list = data !== null && typeof data === "object" && Array.isArray(data.models) ? data.models : [];
    for (const m of list) {
        if (m === null || typeof m !== "object" || (m.name !== model && m.model !== model)) continue;
        const n = Number(m.context_length);
        return typeof m.context_length === "number" && isFinite(n) && n > 0 ? Math.floor(n) : -1;
    }
    return -1;
}

function smallForTools(length) {
    return typeof length === "number" && length > 0 && length < MIN_TOOL_CONTEXT;
}
