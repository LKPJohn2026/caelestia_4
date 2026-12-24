.pragma library
// caelestia4: what AcpClient.qml runs and shows, as pure functions: the agent's argv from its configured command, the
// relay's argv around it, which configured agent is used (and whether the AI policy allows it), and the text of each
// message in the sidebar. No QML, no imports and no I/O, so tools/tests/acp-client/test.js loads this file in node.
// The words come from QML (Translation.tr there, so tools/i18n-missing.py finds them) and the text functions of
// services/ai/safety.js are passed in, so this file keeps no import.
// Everything the agent sends is untrusted. It reaches the sidebar only as Markdown text that MessageTextBlock shows
// through Untrusted.markdownSafe, and text of the agent's that is put in a fence or a <think> block goes through
// breakFences first, so it can't close either early.

const RELAY_KIB_MIN = 256;
const RELAY_KIB_MAX = 65536;
const RELAY_KIB_DEFAULT = 4096;
const OUTPUT_CAP = 200000;        // a tool's output kept for its message when ai.toolOutputLimit is 0 (all)
const ARG_MAX = 64;               // words in an agent's command
const LABEL_CAP = 60;
const APPROVAL_SECONDS = 120;     // shell-mcp.py takes a token at most 300 s ahead
const SESSIONS_VERSION = 1;

function isObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
}

function cut(text, max) {
    const s = String(text ?? "");
    if (s.length <= max) return s;
    let end = max;
    const c = s.charCodeAt(end - 1);
    if (c >= 0xD800 && c <= 0xDBFF) end -= 1;
    return s.slice(0, end);
}

// A list as QML hands it over (a list<var> property is array-like, not an Array)
function asArray(list) {
    if (Array.isArray(list)) return list;
    if (list && typeof list === "object" && typeof list.length === "number") return Array.prototype.slice.call(list);
    return [];
}

// ~ and ~/x -> under home. Nothing else is expanded: no variables, no globs, no quotes
function expandHome(word, home) {
    if (typeof word !== "string") return "";
    if (typeof home !== "string" || !home.startsWith("/")) return word;
    const h = home.endsWith("/") && home.length > 1 ? home.slice(0, -1) : home;
    if (word === "~") return h;
    if (word.startsWith("~/")) return h + word.slice(1);
    return word;
}

// The configured command -> argv, split on white space (no quoting and no shell: the words are passed as they are), or
// null when it is empty, too long, or holds a NUL
function agentArgv(command, home) {
    if (typeof command !== "string" || command.indexOf("\0") >= 0) return null;
    const words = command.trim().split(/\s+/).filter(w => w.length > 0);
    if (words.length === 0 || words.length > ARG_MAX) return null;
    return words.map(w => expandHome(w, home));
}

function lineCapKiB(kib) {
    const n = Math.floor(Number(kib));
    if (!Number.isFinite(n) || n <= 0) return RELAY_KIB_DEFAULT;
    return Math.min(RELAY_KIB_MAX, Math.max(RELAY_KIB_MIN, n));
}

// The agent runs under the relay (scripts/caelestia4/acp-relay.py: the line cap, its own process group, ended on our
// stdin's EOF), and the relay under timeout with a limit never reached (365d; not 0, which uutils' timeout before 0.13
// takes as "hold back every signal"): timeout leads a process group, so one kill of that group from
// Component.onDestruction ends the relay too. timeout's own KILL comes after 6 s: well after the relay's KILL to the
// agent's group (1.5 s) and the client's KILL to timeout's group (4 s), so the relay is never killed before it has
// ended what the agent started. Not Safety.cappedArgv: its byte cap would end the session
function relayArgv(relayPath, maxLineKiB, argv) {
    if (typeof relayPath !== "string" || !relayPath.startsWith("/") || !Array.isArray(argv) || argv.length === 0) return null;
    return ["timeout", "--kill-after=6", "365d", "/usr/bin/env", "python3", "-I", relayPath,
        "--max-line", String(lineCapKiB(maxLineKiB) * 1024), "--"].concat(argv);
}

// Room kept under the line cap for a prompt: a load replays it as a user_message_chunk line, a few fields longer
const PROMPT_ROOM = 1024;

// A prompt's line (acp.js promptLineBytes) -> { ok, bytes, cap }: ok when the relay's cap (cap, in bytes) can still
// carry it back once the session is loaded again, with PROMPT_ROOM to spare. A longer one is refused before it is sent
function promptFits(bytes, maxLineKiB) {
    const cap = lineCapKiB(maxLineKiB) * 1024;
    const n = typeof bytes === "number" && Number.isFinite(bytes) && bytes >= 0 ? bytes : Infinity;
    return { ok: n + PROMPT_ROOM <= cap, bytes: n, cap: cap };
}

