.pragma library

// caelestia4: what is drawn on a screenshot (ShotEditor.qml): the list of drawings with undo, and their geometry. No Qt
// objects, so tools/tests/shot-edit runs it in node. All numbers are pixels of the picture, whatever the monitor's scale.
// A drawing: {id, type, color, width, unit, ...}, unit is how many pixels one unit on the screen had, and
//   arrow, mark   a, b: {x, y}, its two ends (mark is the highlighter: one straight band, since a see-through line that
//                 crosses itself would be darker there)
//   pen           points: [{x, y}, ...]
//   box, hide     rect: {x, y, w, h}; hide also has seed
//   step          at: {x, y}, the middle of a circle with a number, which is not kept: see stepNumber
//   text          at: {x, y}, the top left corner; text; wrap, the width of its lines; size: {w, h}, what it takes

const STEPS = 100; // how many can be undone
const SMALLEST = 3; // a click that slipped, not a drawing
const PEN_GAP = 1.5;
const BLOCKS = 400;

function clamp(v, lo, hi) {
    return Math.min(Math.max(v, lo), Math.max(lo, hi));
}

// ops: the drawings, the last one on top. They and the lists are never changed in place, so undo only keeps old lists
function empty() {
    return { ops: [], undo: [], redo: [] };
}

function change(state, ops) {
    return { ops, undo: [...state.undo, state.ops].slice(-STEPS), redo: [] };
}

function commit(state, op) {
    return change(state, [...state.ops, op]);
}

function remove(state, id) {
    return change(state, state.ops.filter(o => o.id !== id));
}

// The drawing with op's id becomes op
function replace(state, op) {
    return change(state, state.ops.map(o => o.id === op.id ? op : o));
}

function undo(state) {
    const last = state.undo.length - 1;
    return last < 0 ? state : { ops: state.undo[last], undo: state.undo.slice(0, last), redo: [...state.redo, state.ops] };
}

function redo(state) {
    const last = state.redo.length - 1;
    return last < 0 ? state : { ops: state.redo[last], undo: [...state.undo, state.ops], redo: state.redo.slice(0, last) };
}

function find(ops, id) {
    return ops.find(o => o.id === id) ?? null;
}

// The rectangle between two corners, in whichever order
function span(a, b) {
    return { x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(a.x - b.x), h: Math.abs(a.y - b.y) };
}

// The part of a rectangle that is in the picture
function within(rect, width, height) {
    const x = clamp(rect.x, 0, width);
    const y = clamp(rect.y, 0, height);
    return { x, y, w: clamp(rect.x + rect.w, 0, width) - x, h: clamp(rect.y + rect.h, 0, height) - y };
}

// With Shift: where the other end goes. A square for box and hide, else the nearest of eight directions
function constrain(type, a, b) {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    if (type === "box" || type === "hide") {
        const side = Math.max(Math.abs(dx), Math.abs(dy));
        return { x: a.x + (dx < 0 ? -side : side), y: a.y + (dy < 0 ? -side : side) };
    }
    const turn = Math.round(Math.atan2(dy, dx) / (Math.PI / 4)) * Math.PI / 4;
    const far = dx * Math.cos(turn) + dy * Math.sin(turn);
    return { x: a.x + far * Math.cos(turn), y: a.y + far * Math.sin(turn) };
}

// A new drawing from the path of the pointer, or null while there is nothing to see. path: the points it went through;
// straight: Shift is down; picture: {w, h}
function make(type, path, straight, picture, more) {
    const a = path[0];
    const b = straight ? constrain(type, a, path[path.length - 1]) : path[path.length - 1];
    const op = Object.assign({ type }, more);
    if (type === "pen") {
        op.points = straight ? [a, b] : thin(path);
        const far = p => Math.hypot(p.x - a.x, p.y - a.y);
        return op.points.some(p => far(p) >= SMALLEST) ? op : null;
    }
    if (type === "box" || type === "hide") {
        const rect = span(a, b);
        if (Math.max(rect.w, rect.h) < SMALLEST)
            return null;
        op.rect = snapOut(rect, picture.w, picture.h);
        return op.rect.w > 0 && op.rect.h > 0 ? op : null;
    }
    if (type === "step") {
        op.at = b;
        return op;
    }
    op.a = a;
    op.b = b;
    return Math.hypot(b.x - a.x, b.y - a.y) >= SMALLEST ? op : null;
}

