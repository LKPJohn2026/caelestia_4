.pragma library
// caelestia4: the Agent Client Protocol (ACP v1) as the sidebar speaks it to a coding agent (the Claude adapter first):
// lines in and out, which message is which, the state of one session and its turn, permission requests, modes and
// the session index. Pure functions, no QML, no imports and no I/O, so tools/tests/acp/test.js can load this file in
// node. AcpClient.qml keeps one connection object and one session object and calls these; each returns the lines to
// send and what changed. Everything the agent sends is untrusted: what can't be read is dropped and counted, never
// guessed at, and nothing here ever picks an allow option by itself.

const PROTOCOL_VERSION = 1;
const CLIENT_NAME = "caelestia4-shell";

// The marker line the relay (scripts/caelestia4/acp-relay.py) writes in place of a line longer than its cap
const DROPPED_METHOD = "_caelestia4/dropped";

// Our own MCP server (scripts/caelestia4/shell-mcp.py) and its one tool that changes something
const SHELL_SERVER = "caelestia4";
const SHELL_SET_TOOL = "mcp__caelestia4__shell_settings_set";

const ERR_AUTH_REQUIRED = -32000;
const ERR_NOT_FOUND = -32002;
const ERR_METHOD_NOT_FOUND = -32601;
const ERR_INTERNAL = -32603;

// Caps. A reply longer than this is cut once and the rest of it dropped; the box shows the start of a long input
const MESSAGE_CHAR_CAP = 200000;
const INPUT_TEXT_CAP = 4000;
const URI_CAP = 200;
const ERROR_TEXT_CAP = 300;
const COMMANDS_CAP = 300;
const TITLE_CAP = 120;
const INDEX_MAX = 50;
const CUT_MARK = "[... cut ...]";

// What one session may make the shell hold: the text of its messages and tool calls, and its number of messages. Past
// either, nothing more is added and the turn is stopped: a looping or hostile agent can't run the shell out of memory
const SESSION_CHAR_CAP = 10000000;
const MESSAGES_MAX = 5000;
// A tool call's input, output or content, as JSON, is kept up to this long (its message shows less)
const TOOL_FIELD_CAP = 100000;

// A command that reads from the network: what it prints enters the model's context as a web page does
const NET_COMMAND_RE = /[a-z][a-z0-9+.-]*:\/\/|\b(curl|wget|xh|https?|aria2c|lynx|w3m|links|elinks|yt-dlp|ftp|sftp|scp|rsync|ssh|nc|ncat|netcat|socat|telnet)\b|\bgit\s+(clone|fetch|pull|ls-remote|submodule)\b|\bgh\s+(api|issue|pr|repo|release|gist|search|run)\b/i;

// Mode ids, names and descriptions that mean "no questions asked". Such a mode is never offered, never set, and a
// session found in one is moved out of it before any prompt. The same test runs on every select option's values and on
// the options of a permission request (the adapter's plan mode offers "Yes, and bypass permissions")
const BYPASS_RE = /bypass|yolo|danger|skip.?perm|full.?access|never.?ask|no.?confirm/i;

// The mode to start in when the wanted one is not offered: one that asks
const ASKING_MODE_RE = /manual|default|ask/i;

// How many times one session may be moved out of a bypass-like mode before the client gives up and stops the agent
const MODE_FIX_MAX = 3;

const SESSION_ID_RE = /^[A-Za-z0-9._-]{1,128}$/;

const UPDATE_KINDS = ["agent_message_chunk", "agent_thought_chunk", "user_message_chunk", "tool_call", "tool_call_update",
    "plan", "available_commands_update", "current_mode_update", "config_option_update", "session_info_update",
    "usage_update"];
const TOOL_KINDS = ["read", "edit", "delete", "move", "search", "execute", "think", "fetch", "switch_mode", "other"];
const TOOL_STATUSES = ["pending", "in_progress", "completed", "failed"];
const OPTION_KINDS = ["allow_once", "allow_always", "reject_once", "reject_always"];
const STOP_REASONS = ["end_turn", "max_tokens", "max_turn_requests", "refusal", "cancelled"];
const TAINT_REASONS = ["web", "search", "mcp", "loaded-chat"];

// What Claude sends as the user's line when a turn was stopped; shown as a "Stopped" line on a replay
const INTERRUPTED_TEXT = "[Request interrupted by user]";

// ---- small helpers

function isObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
}

function has(o, k) {
    return Object.prototype.hasOwnProperty.call(o, k);
}

// A JSON-RPC id: a finite number or a string. null and undefined are "no id"
function isId(v) {
    return (typeof v === "number" && Number.isFinite(v)) || typeof v === "string";
}

// At most max UTF-16 units, never half of a surrogate pair
function cutText(text, max) {
    const s = String(text);
    if (s.length <= max) return s;
    let end = max;
    const c = s.charCodeAt(end - 1);
    if (end > 0 && c >= 0xD800 && c <= 0xDBFF) end -= 1;
    return s.slice(0, end);
}

function str(v, max) {
    return typeof v === "string" ? cutText(v, max) : "";
}

function line(msg) {
    return JSON.stringify(msg) + "\n";
}

// ---- 1. Framing and routing

// One line from the agent (the relay's stdout) -> { kind, msg, why }. kind: "request" (from the agent, it waits for
// an answer), "notification", "response" (to one of ours), "dropped" (the relay's marker, with bytes, id and method
// of the line it dropped) or "bad". A blank line is "bad" with why "blank" and is not counted. conn, when given,
// counts bad and dropped lines
function parseLine(text, conn) {
    const bad = why => {
        if (conn && why !== "blank") conn.bad += 1;
        return { kind: "bad", msg: null, why: why };
    };
    if (typeof text !== "string") return bad("not text");
    let s = text;
    if (s.endsWith("\n")) s = s.slice(0, -1);
    if (s.endsWith("\r")) s = s.slice(0, -1);
    if (s.trim().length === 0) return bad("blank");
    let msg;
    try {
        msg = JSON.parse(s);
    } catch (e) {
        return bad("json");
    }
    if (!isObject(msg)) return bad("not an object");
    if (msg.jsonrpc !== "2.0") return bad("jsonrpc");
    const hasMethod = has(msg, "method");
    const hasId = msg.id !== undefined && msg.id !== null;
    if (hasId && !isId(msg.id)) return bad("id");
    if (hasMethod) {
        if (typeof msg.method !== "string" || msg.method.length === 0) return bad("method");
        if (has(msg, "params") && msg.params !== undefined && msg.params !== null && typeof msg.params !== "object")
            return bad("params");
        if (msg.method === DROPPED_METHOD && !hasId) {
            const p = isObject(msg.params) ? msg.params : {};
            if (conn) conn.dropped += 1;
            return {
                kind: "dropped", msg: msg, why: "too long",
                bytes: typeof p.bytes === "number" && p.bytes >= 0 ? Math.floor(p.bytes) : 0,
                id: isId(p.id) ? p.id : null,
                method: typeof p.method === "string" && p.method.length > 0 ? cutText(p.method, 128) : null
            };
        }
        return { kind: hasId ? "request" : "notification", msg: msg, why: "" };
    }
    if (!hasId) return bad("no method and no id");
    const hasResult = has(msg, "result"), hasError = has(msg, "error");
    if (hasResult === hasError) return bad("result and error");
    if (hasError && !isObject(msg.error)) return bad("error");
    return { kind: "response", msg: msg, why: "" };
}

