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
// Shown in place of what this client leaves out; setWords gives them in the user's language ("%1" is the file)
const HIDDEN_WORDS = { cut: CUT_MARK, image: "[image not shown]", audio: "[audio not shown]", file: "[file: %1]",
    content: "[content not shown]" };

// What one session may make the shell hold: the text of its messages and tool calls, and its number of messages. Past
// either, nothing more is added and the turn is stopped: a looping or hostile agent can't run the shell out of memory
const SESSION_CHAR_CAP = 10000000;
const MESSAGES_MAX = 5000;
// A tool call's input, output or content, as JSON, is kept up to this long (its message shows less)
const TOOL_FIELD_CAP = 100000;

// A command that reads from the network: what it prints enters the model's context as a web page does. The scheme is
// at most 32 characters: an open-ended one made each long command (up to TOOL_FIELD_CAP) take seconds
const NET_COMMAND_RE = /[a-z][a-z0-9+.-]{0,31}:\/\/|\b(curl|wget|xh|https?|aria2c|lynx|w3m|links|elinks|yt-dlp|ftp|sftp|scp|rsync|ssh|nc|ncat|netcat|socat|telnet)\b|\bgit\s+(clone|fetch|pull|ls-remote|submodule)\b|\bgh\s+(api|issue|pr|repo|release|gist|search|run)\b/i;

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
// "hands": a tool of a listed computer-use server ran (it may have read the screen). Unlike the others it does not
// refuse the next hands request, or computer use could never be approved at all. "notification", "crash-log",
// "clipboard" and "selection": the user sent outside text the shell handed to the chat
const TAINT_REASONS = ["web", "search", "mcp", "loaded-chat", "notification", "crash-log", "clipboard", "selection",
    "hands"];

// While computer use is on, a mode (or a plan option) that lets a model classifier approve calls is refused like a
// bypass-like one: whether an ask rule still prompts there is not known
const AUTO_RE = /^auto$|(^|-)auto$/i;

// Ask rules sent with every Claude session: programs that type, click or drive the compositor or the shell. A speed
// bump, not a boundary (a path, env or sh -c spelling gets past a prefix rule); the boundary is the per-call box
const HANDS_BASH_ASK = ["Bash(ydotool *)", "Bash(wtype *)", "Bash(dotool *)", "Bash(dotoolc *)", "Bash(wlrctl *)",
    "Bash(xdotool *)", "Bash(hyprctl dispatch *)", "Bash(hyprctl --batch *)", "Bash(hyprctl eval *)",
    "Bash(hyprctl repl *)", "Bash(hyprctl keyword *)", "Bash(hyprctl plugin *)", "Bash(hyprctl -*)", "Bash(qs *)",
    "Bash(quickshell *)"];
// Ask rules sent with every Claude session as well: programs that run a command as root. The password used to be the
// last stop for these, but while Passwordless sudo is on (Nexus > Updates) sudo asks for none, so an "always" answer or
// an allow rule kept from before must not let one through. The same speed bump, not a boundary
const ROOT_BASH_ASK = ["Bash(sudo *)", "Bash(sudoedit *)", "Bash(pkexec *)", "Bash(run0 *)", "Bash(doas *)", "Bash(su *)"];

// A computer-use server's name as config may list it. Never our own server: a deny on it would end the settings tools
const HANDS_SERVER_RE = /^[A-Za-z0-9_-]{1,64}$/;
const HANDS_SERVERS_MAX = 32;

// Programs that make input on their own: a command running one of them is an "input-command" hands call
const INPUT_PROGRAMS = ["ydotool", "wtype", "dotool", "dotoolc", "wlrctl", "xdotool"];
// hyprctl subcommands that dispatch (eval and repl run Lua, which can dispatch anything)
const HYPRCTL_INPUT = ["dispatch", "--batch", "eval", "repl"];
// Words that run the next word as the program (shell keywords too: then ydotool..., { ydotool...; })
const WRAPPER_PROGRAMS = ["env", "nohup", "setsid", "exec", "command", "builtin", "sudo", "doas", "run0", "time",
    "nice", "stdbuf", "timeout", "ionice", "xargs", "watch", "flock", "chrt", "taskset", "busybox", "unbuffer", "if", "then",
    "elif", "else", "do", "while", "until", "{", "!"];
