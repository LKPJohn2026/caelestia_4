.pragma library
// caelestia4: which decision belongs to which review attempt. Several workers run at once; each may ask the user
// for a decision (a permission, a choice) with its own native request id, and two workers may use the same id. This
// file keeps the book: attempts, the decisions they asked for, and what is known about each attempt's result. It
// extends the rule of services/ai/turn.js (an approval belongs to one turn of one live chat) to many attempts.
//
// Pure functions over a book the caller owns: no QML, no I/O, and no clock (the caller passes `now`, a number).
// tools/tests/team-attempts/test.js loads this file in node. Nothing here sends an answer: decide() returns the
// response for the caller to send, at most once per decision.
//
// Words used: a run is one worker's task; an attempt is one try at it (a retry is a new attempt); a generation is
// one connection of an attempt (a reconnect is a new generation). A decision is bound to all of them, to the exact
// action asked about, to the answers allowed, to the policy revision it was judged under, and to an expiry.

// How an attempt ends. The first end stands: a later one cannot replace it
const ENDS = ["stopped", "interrupted", "finished", "failed"];
// What is known about an attempt, kept apart: whether the work ran, whether a reply came, whether the input got there
const EXECUTIONS = ["pending", "unknown", "finished", "failed", "stopped", "interrupted"];
const REPLIES = ["none", "partial", "complete", "missing"];
const DELIVERIES = ["not-sent", "sent", "unknown"];
const FACTS = ["seen", "authorized", "delivery", "execution", "reply"];

// Bounds. Over one of them a call is refused; an open decision is never dropped to make room
const DEFAULT_LIMITS = {
    "maxLive": 8,           // attempts that have not ended
    "maxAttempts": 64,      // attempts remembered, ended ones included (the oldest ended one is forgotten first)
    "maxOpen": 8,           // open decisions of one attempt
    "maxAnswers": 8,        // answers one decision allows
    "maxActionChars": 65536,// the action: a text's own length, anything else its canonical text
    "maxIdChars": 256       // a run, a native id or type, a revision, an answer
};

const MAX_DEPTH = 32;

function isObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
}

function isTime(v) {
    return typeof v === "number" && Number.isFinite(v);
}

function limitsFrom(given) {
    const out = {};
    for (const k of Object.keys(DEFAULT_LIMITS)) {
        const v = isObject(given) ? given[k] : undefined;
        out[k] = typeof v === "number" && Number.isFinite(v) && v >= 1 ? Math.floor(v) : DEFAULT_LIMITS[k];
    }
    return out;
}

// An id from outside as a key of our maps: its type is part of it, so the number 0 and the text "0" are two ids
// (as in JSON-RPC), and no text can name a property of Object.prototype (the maps have no prototype anyway).
// null: not an id (an object, a list, NaN, an empty or too long text)
function keyOf(v, limits) {
    if (typeof v === "string") return v.length >= 1 && v.length <= limits.maxIdChars ? "s:" + v : null;
    if (typeof v === "number") return Number.isFinite(v) ? "n:" + String(v) : null;
    return null;
}

// The exact action as one text: objects with their keys in order, so two equal actions give the same text whatever
// order their keys were written in. null for what cannot be compared safely: a function, undefined, a number that
// is not finite, a cycle or nesting deeper than MAX_DEPTH, an object that is not a plain one
function canon(v, depth) {
    const d = depth === undefined ? 0 : depth;
    if (d > MAX_DEPTH) return null;
    if (v === null) return "null";
    if (typeof v === "string") return JSON.stringify(v);
    if (typeof v === "boolean") return v ? "true" : "false";
    if (typeof v === "number") return Number.isFinite(v) ? JSON.stringify(v) : null;
    if (Array.isArray(v)) {
        const parts = [];
        for (let i = 0; i < v.length; i++) {
            const p = canon(v[i], d + 1);
            if (p === null) return null;
            parts.push(p);
        }
        return "[" + parts.join(",") + "]";
    }
    if (typeof v === "object") {
        const proto = Object.getPrototypeOf(v);
        if (proto !== null && proto !== Object.prototype) return null;
        const keys = Object.keys(v).sort(), parts = [];
        for (const k of keys) {
            const p = canon(v[k], d + 1);
            if (p === null) return null;
            parts.push(JSON.stringify(k) + ":" + p);
        }
        return "{" + parts.join(",") + "}";
    }
    return null;
}