// KiB for the chat's lines, rounded up (a byte over the cap never reads as the cap itself)
function kibOf(bytes) {
    return Math.ceil(bytes / 1024);
}

// The session's taint reasons not yet named in this chat (shown: the ones named so far), in their order
function newTaints(shown, reasons) {
    const seen = asArray(shown);
    const out = [];
    for (const r of asArray(reasons))
        if (typeof r === "string" && seen.indexOf(r) < 0 && out.indexOf(r) < 0) out.push(r);
    return out;
}

// The agent to use -> { ok, why, agent }. why: "policy-off" (AI is off), "missing" (no agent of that name),
// "no-command", "local-only" (policies.ai is 2 and the agent is not marked local). agent: { name, argv, cwd,
// startMode, login, install, local }, cwd "" when none (or not absolute) is set
function agentConfig(agents, name, policy, home) {
    const out = { ok: false, why: "", agent: null };
    if (policy === 0) { out.why = "policy-off"; return out; }
    const found = asArray(agents).find(a => isObject(a) && typeof a.name === "string" && a.name === name);
    if (found === undefined) { out.why = "missing"; return out; }
    const argv = agentArgv(found.command, home);
    if (argv === null) { out.why = "no-command"; return out; }
    if (policy === 2 && found.local !== true) { out.why = "local-only"; return out; }
    const cwd = expandHome(typeof found.cwd === "string" ? found.cwd.trim() : "", home);
    out.ok = true;
    out.agent = {
        name: cut(found.name, 64),
        argv: argv,
        cwd: cwd.startsWith("/") ? cwd : "",
        startMode: typeof found.startMode === "string" && found.startMode.length > 0 ? cut(found.startMode, 128) : "default",
        login: typeof found.login === "string" ? cut(found.login, 500) : "",
        install: typeof found.install === "string" ? cut(found.install, 500) : "",
        local: found.local === true
    };
    return out;
}

// The command, working directory and locality belong to the process that
// was launched. Cosmetic edits and changes to other entries do not revoke it.
function sameRecipient(bound, current) {
    return !!bound && !!current && bound.name === current.name && bound.local === current.local
        && bound.cwd === current.cwd && JSON.stringify(bound.argv) === JSON.stringify(current.argv);
}

function agentNames(agents) {
    return asArray(agents).filter(a => isObject(a) && typeof a.name === "string" && a.name.length > 0).map(a => a.name);
}

// A name the agent gave (a mode, a model, a session title) for a chip or a suggestion: one line, no control
// characters, short. Those widgets show plain text; this only keeps them tidy
function label(text, max) {
    const s = String(text ?? "").replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u2064\ufeff]/g, " ")
        .replace(/\s+/g, " ").trim();
    return cut(s, typeof max === "number" && max > 0 ? max : LABEL_CAP);
}

// usage_update -> "12%" of the context, or "" before the first one
function usageText(usage) {
    if (!isObject(usage) || !(usage.size > 0) || !(usage.used >= 0)) return "";
    return String(Math.min(100, Math.round(usage.used * 100 / usage.size))) + "%";
}

// A number with a group mark every three digits ("38,249"); the mark comes from the caller's words
function grouped(n, mark) {
    const s = String(Math.round(Math.max(0, Number(n) || 0)));
    const m = typeof mark === "string" ? mark : ",";
    return s.replace(/\B(?=(\d{3})+$)/g, m);
}

function percentOf(utilization) {
    return Math.round(utilization * 100);
}

// A cost as the pill and tooltip show it: two decimals, "<0.01" for less, then the currency
function costText(cost) {
    if (!isObject(cost) || typeof cost.amount !== "number" || !(cost.amount >= 0)) return "";
    const a = cost.amount > 0 && cost.amount < 0.005 ? "<0.01" : cost.amount.toFixed(2);
    return a + " " + String(cost.currency ?? "");
}

function fill(template, args) {
    let s = typeof template === "string" ? template : "";
    args.forEach((a, i) => { s = s.split("%" + String(i + 1)).join(String(a)); });
    return s;
}