// A wrapper's options that take the next word as their value (sudo -u me ydotool: "me" is not the program)
const WRAPPER_VALUED = {
    sudo: ["-u", "-g", "-C", "-D", "-h", "-p", "-r", "-t", "-U", "-T", "--user", "--group", "--chdir", "--host",
        "--prompt", "--role", "--type", "--other-user", "--close-from", "--command-timeout"],
    doas: ["-u", "-C"], run0: ["-u", "-g", "-D", "--user", "--group", "--chdir", "--property", "--setenv"],
    env: ["-u", "-C", "--unset", "--chdir"], timeout: ["-s", "-k", "--signal", "--kill-after"],
    nice: ["-n", "--adjustment"], ionice: ["-c", "-n", "-p", "-P", "-u"],
    stdbuf: ["-i", "-o", "-e"], watch: ["-n", "-d", "--interval", "--differences"],
    xargs: ["-a", "-d", "-E", "-I", "-L", "-n", "-P", "-s", "--arg-file", "--delimiter", "--max-args", "--max-procs"],
    flock: ["-w", "-E", "--timeout", "--conflict-exit-code"]
};
// A wrapper's words before the program that are no option (flock <file> cmd, taskset <mask> cmd)
const WRAPPER_POSITIONAL = { flock: 1, taskset: 1 };
const SHELL_PROGRAMS = ["sh", "bash", "zsh", "dash", "ksh", "fish", "ash", "mksh", "yash"];
// An MCP tool whose tool part reads like this may drive the pointer or keyboard: a warning, never a gate (a name is
// untrusted text)
const HANDS_WORD_RE =
    /pointer|click|mouse|keyboard|type_?text|press_?key|key_?press|drag|scroll|sendshortcut|launch|screenshot/i;
const HANDS_RANK = { possible: 1, "input-command": 2, listed: 3 };

// rateLimit windows: a reset time is kept only this near to now (seconds)
const RESET_PAST_S = 86400;
const RESET_FUTURE_S = 40 * 86400;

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

// session/new (no sessionId), session/load and session/resume params. cwd must be absolute. meta (sessionMetaOptions),
// when an object, is sent as _meta; anything else is left out
function sessionParams(cwd, mcpServers, sessionId, meta) {
    if (typeof cwd !== "string" || !cwd.startsWith("/")) return null;
    const p = {};
    if (sessionId !== undefined && sessionId !== null) {
        if (typeof sessionId !== "string" || !SESSION_ID_RE.test(sessionId)) return null;
        p.sessionId = sessionId;
    }
    p.cwd = cwd;
    p.mcpServers = Array.isArray(mcpServers) ? mcpServers.filter(m => m !== null) : [];
    if (isObject(meta)) p._meta = meta;
    return p;
}

// The configured computer-use server names -> { names, skipped }: a name that is not plain (HANDS_SERVER_RE), is our
// own server, is listed twice or is past HANDS_SERVERS_MAX is skipped and counted. A QML list is array-like
function handsServerList(list) {
    const out = { names: [], skipped: 0 };
    const arrayLike = list !== null && typeof list === "object" && typeof list.length === "number";
    const items = Array.isArray(list) ? list : (arrayLike ? Array.prototype.slice.call(list) : []);
    for (const n of items) {
        if (typeof n !== "string" || !HANDS_SERVER_RE.test(n) || n === SHELL_SERVER || out.names.indexOf(n) >= 0
                || out.names.length >= HANDS_SERVERS_MAX) {
            out.skipped += 1;
            continue;
        }
        out.names.push(n);
    }
    return out;
}

// The hands servers denied at session start: all of them while computer use is off or after a panic (handsBlocked)
function deniedHandsServers(cfg) {
    const c = isObject(cfg) ? cfg : {};
    const names = handsServerList(c.handsServers).names;
    return c.computerUse === true && c.handsBlocked !== true ? [] : names;
}

// The _meta of session/new, load and resume for the Claude adapter, which spreads claudeCode.options into its SDK
// options: bypass turned off at the agent, and the ask and deny rules as the programmatic settings tier. Exactly these
// keys: any other would reach the SDK as it is. cfg: { claudeMeta (must be true: other agents get no _meta, null),
// computerUse, handsServers, handsBlocked }
function sessionMetaOptions(cfg) {
    if (!isObject(cfg) || cfg.claudeMeta !== true) return null;
    const names = handsServerList(cfg.handsServers).names;
    const denied = deniedHandsServers(cfg);
    const ask = HANDS_BASH_ASK.concat(ROOT_BASH_ASK);
    if (cfg.computerUse === true && denied.length === 0) for (const n of names) ask.push("mcp__" + n);
    return { claudeCode: { options: {
        allowDangerouslySkipPermissions: false,
        settings: { permissions: { ask: ask, deny: denied.map(n => "mcp__" + n) } }
    } } };
}

// What the session must know of computer use (set at each session start, and when the options change): the listed
// servers, which of them this session start denied (cfg.claudeMeta: only an agent sent the _meta got a deny rule),
// whether computer use is on, and Safety.scanCommand (passed in, so this file keeps no import) to find the programs
// of a command. A session in auto mode when computer use is turned on is blocked by the next guardMode
function setHandsConfig(s, cfg) {
    const c = isObject(cfg) ? cfg : {};
    s.handsServers = handsServerList(c.handsServers).names;
    // Denied only where a deny rule was sent: the Claude _meta (sessionMetaOptions). Another agent got none
    s.handsDenied = c.claudeMeta === true ? deniedHandsServers(c) : [];
    s.computerUse = c.computerUse === true;
    s.scanCommand = typeof c.scanCommand === "function" ? c.scanCommand : null;
}

