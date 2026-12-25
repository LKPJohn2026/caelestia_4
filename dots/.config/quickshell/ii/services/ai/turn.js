.pragma library
// caelestia4: the state of one user turn of the AI chat and the decisions about it: how many follow-up requests it
// made, what it cost, whether it read content from outside, whether it was stopped. Pure functions, no QML and no
// I/O, so tools/tests/ai-turn/test.js can load this file in node. Ai.qml keeps one state per user message.

// Why a turn counts as holding content from outside. Fixed, so the UI can translate them
const TAINT_REASONS = ["search", "command-output", "attachment", "web", "loaded-chat", "notification", "crash-log",
                       "clipboard", "selection"];

// The reasons a hand-off (services/ai/handoff.js: a notification, a crash log, the clipboard or selected text in the input)
// gives a user message: message.handoffTaint holds one, and the message taints every turn of its chat
const HANDOFF_REASONS = ["notification", "crash-log", "clipboard", "selection"];

// Used when the limit given is not a number: a broken setting must not turn the cap off
const DEFAULT_MAX_STEPS = 8;

// Functions whose result is the shell's own text or the user's own config, not content from outside
const OWN_FUNCTIONS = ["get_shell_config", "set_shell_config", "save_note", "switch_to_search_mode"];

// Interactions API steps that hold only what the model wrote
const MODEL_STEPS = ["thought", "model_output", "function_call"];

// A list as QML hands it over: a JS array, or the array-like object a var property gives back for a list that was
// set from a saved chat (Array.isArray is false for that one)
function isList(v) {
    return Array.isArray(v) || (v !== null && typeof v === "object" && typeof v.length === "number" && v.length >= 0);
}

function isObject(v) {
    return v !== null && typeof v === "object" && !isList(v);
}

// A limit as a whole number, 0 = no limit. null, "", NaN, a negative number, text: the fallback
function limitValue(v, fallback) {
    if (v === null || v === undefined || v === "" || typeof v === "boolean")
        return fallback;
    const n = Number(v);
    if (!Number.isFinite(n) || n < 0)
        return fallback;
    return Math.floor(n);
}

// limits = { maxSteps, maxTokens }, 0 = no limit. maxSteps that can't be read is the default cap, maxTokens off
function normalLimits(limits) {
    const l = isObject(limits) ? limits : {};
    return { "maxSteps": limitValue(l.maxSteps, DEFAULT_MAX_STEPS), "maxTokens": limitValue(l.maxTokens, 0) };
}

// steps: follow-up requests made (the first request of the turn is not one). tokens: reported input + output of every
// request, or the estimate for the requests whose provider reported none (estimated says there was one). chars: the
// text those requests produced
function newTurn(limits) {
    return {
        "steps": 0,
        "tokens": 0,
        "chars": 0,
        "tainted": false,
        "taintReasons": [],
        "stopped": "",
        "estimated": false,
        "limits": normalLimits(limits)
    };
}

// A live chat owns one message map and each user turn owns a fresh state object. Identity matters:
// restored messages may have the same IDs and text, but can never inherit the right to answer a card.
function matchesApproval(binding, chat, state, message) {
    return !!message && message.functionPending === true && !!chat && binding?.chat === chat
        && binding.turn === state && state?.stopped === "" && binding.message === message;
}

function count(v) {
    const n = Number(v);
    return typeof v !== "boolean" && v !== null && v !== "" && Number.isFinite(n) && n >= 0 ? n : -1;
}

// Once per finished request. usage = the strategies' tokenUsage { input, output, total } (-1 or missing = not
// reported), textLength = the characters of the reply (and of a tool result sent with it, if the caller counts it).
// Without usage the cost is estimated at 4 characters a token, rounded up, so the budget still ends a turn on a
// server that reports nothing
function noteUsage(state, usage, textLength) {
    if (!isObject(state))
        return state;
    const chars = Math.max(0, Math.floor(count(textLength)));
    state.chars += chars;
    const input = count(usage?.input), output = count(usage?.output), total = count(usage?.total);
    if (input >= 0 || output >= 0) {
        // one side missing: the total when it is at least the side given, else that side alone
        const sum = Math.max(input, 0) + Math.max(output, 0);
        state.tokens += Math.max(sum, total);
    } else if (total >= 0) {
        state.tokens += total;
    } else {
        state.tokens += Math.ceil(chars / 4);
        state.estimated = true;
    }
    return state;
}

// The turn read content from outside. Never cleared: there is no way to take the text back out of the context. A
// reason outside the list still taints (as "web")
function taint(state, reason) {
    if (!isObject(state))
        return state;
    const r = TAINT_REASONS.indexOf(reason) >= 0 ? reason : "web";
    state.tainted = true;
    if (!Array.isArray(state.taintReasons))
        state.taintReasons = [];
    if (state.taintReasons.indexOf(r) < 0)
        state.taintReasons.push(r);
    return state;
}