// The usage meter -> { pillText, level, tooltipLines }. usage: acp.js s.usage. words (Translation.tr in QML): context
// "Context: %1 of %2 tokens", fiveHour "5-hour limit: %1%", sevenDay "7-day limit: %1%", resets ", resets %1",
// fiveHourShort "5h %1%", cost "Cost so far: %1 (equivalent; since the agent started)", lastTurn "Last turn: %1 in,
// %2 out, %3 cached", group (the digit group mark). opts: { showCost, showLimits } (both true when left out).
// pillText: the context percent, then " · 5h 29%" and " · 0.03 USD" when shown. level: "high" when a limit's use or
// the context is at 90% or more, "warn" at 75%, else "ok". tooltipLines: [{ key, text, resetsAt }]: a line with a
// reset time has resetsAt (epoch seconds) and "%1" left in its text for the time, which QML formats with
// Translation.formatTime; this file formats no date. nowMs is the clock (passed in): a reset already past is not shown
function usageView(usage, nowMs, words, opts) {
    const out = { pillText: "", level: "ok", tooltipLines: [] };
    if (!isObject(usage)) return out;
    const w = isObject(words) ? words : {};
    const o = isObject(opts) ? opts : {};
    const showCost = o.showCost !== false, showLimits = o.showLimits !== false;
    const nowS = typeof nowMs === "number" && Number.isFinite(nowMs) ? nowMs / 1000 : null;
    const pill = [];
    const context = usageText(usage);
    let worst = 0;
    if (context !== "") {
        pill.push(context);
        worst = usage.used / usage.size;
        out.tooltipLines.push({ key: "context", text: fill(w.context, [grouped(usage.used, w.group),
            grouped(usage.size, w.group)]), resetsAt: null });
    }
    const limits = isObject(usage.limits) ? usage.limits : {};
    for (const key of ["fiveHour", "sevenDay"]) {
        const win = limits[key];
        if (!isObject(win) || typeof win.utilization !== "number") continue;
        worst = Math.max(worst, win.utilization);
        if (!showLimits) continue;
        const pct = percentOf(win.utilization);
        if (key === "fiveHour") pill.push(fill(w.fiveHourShort, [pct]));
        const reset = typeof win.resetsAt === "number" && (nowS === null || win.resetsAt > nowS) ? win.resetsAt : null;
        const text = fill(w[key], [pct]) + (reset !== null && typeof w.resets === "string" ? w.resets : "");
        out.tooltipLines.push({ key: key, text: text, resetsAt: reset });
    }
    if (showCost && isObject(usage.cost)) {
        const c = costText(usage.cost);
        if (c !== "") {
            pill.push(c);
            out.tooltipLines.push({ key: "cost", text: fill(w.cost, [c]), resetsAt: null });
        }
    }
    const t = usage.lastTurn;
    if (isObject(t)) {
        const cached = (t.cachedRead || 0) + (t.cachedWrite || 0);
        out.tooltipLines.push({ key: "lastTurn", text: fill(w.lastTurn, [grouped(t.input, w.group),
            grouped(t.output, w.group), grouped(cached, w.group)]), resetsAt: null });
    }
    out.pillText = pill.join(" · ");
    out.level = worst >= 0.9 ? "high" : (worst >= 0.75 ? "warn" : "ok");
    return out;
}

// The computer-use state for the chip and the bar -> { present, active, kind, server, breaches }: present once a
// listed tool was seen, active while an approved hands call runs; kind and server of the newest such call running,
// else of the newest one seen ("" when none). s: acp.js's session
function handsView(s) {
    const out = { present: false, active: false, kind: "", server: "", breaches: 0 };
    if (!isObject(s) || !isObject(s.hands)) return out;
    const h = s.hands;
    out.present = h.present === true;
    out.breaches = typeof h.breaches === "number" ? h.breaches : 0;
    const active = isObject(h.active) ? h.active : {};
    out.active = Object.keys(active).length > 0;
    let pick = null;
    for (const id of Object.keys(isObject(s.toolCalls) ? s.toolCalls : {})) {
        const e = s.toolCalls[id];
        if (!isObject(e) || (e.hands !== "listed" && e.hands !== "input-command")) continue;
        if (out.active && active[id] !== true) continue;
        pick = e;
    }
    if (pick !== null) {
        out.kind = pick.hands;
        const name = typeof pick.name === "string" && pick.name.startsWith("mcp__") ? pick.name.split("__")[1] : "";
        out.server = label(name || (typeof pick.mcpServer === "string" ? pick.mcpServer : ""), 64);
    }
    return out;
}

