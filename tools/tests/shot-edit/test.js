#!/usr/bin/env node
// caelestia4: shot.js on made-up drawings. Prints "ok: ..." lines; exits non-zero on the first failure.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const src = fs.readFileSync(path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/shot/shot.js"), "utf8");
assert.ok(src.startsWith(".pragma library\n"), "shot.js is a .pragma library");
const names = [...src.matchAll(/^function (\w+)/gm)].map(m => m[1]);
const S = new Function(src.replace(/^\.pragma library\s*/, "") + `\nreturn { STEPS, BLOCKS, ${names.join(", ")} };`)();
const ok = name => console.log("ok: " + name);
const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-6, `${a} is not ${b}`);
const at = (x, y) => ({ x, y });
const ids = state => state.ops.map(o => o.id).join("");
const freeze = o => {
    for (const v of Object.values(o))
        if (v && typeof v === "object")
            freeze(v);
    return Object.freeze(o);
};
const picture = { w: 200, h: 100 };

// Every type, frozen: a change in place would throw
const each = ["arrow", "mark", "pen", "box", "hide", "step"].map((type, i) =>
    freeze(S.make(type, [at(10, 10), at(30, 20), at(60, 50)], false, picture, { id: i + 1, color: "#e53935", width: 4, unit: 1, seed: 7 })));
each.push(freeze({ id: 7, type: "text", at: at(20, 30), text: "a", wrap: 100, size: { w: 50, h: 20 }, color: "#e53935", width: 4, unit: 1 }));
let state = S.empty();
for (const op of each)
    state = freeze(S.commit(state, op));
assert.strictEqual(ids(state), "1234567");
for (let i = 6; i >= 0; i--) {
    state = freeze(S.undo(state));
    assert.strictEqual(ids(state), "1234567".slice(0, i));
}
assert.strictEqual(S.undo(state), state);
for (let i = 1; i <= 7; i++)
    state = freeze(S.redo(state));
assert.strictEqual(ids(state), "1234567");
assert.strictEqual(S.redo(state), state);
assert.deepStrictEqual(state.ops, each);
ok("undo and redo over every type, nothing changed in place");
state = S.commit(S.undo(S.undo(state)), { ...each[0], id: 9 });
assert.strictEqual(ids(state), "123459");
assert.strictEqual(S.redo(state), state);
assert.strictEqual(ids(S.undo(state)), "12345");
ok("a new drawing clears redo");
for (let i = 0; i < 300; i++)
    state = S.commit(state, { ...each[0], id: 100 + i });
assert.strictEqual(state.undo.length, S.STEPS);
ok("a limit on what is kept");
assert.strictEqual(S.find(each, 3), each[2]);
assert.strictEqual(S.find(each, 99), null);

for (const type of ["arrow", "mark", "pen", "box", "hide"]) {
    assert.strictEqual(S.make(type, [at(10, 10), at(11, 11)], false, picture, {}), null);
    assert.strictEqual(S.make(type, [at(10, 10)], false, picture, {}), null);
}
assert.ok(S.make("pen", [at(10, 10), at(30, 10), at(10, 10)], false, picture, {}), "a pen line that ends where it began");
assert.strictEqual(S.make("hide", [at(210, 110), at(260, 160)], false, picture, {}), null);
ok("a slip of the hand is no drawing");
assert.deepStrictEqual(S.make("step", [at(10, 12)], false, picture, {}).at, at(10, 12));
ok("but a click is a numbered step");

// Steps: 1 2 3 with other drawings between them
const steps = [each[0], { ...each[5], id: 11 }, each[1], { ...each[5], id: 12 }, { ...each[5], id: 13 }];
state = steps.reduce(S.commit, S.empty());
const numbers = ops => ops.filter(o => o.type === "step").map(o => S.stepNumber(ops, o.id)).join("");
assert.strictEqual(numbers(state.ops), "123");
assert.strictEqual(S.stepNumber(state.ops, 0), 4, "the one being drawn");
state = S.remove(state, 11);
assert.strictEqual(numbers(state.ops), "12");
assert.strictEqual(S.stepNumber(state.ops, 13), 2);
state = S.undo(state);
assert.strictEqual(numbers(state.ops), "123");
ok("steps have no gap after one is removed, and undo brings it back");
state = S.replace(state, { ...each[5], id: 12, at: at(1, 1) });
assert.deepStrictEqual(state.ops.map(o => o.id), [1, 11, 2, 12, 13]);
assert.deepStrictEqual(S.find(state.ops, 12).at, at(1, 1));
assert.deepStrictEqual(S.find(S.undo(state).ops, 12).at, at(60, 50));
ok("a changed drawing keeps its place among the others");