function newConn() {
    return { nextId: 1, pending: {}, initialized: false, caps: null, ignored: 0, bad: 0, dropped: 0 };
}

// A request of ours -> { line, key, id }. key = "c:<id>", the pending table remembers its method
function request(conn, method, params) {
    const id = conn.nextId;
    conn.nextId += 1;
    const msg = { jsonrpc: "2.0", id: id, method: method };
    if (params !== undefined) msg.params = params;
    const key = "c:" + String(id);
    conn.pending[key] = method;
    return { line: line(msg), key: key, id: id };
}

function notify(method, params) {
    const msg = { jsonrpc: "2.0", method: method };
    if (params !== undefined) msg.params = params;
    return line(msg);
}

function respond(id, result) {
    return line({ jsonrpc: "2.0", id: id, result: result });
}

function respondError(id, code, message) {
    return line({ jsonrpc: "2.0", id: id, error: { code: code, message: String(message) } });
}

// An error as the agent sent it, made safe to show: { code, message } with the text cut, data left out
function readError(error) {
    if (!isObject(error)) return { code: ERR_INTERNAL, message: "" };
    return {
        code: typeof error.code === "number" && Number.isFinite(error.code) ? error.code : ERR_INTERNAL,
        message: str(error.message, ERROR_TEXT_CAP)
    };
}

// A response -> { method, key, result, error } for a request of ours, or null (counted) for an id we never sent or
// already had the answer to. Our ids are numbers: a string id is never ours
function takeResponse(conn, msg) {
    if (!isObject(msg) || typeof msg.id !== "number") { conn.ignored += 1; return null; }
    const key = "c:" + String(msg.id);
    if (!has(conn.pending, key)) { conn.ignored += 1; return null; }
    const method = conn.pending[key];
    delete conn.pending[key];
    const isError = has(msg, "error");
    return { method: method, key: key, result: isError ? null : msg.result, error: isError ? readError(msg.error) : null };
}

// A line the relay dropped. A response of ours -> { response } to fail that request. A request of the agent's ->
// { line } with the -32603 answer. A notification (a huge text chunk) -> null: nothing to answer
function takeDropped(conn, dropped) {
    if (!dropped || dropped.kind !== "dropped" || dropped.id === null) return null;
    if (dropped.method === null) {
        if (typeof dropped.id !== "number") return null;
        const key = "c:" + String(dropped.id);
        if (!has(conn.pending, key)) return null;
        const method = conn.pending[key];
        delete conn.pending[key];
        return { response: { method: method, key: key, result: null, error: { code: ERR_INTERNAL, message: "message too large" } } };
    }
    // The relay reads the id from the start of the line: in a notification it can be a nested one, never answer it
    if (dropped.method === "session/update" || dropped.method.startsWith("notifications/")) return null;
    return { line: respondError(dropped.id, ERR_INTERNAL, "message too large") };
}

// A request from the agent we do not serve -> the -32601 line. session/request_permission -> null (the caller holds
// it for the user). With clientCapabilities {} there is nothing else we answer: no files, no terminals, no forms
function agentRequestReply(msg) {
    if (!isObject(msg) || !isId(msg.id)) return null;
    if (msg.method === "session/request_permission") return null;
    return respondError(msg.id, ERR_METHOD_NOT_FOUND, "Method not found");
}

// ---- 2. Handshake helpers

// No capability at all: the agent may not read or write our files, run terminals or ask with forms
function initializeParams(version) {
    return {
        protocolVersion: PROTOCOL_VERSION,
        clientCapabilities: {},
        clientInfo: { name: CLIENT_NAME, version: typeof version === "string" && version.length > 0 ? cutText(version, 32) : "0" }
    };
}

// The initialize result -> { ok, why, loadSession, resume, agentName, agentVersion }. Only v1 is spoken
function readInitialize(result) {
    const out = { ok: false, why: "", loadSession: false, resume: false, agentName: "", agentVersion: "" };
    if (!isObject(result)) { out.why = "no result"; return out; }
    if (result.protocolVersion !== PROTOCOL_VERSION) { out.why = "version"; return out; }
    const caps = isObject(result.agentCapabilities) ? result.agentCapabilities : {};
    const sessionCaps = isObject(caps.sessionCapabilities) ? caps.sessionCapabilities : {};
    const info = isObject(result.agentInfo) ? result.agentInfo : {};
    out.ok = true;
    out.loadSession = caps.loadSession === true;
    out.resume = !!sessionCaps.resume;
    out.agentName = str(info.title, 80) || str(info.name, 80);
    out.agentVersion = str(info.version, 40);
    return out;
}

// A stdio MCP server as ACP v1 wants it: no type, args and env always there, env a list. command must be absolute
function mcpServerEntry(name, command, args) {
    if (typeof name !== "string" || name.length === 0 || name.length > 64) return null;
    if (typeof command !== "string" || !command.startsWith("/")) return null;
    const list = args === undefined ? [] : args;
    if (!Array.isArray(list) || list.some(a => typeof a !== "string")) return null;
    return { name: name, command: command, args: list.slice(), env: [] };
}

// session/new (no sessionId), session/load and session/resume params. cwd must be absolute
function sessionParams(cwd, mcpServers, sessionId) {
    if (typeof cwd !== "string" || !cwd.startsWith("/")) return null;
    const p = {};
    if (sessionId !== undefined) {
        if (typeof sessionId !== "string" || !SESSION_ID_RE.test(sessionId)) return null;
        p.sessionId = sessionId;
    }
    p.cwd = cwd;
    p.mcpServers = Array.isArray(mcpServers) ? mcpServers.filter(m => m !== null) : [];
    return p;
}

// The only prompt we send: one text block
function textPrompt(sessionId, text) {
    return { sessionId: sessionId, prompt: [{ type: "text", text: String(text) }] };
}

// The size in UTF-8 bytes of a string. A lone surrogate counts 3: UTF-8 writes U+FFFD in its place
function utf8Bytes(text) {
    const s = String(text ?? "");
    let n = 0;
    for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        if (c < 0x80) n += 1;
        else if (c < 0x800) n += 2;
        else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < s.length && s.charCodeAt(i + 1) >= 0xDC00 && s.charCodeAt(i + 1) <= 0xDFFF) {
            n += 4;
            i += 1;
        } else n += 3;
    }
    return n;
}

// The size of a JSON text written ASCII-only: each UTF-16 unit from U+0080 up as a 6-byte \uXXXX escape (what
// Python's json.dumps writes by default; a pair is two escapes). Never less than its UTF-8 size
function jsonEscapedBytes(text) {
    const s = String(text ?? "");
    let n = s.length;
    for (let i = 0; i < s.length; i++) if (s.charCodeAt(i) >= 0x80) n += 5;
    return n;
}