// The words of HIDDEN_WORDS in the user's language; one left out stays English
function setWords(s, words) {
    s.words = isObject(words) ? words : {};
}

function hiddenWord(s, key) {
    const w = isObject(s) && isObject(s.words) ? s.words[key] : undefined;
    return typeof w === "string" && w !== "" ? w : HIDDEN_WORDS[key];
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
        title: "", usage: { used: 0, size: 0, cost: null, limits: null, lastTurn: null },
        tainted: false, taintReasons: [], ignored: 0,
        // Computer use (setHandsConfig): listed servers, those denied at this start, the switch, the command scanner.
        // hands: whether a listed tool was seen, approved calls running, tool calls a request was made for, calls that
        // ran with none (breached), and whether a hands call has finished (it may have read the screen)
        handsServers: [], handsDenied: [], computerUse: false, scanCommand: null,
        hands: { present: false, active: {}, asked: {}, answers: {}, breached: {}, breaches: 0, done: false },
        freshContext: false, // a plan answer cleared the context: the agent's inner session id is no longer ours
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
function blockText(s, block) {
    if (!isObject(block)) return "";
    if (block.type === "text") return typeof block.text === "string" ? block.text : "";
    if (block.type === "image") return hiddenWord(s, "image");
    if (block.type === "audio") return hiddenWord(s, "audio");
    if (block.type === "resource_link") return hiddenWord(s, "file").replace("%1", () => str(block.uri, URI_CAP));
    if (block.type === "resource")
        return hiddenWord(s, "file").replace("%1", () => str(isObject(block.resource) ? block.resource.uri : "", URI_CAP));
    return hiddenWord(s, "content");
}

// Text added to a message, up to MESSAGE_CHAR_CAP; past it one cut mark and nothing more for that message
function appendText(s, m, add) {
    if (m.cut || add.length === 0) return false;
    if (m.text.length + add.length <= MESSAGE_CHAR_CAP) {
        m.text += add;
        return true;
    }
    m.text = m.text + cutText(add, MESSAGE_CHAR_CAP - m.text.length) + hiddenWord(s, "cut");
    m.cut = true;
    return true;
}

function applyChunk(s, kind, u, effects) {
    const add = blockText(s, u.content);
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
        if (appendText(s, last, add)) effects.push({ op: "change", key: s.lastKey });
        s.held += last.text.length - before;
        return;
    }
    if (!room(s, add.length, true)) return;
    const m = { kind: kind, text: "", messageId: messageId, toolCallId: "", cut: false };
    appendText(s, m, add);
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

function claudeMetaOf(fields) {
    return isObject(fields._meta) && isObject(fields._meta.claudeCode) ? fields._meta.claudeCode : {};
}

function mcpServerOf(fields) {
    const meta = claudeMetaOf(fields);
    const server = isObject(meta.mcpServer) ? meta.mcpServer.name : undefined;
    return typeof server === "string" ? cutText(server, 64) : undefined;
}

// The server's source as the adapter tells it ("user", "project", "sdk"...): shown, never trusted
function mcpSourceOf(fields) {
    const meta = claudeMetaOf(fields);
    const source = isObject(meta.mcpServer) ? meta.mcpServer.source : undefined;
    return typeof source === "string" ? cutText(source, 32) : undefined;
}

// ---- Computer use ("hands")

// The tool's name: name, else the adapter's _meta.claudeCode.toolName
function toolNameOf(fields) {
    if (typeof fields.name === "string" && fields.name.length > 0) return fields.name;
    const t = claudeMetaOf(fields).toolName;
    return typeof t === "string" ? t : "";
}

// The programs a command runs: per part of the command line, its first word past assignments and wrappers (env,
// sudo -u x, nohup, then, {...), and the words after it; sh -c '...' and eval '...' are read too (two levels deep).
// scan is Safety.scanCommand. Without it, or for a line it can't read, the line is split on operators and white
// space: rougher, never fewer hits. Each program: { name, args, wrapped (it came after a wrapper), stdin (a shell
// with no -c and no script: it runs what a pipe or a here-string feeds it) }
function commandPrograms(command, scan, depth) {
    const out = [];
    if (typeof command !== "string" || command.length === 0) return out;
    const d = typeof depth === "number" ? depth : 0;
    let parts = null;
    if (typeof scan === "function") {
        let r = null;
        try { r = scan(command); } catch (e) { r = null; }
        if (isObject(r) && r.ok === true && Array.isArray(r.parts))
            parts = r.parts.map(p => (isObject(p) && Array.isArray(p.words) ? p.words : [])
                .map(w => isObject(w) && typeof w.v === "string" ? w.v : ""));
    }
    if (parts === null)
        parts = command.split(/[;&|\n()`]+|\$\(/).map(p => p.trim().split(/\s+/)
            .map(w => w.replace(/^['"]+|['"]+$/g, "")).filter(w => w.length > 0));
    for (const words of parts) {
        let i = 0, wrapper = "", positional = 0, wrapped = false;
        while (i < words.length) {
            const w = words[i];
            const base = w.slice(w.lastIndexOf("/") + 1);
            // An assignment, a wrapper, and a wrapper's options, their values and numbers (timeout 5, nice -n 5)
            if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(w) || WRAPPER_PROGRAMS.indexOf(base) >= 0) {
                wrapper = WRAPPER_PROGRAMS.indexOf(base) >= 0 ? base : wrapper;
                positional = WRAPPER_POSITIONAL[wrapper] ?? 0;
                i += 1;
                wrapped = true;
                continue;
            }
            if (wrapped && w.startsWith("-")) {
                const valued = WRAPPER_VALUED[wrapper] ?? [];
                i += valued.indexOf(w) >= 0 ? 2 : 1;
                continue;
            }
            if (wrapped && /^[0-9.]+[smhd]?$/.test(w)) { i += 1; continue; }
            if (wrapped && positional > 0) { positional -= 1; i += 1; continue; }
            break;
        }
        if (i >= words.length) continue;
        const name = words[i].slice(words[i].lastIndexOf("/") + 1);
        const args = words.slice(i + 1);
        const p = { name: name, args: args, wrapped: wrapped, stdin: false };
        out.push(p);
        if (name === "eval" && d < 2) {
            for (const q of commandPrograms(args.join(" "), scan, d + 1)) out.push(q);
        } else if (SHELL_PROGRAMS.indexOf(name) >= 0) {
            const c = args.findIndex(a => /^-[A-Za-z]*c[A-Za-z]*$/.test(a));
            if (c >= 0 && c + 1 < args.length) {
                if (d < 2) for (const q of commandPrograms(args[c + 1], scan, d + 1)) out.push(q);
            } else if (c < 0 && !args.some(a => !a.startsWith("-"))) {
                p.stdin = true;
            }
        }
    }
    return out;
}

// One program that makes input by itself: an input tool, or hyprctl dispatching (any of its words: an option's value
// may come first, hyprctl -i 0 dispatch)
function isInputProgram(p) {
    if (INPUT_PROGRAMS.indexOf(p.name) >= 0) return true;
    return p.name === "hyprctl" && p.args.some(a => HYPRCTL_INPUT.indexOf(a) >= 0);
}

// The fail-closed scan of a whole command line (or of a cut input): any word, split on white space, quotes and shell
// operators (also with the quotes taken out, as the shell joins ydo''tool), whose last path part is an input program,
// or hyprctl with a dispatching word anywhere after it
function roughInputHit(text) {
    if (typeof text !== "string" || text.length === 0) return false;
    const plain = text.replace(/\\/g, "");
    const hit = s => {
        const words = s.split(/[\s'"`;&|()<>{}=,$]+/).filter(w => w.length > 0)
            .map(w => w.slice(w.lastIndexOf("/") + 1));
        if (words.some(w => INPUT_PROGRAMS.indexOf(w) >= 0)) return true;
        const h = words.indexOf("hyprctl");
        return h >= 0 && words.slice(h + 1).some(w => HYPRCTL_INPUT.indexOf(w) >= 0);
    };
    return hit(plain) || hit(plain.replace(/['"]/g, ""));
}

// A command -> "sure" (a program of a part makes input, or a shell reads its commands from a pipe or a here-string
// and the line names an input program), "rough" (only the fail-closed word scan hits: a word may be an argument, as
// in git commit -m "drop ydotool") or null
function commandHands(command, scan) {
    if (typeof command !== "string" || command.length === 0) return null;
    const programs = commandPrograms(command, scan, 0);
    const rough = roughInputHit(command);
    if (programs.some(isInputProgram) || (rough && programs.some(p => p.stdin))) return "sure";
    return rough ? "rough" : null;
}

// A tool call -> { kind, sure }. kind: "listed" (a tool of a server in cfg.handsServers), "input-command" (an execute
// call that runs an input program, by commandHands; an input too long to keep, a cut string, by the word scan),
// "possible" (another MCP tool whose name reads like pointer or keyboard work: a warning only) or null. sure: a
// listed call, or an input-command the parse found (a rough hit narrows the box but never counts as a breach). cfg:
// { handsServers, scanCommand }. The server comes from the tool's name (mcp__<server>__<tool>) only
function handsCheck(toolCall, cfg) {
    if (!isObject(toolCall)) return { kind: null, sure: false };
    const c = isObject(cfg) ? cfg : {};
    const servers = Array.isArray(c.handsServers) ? c.handsServers : [];
    const name = toolNameOf(toolCall);
    if (name.startsWith("mcp__")) {
        const parts = name.split("__");
        if (parts.length >= 3 && servers.indexOf(parts[1]) >= 0) return { kind: "listed", sure: true };
    }
    if (toolCall.kind === "execute") {
        const raw = toolCall.rawInput;
        let hit = null;
        if (isObject(raw) && typeof raw.command === "string") hit = commandHands(raw.command, c.scanCommand);
        else if (typeof raw === "string") hit = roughInputHit(raw) ? "rough" : null;
        if (hit !== null) return { kind: "input-command", sure: hit === "sure" };
    }
    if (name.startsWith("mcp__")) {
        const tool = name.split("__").slice(2).join("__");
        if (HANDS_WORD_RE.test(tool)) return { kind: "possible", sure: false };
    }
    return { kind: null, sure: false };
}

function handsKind(toolCall, cfg) {
    return handsCheck(toolCall, cfg).kind;
}

function isHandsGate(kind) {
    return kind === "listed" || kind === "input-command";
}

// The server part of an mcp__ tool name, or ""
function serverOfName(name) {
    if (typeof name !== "string" || !name.startsWith("mcp__")) return "";
    const parts = name.split("__");
    return parts.length >= 3 ? parts[1] : "";
}

// After an update of a tool call: its hands kind (sticky, it only goes up: the command of a Bash call comes in a later
// update), whether a listed tool was seen, the approved calls running, and the breach: a listed or sure input-command
// call that runs or ran with no permission request for it, or against a no (a reject, or a request answered
// "cancelled"). Not on a replay (a load replays old calls with no request); not when it failed with no request because
// this session's start denied its server, or because the user stopped the turn (prevStatus is the status before this
// update: a local "cancelled"). The kind is read from the update's own input when it has one (fields.rawInput, whole:
// the kept copy may be cut or not taken at all near the session's cap). A breach is after the fact: the caller stops
// the agent
function handsAfterUpdate(s, entry, fields, effects, prevStatus) {
    const input = isObject(fields.rawInput) ? fields.rawInput : entry.rawInput;
    const check = handsCheck({ name: entry.name, kind: entry.kind, rawInput: input, _meta: fields._meta },
        { handsServers: s.handsServers, scanCommand: s.scanCommand });
    const kind = check.kind;
    if (kind !== null && (entry.hands === undefined || HANDS_RANK[kind] > HANDS_RANK[entry.hands])) {
        entry.hands = kind;
        effects.push({ op: "state", what: "hands" });
    }
    if (check.sure && kind === entry.hands && entry.handsSure !== true) entry.handsSure = true;
    const h = s.hands;
    if (entry.hands === "listed" && !h.present) {
        h.present = true;
        effects.push({ op: "state", what: "hands" });
    }
    if (!isHandsGate(entry.hands)) return;
    const id = entry.toolCallId;
    const ended = entry.status === "completed" || entry.status === "failed" || entry.status === "cancelled";
    if (entry.status === "completed" && s.phase !== "replaying") h.done = true;
    if (ended && has(h.active, id)) {
        delete h.active[id];
        effects.push({ op: "state", what: "hands" });
    }
    if (s.phase === "replaying" || has(h.breached, id)) return;
    if (entry.hands !== "listed" && entry.handsSure !== true) return;
    const ran = entry.status === "in_progress" || entry.status === "completed";
    let breach = ran;
    if (has(h.asked, id)) {
        breach = ran && h.answers[id] === "no";
    } else if (entry.status === "failed") {
        breach = !(entry.hands === "listed" && s.handsDenied.indexOf(serverOfName(entry.name)) >= 0)
            && prevStatus !== "cancelled" && s.phase !== "cancelling";
    }
    if (!breach) return;
    h.breached[id] = true;
    h.breaches += 1;
    effects.push({ op: "breach", toolCallId: id });
    effects.push({ op: "state", what: "hands" });
}

// A tool call's input, output or content as kept -> { value, size }: whole up to TOOL_FIELD_CAP characters of JSON,
// else that JSON cut, as text (content as one text block, so the message still shows it)
function keptField(s, v, asContent) {
    let t;
    try { t = JSON.stringify(v); } catch (e) { t = undefined; }
    if (typeof t !== "string") return { value: asContent ? [] : null, size: 0 };
    if (t.length <= TOOL_FIELD_CAP) return { value: v, size: t.length };
    const cut = cutText(t, TOOL_FIELD_CAP) + hiddenWord(s, "cut");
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
    else if (entry.name === "" && typeof claudeMetaOf(fields).toolName === "string")
        entry.name = cutText(claudeMetaOf(fields).toolName, 200);
    const take = (name, value, asContent) => {
        const k = keptField(s, value, asContent);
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
    const source = mcpSourceOf(fields);
    if (source !== undefined) entry.mcpSource = source;
    return { entry: entry, created: created };
}

function applyTool(s, fields, effects) {
    if (!isObject(fields) || typeof fields.toolCallId !== "string" || fields.toolCallId.length === 0
            || fields.toolCallId.length > 200) {
        s.ignored += 1;
        return null;
    }
    const prev = s.toolCalls[fields.toolCallId];
    const prevStatus = prev === undefined ? "" : prev.status;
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
    handsAfterUpdate(s, r.entry, fields, effects, prevStatus);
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
// that was running (send the lines: session/cancel and a "cancelled" for each held request). A tool call of a hands
// kind that ran with no request adds { op: "breach", toolCallId } (stop the agent). nowMs (the clock, passed in)
// checks the reset times of a usage_update
function applyUpdate(s, params, nowMs) {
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
        applyUsage(s, u, nowMs);
        effects.push({ op: "state", what: "usage" });
    }
    if (s.full && !wasFull) {
        effects.push({ op: "full" });
        cancelEffect(s, effects);
    }
    return effects;
}

function isCount(v) {
    return typeof v === "number" && Number.isFinite(v) && v >= 0;
}

// One rate-limit window -> { utilization, resetsAt, status } or null (no utilization we can read). resetsAt (epoch
// seconds) is null unless it is within a day before and 40 days after now
function cleanWindow(w, nowMs) {
    if (!isObject(w) || !isCount(w.utilization)) return null;
    let resetsAt = null;
    if (isCount(w.resetsAt) && typeof nowMs === "number" && Number.isFinite(nowMs)) {
        const now = nowMs / 1000;
        if (w.resetsAt >= now - RESET_PAST_S && w.resetsAt <= now + RESET_FUTURE_S) resetsAt = w.resetsAt;
    }
    return { utilization: w.utilization, resetsAt: resetsAt, status: str(w.status, 40) };
}

// usage_update: the context (used, size), the cost so far (cumulative; null clears it; a currency that is not three
// capital letters drops it), and the Claude adapter's rate-limit windows, read at that one _meta key only. A field
// left out keeps its value: the adapter's last update of a turn has the cost but no rate limits
function applyUsage(s, u, nowMs) {
    const usage = s.usage;
    if (isCount(u.used)) usage.used = u.used;
    if (isCount(u.size)) usage.size = u.size;
    if (u.cost === null) usage.cost = null;
    else if (u.cost !== undefined) {
        const c = u.cost;
        usage.cost = isObject(c) && isCount(c.amount) && typeof c.currency === "string" && /^[A-Z]{3}$/.test(c.currency)
            ? { amount: c.amount, currency: c.currency } : null;
    }
    const meta = isObject(u._meta) ? u._meta["_claude/rateLimit"] : undefined;
    if (isObject(meta) && isObject(meta.unifiedWindows)) {
        const fiveHour = cleanWindow(meta.unifiedWindows.five_hour, nowMs);
        const sevenDay = cleanWindow(meta.unifiedWindows.seven_day, nowMs);
        usage.limits = fiveHour === null && sevenDay === null ? null : { fiveHour: fiveHour, sevenDay: sevenDay };
    }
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
function onNotification(s, msg, nowMs) {
    if (isObject(msg) && msg.method === "session/update")
        return { effects: applyUpdate(s, msg.params, nowMs), line: "" };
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
    s.hands.active = {};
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
        // The turn's tokens, kept only for a turn that used some (a cancel reports zeros)
        const t = isObject(res.result) && isObject(res.result.usage) ? res.result.usage : null;
        if (t !== null && isCount(t.totalTokens) && t.totalTokens > 0) {
            const n = v => isCount(v) ? v : 0;
            s.usage.lastTurn = { input: n(t.inputTokens), output: n(t.outputTokens), cachedRead: n(t.cachedReadTokens),
                cachedWrite: n(t.cachedWriteTokens), total: t.totalTokens };
            out.effects.push({ op: "state", what: "usage" });
        }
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
        s.hands.answers[p.toolCallId] = "no";
        // Its tool call will not run: a local status, so its message does not stay "waiting" after the turn
        const t = s.toolCalls[p.toolCallId];
        if (t !== undefined && (t.status === "pending" || t.status === "in_progress")) t.status = "cancelled";
        if (has(s.hands.active, p.toolCallId)) {
            delete s.hands.active[p.toolCallId];
            effects.push({ op: "state", what: "hands" });
        }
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
        if (has(s.hands.active, id)) {
            delete s.hands.active[id];
            out.effects.push({ op: "state", what: "hands" });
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
    // A request we answer "cancelled" ourselves: its tool call failing next is the agent taking that no, not a breach
    // (running anyway is one). Never over a request already held for it
    const tcId = isObject(p.toolCall) && typeof p.toolCall.toolCallId === "string" && p.toolCall.toolCallId.length > 0
        && p.toolCall.toolCallId.length <= 200 ? p.toolCall.toolCallId : "";
    const refuseNo = note => {
        if (tcId !== "" && !has(s.hands.asked, tcId)) {
            s.hands.asked[tcId] = true;
            s.hands.answers[tcId] = "no";
        }
        return refuse(note);
    };
    if (s.phase !== "running" && s.phase !== "awaitingPermission") return refuseNo("no-turn");
    if (s.full) return refuseNo("full");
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
        s.hands.answers[old.toolCallId] = "no";
        out.effects.push({ op: "change", key: "tool:" + old.toolCallId });
        phaseOnPermission(s);
        return refuse("duplicate");
    }
    if (Object.keys(s.permissions).some(k => s.permissions[k].toolCallId === tc.toolCallId)) return refuse("same-tool");
    // Asked: this tool call running later is no breach (whatever the answer, the user saw it)
    const askedBefore = has(s.hands.asked, tc.toolCallId);
    s.hands.asked[tc.toolCallId] = true;
    if (applyTool(s, tc, out.effects) === null) {
        if (!askedBefore) delete s.hands.asked[tc.toolCallId];
        return refuseNo("full");
    }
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
// or that option is not allowed (optionAllowed; locked: the screen is locked, see boxContext). hold: the line is not
// sent yet (AcpClient first writes the approval file): the request stays held, being answered, until releaseAnswer; a
// Stop or the turn's end before that answers it "cancelled" instead
function answerPermission(s, key, optionId, at, hold, locked) {
    if (typeof key !== "string" || !has(s.permissions, key) || typeof optionId !== "string") return null;
    const p = s.permissions[key];
    if (p.answering !== undefined || (at !== undefined && at !== p.at)) return null;
    const option = p.options.find(o => o.optionId === optionId);
    if (option === undefined || !optionAllowed(s, option, boxContext(s, p, locked))) return null;
    const l = respond(p.id, { outcome: { outcome: "selected", optionId: option.optionId } });
    // A plan answer that clears the context restarts the agent's inner session under another id
    if (option.optionId.startsWith("exit-plan-clear")) s.freshContext = true;
    const entry = s.toolCalls[p.toolCallId];
    if (option.kind === "allow_once" && entry !== undefined && isHandsGate(entry.hands))
        s.hands.active[p.toolCallId] = true;
    if (hold === true) {
        p.answering = l;
        return l;
    }
    s.hands.answers[p.toolCallId] = answerWord(option.kind);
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

// The answer sent for a tool call, as the breach rule reads it: "no" for a reject, else "allow" (a kind we don't know
// may mean either: not counted against the agent)
function answerWord(kind) {
    return typeof kind === "string" && kind.startsWith("reject") ? "no" : "allow";
}

// $/cancel_request from the agent -> { key, toolCallId, line } with the "cancelled" answer, or null
function withdrawPermission(s, requestId) {
    if (!isId(requestId)) return null;
    const key = "a:" + String(requestId);
    if (!has(s.permissions, key)) return null;
    const p = s.permissions[key];
    delete s.permissions[key];
    s.hands.answers[p.toolCallId] = "no";
    phaseOnPermission(s);
    return { key: key, toolCallId: p.toolCallId, line: cancelledAnswer(p.id) };
}

// What decides a request's box beyond its options: its hands kind, and why its allow options are refused ("locked":
// the screen is locked; "tainted": the session holds outside content other than a hands tool's own output). Only a
// listed or input-command request is ever refused so
function boxContext(s, p, locked) {
    const entry = s.toolCalls[p.toolCallId];
    const hands = entry !== undefined && entry.hands !== undefined ? entry.hands : null;
    let refusedWhy = "";
    if (isHandsGate(hands)) {
        if (locked === true) refusedWhy = "locked";
        else if (s.taintReasons.some(r => r !== "hands")) refusedWhy = "tainted";
    }
    return { hands: hands, refusedWhy: refusedWhy, computerUse: s.computerUse === true };
}

// An option the user may click: never one whose id or name is bypass-like (it would switch the running session to a
// mode that does not ask), nor, while computer use is on, one that moves to auto mode; "always" (and a kind we don't
// know, which might mean the same) not while tainted. ctx (boxContext): a listed or input-command request offers
// "once" and "reject once" only, and no allow at all while refused
function optionAllowed(s, option, ctx) {
    if (BYPASS_RE.test(option.optionId) || BYPASS_RE.test(option.name)) return false;
    const c = isObject(ctx) ? ctx : {};
    if (c.computerUse === true && AUTO_RE.test(option.optionId)) return false;
    if (isHandsGate(c.hands)) {
        if (option.kind === "reject_once") return true;
        return option.kind === "allow_once" && c.refusedWhy === "";
    }
    if (!s.tainted) return true;
    return option.kind === "allow_once" || option.kind === "reject_once" || option.kind === "reject_always";
}

// Whether a listed or input-command request is held (the client watches for a lock screen while one is)
function handsHeld(s) {
    return Object.keys(s.permissions).some(k => {
        const entry = s.toolCalls[s.permissions[k].toolCallId];
        return entry !== undefined && isHandsGate(entry.hands);
    });
}

// A listed or input-command request that may not be allowed now (tainted, or the screen locked) -> { optionId, why }:
// its reject_once option, which the client answers at once, and why for the chat line. null when it may be asked
function handsRefusal(s, key, locked) {
    if (typeof key !== "string" || !has(s.permissions, key)) return null;
    const p = s.permissions[key];
    if (p.answering !== undefined) return null;
    const ctx = boxContext(s, p, locked);
    if (ctx.refusedWhy === "") return null;
    const reject = p.options.find(o => o.kind === "reject_once");
    return reject === undefined ? null : { optionId: reject.optionId, why: ctx.refusedWhy };
}

// What the box shows, from the request only (never from replies or earlier updates), and its hands kind (from the tool
// call's updates: a Bash command may come only in a later one). taint overrides s.tainted; locked: the screen is
// locked. view.hands: the kind or null; view.server: { name, source } of a hands tool's server, to show (escaped);
// view.refusedWhy: "" or why its allow options are refused; view.screenRead: a hands call has finished in this session
function permissionView(s, key, taint, locked) {
    if (typeof key !== "string" || !has(s.permissions, key)) return null;
    const p = s.permissions[key];
    if (p.answering !== undefined) return null;
    const tc = p.toolCall;
    const tainted = typeof taint === "boolean" ? taint : s.tainted;
    const ctx = boxContext(s, p, locked);
    let inputText = "";
    if (tc.rawInput !== undefined && tc.rawInput !== null) {
        let t;
        try { t = JSON.stringify(tc.rawInput, null, 2); } catch (e) { t = ""; }
        t = typeof t === "string" ? t : "";
        const mark = hiddenWord(s, "cut");
        inputText = t.length <= INPUT_TEXT_CAP ? t : cutText(t, INPUT_TEXT_CAP - mark.length - 1) + "\n" + mark;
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
        hands: ctx.hands,
        server: null,
        refusedWhy: ctx.refusedWhy,
        screenRead: ctx.hands !== null && s.hands.done === true,
        options: p.options.map(o => ({
            optionId: o.optionId,
            name: o.name,
            kind: OPTION_KINDS.indexOf(o.kind) >= 0 ? o.kind : "",
            allowed: optionAllowed({ tainted: tainted }, o, ctx)
        }))
    };
    if (ctx.hands !== null) {
        const entry = s.toolCalls[p.toolCallId];
        const name = serverOfName(entry.name) || (typeof entry.mcpServer === "string" ? entry.mcpServer : "");
        const source = typeof entry.mcpSource === "string" ? entry.mcpSource : "";
        if (name !== "") view.server = { name: name, source: source };
    }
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

// Bypass-like by its id, or by the name or description either list gives it. While computer use is on, auto mode
// (a classifier approves calls) is refused the same way
function isBypassMode(s, id) {
    if (typeof id !== "string") return false;
    if (BYPASS_RE.test(id)) return true;
    if (s.computerUse === true && AUTO_RE.test(id)) return true;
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
    const mode = modeOption(s);
    for (const o of s.configOptions) {
        if (o.type !== "select" || (o.category !== category && o.id !== category)) continue;
        for (const c of o.options) {
            if (bypassValue(o, c.value) || (o === mode && isBypassMode(s, c.value))) continue;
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
// is not ours), "hands" in its place for a server listed for computer use (s.handsServers). "hands" only once the
// call ran: completed, or running with its result in; announced, held, refused or failed, it has read nothing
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
    if (typeof server === "string" && server !== SHELL_SERVER) {
        const listed = Array.isArray(s.handsServers) && s.handsServers.indexOf(server) >= 0;
        const ran = entry.status === "completed" || (entry.status === "in_progress" && entry.rawOutput !== null
            && entry.rawOutput !== undefined);
        const reason = listed ? (ran ? "hands" : "") : "mcp";
        if (reason !== "" && addTaint(s, reason)) added.push(reason);
    }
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