// The caller's object is read once, into a plain copy, before anything in the book is looked at or changed: a
// property that runs code when read (a getter) can then neither call back into the book between a check and its
// use, nor give one value to the check and another to the answer. The action is made canonical here for the same
// reason. null: the object could not be read (a getter threw)
function capture(spec, fields) {
    try {
        const out = {};
        for (const f of fields) out[f] = spec[f];
        out.actionText = fields.indexOf("action") >= 0 ? canon(out.action) : null;
        out.actionChars = typeof out.action === "string" ? out.action.length : out.actionText === null ? 0 : out.actionText.length;
        // The answers are copied element by element into a list of our own (slice would let the caller's array
        // class build the copy), and only as many as could be valid
        if (fields.indexOf("answers") >= 0 && Array.isArray(out.answers)) {
            const given = out.answers, n = given.length, own = [];
            if (typeof n === "number" && n >= 0 && n <= 4096) for (let i = 0; i < n; i++) own.push(given[i]);
            else own.length = 4097; // too long to be valid: cleanAnswers refuses it
            out.answers = own;
        }
        return out;
    } catch (e) {
        return null;
    }
}

function sameList(a, b) {
    if (a.length !== b.length) return false;
    for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
    return true;
}

function refuse(why, extra) {
    const out = { "ok": false, "why": why };
    if (extra) for (const k of Object.keys(extra)) out[k] = extra[k];
    return out;
}

function newBook(limits) {
    return {
        "limits": limitsFrom(limits),
        "attempts": Object.create(null),  // attempt id -> attempt
        "decisions": Object.create(null), // decision id -> decision
        "order": [],                      // attempt ids, oldest first
        "nextAttempt": 1,
        "nextDecision": 1,
        "clock": -Infinity                // the latest time any call gave: a clock set back cannot undo an expiry
    };
}

function isBook(book) {
    return isObject(book) && isObject(book.limits) && isObject(book.attempts) && isObject(book.decisions)
        && Array.isArray(book.order);
}

// The time of this call, never earlier than a time already seen. null: not a time
function tick(book, now) {
    if (!isTime(now)) return null;
    if (now > book.clock) book.clock = now;
    return book.clock;
}

function attemptOf(book, id) {
    return typeof id === "string" && id in book.attempts ? book.attempts[id] : null;
}

function newResult() {
    return { "seen": false, "authorized": false, "delivery": "not-sent", "execution": "pending", "reply": "none" };
}

// An open decision stops being one, for good. why: "timeout", "action-changed", "policy-changed",
// "stale-generation", "reconnected", "retried" or the way its attempt ended
function expire(book, d, why) {
    if (d.state !== "open") return;
    d.state = "expired";
    d.why = why;
    const a = book.attempts[d.attempt];
    if (!a) return;
    if (a.open[d.nativeKey] === d.id) {
        delete a.open[d.nativeKey];
        a.openCount -= 1;
        if (a.used[d.nativeKey] === "open") a.used[d.nativeKey] = "expired";
    }
}

function expireOpen(book, a, why) {
    const ids = [];
    for (const key of Object.keys(a.open)) ids.push(a.open[key]);
    for (const id of ids) expire(book, book.decisions[id], why);
    return ids;
}

function liveCount(book) {
    let n = 0;
    for (const id of book.order) if (book.attempts[id].ended === "") n += 1;
    return n;
}