// Moving, each type: what is around it moves with it
for (const op of each) {
    const before = S.bounds(op);
    const to = S.moved(op, 5.4, -3.6, picture);
    const after = S.bounds(to);
    near(after.x, before.x + 5); near(after.y, before.y - 4); near(after.w, before.w); near(after.h, before.h);
    assert.strictEqual(to.id, op.id);
}
const covering = each[4];
for (const [dx, dy] of [[500, 500], [-500, -500], [0.5, 0.49], [140, 0]]) {
    const r = S.moved(covering, dx, dy, picture).rect;
    assert.ok([r.x, r.y].every(Number.isInteger) && r.x >= 0 && r.y >= 0 && r.x + r.w <= picture.w && r.y + r.h <= picture.h);
    assert.deepStrictEqual([r.w, r.h], [covering.rect.w, covering.rect.h]);
}
ok("moved by whole pixels; hide stays in the picture, as large as it was");

const which = (ops, x, y) => S.hit(ops, at(x, y))?.type ?? null;
const make = (type, ...points) => S.make(type, points, false, picture, { color: "#000000", width: 4, unit: 1, id: 1 });
assert.strictEqual(which([make("arrow", at(10, 10), at(90, 10))], 50, 14), "arrow");
assert.strictEqual(which([make("arrow", at(10, 10), at(90, 10))], 50, 40), null);
assert.strictEqual(which([make("arrow", at(10, 10), at(90, 10))], 110, 10), null);
assert.strictEqual(which([make("mark", at(10, 10), at(90, 10))], 50, 19), "mark");
assert.strictEqual(which([make("pen", at(10, 10), at(50, 50), at(90, 10))], 70, 30), "pen");
assert.strictEqual(which([make("pen", at(10, 10), at(50, 50), at(90, 10))], 50, 10), null);
assert.strictEqual(which([make("box", at(10, 10), at(90, 90))], 12, 50), "box");
assert.strictEqual(which([make("box", at(10, 10), at(90, 90))], 50, 50), null);
assert.strictEqual(which([make("hide", at(10, 10), at(90, 90))], 50, 50), "hide");
assert.strictEqual(which([make("step", at(50, 50))], 60, 55), "step");
assert.strictEqual(which([each[6]], 69, 49), "text");
assert.strictEqual(which([each[6]], 90, 49), null);
const pile = [make("hide", at(10, 10), at(90, 90)), make("arrow", at(20, 50), at(80, 50)), make("step", at(50, 50))];
assert.deepStrictEqual([which(pile, 50, 50), which(pile, 25, 50), which(pile, 20, 20)], ["step", "arrow", "hide"]);
assert.strictEqual(which([], 1, 1), null);
ok("a click finds the drawing on top, beside a thin line too, and reaches through a box");

assert.deepStrictEqual(["#e53935", "#fdd835", "#43a047", "#1e88e5", "#ffffff", "#000000"].map(S.readableOn), ["#ffffff", "#000000", "#ffffff", "#ffffff", "#000000", "#ffffff"]);
ok("a number can be read on every colour");

assert.deepStrictEqual(S.constrain("box", at(10, 10), at(40, 30)), at(40, 40));
assert.deepStrictEqual(S.constrain("hide", at(50, 50), at(45, 20)), at(20, 20));
let end = S.constrain("arrow", at(0, 0), at(100, 5));
near(end.x, 100); near(end.y, 0);
end = S.constrain("mark", at(0, 0), at(-50, -60));
near(end.x, -55); near(end.y, -55);
end = S.constrain("arrow", at(10, 10), at(12, 90));
near(end.x, 10); near(end.y, 90);
assert.strictEqual(S.make("pen", [at(0, 0), at(20, 9), at(50, 2)], true, picture, {}).points.length, 2);
ok("Shift: squares, and lines in eight directions");

const line = Array.from({ length: 101 }, (_, i) => at(i * 0.5, 0));
const thinned = S.thin(line);
assert.ok(thinned.length < 40 && thinned.length > 30);
assert.deepStrictEqual([thinned[0], thinned[thinned.length - 1]], [line[0], line[100]]);
assert.deepStrictEqual(S.thin([at(1, 1)]), [at(1, 1)]);
ok("a pen line loses the points that don't show, never its ends");