// A pen line without the points that are too close to the one before to show. The last one stays: it is where it ends
function thin(points) {
    const out = [];
    points.forEach((p, i) => {
        const before = out[out.length - 1];
        if (!before || i === points.length - 1 || Math.hypot(p.x - before.x, p.y - before.y) >= PEN_GAP)
            out.push(p);
    });
    return out;
}

// The head of an arrow from a to b, and where its line ends, inside the head
function arrowHead(a, b, width) {
    const length = Math.hypot(b.x - a.x, b.y - a.y) || 1;
    const ux = (b.x - a.x) / length;
    const uy = (b.y - a.y) / length;
    const long = Math.min(width * 4 + 8, length);
    const half = long * 0.5;
    const foot = { x: b.x - ux * long, y: b.y - uy * long };
    return {
        tip: b,
        left: { x: foot.x - uy * half, y: foot.y + ux * half },
        right: { x: foot.x + uy * half, y: foot.y - ux * half },
        neck: { x: b.x - ux * long * 0.8, y: b.y - uy * long * 0.8 }
    };
}

// Whole pixels, always outward: hide covers every pixel it touches. Cut to the picture
function snapOut(rect, width, height) {
    const x = Math.floor(rect.x);
    const y = Math.floor(rect.y);
    return within({ x, y, w: Math.ceil(rect.x + rect.w) - x, h: Math.ceil(rect.y + rect.h) - y }, width, height);
}

// The number in a step: its place among the steps. So after one is removed there is no gap. draft: one that isn't in
// the list yet
function stepNumber(ops, id) {
    const steps = ops.filter(o => o.type === "step");
    const at = steps.findIndex(o => o.id === id);
    return (at < 0 ? steps.length : at) + 1;
}

function stepRadius(op) {
    return op.width * 1.75 + op.unit * 8;
}

function textPixels(op) {
    return Math.round(op.width * 3 + op.unit * 10);
}

// Black or white, whichever can be read on a colour, "#rrggbb"
function readableOn(color) {
    const part = at => Math.pow(parseInt(color.slice(at, at + 2), 16) / 255, 2.2);
    return 0.2126 * part(1) + 0.7152 * part(3) + 0.0722 * part(5) > 0.3 ? "#000000" : "#ffffff";
}

// The drawing somewhere else, by whole pixels. Hide stays all in the picture: a part outside would cover nothing
function moved(op, dx, dy, picture) {
    const by = p => ({ x: p.x + dx, y: p.y + dy });
    dx = Math.round(dx);
    dy = Math.round(dy);
    const to = Object.assign({}, op);
    if (op.rect) {
        if (op.type === "hide") {
            dx = clamp(dx, -op.rect.x, picture.w - op.rect.x - op.rect.w);
            dy = clamp(dy, -op.rect.y, picture.h - op.rect.y - op.rect.h);
        }
        to.rect = Object.assign({}, op.rect, by(op.rect));
    }
    if (op.at)
        to.at = by(op.at);
    if (op.points)
        to.points = op.points.map(by);
    if (op.a) {
        to.a = by(op.a);
        to.b = by(op.b);
    }
    return to;
}

// How far a point is from the line between two others
function away(p, a, b) {
    const length = (b.x - a.x) ** 2 + (b.y - a.y) ** 2;
    const t = length === 0 ? 0 : clamp(((p.x - a.x) * (b.x - a.x) + (p.y - a.y) * (b.y - a.y)) / length, 0, 1);
    return Math.hypot(p.x - a.x - t * (b.x - a.x), p.y - a.y - t * (b.y - a.y));
}