// The most bytes the session/prompt line request() would write for this text now (its id is the next one, its
// newline counted) can take, without taking that id: its UTF-8 size, or larger when written ASCII-only, as an agent
// may write the prompt back on a load. A prompt the relay's line cap can't carry back is lost when the session is
// loaded
function promptLineBytes(conn, sessionId, text) {
    const id = conn && typeof conn.nextId === "number" ? conn.nextId : 0;
    const l = line({ jsonrpc: "2.0", id: id, method: "session/prompt", params: textPrompt(sessionId, text) });
    return Math.max(utf8Bytes(l), jsonEscapedBytes(l));
}

// An error from session/new, load, resume or prompt -> "auth" (sign in with the agent's own CLI), "not-found" (the
// stored session is gone: start a new one) or "other"
function errorKind(error) {
    const e = readError(error);
    if (e.code === ERR_AUTH_REQUIRED) return "auth";
    if (e.code === ERR_NOT_FOUND) return "not-found";
    return "other";
}

// ---- 3. The turn-state object. ACP v2 moves the turn into state_update notifications: only the phase* functions
// below change then, the rest of this object stays

function newSession(sessionId, startMode) {
    return {
        id: typeof sessionId === "string" ? sessionId : "",
        phase: "idle",
        promptKey: "",
        stopReason: "", error: null,
        permissions: {},
        toolCalls: {},
        toolSizes: {}, // toolCallId -> the characters its input, output and content hold (keptField)
        messages: {},
        order: [],
        modes: { current: "", available: [] }, configOptions: [], commands: [],
        title: "", usage: { used: 0, size: 0 },
        tainted: false, taintReasons: [], ignored: 0,
        blocked: false,
        startMode: typeof startMode === "string" && startMode.length > 0 ? startMode : "default",
        modeFixes: 0,
        guardPending: false, // a guard request is out: the next news of the same mode change sends no second one
        held: 0, full: false, // characters held (SESSION_CHAR_CAP), and whether a cap was reached
        lastKey: "",
        seq: 0
    };
}

function isBusy(s) {
    return s.phase !== "idle";
}

// Room for chars more (and one more message)? Past a cap the session is full, for good: the caller stops the turn
function room(s, chars, newMessage) {
    if (s.full) return false;
    if (s.held + chars > SESSION_CHAR_CAP || (newMessage && s.order.length >= MESSAGES_MAX)) {
        s.full = true;
        return false;
    }
    return true;
}

function addMessage(s, key, message, effects) {
    s.messages[key] = message;
    s.order.push(key);
    s.lastKey = key;
    effects.push({ op: "add", key: key });
}

function nextKey(s, prefix) {
    s.seq += 1;
    return prefix + ":" + String(s.seq);
}

// A content block as text: text as it is, everything else as a plain marker (no image, audio or file is shown)
function blockText(block) {
    if (!isObject(block)) return "";
    if (block.type === "text") return typeof block.text === "string" ? block.text : "";
    if (block.type === "image") return "[image not shown]";
    if (block.type === "audio") return "[audio not shown]";
    if (block.type === "resource_link") return "[file: " + str(block.uri, URI_CAP) + "]";
    if (block.type === "resource") return "[file: " + str(isObject(block.resource) ? block.resource.uri : "", URI_CAP) + "]";
    return "[content not shown]";
}

// Text added to a message, up to MESSAGE_CHAR_CAP; past it one cut mark and nothing more for that message
function appendText(m, add) {
    if (m.cut || add.length === 0) return false;
    if (m.text.length + add.length <= MESSAGE_CHAR_CAP) {
        m.text += add;
        return true;
    }
    m.text = m.text + cutText(add, MESSAGE_CHAR_CAP - m.text.length) + CUT_MARK;
    m.cut = true;
    return true;
}

function applyChunk(s, kind, u, effects) {
    const add = blockText(u.content);
    const messageId = str(u.messageId, 200);
    if (kind === "user" && add.trim() === INTERRUPTED_TEXT) {
        if (!room(s, 0, true)) return;
        addMessage(s, nextKey(s, "note"), { kind: "note", text: "Stopped", note: "stopped", messageId: messageId, toolCallId: "" }, effects);
        return;
    }
    const last = s.messages[s.lastKey];
    const same = last !== undefined && last.kind === kind && (messageId === "" || messageId === last.messageId);
    if (same) {
        if (last.cut || add.length === 0 || !room(s, add.length, false)) return;
        const before = last.text.length;
        if (appendText(last, add)) effects.push({ op: "change", key: s.lastKey });
        s.held += last.text.length - before;
        return;
    }
    if (!room(s, add.length, true)) return;
    const m = { kind: kind, text: "", messageId: messageId, toolCallId: "", cut: false };
    appendText(m, add);
    s.held += m.text.length;
    addMessage(s, nextKey(s, kind), m, effects);
}

function cleanLocations(list) {
    if (!Array.isArray(list)) return null;
    const out = [];
    for (const l of list) {
        if (!isObject(l) || typeof l.path !== "string" || l.path.length === 0) continue;
        const e = { path: cutText(l.path, 500) };
        if (typeof l.line === "number" && Number.isFinite(l.line)) e.line = l.line;
        out.push(e);
        if (out.length >= 20) break;
    }
    return out;
}

function mcpServerOf(fields) {
    const meta = isObject(fields._meta) && isObject(fields._meta.claudeCode) ? fields._meta.claudeCode : {};
    const server = isObject(meta.mcpServer) ? meta.mcpServer.name : undefined;
    return typeof server === "string" ? cutText(server, 64) : undefined;
}

// A tool call's input, output or content as kept -> { value, size }: whole up to TOOL_FIELD_CAP characters of JSON,
// else that JSON cut, as text (content as one text block, so the message still shows it)
function keptField(v, asContent) {
    let t;
    try { t = JSON.stringify(v); } catch (e) { t = undefined; }
    if (typeof t !== "string") return { value: asContent ? [] : null, size: 0 };
    if (t.length <= TOOL_FIELD_CAP) return { value: v, size: t.length };
    const cut = cutText(t, TOOL_FIELD_CAP) + CUT_MARK;
    return { value: asContent ? [{ type: "content", content: { type: "text", text: cut } }] : cut, size: cut.length };
}

