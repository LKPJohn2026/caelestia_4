#!/usr/bin/env node
// caelestia4: tests for services/team/attempts.js. Usage: tools/tests/team-attempts/run.sh
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const file = path.join(__dirname, "../../../dots/.config/quickshell/ii/services/team/attempts.js");
const text = fs.readFileSync(file, "utf8");
const names = ["ENDS", "EXECUTIONS", "REPLIES", "DELIVERIES", "FACTS", "DEFAULT_LIMITS", "canon", "newBook", "openAttempt",
    "endAttempt", "reconnect", "request", "decide", "sweep", "openDecisions", "note", "mayRetry", "status"];
const T = new Function(text.replace(/^\.pragma library\s*/, "") + `\nreturn { ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);
const code = text.replace(/\/\/.*$/gm, "");

assert.ok(text.startsWith(".pragma library\n"), "attempts.js starts with .pragma library");
assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(text), "it imports nothing");
assert.ok(!/\(\?<[=!]/.test(text), "no lookbehind");
assert.ok(!/\bclass\b|\b\d+n\b|catch\s*\{|\?\?=|\.flatMap\(/.test(code), "no class, BigInt, bare catch, ??= or flatMap");
// It keeps a book. It has no clock and no way to send, launch or store anything
assert.ok(!/Date\.now|new Date|Math\.random|setTimeout|Quickshell|\bProcess\b|execDetached|XMLHttpRequest|fetch\(|\bQt\./.test(code),
    "no clock, no randomness, nothing that sends or launches");
ok("attempts.js is a pure library with no clock");

// Helpers: a book with two attempts, and a request with defaults
const open = (book, run, now) => {
    const r = T.openAttempt(book, { run, profileRevision: "p1", policyRevision: "pol1", now: now === undefined ? 1 : now });
    assert.ok(r.ok, "openAttempt " + run + ": " + r.why);
    return r.attempt;
};
const ask = (book, attempt, extra) => T.request(book, Object.assign({ attempt, generation: 1, nativeId: 0,
    nativeType: "permission", action: { tool: "bash", command: "ls" }, answers: ["allow", "deny"],
    policyRevision: "pol1", expiresAt: 100, now: 10 }, extra || {}));
const click = (book, decision, extra) => T.decide(book, Object.assign({ decision, answer: "allow",
    action: { tool: "bash", command: "ls" }, policyRevision: "pol1", now: 20 }, extra || {}));

// 1. Two workers, the same native id 0, decided in reverse order
{
    const book = T.newBook();
    const A = open(book, "alpha"), B = open(book, "beta");
    const da = ask(book, A, { nativeType: "permission" }), db = ask(book, B, { nativeType: "tool", action: "rm x" });
    assert.ok(da.ok && db.ok && da.decision !== db.decision && A !== B);
    const rb = click(book, db.decision, { answer: "deny", action: "rm x" });
    assert.deepStrictEqual(rb.response, { attempt: B, run: "beta", generation: 1, nativeId: 0, nativeType: "tool", answer: "deny" });
    const ra = click(book, da.decision);
    assert.deepStrictEqual(ra.response, { attempt: A, run: "alpha", generation: 1, nativeId: 0, nativeType: "permission", answer: "allow" });
    ok("1: the same native id in two attempts routes to each, in any order");
}

// 2. The same request again, before and after the click
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d = ask(book, A);
    const again = ask(book, A, { action: { command: "ls", tool: "bash" } }); // the same action, keys in another order
    assert.ok(!again.ok && again.why === "duplicate" && again.decision === d.decision);
    assert.strictEqual(T.openDecisions(book).length, 1);
    assert.ok(click(book, d.decision).ok);
    const second = click(book, d.decision);
    assert.ok(!second.ok && second.why === "answered" && second.response === undefined);
    const replay = ask(book, A);
    assert.ok(!replay.ok && replay.why === "already-answered" && T.openDecisions(book).length === 0);
    ok("2: a redelivered request is no second card, and a second click gives no response");
}

// 3. Another action under the same native id replaces the card
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d1 = ask(book, A);
    const d2 = ask(book, A, { action: { tool: "bash", command: "rm -rf x" } });
    assert.ok(d2.ok && d2.decision !== d1.decision && d2.replaced === d1.decision);
    const old = click(book, d1.decision);
    assert.ok(!old.ok && old.why === "expired" && old.detail === "action-changed");
    assert.ok(click(book, d2.decision, { action: { tool: "bash", command: "rm -rf x" } }).ok);
    assert.strictEqual(click(book, d2.decision, { action: { tool: "bash", command: "rm -rf x" } }).why, "answered");
    // other answers under the same id are another card too
    const B = open(book, "beta");
    const b1 = ask(book, B), b2 = ask(book, B, { answers: ["allow", "deny", "always"] });
    assert.ok(b2.ok && b2.replaced === b1.decision && click(book, b1.decision).why === "expired");
    ok("3: a changed action or changed answers under one native id expire the old card");
}

// 4. The action in force at the click is compared whole
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d = ask(book, A, { action: { tool: "bash", command: "ls", cwd: "/a" } });
    const changed = click(book, d.decision, { action: { tool: "bash", command: "ls", cwd: "/b" } });
    assert.ok(!changed.ok && changed.why === "action-changed");
    const back = click(book, d.decision, { action: { tool: "bash", command: "ls", cwd: "/a" } });
    assert.ok(!back.ok && back.why === "expired" && back.detail === "action-changed", "the original action no longer answers it");
    const fresh = ask(book, A, { action: { tool: "bash", command: "ls", cwd: "/a" }, now: 21 });
    assert.ok(fresh.ok && click(book, fresh.decision, { action: { cwd: "/a", command: "ls", tool: "bash" }, now: 22 }).ok);
    // a missing or unreadable action at the click is a changed one
    const e = ask(book, A, { nativeId: 1 });
    assert.strictEqual(click(book, e.decision, { action: undefined }).why, "action-changed");
    ok("4: a click with another action fails and expires the card; a fresh request answers");
}

// 5. The policy changed while the card was up
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d0 = ask(book, A), d1 = ask(book, A, { nativeId: 1, policyRevision: "pol2" });
    assert.strictEqual(click(book, d0.decision, { policyRevision: "pol2" }).why, "policy-changed");
    assert.strictEqual(click(book, d0.decision).why, "expired");
    assert.ok(click(book, d1.decision, { policyRevision: "pol2" }).ok);
    // a number and the text of it are two revisions
    const d2 = ask(book, A, { nativeId: 2, policyRevision: 3 });
    assert.strictEqual(click(book, d2.decision, { policyRevision: "3" }).why, "policy-changed");
    ok("5: a click under another policy revision fails for good; a card answers under its own revision");
}

// 6. Answers: only the allowed ones, and the caller's list is copied
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const mine = ["deny"];
    const d = ask(book, A, { answers: mine });
    mine.push("allow");
    const bad = click(book, d.decision);
    assert.ok(!bad.ok && bad.why === "bad-answer");
    assert.strictEqual(T.openDecisions(book).length, 1, "a wrong answer leaves the card");
    const shown = T.openDecisions(book)[0];
    shown.answers.push("allow");
    shown.action.command = "rm";
    assert.strictEqual(click(book, d.decision).why, "bad-answer", "what openDecisions gave back is a copy");
    assert.ok(click(book, d.decision, { answer: "deny" }).ok);
    for (const answers of [[], ["a", "a"], [""], "allow", [1], null, new Array(9).fill(0).map((_, i) => "a" + i)])
        assert.strictEqual(ask(book, A, { nativeId: 5, answers }).why, "bad-input");
    ok("6: an answer that is not allowed is refused without using the card up");
}

// 7. Unknown handles and malformed clicks
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d = ask(book, A);
    for (const decision of ["d999", "", "__proto__", "constructor", "toString", 1, null, undefined, {}, ["d1"]])
        assert.ok(["unknown", "bad-input"].includes(click(book, decision).why), String(decision));
    assert.strictEqual(click(book, d.decision, { now: NaN }).why, "bad-input");
    assert.strictEqual(click(book, d.decision, { now: "20" }).why, "bad-input");
    assert.strictEqual(click(book, d.decision, { answer: 1 }).why, "bad-input");
    assert.strictEqual(T.decide(book, null).why, "bad-input");
    assert.strictEqual(T.decide(null, { decision: d.decision }).why, "bad-input");
    assert.strictEqual(T.decide({}, { decision: d.decision, now: 1 }).why, "bad-input");
    assert.ok(click(book, d.decision).ok, "the real card is still there");
    ok("7: unknown and malformed clicks refuse without throwing or using a card up");
}

// 8. Expiry: expiresAt is the first instant that is too late, and a clock set back does not undo it
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d0 = ask(book, A, { expiresAt: 50 }), d1 = ask(book, A, { nativeId: 1, expiresAt: 50 }), d2 = ask(book, A, { nativeId: 2, expiresAt: 50 });
    assert.ok(click(book, d0.decision, { now: 49 }).ok);
    const late = click(book, d1.decision, { now: 50 });
    assert.ok(!late.ok && late.why === "expired" && late.detail === "timeout");
    assert.strictEqual(click(book, d1.decision, { now: 10 }).why, "expired", "an expiry seen once stays");
    assert.strictEqual(click(book, d2.decision, { now: 10 }).why, "expired", "the book's clock does not go back");
    assert.strictEqual(ask(book, A, { nativeId: 3, expiresAt: 40, now: 5 }).why, "expired", "nor for a new request");
    const book2 = T.newBook();
    const B = open(book2, "beta");
    const e = ask(book2, B, { expiresAt: 30 });
    assert.deepStrictEqual(T.sweep(book2, 30), [e.decision]);
    assert.deepStrictEqual(T.openDecisions(book2), []);
    assert.ok(ask(book2, B, { expiresAt: 60, now: 31 }).ok, "after a timeout the same native id may ask again");
    for (const expiresAt of [NaN, Infinity, "100", null])
        assert.strictEqual(ask(book2, B, { nativeId: 9, expiresAt }).why, "bad-input");
    ok("8: a decision ends at expiresAt, and stays ended when the clock is set back");
}

// 9. Reconnect: the old connection's cards and late traffic are void
{
    const book = T.newBook();
    const A = open(book, "alpha"), B = open(book, "beta");
    const a0 = ask(book, A), a1 = ask(book, A, { nativeId: 1 }), b0 = ask(book, B);
    const re = T.reconnect(book, A, 15);
    assert.ok(re.ok && re.generation === 2 && re.expired.length === 2);
    assert.strictEqual(ask(book, A, { nativeId: 7, now: 16 }).why, "stale-generation", "a request of the old connection");
    assert.strictEqual(click(book, a0.decision).why, "expired");
    assert.strictEqual(click(book, a1.decision).detail, "reconnected");
    const again = ask(book, A, { generation: 2, now: 16 });
    assert.ok(again.ok, "native ids start over on a new connection");
    assert.strictEqual(click(book, again.decision).response.generation, 2);
    assert.strictEqual(click(book, b0.decision).response.generation, 1);
    assert.strictEqual(T.reconnect(book, "a99", 20).why, "unknown-attempt");
    for (const generation of ["2", null, 3, 0])
        assert.ok(["bad-input", "stale-generation"].includes(ask(book, A, { nativeId: 8, generation }).why));
    ok("9: a reconnect expires that attempt's cards only, and refuses the old connection's requests");
}

// 10. A retry of a run is another attempt
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const a0 = ask(book, A);
    const r = T.openAttempt(book, { run: "alpha", profileRevision: "p1", policyRevision: "pol1", now: 12 });
    const C = r.attempt;
    assert.ok(r.ok && C !== A && r.replaced.length === 1 && r.replaced[0] === A);
    assert.strictEqual(click(book, a0.decision).why, "expired");
    assert.strictEqual(T.status(book, A).ended, "interrupted");
    assert.strictEqual(ask(book, A, { nativeId: 1 }).why, "attempt-ended");
    const c0 = ask(book, C, { now: 13 });
    assert.deepStrictEqual(click(book, c0.decision).response, { attempt: C, run: "alpha", generation: 1, nativeId: 0, nativeType: "permission", answer: "allow" });
    ok("10: a retry is a new attempt; the old attempt's cards cannot be answered");
}

// 11. Every way an attempt ends closes its cards
for (const how of T.ENDS) {
    const book = T.newBook();
    const A = open(book, "alpha"), B = open(book, "beta");
    const a0 = ask(book, A), a1 = ask(book, A, { nativeId: 1 }), b0 = ask(book, B);
    assert.ok(T.endAttempt(book, A, how, 15).ok);
    assert.strictEqual(click(book, a0.decision).why, "expired");
    assert.strictEqual(click(book, a1.decision).detail, how);
    assert.strictEqual(ask(book, A, { nativeId: 2 }).why, "attempt-ended");
    assert.strictEqual(T.reconnect(book, A, 16).why, "attempt-ended");
    const other = T.ENDS[(T.ENDS.indexOf(how) + 1) % T.ENDS.length];
    assert.strictEqual(T.endAttempt(book, A, other, 17).why, "already-ended", "the first end stands");
    assert.strictEqual(T.status(book, A).ended, how);
    assert.ok(click(book, b0.decision).ok);
}
assert.strictEqual(T.endAttempt(T.newBook(), "a1", "stopped", 1).why, "unknown-attempt");
assert.strictEqual(T.endAttempt(T.newBook(), "a1", "paused", 1).why, "bad-input");
ok("11: stopped, interrupted, finished and failed each expire the attempt's cards and no other's");

// 12. Late facts after a stop
for (const how of ["stopped", "interrupted"]) {
    const book = T.newBook();
    const A = open(book, "alpha");
    assert.ok(T.note(book, A, "delivery", "unknown", 21).ok);
    assert.ok(T.endAttempt(book, A, how, 25).ok);
    assert.strictEqual(T.note(book, A, "execution", "finished", 30).why, "settled");
    const late = T.note(book, A, "reply", "complete", 31);
    assert.ok(late.ok && late.recorded === "partial");
    const s1 = T.status(book, A), s2 = T.status(book, A);
    assert.deepStrictEqual(s1, s2);
    assert.ok(s1.execution === how && s1.reply === "partial" && s1.delivery === "unknown" && s1.passed === false);
    assert.deepStrictEqual(s1.words, [how, "reply-partial", "delivery-unknown"]);
    assert.strictEqual(T.mayRetry(book, A), false, "unknown delivery is never a reason to send again");
    assert.strictEqual(T.note(book, A, "delivery", "not-sent", 32).why, "settled");
}
ok("12: after a stop, late success is not taken: the reply is partial at most and nothing is retried");

// 13. Seen, authorized, finished, and still no reply
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d = ask(book, A);
    assert.ok(T.note(book, A, "seen", true, 21).ok);
    let s = T.status(book, A);
    assert.ok(s.seen && !s.authorized && s.open === 1 && s.execution === "pending" && !s.passed);
    assert.deepStrictEqual(s.words, ["pending", "waiting"]);
    assert.ok(click(book, d.decision, { now: 30 }).ok, "seeing the card did not answer it");
    assert.ok(T.note(book, A, "authorized", true, 31).ok);
    s = T.status(book, A);
    assert.ok(s.authorized && s.execution === "pending" && !s.passed, "authorizing says nothing about the work");
    assert.ok(T.endAttempt(book, A, "finished", 32).ok);
    s = T.status(book, A);
    assert.deepStrictEqual(s.words, ["finished", "reply-missing"]);
    assert.ok(s.reply === "none" && s.passed === false);
    assert.strictEqual(T.note(book, A, "seen", false, 33).why, "bad-input");
    // a reply recovered later counts, for work that finished
    assert.strictEqual(T.note(book, A, "reply", "missing", 33).recorded, "missing");
    assert.strictEqual(T.note(book, A, "reply", "complete", 34).recorded, "complete");
    assert.ok(T.status(book, A).passed);
    assert.strictEqual(T.note(book, A, "reply", "partial", 35).why, "settled", "a complete reply stays");
    assert.strictEqual(T.note(book, A, "reply", "none", 35).why, "bad-input");
    ok("13: seen, authorized, finished and reply are four facts; finished with no reply is not a pass");
}

// 14. Bounds: refused, never made room for by dropping an open card
{
    const book = T.newBook({ maxLive: 2, maxAttempts: 2, maxOpen: 2, maxActionChars: 8 });
    const A = open(book, "alpha"), B = open(book, "beta");
    const a0 = ask(book, A, { action: "12345678" }), a1 = ask(book, A, { nativeId: 1, action: "12345678" });
    assert.ok(a0.ok && a1.ok);
    const third = T.openAttempt(book, { run: "gamma", profileRevision: "p1", policyRevision: "pol1", now: 11 });
    assert.ok(!third.ok && third.why === "too-many-live");
    assert.strictEqual(ask(book, A, { nativeId: 2, action: "12345678" }).why, "too-many-open");
    assert.strictEqual(ask(book, B, { action: "123456789" }).why, "action-too-long");
    const b0 = ask(book, B, { action: "12345678" });
    assert.ok(b0.ok, "another attempt's full list does not count against this one");
    for (const d of [a0, a1, b0]) assert.ok(click(book, d.decision, { action: "12345678" }).ok);
    // ended attempts are forgotten, oldest first, to make room; a live one never is
    assert.ok(T.endAttempt(book, A, "finished", 30).ok);
    const D = open(book, "delta", 31);
    assert.strictEqual(T.status(book, A), null, "the ended attempt was forgotten");
    assert.strictEqual(click(book, a0.decision).why, "unknown");
    assert.ok(T.status(book, B) !== null && T.status(book, D) !== null);
    // limits that cannot be read are the defaults
    assert.deepStrictEqual(T.newBook({ maxOpen: "many", maxLive: 0, maxAnswers: NaN }).limits, T.DEFAULT_LIMITS);
    ok("14: over a bound a call is refused; nothing open is dropped, and an action is never cut");
}

// 15. Native ids keep their type
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const n = ask(book, A, { nativeId: 0 }), s = ask(book, A, { nativeId: "0" });
    assert.ok(n.ok && s.ok && n.decision !== s.decision);
    assert.strictEqual(click(book, s.decision).response.nativeId, "0");
    assert.strictEqual(click(book, n.decision).response.nativeId, 0);
    ok("15: the number 0 and the text \"0\" are two native ids, each given back as it came");
}

// 16. Hostile keys from outside
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const real = ask(book, A, { nativeId: 100 });
    const before = Object.getOwnPropertyNames(Object.prototype).length;
    const ids = ["__proto__", "constructor", "toString", "hasOwnProperty", "s:0", "n:0", "a b\n\u0000"];
    const made = ids.map(nativeId => ask(book, A.slice(), { nativeId, nativeType: "__proto__" }));
    assert.ok(made.slice(0, 7).every(r => r.ok), "odd texts are plain ids");
    assert.strictEqual(new Set(made.map(r => r.decision)).size, ids.length);
    assert.strictEqual(ask(book, A, { nativeId: "ninth" }).why, "too-many-open");
    for (const nativeId of [{}, [], null, undefined, NaN, Infinity, "", "x".repeat(257), () => 0, true])
        assert.strictEqual(ask(book, A, { nativeId }).why, "bad-input");
    for (const attempt of ["__proto__", "constructor", 1, null, {}, "a999"])
        assert.strictEqual(ask(book, attempt, { nativeId: 200 }).why, "unknown-attempt");
    for (const run of ["", 5, null, {}, "x".repeat(257)])
        assert.strictEqual(T.openAttempt(book, { run, profileRevision: "p", policyRevision: "q", now: 11 }).why, "bad-input");
    const P = T.openAttempt(book, { run: "__proto__", profileRevision: "p", policyRevision: "q", now: 11 });
    assert.ok(P.ok && T.status(book, P.attempt).run === "__proto__");
    assert.strictEqual(Object.getOwnPropertyNames(Object.prototype).length, before);
    assert.strictEqual(({}).polluted, undefined);
    made.forEach((r, i) => assert.strictEqual(click(book, r.decision).response.nativeId, ids[i]));
    assert.ok(click(book, real.decision).ok);
    // actions that cannot be compared safely are refused, not guessed at
    const cyc = {}; cyc.self = cyc;
    class Odd { constructor() { this.x = 1; } }
    for (const action of [undefined, () => 0, NaN, { a: undefined }, cyc, new Odd(), new Date(0), { a: [Infinity] }])
        assert.strictEqual(ask(book, A, { nativeId: 300, action }).why, "bad-action");
    assert.strictEqual(T.canon({ b: 1, a: [true, null, "x"] }), '{"a":[true,null,"x"],"b":1}');
    assert.strictEqual(T.canon(JSON.parse('{"__proto__": 1}')), '{"__proto__":1}');
    ok("16: hostile ids and actions cannot collide, reach a prototype or throw");
}

// The remaining rules of the result: delivery and execution
{
    const book = T.newBook();
    const A = open(book, "alpha");
    assert.strictEqual(T.mayRetry(book, A), true, "nothing was sent yet");
    assert.strictEqual(T.note(book, A, "delivery", "sent", 5).recorded, "sent");
    assert.strictEqual(T.note(book, A, "delivery", "unknown", 6).why, "settled", "sent is known");
    assert.strictEqual(T.mayRetry(book, A), false);
    assert.strictEqual(T.note(book, A, "execution", "unknown", 7).recorded, "unknown");
    assert.strictEqual(T.note(book, A, "execution", "pending", 8).why, "settled");
    assert.strictEqual(T.note(book, A, "execution", "failed", 9).recorded, "failed");
    assert.strictEqual(T.note(book, A, "execution", "finished", 10).why, "settled");
    assert.strictEqual(T.note(book, A, "reply", "partial", 11).recorded, "partial");
    assert.strictEqual(T.note(book, A, "reply", "missing", 12).why, "settled", "a partial reply is not missing");
    assert.deepStrictEqual(T.status(book, A).words, ["failed", "reply-partial"]);
    assert.strictEqual(T.note(book, A, "mood", "good", 13).why, "bad-input");
    assert.strictEqual(T.note(book, "a99", "seen", true, 13).why, "unknown-attempt");
    assert.strictEqual(T.status(book, "a99"), null);
    assert.strictEqual(T.mayRetry(book, "a99"), false);
    const B = open(book, "beta");
    assert.strictEqual(T.note(book, B, "delivery", "unknown", 14).recorded, "unknown");
    assert.strictEqual(T.note(book, B, "delivery", "sent", 15).recorded, "sent", "an explicit word settles an unknown delivery");
    // an ended attempt takes no other word for its work
    const C = open(book, "gamma");
    T.endAttempt(book, C, "failed", 16);
    assert.strictEqual(T.note(book, C, "execution", "finished", 17).why, "settled");
    assert.strictEqual(T.status(book, C).execution, "failed");
    ok("delivery, execution and reply only move forward");
}
// Found in review: answer lists are compared element by element
{
    const book = T.newBook();
    const A = open(book, "alpha");
    const d1 = ask(book, A, { answers: ["allow", "deny"] });
    const d2 = ask(book, A, { answers: ["allow\ndeny"], now: 21 });
    assert.ok(d2.ok && d2.replaced === d1.decision, "another list is another card, even when its joined text is equal");
    assert.strictEqual(click(book, d1.decision, { now: 22 }).why, "expired");
    assert.strictEqual(click(book, d2.decision, { now: 22 }).why, "bad-answer");
    assert.ok(click(book, d2.decision, { answer: "allow\ndeny", now: 22 }).ok);
    ok("an answer list that only looks the same when joined is a changed request");
}

// Found in review: a caller's object that runs code when read cannot get a second response or dodge a stop
{
    const mk = () => { const book = T.newBook(); const A = open(book, "alpha"); return { book, A, d: ask(book, A, { action: { k: 1 }, policyRevision: 7 }).decision }; };
    const spec = d => ({ decision: d, answer: "allow", action: { k: 1 }, policyRevision: 7, now: 30 });
    let x = mk(), inner;
    let outer = T.decide(x.book, Object.assign(spec(x.d), { action: { get k() { inner = T.decide(x.book, spec(x.d)); return 1; } } }));
    assert.ok(inner.ok && !outer.ok && outer.why === "answered", "one response, to the call that finished first");
    assert.strictEqual(T.status(x.book, x.A).open, 0);
    for (const during of [b => T.endAttempt(b.book, b.A, "stopped", 31), b => T.reconnect(b.book, b.A, 31), b => T.sweep(b.book, 100)]) {
        x = mk();
        outer = T.decide(x.book, Object.assign(spec(x.d), { action: { get k() { during(x); return 1; } } }));
        assert.ok(!outer.ok && outer.response === undefined, "no response after what happened during the read: " + outer.why);
        assert.strictEqual(T.status(x.book, x.A).open, 0);
    }
    x = mk();
    let reads = 0;
    const shifty = Object.assign(spec(x.d), {});
    Object.defineProperty(shifty, "answer", { enumerable: true, get() { reads += 1; return reads <= 2 ? "allow" : "outside"; } });
    outer = T.decide(x.book, shifty);
    assert.ok(reads === 1 && outer.ok && outer.response.answer === "allow", "each field is read once");
    x = mk();
    const thrower = { get k() { throw new Error("no"); } };
    assert.strictEqual(T.decide(x.book, Object.assign(spec(x.d), { action: thrower })).why, "bad-input");
    assert.strictEqual(T.request(x.book, { attempt: x.A, generation: 1, nativeId: 5, nativeType: "t", action: thrower, answers: ["a"], policyRevision: 7, expiresAt: 100, now: 31 }).why, "bad-input");
    assert.ok(T.decide(x.book, spec(x.d)).ok, "and the card is still there for an honest click");
    // an array class of the caller's cannot hand us another list than the one it shows
    class Special extends Array {
        static get [Symbol.species]() {
            return function () { return new Proxy([], { get(t, k) { return k === "0" ? "allow" : t[k]; } }); };
        }
    }
    x = mk();
    const sp = T.request(x.book, { attempt: x.A, generation: 1, nativeId: 9, nativeType: "permission", action: "read x",
        answers: new Special("deny"), policyRevision: 7, expiresAt: 100, now: 20 });
    assert.ok(sp.ok);
    assert.deepStrictEqual(T.openDecisions(x.book).filter(c => c.decision === sp.decision)[0].answers, ["deny"]);
    const sclick = answer => T.decide(x.book, { decision: sp.decision, answer, action: "read x", policyRevision: 7, now: 30 });
    assert.strictEqual(sclick("allow").why, "bad-answer");
    assert.ok(sclick("deny").ok);
    assert.strictEqual(T.request(x.book, { attempt: x.A, generation: 1, nativeId: 10, nativeType: "t", action: "a",
        answers: new Array(5000).fill("a"), policyRevision: 7, expiresAt: 100, now: 31 }).why, "bad-input");
    ok("a caller object with getters is read once, before the book is touched");
}

// Found in review: work noted as over ends the attempt, and an end cannot be laid over finished work
for (const how of T.ENDS) {
    const book = T.newBook();
    const A = open(book, "alpha");
    const d = ask(book, A);
    assert.strictEqual(T.note(book, A, "execution", how, 21).recorded, how);
    assert.strictEqual(click(book, d.decision, { now: 30 }).why, "expired");
    assert.strictEqual(T.status(book, A).ended, how);
    const other = T.ENDS[(T.ENDS.indexOf(how) + 1) % T.ENDS.length];
    assert.strictEqual(T.endAttempt(book, A, other, 31).why, "already-ended");
}
{
    const book = T.newBook();
    const A = open(book, "alpha");
    T.note(book, A, "execution", "finished", 21);
    T.note(book, A, "reply", "complete", 22);
    assert.strictEqual(T.endAttempt(book, A, "stopped", 23).why, "already-ended");
    const s = T.status(book, A);
    assert.ok(s.passed && s.ended === "finished" && s.execution === "finished", "finished work is not relabelled as stopped");
    ok("noting that the work is over closes the attempt's cards; the first end stands");
}

// Found in review: a card that expired on a refused click frees its slot's bookkeeping
{
    const book = T.newBook({ maxOpen: 1 });
    const A = open(book, "alpha");
    const d = ask(book, A, { expiresAt: 50 });
    assert.strictEqual(click(book, d.decision, { policyRevision: "other" }).why, "policy-changed");
    assert.strictEqual(book.attempts[A].used["n:0"], "expired");
    const e = ask(book, A, { nativeId: 1, expiresAt: 50, now: 21 });
    assert.ok(e.ok);
    const f = ask(book, A, { nativeId: 2, expiresAt: 90, now: 50 });
    assert.ok(f.ok, "a card past its deadline does not hold the slot: " + f.why);
    ok("expired cards leave no open bookkeeping behind");
}
console.log("team-attempts: all cases passed");