// Whether an agent entry gets the Claude session _meta (acp.js sessionMetaOptions): its claudeMeta when set, else only
// an entry named "Claude" whose command runs the Claude adapter (configs written before the field existed)
function claudeMetaFor(entry) {
    if (!isObject(entry)) return false;
    if (typeof entry.claudeMeta === "boolean") return entry.claudeMeta;
    if (entry.name !== "Claude" || typeof entry.command !== "string") return false;
    const words = entry.command.trim().split(/\s+/);
    return /(^|\/)claude-agent-acp(@[A-Za-z0-9._-]+)?$/.test(words[words.length - 1]);
}

// The adapter's session ids are random UUIDs; the terminal gets nothing else
const SESSION_UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

// The terminal hand-off's argv -> ["/bin/sh", "-c", script, "sh", cwd, ...words] or null. template: the agent entry's
// terminal string, split on white space like its command (no quoting, no ~, no variables); a word that is exactly
// {session} becomes the session id (a UUID), nothing else is replaced, and it must be there. cwd: absolute. The one
// shell takes cwd and the words as positional parameters: no value is ever part of its script
function terminalArgv(template, sessionId, cwd) {
    if (typeof template !== "string" || template.indexOf("\0") >= 0) return null;
    if (typeof sessionId !== "string" || !SESSION_UUID_RE.test(sessionId)) return null;
    if (typeof cwd !== "string" || !cwd.startsWith("/") || cwd.indexOf("\0") >= 0) return null;
    const words = template.trim().split(/\s+/).filter(x => x.length > 0);
    if (words.length === 0 || words.length > ARG_MAX || words.indexOf("{session}") < 0) return null;
    return ["/bin/sh", "-c", 'cd -- "$1" && shift && exec "$@"', "sh", cwd]
        .concat(words.map(x => x === "{session}" ? sessionId : x));
}

// ---- messages

function roleFor(kind) {
    if (kind === "user") return "user";
    if (kind === "note") return "interface";
    return "assistant";
}

// What a session message is, for services/ai/link.js: the agent's text is an answer, the rest keeps its own name.
// A kind this client does not know is nothing ("")
function partFor(kind) {
    if (kind === "user") return "question";
    if (kind === "agent") return "answer";
    return ["thought", "plan", "tool", "note"].indexOf(kind) >= 0 ? kind : "";
}

function fence(text, lang, breakFences) {
    return "```" + (lang ?? "") + "\n" + breakFences(String(text ?? "")) + "\n```";
}

function jsonText(value) {
    let t;
    try { t = JSON.stringify(value, null, 2); } catch (e) { t = ""; }
    return typeof t === "string" ? t : "";
}

// What a tool printed: rawOutput (a string as it is, anything else as JSON), else its content: text blocks, diffs as
// a "diff" fence with the path. words.hidden: { content, terminal }, said in place of what is not shown.
// -> [{ text, lang }]
function toolOutput(entry, words) {
    const raw = entry.rawOutput;
    if (typeof raw === "string" && raw.length > 0) return [{ text: raw, lang: "" }];
    if (raw !== null && raw !== undefined && typeof raw !== "string") {
        const t = jsonText(raw);
        if (t !== "" && t !== "{}" && t !== "[]") return [{ text: t, lang: "" }];
    }
    const hidden = isObject(words) && isObject(words.hidden) ? words.hidden : {};
    const parts = [];
    for (const c of asArray(entry.content)) {
        if (!isObject(c)) continue;
        if (c.type === "content" && isObject(c.content)) {
            if (c.content.type === "text" && typeof c.content.text === "string") parts.push({ text: c.content.text, lang: "" });
            else parts.push({ text: hidden.content ?? "[content not shown]", lang: "" });
        } else if (c.type === "diff") {
            const p = typeof c.path === "string" ? cut(c.path, 500) : "";
            const lines = ["--- " + p, "+++ " + p];
            if (typeof c.oldText === "string" && c.oldText.length > 0) for (const l of c.oldText.split("\n")) lines.push("-" + l);
            if (typeof c.newText === "string") for (const l of c.newText.split("\n")) lines.push("+" + l);
            parts.push({ text: lines.join("\n"), lang: "diff" });
        } else if (c.type === "terminal") {
            parts.push({ text: hidden.terminal ?? "[terminal output not shown]", lang: "" });
        }
    }
    return parts;
}

