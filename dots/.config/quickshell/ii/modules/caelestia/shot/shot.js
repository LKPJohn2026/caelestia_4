.pragma library

// caelestia4: what is drawn on a screenshot (ShotEditor.qml): the list of drawings with undo, and their geometry. No Qt
// objects, so tools/tests/shot-edit runs it in node. All numbers are pixels of the picture, whatever the monitor's scale.
// A drawing: {id, type, color, width, ...} and
//   arrow, mark   a, b: {x, y}, its two ends (mark is the highlighter: one straight band, since a see-through line that
//                 crosses itself would be darker there)
//   pen           points: [{x, y}, ...]
//   box, hide     rect: {x, y, w, h}; hide also has seed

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