// Upsert one tool call: an omitted field keeps its value, null on rawInput/rawOutput/name keeps it, content replaces
// the whole list, an unknown status or kind is not taken. Its input, output and content are capped (keptField) and
// count towards the session's cap: past it they are not taken, the rest is. -> { entry, created }, or null when
// there is no room for a new one
function upsertTool(s, fields) {
    const id = fields.toolCallId;
    let entry = s.toolCalls[id];
    const created = entry === undefined;
    if (created) {
        if (!room(s, 0, true)) return null;
        entry = { toolCallId: id, title: "", kind: "other", name: "", status: "pending", rawInput: null, rawOutput: null,
            content: [], locations: [] };
        s.toolCalls[id] = entry;
        s.toolSizes[id] = { rawInput: 0, rawOutput: 0, content: 0 };
    }
    const sizes = s.toolSizes[id];
    if (typeof fields.title === "string") entry.title = cutText(fields.title, 1000);
    if (typeof fields.kind === "string" && TOOL_KINDS.indexOf(fields.kind) >= 0) entry.kind = fields.kind;
    if (typeof fields.status === "string" && TOOL_STATUSES.indexOf(fields.status) >= 0) entry.status = fields.status;
    if (typeof fields.name === "string") entry.name = cutText(fields.name, 200);
    const take = (name, value, asContent) => {
        const k = keptField(value, asContent);
        const grow = k.size - sizes[name];
        if (grow > 0 && !room(s, grow, false)) return;
        entry[name] = k.value;
        sizes[name] = k.size;
        s.held += grow;
    };
    if (fields.rawInput !== undefined && fields.rawInput !== null) take("rawInput", fields.rawInput, false);
    if (fields.rawOutput !== undefined && fields.rawOutput !== null) take("rawOutput", fields.rawOutput, false);
    if (Array.isArray(fields.content)) take("content", fields.content.slice(), true);
    const locations = cleanLocations(fields.locations);
    if (locations !== null) entry.locations = locations;
    const server = mcpServerOf(fields);
    if (server !== undefined) entry.mcpServer = server;
    return { entry: entry, created: created };
}

function applyTool(s, fields, effects) {
    if (!isObject(fields) || typeof fields.toolCallId !== "string" || fields.toolCallId.length === 0
            || fields.toolCallId.length > 200) {
        s.ignored += 1;
        return null;
    }
    const r = upsertTool(s, fields);
    if (r === null) {
        s.ignored += 1;
        return null;
    }
    const key = "tool:" + r.entry.toolCallId;
    if (s.messages[key] === undefined)
        addMessage(s, key, { kind: "tool", text: "", messageId: "", toolCallId: r.entry.toolCallId }, effects);
    else
        effects.push({ op: "change", key: key });
    if (taintFromTool(s, r.entry).length > 0) effects.push({ op: "state", what: "taint" });
    return r.entry;
}

const PLAN_MARKS = { pending: "[ ]", in_progress: "[~]", completed: "[x]" };

function applyPlan(s, u, effects) {
    const entries = Array.isArray(u.entries) ? u.entries : [];
    const lines = [];
    for (const e of entries) {
        if (!isObject(e) || typeof e.content !== "string") continue;
        lines.push((PLAN_MARKS[e.status] ?? "[?]") + " " + cutText(e.content.replace(/\s+/g, " ").trim(), 500));
        if (lines.length >= 100) break;
    }
    const text = lines.join("\n");
    const old = s.messages.plan;
    const grow = text.length - (old === undefined ? 0 : old.text.length);
    if (!room(s, Math.max(0, grow), old === undefined)) return;
    s.held += grow;
    if (old === undefined)
        addMessage(s, "plan", { kind: "plan", text: text, messageId: "", toolCallId: "" }, effects);
    else {
        old.text = text;
        effects.push({ op: "change", key: "plan" });
    }
}

function applyCommands(s, u) {
    const list = Array.isArray(u.availableCommands) ? u.availableCommands : [];
    const out = [];
    for (const c of list) {
        if (!isObject(c) || typeof c.name !== "string" || !/^[^\s\/][^\s]{0,127}$/.test(c.name)) continue;
        out.push({ name: c.name, description: str(c.description, 300) });
        if (out.length >= COMMANDS_CAP) break;
    }
    s.commands = out;
}

function cleanModes(modes) {
    const out = { current: "", available: [] };
    if (!isObject(modes)) return out;
    out.current = str(modes.currentModeId, 128);
    if (Array.isArray(modes.availableModes))
        for (const m of modes.availableModes) {
            if (!isObject(m) || typeof m.id !== "string" || m.id.length === 0) continue;
            out.available.push({ id: cutText(m.id, 128), name: str(m.name, 200), description: str(m.description, 500) });
        }
    return out;
}

// The choices of a select option, groups flattened
function cleanChoices(options) {
    const out = [];
    if (!Array.isArray(options)) return out;
    for (const o of options) {
        if (!isObject(o)) continue;
        if (Array.isArray(o.options)) {
            for (const c of cleanChoices(o.options)) out.push(c);
            continue;
        }
        if (typeof o.value !== "string" || o.value.length === 0) continue;
        out.push({ value: cutText(o.value, 200), name: str(o.name, 200), description: str(o.description, 500) });
    }
    return out;
}

function cleanConfigOptions(list) {
    const out = [];
    if (!Array.isArray(list)) return out;
    for (const o of list) {
        if (!isObject(o) || typeof o.id !== "string" || o.id.length === 0) continue;
        out.push({
            id: cutText(o.id, 128), name: str(o.name, 200), description: str(o.description, 500),
            category: str(o.category, 64), type: str(o.type, 32),
            currentValue: typeof o.currentValue === "string" || typeof o.currentValue === "boolean" ? o.currentValue : "",
            options: cleanChoices(o.options)
        });
    }
    return out;
}

// One session/update -> effects: { op: "add"|"change", key } for messages, { op: "state", what } for the title,
// usage, modes, options, commands or taint, { op: "guard", request } / { op: "stop", why } when the session was put
// in a bypass-like mode (send the request: it moves the session out; or stop the agent), { op: "full" } once when the
// session reached its cap (SESSION_CHAR_CAP, MESSAGES_MAX), and { op: "cancel", lines } when either stopped the turn
// that was running (send the lines: session/cancel and a "cancelled" for each held request)
function applyUpdate(s, params) {
    const effects = [];
    if (!isObject(params) || params.sessionId !== s.id || s.id === "" || !isObject(params.update)) {
        s.ignored += 1;
        return effects;
    }
    const wasFull = s.full;
    const u = params.update;
    const kind = u.sessionUpdate;
    if (typeof kind !== "string" || UPDATE_KINDS.indexOf(kind) < 0) {
        s.ignored += 1;
        return effects;
    }
    if (kind === "agent_message_chunk") applyChunk(s, "agent", u, effects);
    else if (kind === "agent_thought_chunk") applyChunk(s, "thought", u, effects);
    else if (kind === "user_message_chunk") {
        // Outside a replay this is at best an echo of our own prompt
        if (s.phase !== "replaying") s.ignored += 1;
        else applyChunk(s, "user", u, effects);
    }
    else if (kind === "tool_call" || kind === "tool_call_update") applyTool(s, u, effects);
    else if (kind === "plan") applyPlan(s, u, effects);
    else if (kind === "available_commands_update") { applyCommands(s, u); effects.push({ op: "state", what: "commands" }); }
    else if (kind === "current_mode_update") {
        if (typeof u.currentModeId === "string") setCurrentMode(s, cutText(u.currentModeId, 128));
        effects.push({ op: "state", what: "modes" });
        guardEffect(s, guardMode(s), effects);
    }
    else if (kind === "config_option_update") {
        effects.push({ op: "state", what: "options" });
        guardEffect(s, applyConfigOptions(s, u.configOptions), effects);
    }
    else if (kind === "session_info_update") {
        if (typeof u.title === "string") { s.title = cutText(u.title.replace(/\s+/g, " ").trim(), 200); effects.push({ op: "state", what: "title" }); }
    }
    else if (kind === "usage_update") {
        const n = v => typeof v === "number" && Number.isFinite(v) && v >= 0;
        if (n(u.used)) s.usage.used = u.used;
        if (n(u.size)) s.usage.size = u.size;
        effects.push({ op: "state", what: "usage" });
    }
    if (s.full && !wasFull) {
        effects.push({ op: "full" });
        cancelEffect(s, effects);
    }
    return effects;
}