// Forget the oldest attempt that has ended, with its decisions: a click on one of them is then "unknown"
function forgetOneEnded(book) {
    for (let i = 0; i < book.order.length; i++) {
        const a = book.attempts[book.order[i]];
        if (a.ended === "") continue;
        for (const id of a.decisionIds) delete book.decisions[id];
        delete book.attempts[a.id];
        book.order.splice(i, 1);
        return true;
    }
    return false;
}

// A new attempt of a run. An attempt of the same run that has not ended is interrupted first (a retry replaces
// it), so its open decisions expire. -> { ok, why, attempt, generation, replaced: [attempt ids] }
function openAttempt(book, given) {
    if (!isBook(book) || !isObject(given)) return refuse("bad-input");
    const spec = capture(given, ["run", "profileRevision", "policyRevision", "now"]);
    if (spec === null) return refuse("bad-input");
    const now = tick(book, spec.now);
    const run = keyOf(spec.run, book.limits);
    const profile = keyOf(spec.profileRevision, book.limits), policy = keyOf(spec.policyRevision, book.limits);
    if (now === null || run === null || typeof spec.run !== "string" || profile === null || policy === null)
        return refuse("bad-input");
    const replaced = [];
    for (const id of book.order) {
        const old = book.attempts[id];
        if (old.runKey !== run || old.ended !== "") continue;
        close(book, old, "interrupted", now, "retried");
        replaced.push(id);
    }
    if (liveCount(book) >= book.limits.maxLive) return refuse("too-many-live", { "replaced": replaced });
    while (book.order.length >= book.limits.maxAttempts)
        if (!forgetOneEnded(book)) return refuse("too-many-attempts", { "replaced": replaced });
    const id = "a" + book.nextAttempt;
    book.nextAttempt += 1;
    book.attempts[id] = {
        "id": id, "run": spec.run, "runKey": run, "generation": 1, "profileRevision": spec.profileRevision,
        "policyRevision": spec.policyRevision, "openedAt": now, "ended": "", "endedAt": null,
        "open": Object.create(null),   // native key -> the open decision's id
        "used": Object.create(null),   // native key -> "open" | "answered" | "expired", for this generation
        "openCount": 0, "decisionIds": [], "result": newResult()
    };
    book.order.push(id);
    return { "ok": true, "why": "", "attempt": id, "generation": 1, "replaced": replaced };
}

function close(book, a, how, now, why) {
    a.ended = how;
    a.endedAt = now;
    expireOpen(book, a, why);
    // The way it ended is what is known about the work, unless more was known already
    if (a.result.execution === "pending" || a.result.execution === "unknown") a.result.execution = how;
}

// The attempt is over: how is one of ENDS. Its open decisions expire. The first end stands
function endAttempt(book, attempt, how, now) {
    if (!isBook(book) || ENDS.indexOf(how) < 0) return refuse("bad-input");
    const t = tick(book, now);
    if (t === null) return refuse("bad-input");
    const a = attemptOf(book, attempt);
    if (a === null) return refuse("unknown-attempt");
    if (a.ended !== "") return refuse("already-ended", { "ended": a.ended });
    close(book, a, how, t, how);
    return { "ok": true, "why": "", "ended": how };
}

// The attempt's connection was made again: a new generation. What the old connection asked is void, and native
// ids may start over. -> { ok, why, generation, expired: [decision ids] }
function reconnect(book, attempt, now) {
    if (!isBook(book)) return refuse("bad-input");
    const t = tick(book, now);
    if (t === null) return refuse("bad-input");
    const a = attemptOf(book, attempt);
    if (a === null) return refuse("unknown-attempt");
    if (a.ended !== "") return refuse("attempt-ended");
    const expired = expireOpen(book, a, "reconnected");
    a.generation += 1;
    a.used = Object.create(null);
    return { "ok": true, "why": "", "generation": a.generation, "expired": expired };
}

