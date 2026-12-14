// An unsent draft has no answer link. Exercise its own preview without any provider.
const assert = require("assert").strict;
const fs = require("fs");
const file = __dirname + "/../../../dots/.config/quickshell/ii/services/team/plan.js";
const code = fs.readFileSync(file, "utf8").replace(/^\.pragma library/, "");
const make = new Function(code + "\nreturn pairPlanner;")();
const planner = make("drawer");
const route = id => ({
    providerId: id, model: "model-" + id, endpoint: "https://" + id + ".invalid/v1", account: "slot-" + id,
    accountRevision: 1, qualified: true, available: true
});
const draft = () => ({
    chat: "chat-1", revision: 1, epoch: "epoch-1", policy: { review: true, ai: 1, revision: 1 },
    question: "  Câu hỏi 🔎\n", evidence: ["A\n````\nB", "chosen"], routes: [route("left"), route("right")]
});
const d = draft();
d.answer = "private";
Object.defineProperty(d.routes[0], "key", { get() { throw Error("read a credential"); } });
const p = planner.preview(d);
assert(p.ok);
const [left, right] = p.assignments;
assert.equal(left.text, right.text);
assert(left.text.includes(d.question) && d.evidence.every(e => left.text.includes(e)));
assert(!JSON.stringify(p).includes("private"));
assert(Object.isFrozen(left) && Object.isFrozen(left.route) && Object.isFrozen(p.assignments));
const second = make("other");
const other = second.preview(d);
assert(!planner.confirm(other.id, d).ok && !second.cancel(p.id));
assert.deepEqual(planner.confirm(JSON.parse(JSON.stringify(p)).id, d).assignments, p.assignments);
assert(!planner.confirm(p.id, d).ok);
console.log("ok: two identical frozen texts, no previous answer or key, confirmed once");

for (const question of ["", " ", "/clear", " \t//new", "\n /terminal", "Q\0", "\ud800", "a".repeat(262144)])
    assert(!planner.preview({ ...draft(), question }).ok);
for (const evidence of [[""], ["\udc00"], [false], new Array(1), Array(17).fill("a"), ["x".repeat(262144)]])
    assert(!planner.preview({ ...draft(), evidence }).ok);
for (const routes of [[], [route("a")], [route("a"), route("a")], [route("a"), route("b"), route("c")],
    [route("a"), null], [route("a"), { ...route("b"), endpoint: route("a").endpoint }]])
    assert(!planner.preview({ ...draft(), routes }).ok);
for (const change of [{qualified:false}, {available:false}, {account:""}, {accountRevision:-1}, {model:""}, {endpoint:""}]) {
    const r = draft();
    Object.assign(r.routes[1], change);
    assert(!planner.preview(r).ok);
}
console.log("ok: no commands, ill-formed strings, oversized briefs, duplicate or missing destinations");

for (const edit of [
    r => r.revision++, r => r.chat += "x", r => r.epoch += "x", r => r.question += " ",
    r => r.evidence.reverse(), r => r.evidence[1] += "x", r => r.policy.review = false,
    r => r.policy.ai = 0, r => r.policy.ai = 2, r => r.policy.revision++, r => r.routes.reverse(),
    r => r.routes[0].accountRevision++, r => r.routes[1].accountRevision++, r => r.routes[1].available = false,
    r => r.routes[1].qualified = false, r => r.routes[0].endpoint += "/x", r => r.routes[1].model += "x",
    r => r.routes[1].account += "x", r => r.routes[0].providerId += "x"
]) {
    const r = draft(), shown = planner.preview(r);
    edit(r);
    assert(!planner.confirm(shown.id, r).ok, String(edit));
    assert(!planner.confirm(shown.id, draft()).ok, "a refusal consumes that preview");
}
const a = planner.preview(d), b = planner.preview(d);
assert(!planner.cancel(a.id) && !planner.confirm(a.id, d).ok);
assert(planner.cancel(b.id) && !planner.confirm(b.id, d).ok);
const c = planner.preview(d);
assert(!planner.preview(null).ok && !planner.confirm(c.id, d).ok);
console.log("ok: stale, cancelled and replaced previews cannot authorize either side");

