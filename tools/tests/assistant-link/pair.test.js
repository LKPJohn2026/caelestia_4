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