function cleanAnswers(list, limits) {
    if (!Array.isArray(list) || list.length < 1 || list.length > limits.maxAnswers) return null;
    const out = [], seen = Object.create(null);
    for (let i = 0; i < list.length; i++) {
        const v = list[i];
        if (typeof v !== "string" || v.length < 1 || v.length > limits.maxIdChars || seen[v] === true) return null;
        seen[v] = true;
        out.push(v);
    }
    return out;
}

// A worker asks for a decision. -> { ok, why, decision, replaced }.
// The same request again (same attempt, generation, native id, type, action and answers) is a "duplicate": no new
// card, `decision` names the one there is. A different action or other answers under the same native id expire the
// old card ("action-changed") and open a new one; `replaced` names the old one. A native id already answered in
// this generation is not asked again ("already-answered"): a replayed frame must not put a second card up
function request(book, given) {
    if (!isBook(book) || !isObject(given)) return refuse("bad-input");
    const spec = capture(given, ["attempt", "generation", "nativeId", "nativeType", "action", "answers", "policyRevision", "expiresAt", "now"]);
    if (spec === null) return refuse("bad-input");
    const L = book.limits;
    const now = tick(book, spec.now);
    const nativeKey = keyOf(spec.nativeId, L), policy = keyOf(spec.policyRevision, L);
    const answers = cleanAnswers(spec.answers, L);
    if (now === null || nativeKey === null || policy === null || answers === null || !isTime(spec.expiresAt)
        || typeof spec.nativeType !== "string" || spec.nativeType.length < 1 || spec.nativeType.length > L.maxIdChars
        || typeof spec.generation !== "number")
        return refuse("bad-input");
    const action = spec.actionText;
    if (action === null) return refuse("bad-action");
    // (a text is measured as it is, anything else as its canonical text)
    if (spec.actionChars > L.maxActionChars) return refuse("action-too-long");
    const a = attemptOf(book, spec.attempt);
    if (a === null) return refuse("unknown-attempt");
    if (a.ended !== "") return refuse("attempt-ended");
    if (spec.generation !== a.generation) return refuse("stale-generation");
    if (spec.expiresAt <= now) return refuse("expired");

    // Cards of this attempt that have run out of time no longer count against its bound
    const timedOut = [];
    for (const key of Object.keys(a.open)) if (book.decisions[a.open[key]].expiresAt <= now) timedOut.push(a.open[key]);
    for (const id of timedOut) expire(book, book.decisions[id], "timeout");

    let replaced = "";
    if (a.used[nativeKey] === "answered") return refuse("already-answered");
    if (nativeKey in a.open) {
        const old = book.decisions[a.open[nativeKey]];
        if (old.expiresAt <= now) expire(book, old, "timeout");
        else if (old.action === action && old.nativeType === spec.nativeType && sameList(old.answers, answers)
            && old.policyKey === policy)
            return refuse("duplicate", { "decision": old.id });
        else {
            expire(book, old, "action-changed");
            replaced = old.id;
        }
    }
    if (a.openCount >= L.maxOpen) return refuse("too-many-open", { "replaced": replaced });

    const id = "d" + book.nextDecision;
    book.nextDecision += 1;
    book.decisions[id] = {
        "id": id, "attempt": a.id, "run": a.run, "generation": a.generation, "nativeKey": nativeKey,
        "nativeId": spec.nativeId, "nativeType": spec.nativeType, "action": action, "answers": answers,
        "policyRevision": spec.policyRevision, "policyKey": policy, "expiresAt": spec.expiresAt, "askedAt": now,
        "state": "open", "why": "", "answer": ""
    };
    a.open[nativeKey] = id;
    a.used[nativeKey] = "open";
    a.openCount += 1;
    a.decisionIds.push(id);
    return { "ok": true, "why": "", "decision": id, "replaced": replaced };
}

