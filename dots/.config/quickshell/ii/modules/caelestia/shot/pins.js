.pragma library

// caelestia4: pictures pinned on the screen (Pins.qml): where they are, how large, how faded, and what is read back from
// the state file. No Qt objects, so tools/tests/pins runs it in node.
// A pin: {file, pxW, pxH, w, h, x, y, zoom, fade, through, dragged}. x and y are its top left corner in Hyprland's layout,
// across all screens; w and h its size there at zoom 1. A screen or an area: {x, y, w, h}, in the same coordinates.

const MAX = 20;
const ZOOM_MIN = 0.1;
const ZOOM_MAX = 5;
const SHORTEST = 32; // a pin made smaller than this couldn't be grabbed any more
const IN_REACH = 48; // this much of a pin stays on a screen
const FADES = [1, 0.75, 0.5, 0.25];
const FADE_MIN = 0.15;
const PLAIN_NAME = /^[A-Za-z0-9._-]+\.png$/;

function clamp(v, lo, hi) {
    return Math.min(Math.max(v, lo), Math.max(lo, hi));
}

function rect(pin) {
    return { x: pin.x, y: pin.y, w: pin.w * pin.zoom, h: pin.h * pin.zoom };
}

// The list with one more on top, or the same list when it is full
function add(list, pin) {
    return list.length >= MAX ? list : [...list, pin];
}

function remove(list, id) {
    return list.filter(p => p.pinId !== id);
}

// The last one is drawn on top
function raise(list, id) {
    const at = list.findIndex(p => p.pinId === id);
    return at < 0 || at === list.length - 1 ? list : [...list.slice(0, at), ...list.slice(at + 1), list[at]];
}

function zoomLimits(pin) {
    // A small picture may stay as small as it is: 1 is always allowed
    return { min: Math.min(1, Math.max(ZOOM_MIN, SHORTEST / Math.min(pin.w, pin.h))), max: ZOOM_MAX };
}

// {zoom, x, y}: larger or smaller by factor, with the point (gx, gy) of the picture staying where it is
function zoomAt(pin, factor, gx, gy) {
    const limits = zoomLimits(pin);
    const zoom = clamp(pin.zoom * factor, limits.min, limits.max);
    const by = zoom / pin.zoom;
    return { zoom, x: gx - (gx - pin.x) * by, y: gy - (gy - pin.y) * by };
}

// The next lower step, and from the lowest one back to the full picture
function nextFade(fade) {
    const next = FADES.find(f => f < fade - 0.001);
    return next === undefined ? FADES[0] : next;
}

function fadeBy(fade, step) {
    return Math.round(clamp(fade + step, FADE_MIN, 1) * 100) / 100;
}

function shared(a, b) {
    return {
        w: Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x),
        h: Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y)
    };
}

function onScreen(pin, screen) {
    const both = shared(rect(pin), screen);
    return both.w > 0 && both.h > 0;
}

// Whether a point of a pin is under another one, which takes the clicks there
function covered(list, id, x, y) {
    return list.slice(list.findIndex(p => p.pinId === id) + 1).some(p => {
        const r = rect(p);
        return !p.through && x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;
    });
}

// {x, y}: where the pin is when enough of it is on one of the screens, else the nearest place where that is so. Without
// a screen (all of them off for a moment) it stays
function clampTo(pin, screens) {
    const r = rect(pin);
    const needW = Math.min(IN_REACH, r.w);
    const needH = Math.min(IN_REACH, r.h);
    let best = { x: pin.x, y: pin.y };
    let least = Infinity;
    for (const s of screens) {
        const x = clamp(r.x, s.x + needW - r.w, s.x + s.w - needW);
        const y = clamp(r.y, s.y + needH - r.h, s.y + s.h - needH);
        const far = Math.hypot(x - r.x, y - r.y);
        if (far < least) {
            least = far;
            best = { x, y };
        }
    }
    return best;
}

// {x, y, zoom} for a picture that comes from no place on the screen: in its middle, and at most 90 % of it
function centred(size, screen) {
    const zoom = Math.min(1, screen.w * 0.9 / size.w, screen.h * 0.9 / size.h);
    return { zoom, x: screen.x + (screen.w - size.w * zoom) / 2, y: screen.y + (screen.h - size.h * zoom) / 2 };
}

// {x, y, inside}: a pin's buttons, in the coordinates of its screen (pin and screen: {x, y, w, h}). Inside the picture at
// the bottom when they fit there, else under it, or above it at the bottom of the screen. Never off the screen
function barPlace(pin, barW, barH, screen) {
    const inside = pin.w >= barW && pin.h >= barH * 2;
    const bottom = Math.min(pin.y + pin.h, screen.h);
    let y = inside ? bottom - barH : pin.y + pin.h;
    if (!inside && y + barH > screen.h)
        y = pin.y - barH;
    // The middle of the part that can be seen
    const middle = (Math.max(pin.x, 0) + Math.min(pin.x + pin.w, screen.w)) / 2;
    return { x: clamp(middle - barW / 2, 0, screen.w - barW), y: clamp(y, 0, screen.h - barH), inside };
}

function dump(list, hidden) {
    return JSON.stringify({
        hidden: hidden,
        pins: list.map(p => ({
            file: p.file, pxW: p.pxW, pxH: p.pxH, w: p.w, h: p.h, x: p.x, y: p.y, zoom: p.zoom, fade: p.fade, through: p.through
        }))
    });
}

// What dump wrote, valid pins only, whatever the file holds: a name in it becomes a path that is shown and removed
function parse(text) {
    let state;
    try {
        state = JSON.parse(text);
    } catch (e) {
        state = null;
    }
    const within = (v, lo, hi) => typeof v === "number" && v >= lo && v <= hi; // (NaN is neither)
    const names = new Set();
    const pins = [];
    for (const p of Array.isArray(state?.pins) ? state.pins : []) {
        if (pins.length >= MAX)
            break;
        if (typeof p?.file !== "string" || !PLAIN_NAME.test(p.file) || names.has(p.file))
            continue;
        if (![p.pxW, p.pxH].every(v => within(v, 1, 100000) && Number.isInteger(v)) || ![p.w, p.h].every(v => within(v, 0.1, 100000)))
            continue;
        if (![p.x, p.y].every(v => within(v, -1000000, 1000000)) || !within(p.zoom, ZOOM_MIN, ZOOM_MAX) || !within(p.fade, FADE_MIN, 1))
            continue;
        names.add(p.file);
        pins.push({ file: p.file, pxW: p.pxW, pxH: p.pxH, w: p.w, h: p.h, x: p.x, y: p.y, zoom: p.zoom, fade: p.fade, through: p.through === true });
    }
    return { hidden: state?.hidden === true && pins.length > 0, pins };
}
