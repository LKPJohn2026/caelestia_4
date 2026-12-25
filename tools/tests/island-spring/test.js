#!/usr/bin/env node
// caelestia4: see run.sh. Prints "ok: ..." lines; exits non-zero on the first failure
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const BAR = path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/end4pc/bar");
const src = fs.readFileSync(path.join(BAR, "spring.js"), "utf8");
assert.ok(/^\/\/.*\n\.pragma library\n/.test(src), "spring.js is a .pragma library");
const Spring = new Function(src.replace(/^\.pragma library$/m, "") + "\nreturn { step, settled };")();
const ok = name => console.log("ok: " + name);

// The two motions as IslandMorph.qml asks for them
const morph = fs.readFileSync(path.join(BAR, "IslandMorph.qml"), "utf8");
const motion = fades => {
  const m = new RegExp(`root\\.move\\(${fades}, ([\\d.]+), ([\\d.]+), ([\\d.]+)\\)`).exec(morph);
  assert.ok(m, `IslandMorph.qml: no root.move(${fades}, ...)`);
  return { to: +m[1], response: +m[2], zeta: +m[3] };
};
const open = motion("openAnim"), close = motion("closeAnim");
assert.deepStrictEqual([open.to, close.to], [1, 0]);

// Runs `seconds` of a motion from {x, v} in steps of 1/hz, giving every state on the way
const run = (from, m, hz, seconds) => {
  const out = [from];
  for (let i = 0; i < Math.round(seconds * hz); i++) {
    const s = out[out.length - 1];
    out.push(Spring.step(s.x, s.v, m.to, m.response, m.zeta, 1 / hz));
  }
  return out;
};
const last = a => a[a.length - 1];
const pill = { x: 0, v: 0 }, card = { x: 1, v: 0 };

for (const [m, from] of [[open, pill], [close, card]]) {
  const ends = [60, 120, 165, 240].map(hz => last(run(from, m, hz, 0.2)));
  for (const e of ends)
    assert.ok(Math.abs(e.x - ends[0].x) < 1e-9 && Math.abs(e.v - ends[0].v) < 1e-7, JSON.stringify(ends));
  // and the speed it says it has is the one it moves with
  const a = Spring.step(from.x, from.v, m.to, m.response, m.zeta, 0.05);
  const b = Spring.step(a.x, a.v, m.to, m.response, m.zeta, 1e-6);
  assert.ok(Math.abs((b.x - a.x) / 1e-6 - a.v) < 1e-3, "speed");
}
ok("the same path at 60, 120, 165 and 240 steps a second");

const rise = run(pill, open, 1000, 1);
const over = Math.max(...rise.map(s => s.x)) - 1;
assert.ok(over > 0.005 && over < 0.02, `overshoot ${over}`);
const rest = states => states.findIndex(s => Spring.settled(s.x, s.v, last(states).x > 0.5 ? 1 : 0, 0.002));
assert.ok(rest(rise) > 250 && rest(rise) < 420, `open after ${rest(rise)} ms`);
ok(`opening passes the card by ${(over * 100).toFixed(1)} % and rests after ${rest(rise)} ms`);

const fall = run(card, close, 1000, 1);
assert.ok(fall.every((s, i) => s.x >= 0 && (i === 0 || s.x <= fall[i - 1].x)));
assert.ok(rest(fall) > 200 && rest(fall) < 330, `closed after ${rest(fall)} ms`);
ok(`closing only shrinks, never past the pill, and rests after ${rest(fall)} ms`);

const half = rise[80];
const turned = run(half, close, 1000, 1);
assert.strictEqual(turned[0].v, half.v);
assert.ok(half.v > 5 && Math.abs(Spring.step(half.x, half.v, 0, close.response, close.zeta, 1e-4).v - half.v) < half.v * 0.03, "speed after the turn");
const top = Math.max(...turned.map(s => s.x));
assert.ok(top > half.x + 0.01 && top < 1.03, `top ${top}`);
assert.ok(Math.abs(last(turned).x) < 0.002);
ok("turned round after 80 ms it runs on for a moment, then goes back");

for (const m of [open, close])
  for (const from of [pill, card, { x: 0.5, v: 40 }, { x: 0.5, v: -40 }, { x: 1.03, v: 0 }])
    for (const dt of [1 / 240, 1 / 60, 0.05, 1, 100]) {
      let s = from, n = 0;
      while (!Spring.settled(s.x, s.v, m.to, 0.002) && n++ < 5000)
        s = Spring.step(s.x, s.v, m.to, m.response, m.zeta, dt);
      assert.ok(n < 5000 && Number.isFinite(s.x), `never rests: ${JSON.stringify([m, from, dt])}`);
    }
ok("it always comes to rest, at any speed and also from a step of a second or more");
assert.ok(!Spring.settled(1, 3, 1, 0.002) && !Spring.settled(1.01, 0, 1, 0.002) && Spring.settled(1.001, 0.01, 1, 0.002));
ok("passing the target quickly isn't being there");