// The user's click on a card. spec: { decision, answer, action, policyRevision, now }: the action and the policy
// revision are the ones in force at the click, as the caller holds them now, not the ones stored here.
// -> { ok, why, response }. response: { attempt, run, generation, nativeId, nativeType, answer }, for the caller to
// send, once: the decision is answered from then on.
// Refusals: "bad-input", "unknown", "answered" (a second click), "expired" (with `detail`: why it expired),
// "attempt-ended", "stale-generation", "action-changed", "policy-changed" (these four expire the decision: the card
// must come again from a new request), "bad-answer" (not one of the allowed answers: the card stays)
function decide(book, given) {
    if (!isBook(book) || !isObject(given)) return refuse("bad-input");
    const spec = capture(given, ["decision", "answer", "action", "policyRevision", "now"]);
    if (spec === null || typeof spec.decision !== "string") return refuse("bad-input");
    const now = tick(book, spec.now);
    if (now === null) return refuse("bad-input");
    const d = spec.decision in book.decisions ? book.decisions[spec.decision] : null;
    if (d === null) return refuse("unknown");
    if (d.state === "answered") return refuse("answered");
    if (d.state !== "open") return refuse("expired", { "detail": d.why });
    const a = attemptOf(book, d.attempt);
    if (a === null || a.ended !== "") {
        expire(book, d, a === null ? "interrupted" : a.ended);
        return refuse("attempt-ended");
    }
    if (d.generation !== a.generation) {
        expire(book, d, "stale-generation");
        return refuse("stale-generation");
    }
    if (d.expiresAt <= now) {
        expire(book, d, "timeout");
        return refuse("expired", { "detail": "timeout" });
    }
    if (typeof spec.answer !== "string") return refuse("bad-input");
    const action = spec.actionText;
    if (action === null || action !== d.action) {
        expire(book, d, "action-changed");
        return refuse("action-changed");
    }
    const policy = keyOf(spec.policyRevision, book.limits);
    if (policy === null || policy !== d.policyKey) {
        expire(book, d, "policy-changed");
        return refuse("policy-changed");
    }
    if (d.answers.indexOf(spec.answer) < 0) return refuse("bad-answer");

    d.state = "answered";
    d.answer = spec.answer;
    delete a.open[d.nativeKey];
    a.openCount -= 1;
    a.used[d.nativeKey] = "answered";
    return { "ok": true, "why": "", "response": { "attempt": a.id, "run": a.run, "generation": d.generation,
        "nativeId": d.nativeId, "nativeType": d.nativeType, "answer": spec.answer } };
}

// Expire what has run out of time. -> the ids expired
function sweep(book, now) {
    if (!isBook(book)) return [];
    const t = tick(book, now);
    if (t === null) return [];
    const out = [];
    for (const aid of book.order) {
        const a = book.attempts[aid], ids = [];
        for (const key of Object.keys(a.open)) ids.push(a.open[key]);
        for (const id of ids) {
            const d = book.decisions[id];
            if (d.expiresAt > t) continue;
            expire(book, d, "timeout");
            out.push(id);
        }
    }
    return out;
}

// The cards to show: every open decision, oldest first, as copies
function openDecisions(book, now) {
    if (!isBook(book)) return [];
    if (now !== undefined) sweep(book, now);
    const out = [];
    for (const aid of book.order) {
        const a = book.attempts[aid];
        for (const id of a.decisionIds) {
            const d = book.decisions[id];
            if (!d || d.state !== "open") continue;
            out.push({ "decision": d.id, "attempt": d.attempt, "run": d.run, "generation": d.generation,
                "nativeId": d.nativeId, "nativeType": d.nativeType, "action": JSON.parse(d.action),
                "answers": d.answers.slice(), "policyRevision": d.policyRevision, "expiresAt": d.expiresAt });
        }
    }
    return out;
}