// The turn that is running is stopped (phaseOnCancel) -> one { op: "cancel", lines } effect, then its changes
function cancelEffect(s, effects) {
    if (s.phase !== "running" && s.phase !== "awaitingPermission") return;
    const c = phaseOnCancel(s);
    effects.push({ op: "cancel", lines: c.lines });
    for (const e of c.effects) effects.push(e);
}

// A session found in a bypass-like mode while a turn runs: that turn is stopped first, as its next tool call would
// not ask; then the request that moves the session out (none while one is already out), or the stop
function guardEffect(s, guard, effects) {
    if (guard === null) return;
    cancelEffect(s, effects);
    if (guard.request) effects.push({ op: "guard", request: guard.request });
    else if (guard.stop) effects.push({ op: "stop", why: "bypass" });
}

// A notification from the agent -> { effects, line }. session/update is applied, $/cancel_request withdraws a held
// permission request (line = its "cancelled" answer). Everything else (auth/status_update with the account's email,
// any _x) is counted and dropped without a look at its params
function onNotification(s, msg) {
    if (isObject(msg) && msg.method === "session/update") return { effects: applyUpdate(s, msg.params), line: "" };
    if (isObject(msg) && msg.method === "$/cancel_request" && isObject(msg.params) && isId(msg.params.requestId)) {
        const w = withdrawPermission(s, msg.params.requestId);
        if (w !== null) return { effects: [{ op: "state", what: "permissions" }, { op: "change", key: "tool:" + w.toolCallId }], line: w.line };
        return { effects: [], line: "" };
    }
    s.ignored += 1;
    return { effects: [], line: "" };
}

// A load: the history comes as updates before the result. The transcript starts empty
function beginReplay(s) {
    s.messages = {};
    s.order = [];
    s.toolCalls = {};
    s.toolSizes = {};
    s.held = 0;
    s.full = false;
    s.lastKey = "";
    s.phase = "replaying";
}

// The result of session/new, load or resume: modes and options as the agent has them now -> the guard (see
// applyConfigOptions). Ends a replay
function applySessionResult(s, result) {
    if (s.phase === "replaying" || s.phase === "starting") s.phase = "idle";
    const r = isObject(result) ? result : {};
    if (isObject(r.modes)) s.modes = cleanModes(r.modes);
    if (Array.isArray(r.configOptions)) return applyConfigOptions(s, r.configOptions);
    return guardMode(s);
}

// May a prompt be sent now? -> { ok, why }: why "no session", "busy" (one message at a time), "blocked" (the
// session is in a bypass-like mode until the agent confirms the move out) or "full" (it reached its cap: start a new
// one)
function canPrompt(s) {
    if (s.id === "") return { ok: false, why: "no session" };
    if (s.blocked) return { ok: false, why: "blocked" };
    if (s.full) return { ok: false, why: "full" };
    if (isBusy(s)) return { ok: false, why: "busy" };
    return { ok: true, why: "" };
}

function phaseOnPromptSent(s, key) {
    s.phase = "running";
    s.promptKey = key;
    s.stopReason = "";
    s.error = null;
    s.lastKey = "";
}

// The prompt's answer (from takeResponse) -> null when it is not the open prompt, else { stopReason, error, notice,
// lines, effects }. notice: "" (end_turn, cancelled), "auth" (sign in), "error" (error.message, cut, plain text),
// or the stop reason ("max_tokens", "max_turn_requests", "refusal", "unknown"). A permission request still held is
// answered "cancelled": its turn is over
function phaseOnPromptResult(s, res) {
    if (!isObject(res) || res.key !== s.promptKey || s.promptKey === "") return null;
    const out = { stopReason: "", error: null, notice: "", lines: [], effects: [] };
    if (res.error) {
        out.error = readError(res.error);
        out.notice = out.error.code === ERR_AUTH_REQUIRED ? "auth" : "error";
    } else {
        const reason = isObject(res.result) ? res.result.stopReason : undefined;
        out.stopReason = typeof reason === "string" && STOP_REASONS.indexOf(reason) >= 0 ? reason : "unknown";
        out.notice = out.stopReason === "end_turn" || out.stopReason === "cancelled" ? "" : out.stopReason;
    }
    out.lines = cancelHeld(s, out.effects);
    s.phase = "idle";
    s.promptKey = "";
    s.stopReason = out.stopReason;
    s.error = out.error;
    return out;
}

function cancelledAnswer(id) {
    return respond(id, { outcome: { outcome: "cancelled" } });
}

function cancelHeld(s, effects) {
    const lines = [];
    for (const key of Object.keys(s.permissions)) {
        const p = s.permissions[key];
        lines.push(cancelledAnswer(p.id));
        delete s.permissions[key];
        // Its tool call will not run: a local status, so its message does not stay "waiting" after the turn
        const t = s.toolCalls[p.toolCallId];
        if (t !== undefined && (t.status === "pending" || t.status === "in_progress")) t.status = "cancelled";
        effects.push({ op: "change", key: "tool:" + p.toolCallId });
    }
    if (lines.length > 0) effects.push({ op: "state", what: "permissions" });
    return lines;
}

// A permission request arrived (addPermission calls this): the turn waits for the user
function phaseOnPermission(s) {
    if (Object.keys(s.permissions).length > 0 && s.phase === "running") s.phase = "awaitingPermission";
    else if (Object.keys(s.permissions).length === 0 && s.phase === "awaitingPermission") s.phase = "running";
}

// Stop -> { lines, effects }: the session/cancel notification, then one "cancelled" answer per held request. Tool
// calls not finished get a local status "cancelled" (v1 has none). The turn stays open until the prompt's answer
function phaseOnCancel(s) {
    const out = { lines: [], effects: [] };
    if (s.phase !== "running" && s.phase !== "awaitingPermission") return out;
    out.lines.push(notify("session/cancel", { sessionId: s.id }));
    for (const l of cancelHeld(s, out.effects)) out.lines.push(l);
    for (const id of Object.keys(s.toolCalls)) {
        const t = s.toolCalls[id];
        if (t.status === "pending" || t.status === "in_progress") {
            t.status = "cancelled";
            out.effects.push({ op: "change", key: "tool:" + id });
        }
    }
    s.phase = "cancelling";
    return out;
}