// Before each follow-up request (after a tool result). ok counts the step. limits: the ones in force now (the
// settings can change during a turn); left out, the ones the turn started with. A state that can't be read is stopped
function mayContinue(state, limits) {
    if (!isObject(state) || typeof state.stopped !== "string" || state.stopped !== "")
        return { "ok": false, "why": "stopped" };
    const l = limits === undefined || limits === null ? normalLimits(state.limits) : normalLimits(limits);
    const steps = count(state.steps), tokens = count(state.tokens);
    if (steps < 0 || tokens < 0)
        return { "ok": false, "why": "stopped" };
    if (l.maxSteps > 0 && steps >= l.maxSteps)
        return { "ok": false, "why": "steps" };
    if (l.maxTokens > 0 && tokens >= l.maxTokens)
        return { "ok": false, "why": "budget" };
    state.steps = steps + 1;
    return { "ok": true, "why": "" };
}

// Ends the turn: mayContinue says "stopped" from here on. The first reason stays (e.g. "user", "steps", "budget",
// "rejected", "refused")
function stop(state, why) {
    if (!isObject(state))
        return state;
    if (typeof state.stopped !== "string" || state.stopped === "")
        state.stopped = typeof why === "string" && why !== "" ? why : "stopped";
    return state;
}

// For the UI: a copy, so a binding can't change the turn
function summary(state) {
    const s = isObject(state) ? state : {};
    return {
        "steps": Math.max(0, count(s.steps)),
        "tokens": Math.max(0, count(s.tokens)),
        "chars": Math.max(0, count(s.chars)),
        "estimated": s.estimated === true,
        "tainted": s.tainted === true,
        "taintReasons": Array.isArray(s.taintReasons) ? s.taintReasons.slice() : [],
        "stopped": typeof s.stopped === "string" ? s.stopped : "stopped"
    };
}

function filled(v) {
    if (v === undefined || v === null || v === "" || v === false)
        return false;
    if (isList(v))
        return v.length > 0;
    if (typeof v === "object")
        return Object.keys(v).length > 0;
    return true;
}

// Why one saved message (the fields chatToJson writes) makes its chat tainted: one of TAINT_REASONS, or "". What
// can't be read counts as content from outside
function messageTaint(message) {
    if (!isObject(message))
        return "web";
    // A user message sent with a hand-off's text in it. Any other value there is not one of ours: from outside
    if (filled(message.handoffTaint))
        return HANDOFF_REASONS.indexOf(message.handoffTaint) >= 0 ? message.handoffTaint : "web";
    if (filled(message.annotations) || filled(message.annotationSources) || filled(message.searchQueries))
        return "search";
    if (filled(message.fileUri) || filled(message.localFilePath) || filled(message.fileMimeType))
        return "attachment";
    // A function's result: only the shell's own functions are not content from outside. The name is on the message,
    // or (older chats) only in its call
    // (shellNote: the shell wrote this result itself: a refusal, a rejection, "not run")
    if (filled(message.functionResponse) && message.shellNote !== true) {
        const call = isObject(message.functionCall) ? message.functionCall.name : undefined;
        const name = filled(message.functionName) ? message.functionName : call;
        if (typeof name !== "string" || OWN_FUNCTIONS.indexOf(name) < 0)
            return "command-output";
    }
    // Gemini Interactions steps, resent unchanged: search and URL results are in them
    const steps = message.providerSteps;
    if (steps !== undefined && steps !== null) {
        if (!isList(steps))
            return "web";
        for (let i = 0; i < steps.length; i++) {
            const step = steps[i];
            const type = isObject(step) && typeof step.type === "string" ? step.type : "";
            if (type.indexOf("google_search") === 0)
                return "search";
            if (MODEL_STEPS.indexOf(type) < 0)
                return "web";
            const content = isList(step.content) ? step.content : [];
            for (let j = 0; j < content.length; j++)
                if (isObject(content[j]) && filled(content[j].annotations))
                    return "search";
        }
    }
    return "";
}

// A saved or older chat (the list chatToJson writes, or the live messages) holds content from outside, so a turn
// that continues it is tainted from its start. No chat (null) is not tainted; any other non-list is
function chatTainted(messages) {
    if (messages === undefined || messages === null)
        return false;
    if (!Array.isArray(messages))
        return true;
    for (let i = 0; i < messages.length; i++)
        if (messageTaint(messages[i]) !== "")
            return true;
    return false;
}