// A tool call's message: a status line of our own words (its kind and status), then its title, its input and its
// output, each in a fence. words: { kinds: {kind: text}, statuses: {status: text}, hidden }; deps: { breakFences, capOutput,
// limit (ai.toolOutputLimit, 0 = all) }
function toolText(entry, words, deps) {
    if (!isObject(entry)) return "";
    const kinds = isObject(words) && isObject(words.kinds) ? words.kinds : {};
    const statuses = isObject(words) && isObject(words.statuses) ? words.statuses : {};
    const kind = kinds[entry.kind] ?? kinds.other ?? "";
    const status = statuses[entry.status] ?? "";
    const limit = Number(deps.limit) > 0 ? Math.min(Number(deps.limit), OUTPUT_CAP) : OUTPUT_CAP;
    const out = ["**" + kind + "**" + (status !== "" ? " · " + status : "")];
    const title = cut(entry.title ?? "", 1000);
    if (title.trim().length > 0) out.push(fence(title, "", deps.breakFences));
    if (entry.rawInput !== null && entry.rawInput !== undefined) {
        const input = jsonText(entry.rawInput);
        if (input !== "" && input !== "{}") out.push(fence(deps.capOutput(input, 4000), "json", deps.breakFences));
    }
    for (const part of toolOutput(entry, words))
        out.push(fence(deps.capOutput(part.text, limit), part.lang, deps.breakFences));
    return out.join("\n\n");
}

// The plan as a checklist, in a fence: the entries are the agent's words
function planText(message, words, breakFences) {
    const title = isObject(words) && typeof words.plan === "string" ? words.plan : "";
    return "**" + title + "**\n\n" + fence(message.text, "", breakFences);
}

// The content of one acp.js message for its AiMessageData. entry is its tool call (kind "tool")
function messageContent(message, entry, words, deps) {
    if (!isObject(message)) return "";
    if (message.kind === "user" || message.kind === "agent") return String(message.text ?? "");
    if (message.kind === "thought") return "<think>\n" + deps.breakFences(String(message.text ?? "")) + "\n</think>";
    if (message.kind === "tool") return toolText(entry, words, deps);
    if (message.kind === "plan") return planText(message, words, deps.breakFences);
    if (message.kind === "note") {
        const notes = isObject(words) && isObject(words.notes) ? words.notes : {};
        return notes[message.note] ?? "";
    }
    return "";
}

// A tool message is finished when its call is; the others when the turn is
function toolDone(entry) {
    return isObject(entry) && (entry.status === "completed" || entry.status === "failed" || entry.status === "cancelled");
}

// ---- files

// The approval token for shell-mcp.py: expires in seconds since the epoch
function approvalText(approval, nowMs) {
    if (!isObject(approval)) return "";
    return JSON.stringify({ id: approval.id, value: approval.value, expires: Math.floor(nowMs / 1000) + APPROVAL_SECONDS });
}

// sessions.json -> { version, current: { agent, sessionId, cwd } | null, sessions: [...] }. The caller cleans the
// list with acp.js (indexAdd / indexFind check every entry); a file that can't be read is an empty one
function readSessions(text) {
    const empty = { version: SESSIONS_VERSION, current: null, sessions: [] };
    if (typeof text !== "string" || text.trim().length === 0) return empty;
    let data;
    try { data = JSON.parse(text); } catch (e) { return empty; }
    if (!isObject(data) || data.version !== SESSIONS_VERSION) return empty;
    const c = data.current;
    const current = isObject(c) && typeof c.agent === "string" && typeof c.sessionId === "string" && typeof c.cwd === "string"
        ? { agent: c.agent, sessionId: c.sessionId, cwd: c.cwd } : null;
    return { version: SESSIONS_VERSION, current: current, sessions: Array.isArray(data.sessions) ? data.sessions : [] };
}

function sessionsText(data) {
    return JSON.stringify({ version: SESSIONS_VERSION, current: data.current ?? null, sessions: data.sessions ?? [] }, null, 2) + "\n";
}

// The script that writes a private file: the folder made 0700, the file 0600 through a temporary name and a rename,
// so a reader never sees half of it. Its values come as arguments, never in the script's text
function privateWriteArgv(path, text) {
    if (typeof path !== "string" || !path.startsWith("/") || path.indexOf("\0") >= 0 || String(text).indexOf("\0") >= 0) return null;
    return ["/bin/sh", "-c", 'umask 077 && d=$(dirname -- "$1") && mkdir -p -- "$d" && chmod 700 -- "$d" && '
        + 't="$1.tmp.$$" && printf "%s" "$2" > "$t" && mv -f -- "$t" "$1"', "sh", path, String(text)];
}