const head = S.arrowHead(at(0, 0), at(100, 0), 4);
assert.deepStrictEqual(head.tip, at(100, 0));
near(head.left.x, 76); near(head.left.y, 12); near(head.right.y, -12);
assert.ok(head.neck.x < 100 && head.neck.x > head.left.x);
assert.ok(S.arrowHead(at(0, 0), at(6, 0), 20).left.x >= 0, "the head of a short arrow isn't longer than it");
ok("arrow heads");

// Hide: the pixels a rectangle touches, by looking at each of them
const covers = (r, asked) => {
    for (let y = 0; y < picture.h; y++)
        for (let x = 0; x < picture.w; x++) {
            const touched = x < asked.x + asked.w && x + 1 > asked.x && y < asked.y + asked.h && y + 1 > asked.y;
            const covered = x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;
            assert.ok(!touched || covered, `${x},${y} of ${JSON.stringify(asked)} is not covered by ${JSON.stringify(r)}`);
        }
};
for (const [x, y, w, h] of [[10, 10, 20, 20], [10.2, 10.7, 20.1, 20.9], [0.999, 0.001, 0.5, 0.5], [-5.5, -5.5, 20, 20], [190.5, 90.5, 50, 50], [-10, -10, 500, 500], [99.9999, 50, 0.0002, 1]]) {
    const r = S.snapOut({ x, y, w, h }, picture.w, picture.h);
    assert.ok([r.x, r.y, r.w, r.h].every(Number.isInteger));
    assert.ok(r.x >= 0 && r.y >= 0 && r.x + r.w <= picture.w && r.y + r.h <= picture.h);
    covers(r, { x, y, w, h });
}
const upward = S.make("hide", [at(60.5, 50.5), at(10.5, 10.5)], false, picture, { seed: 1 });
assert.deepStrictEqual(upward.rect, { x: 10, y: 10, w: 51, h: 41 });
ok("hide covers every pixel it touches, on whole pixels, inside the picture, drawn in any direction");

for (const [w, h] of [[1, 1], [7, 3], [8, 8], [100, 100], [161, 161], [3840, 2160], [5000, 3], [3, 5000], [401, 8], [7680, 4320]]) {
    const parts = S.blocks({ x: 5, y: 5, w, h }, 4, 42);
    assert.ok(parts.length <= 400, `${w}x${h}: ${parts.length}`);
    assert.strictEqual(parts.reduce((sum, b) => sum + b.w * b.h, 0), w * h);
    assert.ok(parts.every(b => b.x >= 0 && b.y >= 0 && b.x + b.w <= w && b.y + b.h <= h && b.w > 0 && b.h > 0 && [0, 1, 2, 3].includes(b.c)));
    assert.strictEqual(new Set(parts.map(b => `${b.x},${b.y}`)).size, parts.length);
}
const pattern = seed => S.blocks({ x: 0, y: 0, w: 300, h: 300 }, 4, seed).map(b => b.c).join("");
assert.strictEqual(pattern(1), pattern(1));
assert.notStrictEqual(pattern(1), pattern(2));
assert.ok([0, 1, 2, 3].every(c => pattern(1).split(String(c)).length > 20), "all four are used");
assert.strictEqual(S.blocks.length, 3, "blocks() is given the size, how many colours and the seed: nothing of the picture");
ok("at most 400 blocks that leave no gap, in an order that comes from the seed alone");

assert.deepStrictEqual(S.within({ x: -5, y: 5, w: 500, h: 20 }, 200, 100), { x: 0, y: 5, w: 200, h: 20 });

const screen = { w: 1000, h: 600 };
const place = r => S.toolbarPlace({ x: r[0], y: r[1], w: r[2], h: r[3] }, 500, 80, 10, screen);
assert.deepStrictEqual(place([300, 100, 200, 200]), at(150, 310));
assert.deepStrictEqual(place([300, 400, 200, 190]), at(150, 310));
assert.deepStrictEqual(place([300, 50, 200, 540]), at(150, 500));
assert.deepStrictEqual(place([0, 0, 1000, 600]), at(250, 510));
for (const r of [[0, 0, 5, 5], [995, 595, 5, 5], [0, 0, 5, 600], [995, 0, 5, 600], [0, 300, 1000, 1], [-20, -20, 1100, 700]]) {
    const p = place(r);
    assert.ok(p.x >= 0 && p.x + 500 <= 1000 && p.y >= 0 && p.y + 80 <= 600, `${r}: ${JSON.stringify(p)}`);
}
ok("the toolbar: under, above or in the selection, always on the screen");
