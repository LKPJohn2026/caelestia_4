// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DynamicIsland.qml (what its width moves by); caelestia4 changes: new helper: one step of a damped spring in place of a curve
.pragma library
// caelestia4: one step of a damped spring, without Qt, so that node can test it (tools/tests/island-spring).
// SpringValue.qml moves the dynamic island with it

// Where a value `x` that moves at `v` per second is `dt` seconds later, pulled to `target`: {x, v}. `response` is the
// spring's own period in seconds (smaller is faster); `zeta` its damping: 1 comes in without passing the target, a
// little less passes it once. This is the exact solution and not a sum of small steps, so the path is the same whatever
// the screen's refresh rate, and a late frame can't throw it off
function step(x, v, target, response, zeta, dt) {
    const w = 2 * Math.PI / response;
    const d = x - target;
    if (zeta >= 1) { // (critical; more damping than that is not used here)
        const c = v + w * d;
        const e = Math.exp(-w * dt);
        return { x: target + (d + c * dt) * e, v: (v - w * c * dt) * e };
    }
    const wd = w * Math.sqrt(1 - zeta * zeta);
    const b = (v + zeta * w * d) / wd;
    const e = Math.exp(-zeta * w * dt);
    const cos = Math.cos(wd * dt);
    const sin = Math.sin(wd * dt);
    return { x: target + (d * cos + b * sin) * e, v: (v * cos - (d * wd + zeta * w * b) * sin) * e };
}

// Whether it has arrived: closer than `epsilon` and hardly moving any more
function settled(x, v, target, epsilon) {
    return Math.abs(x - target) < epsilon && Math.abs(v) < epsilon * 25;
}