// ---- 4. Permissions

function cleanOptions(list) {
    const out = [];
    if (!Array.isArray(list)) return out;
    for (const o of list) {
        if (!isObject(o) || typeof o.optionId !== "string" || o.optionId.length === 0 || o.optionId.length > 128) continue;
        if (out.some(x => x.optionId === o.optionId)) continue;
        out.push({ optionId: o.optionId, name: str(o.name, 200) || o.optionId, kind: str(o.kind, 32) });
    }
    return out;
}

// A session/request_permission request -> { key, line, effects, note }. Held: key "a:<id>", line "". Answered
// "cancelled" at once (line set, note says why): another session, no options we can read, no tool call id, no turn
// running (or one being stopped), the session full, an id we already hold, or a tool call that already has a request
// held (one box per tool call: a click must answer the request it shows)
function addPermission(s, msg) {
    const out = { key: "", line: "", effects: [], note: "" };
    if (!isObject(msg) || !isId(msg.id)) { out.note = "bad"; return out; }
    const refuse = note => { out.line = cancelledAnswer(msg.id); out.note = note; return out; };
    const p = isObject(msg.params) ? msg.params : {};
    if (p.sessionId !== s.id || s.id === "") return refuse("other-session");
    if (s.phase !== "running" && s.phase !== "awaitingPermission") return refuse("no-turn");
    if (s.full) return refuse("full");
    const options = cleanOptions(p.options);
    if (options.length === 0) return refuse("no-options");
    const tc = p.toolCall;
    if (!isObject(tc) || typeof tc.toolCallId !== "string" || tc.toolCallId.length === 0 || tc.toolCallId.length > 200)
        return refuse("no-tool-call");
    const key = "a:" + String(msg.id);
    if (has(s.permissions, key)) {
        // Two open requests under one id: neither can be answered safely
        const old = s.permissions[key];
        delete s.permissions[key];
        out.effects.push({ op: "change", key: "tool:" + old.toolCallId });
        phaseOnPermission(s);
        return refuse("duplicate");
    }
    if (Object.keys(s.permissions).some(k => s.permissions[k].toolCallId === tc.toolCallId)) return refuse("same-tool");
    if (applyTool(s, tc, out.effects) === null) return refuse("full");
    s.seq += 1;
    s.permissions[key] = { id: msg.id, toolCallId: tc.toolCallId, options: options, toolCall: tc, at: s.seq };
    out.key = key;
    out.effects.push({ op: "state", what: "permissions" });
    phaseOnPermission(s);
    return out;
}

// The held request for a tool message, or "" (AcpClient.pendingPermission). One being answered has no box
function permissionKeyFor(s, toolCallId) {
    for (const key of Object.keys(s.permissions))
        if (s.permissions[key].toolCallId === toolCallId && s.permissions[key].answering === undefined) return key;
    return "";
}

// Any held request (also one being answered) for this tool call? Its message can't be deleted then
function holdsTool(s, toolCallId) {
    return Object.keys(s.permissions).some(k => s.permissions[k].toolCallId === toolCallId);
}

// The user's click -> the answer line, or null when the request is gone or already being answered, at (the box's
// view.at, when given) is not the request's (the box showed another one), optionId is not one of its own options,
// or that option is not allowed (optionAllowed). hold: the line is not sent yet (AcpClient first writes the approval
// file): the request stays held, being answered, until releaseAnswer; a Stop or the turn's end before that answers it
// "cancelled" instead
function answerPermission(s, key, optionId, at, hold) {
    if (typeof key !== "string" || !has(s.permissions, key) || typeof optionId !== "string") return null;
    const p = s.permissions[key];
    if (p.answering !== undefined || (at !== undefined && at !== p.at)) return null;
    const option = p.options.find(o => o.optionId === optionId);
    if (option === undefined || !optionAllowed(s, option)) return null;
    const l = respond(p.id, { outcome: { outcome: "selected", optionId: option.optionId } });
    if (hold === true) {
        p.answering = l;
        return l;
    }
    delete s.permissions[key];
    phaseOnPermission(s);
    return l;
}

// A held answer (answerPermission with hold) -> its line, to send now, or null when the request was cancelled,
// withdrawn or replaced meanwhile (then nothing is sent: the caller removes the approval file)
function releaseAnswer(s, key, at) {
    if (!isObject(s) || typeof key !== "string" || !has(s.permissions, key)) return null;
    const p = s.permissions[key];
    if (p.at !== at || typeof p.answering !== "string") return null;
    delete s.permissions[key];
    phaseOnPermission(s);
    return p.answering;
}

// $/cancel_request from the agent -> { key, toolCallId, line } with the "cancelled" answer, or null
function withdrawPermission(s, requestId) {
    if (!isId(requestId)) return null;
    const key = "a:" + String(requestId);
    if (!has(s.permissions, key)) return null;
    const p = s.permissions[key];
    delete s.permissions[key];
    phaseOnPermission(s);
    return { key: key, toolCallId: p.toolCallId, line: cancelledAnswer(p.id) };
}

// An option the user may click: never one whose id or name is bypass-like (it would switch the running session to a
// mode that does not ask); "always" (and a kind we don't know, which might mean the same) not while tainted
function optionAllowed(s, option) {
    if (BYPASS_RE.test(option.optionId) || BYPASS_RE.test(option.name)) return false;
    if (!s.tainted) return true;
    return option.kind === "allow_once" || option.kind === "reject_once" || option.kind === "reject_always";
}

// What the box shows, from the request only (never from replies or earlier updates). taint overrides s.tainted
function permissionView(s, key, taint) {
    if (typeof key !== "string" || !has(s.permissions, key)) return null;
    const p = s.permissions[key];
    if (p.answering !== undefined) return null;
    const tc = p.toolCall;
    const tainted = typeof taint === "boolean" ? taint : s.tainted;
    let inputText = "";
    if (tc.rawInput !== undefined && tc.rawInput !== null) {
        let t;
        try { t = JSON.stringify(tc.rawInput, null, 2); } catch (e) { t = ""; }
        t = typeof t === "string" ? t : "";
        inputText = t.length <= INPUT_TEXT_CAP ? t : cutText(t, INPUT_TEXT_CAP - CUT_MARK.length - 1) + "\n" + CUT_MARK;
    }
    const kind = typeof tc.kind === "string" && TOOL_KINDS.indexOf(tc.kind) >= 0 ? tc.kind : "other";
    const toolName = str(tc.name, 200);
    const input = isObject(tc.rawInput) ? tc.rawInput : {};
    const view = {
        key: key,
        at: p.at, // which request this is: a click answers it only while it is still the one held
        toolCallId: p.toolCallId,
        title: str(tc.title, 1000),
        kind: kind,
        toolName: toolName,
        inputText: inputText,
        locations: (cleanLocations(tc.locations) ?? []).map(l => l.path),
        command: kind === "execute" && typeof input.command === "string" ? input.command : "",
        settings: null,
        tainted: tainted,
        taintReasons: s.taintReasons.slice(),
        options: p.options.map(o => ({
            optionId: o.optionId,
            name: o.name,
            kind: OPTION_KINDS.indexOf(o.kind) >= 0 ? o.kind : "",
            allowed: optionAllowed({ tainted: tainted }, o)
        }))
    };
    if (toolName === SHELL_SET_TOOL && typeof input.id === "string" && typeof input.value === "string")
        view.settings = { id: input.id, value: input.value };
    return view;
}