// One fact about an attempt's result became known. -> { ok, why, recorded }.
//   seen, authorized: true, and they stay true. Seeing a card answers nothing; authorizing says nothing about the work.
//   delivery: not-sent -> sent or unknown; unknown -> sent only on this explicit word; sent stays.
//   execution: pending or unknown -> any later word; an end stays (so does the way the attempt ended), and noting
//     one ends the attempt: its open decisions expire.
//   reply: none -> partial, complete or missing; partial or missing -> partial or complete; complete stays.
//     After the work was stopped or interrupted a reply is partial at most: "complete" is recorded as "partial".
function note(book, attempt, fact, value, now) {
    if (!isBook(book) || FACTS.indexOf(fact) < 0 || tick(book, now) === null) return refuse("bad-input");
    const a = attemptOf(book, attempt);
    if (a === null) return refuse("unknown-attempt");
    const r = a.result;
    if (fact === "seen" || fact === "authorized") {
        if (value !== true) return refuse("bad-input");
        r[fact] = true;
        return { "ok": true, "why": "", "recorded": true };
    }
    if (fact === "delivery") {
        if (DELIVERIES.indexOf(value) < 0) return refuse("bad-input");
        if (value === r.delivery) return { "ok": true, "why": "", "recorded": value };
        if (r.delivery === "sent" || value === "not-sent") return refuse("settled", { "recorded": r.delivery });
        r.delivery = value;
        return { "ok": true, "why": "", "recorded": value };
    }
    if (fact === "execution") {
        if (EXECUTIONS.indexOf(value) < 0) return refuse("bad-input");
        if (value === r.execution) return { "ok": true, "why": "", "recorded": value };
        if (r.execution !== "pending" && r.execution !== "unknown") return refuse("settled", { "recorded": r.execution });
        if (value === "pending") return refuse("settled", { "recorded": r.execution });
        // An attempt that has ended has said how: only that word is taken for it
        if (a.ended !== "" && value !== a.ended) return refuse("settled", { "recorded": r.execution });
        // Work that is over is an attempt that is over: its open decisions expire with it, as with endAttempt
        if (a.ended === "" && ENDS.indexOf(value) >= 0) close(book, a, value, book.clock, value);
        r.execution = value;
        return { "ok": true, "why": "", "recorded": value };
    }
    if (REPLIES.indexOf(value) < 0 || value === "none") return refuse("bad-input");
    if (r.reply === "complete") return refuse("settled", { "recorded": "complete" });
    const cut = r.execution === "stopped" || r.execution === "interrupted" || a.ended === "stopped" || a.ended === "interrupted";
    let v = value;
    if (v === "complete" && cut) v = "partial";
    if (v === "missing" && r.reply === "partial") return refuse("settled", { "recorded": "partial" });
    r.reply = v;
    return { "ok": true, "why": "", "recorded": v };
}

// Whether the input may be sent again without asking: only when it is known not to have been sent
function mayRetry(book, attempt) {
    const a = isBook(book) ? attemptOf(book, attempt) : null;
    return a !== null && a.result.delivery === "not-sent";
}

// What to show for an attempt: the facts, and `words`, a short fixed list for the UI to translate, for example
// ["finished", "reply-missing"]. A reply that never came is "reply-missing" once the work is over, "waiting" before.
// `passed` is true only for finished work with a complete reply: a missing reply is never a pass
function status(book, attempt) {
    const a = isBook(book) ? attemptOf(book, attempt) : null;
    if (a === null) return null;
    const r = a.result;
    const over = r.execution !== "pending" && r.execution !== "unknown";
    const reply = r.reply === "complete" ? "reply-complete" : r.reply === "partial" ? "reply-partial"
        : r.reply === "missing" || over ? "reply-missing" : "waiting";
    const words = [r.execution, reply];
    if (r.delivery === "unknown") words.push("delivery-unknown");
    return { "attempt": a.id, "run": a.run, "generation": a.generation, "ended": a.ended, "seen": r.seen,
        "authorized": r.authorized, "delivery": r.delivery, "execution": r.execution, "reply": r.reply,
        "open": a.openCount, "words": words, "passed": r.execution === "finished" && r.reply === "complete" };
}