function inside(p, rect, more) {
    return p.x >= rect.x - more && p.x <= rect.x + rect.w + more && p.y >= rect.y - more && p.y <= rect.y + rect.h + more;
}

// Whether a click there means this drawing: a little beside a thin line too. A box is only its line, so that what is in it
// can be reached
function touches(op, p) {
    const near = Math.max(op.width / 2, op.unit * 6);
    switch (op.type) {
    case "arrow":
        return away(p, op.a, op.b) <= Math.max(near, op.width * 2);
    case "mark":
        return away(p, op.a, op.b) <= Math.max(near, op.width * 2.5);
    case "pen":
        return op.points.some((q, i) => away(p, op.points[Math.max(0, i - 1)], q) <= near);
    case "box":
        return inside(p, op.rect, near) && !inside(p, op.rect, -near - op.width / 2);
    case "hide":
        return inside(p, op.rect, 0);
    case "step":
        return Math.hypot(p.x - op.at.x, p.y - op.at.y) <= Math.max(stepRadius(op), near);
    case "text":
        return inside(p, { x: op.at.x, y: op.at.y, w: op.size.w, h: op.size.h }, near);
    }
    return false;
}

// The drawing at a point, the one on top first, or null
function hit(ops, p) {
    for (let i = ops.length - 1; i >= 0; i--)
        if (touches(ops[i], p))
            return ops[i];
    return null;
}

// The rectangle around a drawing
function bounds(op) {
    if (op.rect)
        return op.rect;
    if (op.type === "text")
        return { x: op.at.x, y: op.at.y, w: op.size.w, h: op.size.h };
    const points = op.points ?? (op.at ? [op.at] : [op.a, op.b]);
    const more = op.type === "step" ? stepRadius(op) : op.type === "mark" ? op.width * 2.5 : op.type === "arrow" ? op.width * 2 : op.width / 2;
    const xs = points.map(p => p.x);
    const ys = points.map(p => p.y);
    const x = Math.min(...xs) - more;
    const y = Math.min(...ys) - more;
    return { x, y, w: Math.max(...xs) + more - x, h: Math.max(...ys) + more - y };
}

// The blocks that hide covers a rectangle with, at most BLOCKS, leaving no gap: {x, y, w, h, c}, c is which colour.
// c comes from the seed alone. It must never depend on the picture: a mosaic made of what is under it can be worked back
function blocks(rect, colours, seed) {
    let side = Math.max(8, Math.ceil(Math.sqrt(rect.w * rect.h / BLOCKS)));
    while (Math.ceil(rect.w / side) * Math.ceil(rect.h / side) > BLOCKS)
        side++;
    let state = seed >>> 0;
    const random = () => { // mulberry32
        state = state + 0x6D2B79F5 | 0;
        let t = Math.imul(state ^ state >>> 15, 1 | state);
        t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
        return ((t ^ t >>> 14) >>> 0) / 4294967296;
    };
    const out = [];
    for (let y = 0; y < rect.h; y += side)
        for (let x = 0; x < rect.w; x += side)
            out.push({ x, y, w: Math.min(side, rect.w - x), h: Math.min(side, rect.h - y), c: Math.floor(random() * colours) });
    return out;
}

// {x, y}: the toolbar under the selection, else above it, else inside it at the bottom, and never off the screen
function toolbarPlace(rect, barW, barH, gap, screen) {
    let y = rect.y + rect.h + gap;
    if (y + barH > screen.h)
        y = rect.y - gap - barH;
    if (y < 0)
        y = Math.min(rect.y + rect.h, screen.h) - gap - barH;
    return { x: clamp(rect.x + (rect.w - barW) / 2, 0, screen.w - barW), y: clamp(y, 0, screen.h - barH) };
}