// The user's deny globs (Phase 1 command-rules.json) on the request's command. decide is Safety.ruleDecision, passed
// in so this file keeps no import; allow globs are never passed (the agent has its own rules). -> { optionId, rule }
// of the request's reject_once option, or null. Never an allow option
function denyMatch(view, rules, decide) {
    if (!isObject(view) || typeof view.command !== "string" || view.command.length === 0) return null;
    if (typeof decide !== "function" || !isObject(rules) || !Array.isArray(rules.deny)) return null;
    let d;
    try { d = decide(view.command, { deny: rules.deny, allow: [] }, false); } catch (e) { return null; }
    if (!isObject(d) || d.decision !== "deny") return null;
    const reject = (view.options ?? []).find(o => o.kind === "reject_once");
    if (reject === undefined) return null;
    return { optionId: reject.optionId, rule: typeof d.rule === "string" ? d.rule : "" };
}

function denyByRules(view, rules, decide) {
    const m = denyMatch(view, rules, decide);
    return m === null ? null : m.optionId;
}

// The request's tool is our own settings tool and the click was an allow: AcpClient writes the approval file then
function approvalFor(s, key, optionId) {
    const view = permissionView(s, key);
    if (view === null || view.settings === null) return null;
    const o = view.options.find(x => x.optionId === optionId);
    if (o === undefined || !o.allowed || (o.kind !== "allow_once" && o.kind !== "allow_always")) return null;
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(view.toolCallId)) return null;
    return { toolCallId: view.toolCallId, id: view.settings.id, value: view.settings.value };
}

// ---- 5. Modes and options

function bypassLike(m) {
    return BYPASS_RE.test(m.id ?? m.value ?? "") || BYPASS_RE.test(m.name ?? "") || BYPASS_RE.test(m.description ?? "");
}

// The session's mode as a select config option. category is optional in ACP v1 ("UX only"), so: the one in category
// "mode", else the one with id "mode", else one that offers a bypass-like value (it is a mode, whatever it is called)
function modeOption(s) {
    const selects = s.configOptions.filter(o => o.type === "select");
    return selects.find(o => o.category === "mode") ?? selects.find(o => o.id === "mode")
        ?? selects.find(o => o.options.some(bypassLike)) ?? null;
}

// A value of a select option that is bypass-like: by itself, or by its choice's name or description
function bypassChoice(o, value) {
    if (typeof value !== "string" || value === "") return false;
    if (BYPASS_RE.test(value)) return true;
    const c = o.options.find(x => x.value === value);
    return c !== undefined && bypassLike(c);
}

// A value never set or offered: a bypass-like choice, or any value of an option (not the mode) that is itself named so
function bypassValue(o, value) {
    if (o.category !== "mode" && o.id !== "mode" && bypassLike(o)) return true;
    return bypassChoice(o, value);
}

// Bypass-like by its id, or by the name or description either list gives it
function isBypassMode(s, id) {
    if (typeof id !== "string") return false;
    if (BYPASS_RE.test(id)) return true;
    const m = s.modes.available.find(x => x.id === id);
    if (m !== undefined && bypassLike(m)) return true;
    const o = modeOption(s);
    const c = o === null ? undefined : o.options.find(x => x.value === id);
    return c !== undefined && bypassLike(c);
}

// The modes the user may pick: [{ id, name, description }], no bypass-like one
function safeModes(s) {
    const o = modeOption(s);
    const list = s.modes.available.length > 0 ? s.modes.available
        : (o === null ? [] : o.options.map(c => ({ id: c.value, name: c.name, description: c.description })));
    return list.filter(m => !isBypassMode(s, m.id)).map(m => ({ id: m.id, name: m.name, description: m.description }));
}

function currentMode(s) {
    const o = modeOption(s);
    if (o !== null && typeof o.currentValue === "string" && o.currentValue !== "") return o.currentValue;
    return s.modes.current;
}

// The request that sets a mode -> { method, params }, or null when the mode is bypass-like or not offered. A mode
// config option, when there is one, wins over session/set_mode
function modeRequest(s, modeId) {
    if (typeof modeId !== "string" || modeId === "" || isBypassMode(s, modeId)) return null;
    if (!safeModes(s).some(m => m.id === modeId)) return null;
    const o = modeOption(s);
    if (o !== null) {
        if (!o.options.some(c => c.value === modeId)) return null;
        return { method: "session/set_config_option", params: { sessionId: s.id, configId: o.id, value: modeId } };
    }
    return { method: "session/set_mode", params: { sessionId: s.id, modeId: modeId } };
}

// The mode to set after session/new: the wanted one (default "default") when offered, else the first safe one that
// asks. "" = the agent has no modes (nothing to set). null = none of its modes asks: stop with a message
function startModeFor(s, wanted) {
    const safe = safeModes(s);
    // No mode list in any form: nothing to set, unless the agent still reports a mode (one we can't move it out of)
    if (safe.length === 0 && s.modes.available.length === 0 && modeOption(s) === null) return currentMode(s) === "" ? "" : null;
    const w = typeof wanted === "string" && wanted.length > 0 ? wanted : "default";
    if (!isBypassMode(s, w) && safe.some(m => m.id === w)) return w;
    const asking = safe.find(m => ASKING_MODE_RE.test(m.id) || ASKING_MODE_RE.test(m.name));
    return asking === undefined ? null : asking.id;
}

// In a bypass-like mode (the mode in either form, or any select option at a bypass-like value, or a boolean option
// named so turned on): blocked, and -> { request } that moves it out (the mode to the start mode, another option to
// a value that asks), { wait: true } while such a request is already out (one per mode change, however many updates
// tell of it), or { stop: true } when there is no safe value or the agent has put it back MODE_FIX_MAX times. Not in
// one: unblocked, null
function guardMode(s) {
    const o = modeOption(s);
    const current = [s.modes.current];
    if (o !== null && typeof o.currentValue === "string") current.push(o.currentValue);
    const modeBad = current.some(id => id !== "" && isBypassMode(s, id));
    const others = s.configOptions.filter(x => x !== o && ((x.type === "select" && bypassChoice(x, x.currentValue))
        || (x.type === "boolean" && x.currentValue === true && bypassLike(x))));
    if (!modeBad && others.length === 0) {
        s.blocked = false;
        s.guardPending = false; // moved out: a later move back in is a new change
        return null;
    }
    s.blocked = true;
    if (s.guardPending) return { wait: true };
    if (s.modeFixes >= MODE_FIX_MAX) return { stop: true };
    let req = null;
    if (modeBad) {
        const target = startModeFor(s, s.startMode);
        req = typeof target === "string" && target !== "" ? modeRequest(s, target) : null;
    } else if (others[0].type === "select") {
        const x = others[0];
        const pick = x.options.find(c => !bypassChoice(x, c.value) && (ASKING_MODE_RE.test(c.value) || ASKING_MODE_RE.test(c.name)));
        if (pick !== undefined) req = { method: "session/set_config_option", params: { sessionId: s.id, configId: x.id, value: pick.value } };
    }
    if (req === null) return { stop: true };
    s.modeFixes += 1;
    s.guardPending = true;
    return { request: req };
}