// Split review: the same text to review, a different check and evidence subset each
const sd = () => ({ ...draft(), evidence: ["LEFT", "RIGHT", "BOTH", "NOBODY"], split: { checks: ["errors", "gaps"], subsets: [[0, 2], [1, 2]] } });
const sp = planner.preview(sd());
assert(sp.ok && sp.kind === "split" && planner.preview(draft()).kind === "ask-both");
const again = planner.preview(sd());
const [one, two] = again.assignments;
const baseOf = t => t.slice(t.indexOf("Text to review:")).split("\nEvidence ")[0];
assert(one.text !== two.text && baseOf(one.text) === baseOf(two.text) && baseOf(one.text).includes(sd().question));
assert(one.check === "errors" && two.check === "gaps" && one.route.providerId === "left" && two.route.providerId === "right");
assert(one.text.includes("LEFT") && one.text.includes("BOTH") && !one.text.includes("RIGHT") && !one.text.includes("NOBODY"));
assert(two.text.includes("RIGHT") && two.text.includes("BOTH") && !two.text.includes("LEFT") && !two.text.includes("NOBODY"));
assert(one.text.includes("Evidence 2 of 2:") && !one.text.includes("of 4"), "a reviewer is not told how much the other got");
assert(one.text.includes("what is wrong") && !one.text.includes("what is missing") && two.text.includes("what is missing"));
assert(Object.isFrozen(one) && Object.isFrozen(one.evidence) && Object.isFrozen(again.assignments));
assert.deepEqual(planner.confirm(again.id, sd()).assignments, again.assignments);
console.log("ok: split: one base, two checks, each reviewer its own evidence only");

for (const split of [
    {}, [], "errors", 1, { checks: ["errors", "gaps"] }, { subsets: [[], []] },
    { checks: ["errors", "errors"], subsets: [[], []] }, { checks: ["gaps", "gaps"], subsets: [[], []] },
    { checks: ["errors"], subsets: [[], []] }, { checks: ["errors", "gaps", "errors"], subsets: [[], [], []] },
    { checks: ["errors", "style"], subsets: [[], []] }, { checks: ["", "gaps"], subsets: [[], []] },
    { checks: ["constructor", "gaps"], subsets: [[], []] }, { checks: ["toString", "errors"], subsets: [[], []] },
    { checks: [null, "gaps"], subsets: [[], []] }, { checks: ["errors", "gaps"], subsets: [[], null] },
    { checks: ["errors", "gaps"], subsets: [[4], []] }, { checks: ["errors", "gaps"], subsets: [[-1], []] },
    { checks: ["errors", "gaps"], subsets: [[1.5], []] }, { checks: ["errors", "gaps"], subsets: [["0"], []] },
    { checks: ["errors", "gaps"], subsets: [[0, 0], []] }, { checks: ["errors", "gaps"], subsets: [[2, 0], []] },
    { checks: ["errors", "gaps"], subsets: [[0]] }, { checks: ["errors", "gaps"], subsets: [[0, 1, 2, 3, 3], []] }
]) {
    const r = planner.preview({ ...sd(), split });
    assert(!r.ok && r.assignments === undefined, JSON.stringify(split));
}
console.log("ok: split: a malformed assignment is refused, never turned into an Ask both");

for (const edit of [
    r => r.split.checks.reverse(), r => r.split.subsets.reverse(), r => r.split.subsets[0].pop(),
    r => r.split.subsets[1].push(3), r => delete r.split, r => r.question += " ", r => r.evidence[2] += "x",
    r => r.evidence[3] += "x", r => r.routes.reverse(), r => r.routes[1].accountRevision++
]) {
    const r = sd(), shown = planner.preview(r);
    edit(r);
    assert(!planner.confirm(shown.id, r).ok, String(edit));
}
const plain = draft(), plainShown = planner.preview(plain);
plain.split = sd().split;
assert(!planner.confirm(plainShown.id, plain).ok);
const empty = planner.preview({ ...draft(), evidence: [], split: { checks: ["gaps", "errors"], subsets: [[], []] } });
assert(empty.ok && empty.assignments[0].check === "gaps" && !empty.assignments[0].text.includes("Evidence"));
console.log("ok: split: a preview is confirmed only as it was shown; an Ask both cannot be confirmed as a split, or the reverse");