// The answer to a guard request (or the start mode's) came: the next news of a bypass-like mode is a new change
function guardAnswered(s) {
    s.guardPending = false;
}

// The request's value is what the session now has: configId "" = the mode (session/set_mode), else that option's
function confirmed(s, configId, value) {
    if (typeof value !== "string" || value === "") return false;
    if (typeof configId !== "string" || configId === "") return currentMode(s) === value;
    const o = s.configOptions.find(x => x.id === configId);
    if (o === undefined) return false;
    return o === modeOption(s) ? currentMode(s) === value : o.currentValue === value;
}

// The two forms of the current mode tell the same thing: the newest news sets both, so neither goes stale (Claude
// sends only config_option_update for a mode change)
function setCurrentMode(s, id) {
    s.modes.current = id;
    const o = modeOption(s);
    if (o !== null) o.currentValue = id;
}

// A complete configOptions list (config_option_update, a set_config_option result): replace, then guard the mode
function applyConfigOptions(s, list) {
    if (Array.isArray(list)) {
        s.configOptions = cleanConfigOptions(list);
        const o = modeOption(s);
        if (o !== null && typeof o.currentValue === "string" && o.currentValue !== "") s.modes.current = o.currentValue;
    }
    return guardMode(s);
}

// The choices of the select options in a category (or with that id): [{ configId, value, name, description, current }].
// A bypass-like choice (bypassValue) is never listed
function selectOptions(s, category) {
    const out = [];
    for (const o of s.configOptions) {
        if (o.type !== "select" || (o.category !== category && o.id !== category)) continue;
        for (const c of o.options) {
            if (bypassValue(o, c.value)) continue;
            out.push({ configId: o.id, value: c.value, name: c.name, description: c.description, current: c.value === o.currentValue });
        }
    }
    return out;
}

// The select options other than the mode and the model, for /option: [{ id, name }]. One named bypass-like is left out
function otherOptions(s) {
    const mode = modeOption(s);
    return s.configOptions.filter(o => o.type === "select" && o !== mode && o.category !== "mode" && o.category !== "model"
        && !bypassLike(o)).map(o => ({ id: o.id, name: o.name }));
}

// The request that sets a select option (/model, /option) -> { method, params }, or null when the option or value is
// not offered, or the value is bypass-like (in any option, whatever its category). The mode goes through modeRequest
function optionRequest(s, configId, value) {
    const o = s.configOptions.find(x => x.id === configId);
    if (o === undefined || o.type !== "select" || typeof value !== "string") return null;
    if (bypassValue(o, value)) return null;
    if (o === modeOption(s) || o.category === "mode") return modeRequest(s, value);
    if (!o.options.some(c => c.value === value)) return null;
    return { method: "session/set_config_option", params: { sessionId: s.id, configId: o.id, value: value } };
}

// ---- 6. Taint: the session holds content from outside (it stays in the model's context for the whole session)

function addTaint(s, reason) {
    if (TAINT_REASONS.indexOf(reason) < 0) return false;
    s.tainted = true;
    if (s.taintReasons.indexOf(reason) >= 0) return false;
    s.taintReasons.push(reason);
    return true;
}

// -> the reasons this tool call added: "web" (fetch, WebFetch, WebSearch, or a command that reads from the network:
// curl, wget, a URL, git clone...), "search" (a search with a URL in its input), "mcp" (a tool of an MCP server that
// is not ours)
function taintFromTool(s, entry) {
    const added = [];
    if (!isObject(entry)) return added;
    const name = typeof entry.name === "string" ? entry.name : "";
    if (entry.kind === "fetch" || name === "WebFetch" || name === "WebSearch")
        if (addTaint(s, "web")) added.push("web");
    if (entry.kind === "execute") {
        const input = isObject(entry.rawInput) ? entry.rawInput.command : entry.rawInput;
        const command = typeof input === "string" ? input : (typeof entry.title === "string" ? entry.title : "");
        if (NET_COMMAND_RE.test(command) && addTaint(s, "web")) added.push("web");
    }
    if (entry.kind === "search") {
        let input = "";
        try { input = JSON.stringify(entry.rawInput ?? null) ?? ""; } catch (e) { input = ""; }
        if (/[a-z][a-z0-9+.-]*:\/\//i.test(input) && addTaint(s, "search")) added.push("search");
    }
    const parts = name.startsWith("mcp__") ? name.split("__") : null;
    const server = parts !== null ? parts[1] : entry.mcpServer;
    if (typeof server === "string" && server !== SHELL_SERVER && addTaint(s, "mcp")) added.push("mcp");
    return added;
}

// ---- 7. The session index (our list of sessions, in the state folder; the agent keeps the sessions themselves)

function cleanEntry(e) {
    if (!isObject(e) || typeof e.agent !== "string" || e.agent.length === 0 || e.agent.length > 64) return null;
    if (typeof e.sessionId !== "string" || !SESSION_ID_RE.test(e.sessionId)) return null;
    if (typeof e.cwd !== "string" || !e.cwd.startsWith("/")) return null;
    return {
        agent: e.agent, sessionId: e.sessionId, cwd: cutText(e.cwd, 4096),
        title: str(e.title, TITLE_CAP).replace(/[\u0000-\u001f\u007f]/g, " "),
        updatedAt: typeof e.updatedAt === "string" || typeof e.updatedAt === "number" ? e.updatedAt : ""
    };
}

// The index with entry first (an older entry for the same session dropped), at most max long. A bad entry: unchanged
function indexAdd(index, entry, max) {
    const list = Array.isArray(index) ? index.map(cleanEntry).filter(e => e !== null) : [];
    const e = cleanEntry(entry);
    if (e === null) return list;
    const limit = typeof max === "number" && max > 0 ? Math.floor(max) : INDEX_MAX;
    const rest = list.filter(x => !(x.agent === e.agent && x.sessionId === e.sessionId));
    return [e].concat(rest).slice(0, limit);
}

// The newest entry for this agent and folder, or null
function indexFind(index, agent, cwd) {
    if (!Array.isArray(index)) return null;
    for (const raw of index) {
        const e = cleanEntry(raw);
        if (e !== null && e.agent === agent && e.cwd === cwd) return e;
    }
    return null;
}

function indexForget(index, agent, sessionId) {
    const list = Array.isArray(index) ? index.map(cleanEntry).filter(e => e !== null) : [];
    return list.filter(x => !(x.agent === agent && x.sessionId === sessionId));
}
