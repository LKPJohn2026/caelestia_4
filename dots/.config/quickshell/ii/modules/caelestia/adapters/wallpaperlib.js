.pragma library
// caelestia4: which wallpapers to choose from. Pure (random numbers come in as an argument), so
// tools/tests/wallpaper-library checks it in node.

// path is somewhere inside the folder dir: "/a/Walls2/x" isn't inside "/a/Walls"
function isInside(path, dir) {
    const base = String(dir ?? "").replace(/\/+$/, "") + "/";
    return base !== "/" && String(path ?? "").startsWith(base);
}

// The same picture: switchwall.sh takes the "-dark" or "-light" one of a pair by itself, so what is on can differ in
// that from what was picked
function samePicture(a, b) {
    const plain = p => String(p ?? "").replace(/-(dark|light)(\.[^.\/]*)$/, "$2");
    return !!a && !!b && plain(a) === plain(b);
}

// The files of the library to show or choose from while the folder shown is `folder`: the ones under it, subfolders too;
// with a folder elsewhere the whole library. The pictures presets bring (walls/presets) only when the user is in there
function libraryPart(folder, walls, library) {
    const here = String(folder ?? "").replace(/\/+$/, "");
    const presets = String(walls ?? "").replace(/\/+$/, "") + "/presets";
    const inPresets = here === presets || isInside(here, presets);
    const inside = isInside(here, walls);
    return library.filter(p => (!inside || isInside(p, here)) && (inPresets || !isInside(p, presets)));
}

// What "random" draws from: that part of the library in the wallpaper folder (walls); elsewhere, or with a search or an
// empty library, the files of the folder itself (shown)
function randomPool(folder, walls, library, shown, searching) {
    const here = String(folder ?? "").replace(/\/+$/, "");
    const inLibrary = isInside(here, walls) || (here !== "" && here === String(walls ?? "").replace(/\/+$/, ""));
    const pool = !searching && inLibrary ? libraryPart(here, walls, library) : [];
    return pool.length ? pool : shown;
}

// One of them, not the one that is on when there is another; "" when there is none. random: a number from 0 up to 1
function pick(pool, current, random) {
    const others = pool.filter(p => !samePicture(p, current));
    const from = others.length ? others : pool;
    return from.length ? from[Math.min(from.length - 1, Math.floor(random * from.length))] : "";
}

// ---- The filters of the wallpaper selector (scripts/caelestia4/wallpaper-index.py reads the sizes and colours)

// "portrait", "square", "landscape" or "ultrawide"
function shapeOf(width, height) {
    const ratio = width / height;
    return ratio < 0.9 ? "portrait" : ratio <= 1.1 ? "square" : ratio <= 2.1 ? "landscape" : "ultrawide";
}

// Within 10 % of a screen's shape: about that much of the picture is cut off at most
function likeScreen(width, height, ratio) {
    return ratio > 0 && Math.abs(width / height / ratio - 1) <= 0.1;
}

// A monitor's width through its height as it stands: Hyprland gives the size before it is turned (transform 1, 3, 5
// and 7 are the quarter turns). 0 when it isn't known
function ratioOf(mon) {
    if (!mon || !(mon.width > 0) || !(mon.height > 0))
        return 0;
    return mon.transform % 2 === 1 ? mon.height / mon.width : mon.width / mon.height;
}

function filtering(filter) {
    return !!(filter.shape || filter.colour || filter.favourites);
}

// Whether a wallpaper gets through every filter that is on. name: its path in the wallpaper folder; entry: what the
// index says about it, nothing yet for one that hasn't been read, which then has no shape and no colour.
// filter: {shape: "" | "screen" | a shape, colour: "" | a name, text: every word has to be in the name}. Its favourites
// (true: only those) decide which files are asked about at all, not whether one matches
function matches(name, entry, filter, screenRatio) {
    if (filter.shape) {
        if (!entry || !(entry.w > 0) || !(entry.h > 0))
            return false;
        if (filter.shape === "screen" ? !likeScreen(entry.w, entry.h, screenRatio) : shapeOf(entry.w, entry.h) !== filter.shape)
            return false;
    }
    if (filter.colour && !(entry && entry.c && entry.c.includes(filter.colour)))
        return false;
    const text = String(filter.text ?? "").toLowerCase().split(" ").filter(w => w);
    const lower = String(name ?? "").toLowerCase();
    return text.every(w => lower.includes(w));
}

// The files a grid shows (shown), brought up to date with the ones that match now, so that the tiles there keep their
// places: what matches no more goes, what is new comes last. row: the highlighted one. Gives {gone: the rows to take out,
// the last one first; added: the paths to put at the end; list: the outcome; row: where the highlighted file is now, or
// what took its place}
function refill(shown, now, row) {
    const matching = {}, had = {};
    for (const p of now)
        matching[p] = true;
    const gone = [], list = [];
    let place = row;
    shown.forEach((p, i) => {
        had[p] = true;
        if (matching[p]) {
            list.push(p);
            return;
        }
        gone.unshift(i);
        if (i < row)
            place--;
    });
    const added = now.filter(p => !had[p]);
    const all = list.concat(added);
    return { gone: gone, added: added, list: all, row: Math.max(0, Math.min(all.length - 1, place)) };
}

// ---- Favourites

// The list with path added at the front, or without it. A new list each time, so a property that holds it changes
function toggled(list, path) {
    const rest = [];
    let had = false;
    for (let i = 0; i < list.length; i++) {
        if (list[i] === path)
            had = true;
        else
            rest.push(list[i]);
    }
    return had || !path ? rest : [path].concat(rest);
}

// ---- The wallpaper that changes by itself (services/WallpaperShuffle.qml, which says when each of these counts)

function isVideo(path) {
    return /\.(mp4|webm|mkv|avi|mov)$/i.test(path);
}

// Milliseconds until the next change: the rest of `minutes` since the last one, at least a second (overdue: after a
// restart), and never more than the whole time (the clock was set back)
function nextDelay(lastChange, minutes, now) {
    const whole = Math.max(5, Math.min(1440, Number(minutes) || 30)) * 60000;
    return Math.max(1000, Math.min(whole, lastChange + whole - now));
}

// What a due change waits for, in the order it is told: the first of these that is true in `state`, "" for nothing
const holds = ["locked", "gameMode", "fullscreen", "picking", "presetApplying", "presetOwns", "ownVideo", "ownWorkspaces", "away", "nothing"];

function holdReason(state) {
    return holds.find(h => state[h]) ?? "";
}

// Whether one of the library's stills would do on a screen of that ratio, as far as the index knows it: not a damaged
// one, and not one that stands while the screen lies, or the other way round
function standsLike(path, entry, ratio) {
    if (!entry || !(entry.w > 0))
        return !entry || !entry.e || /\.svg$/i.test(path);
    const shape = shapeOf(entry.w, entry.h);
    return !(ratio > 0) || (ratio >= 1 ? shape !== "portrait" : shape === "portrait" || shape === "square");
}

// Where the next one comes from. o: {favourites: only those (all of them, videos too), else the stills of the
// library; library, favouriteList: paths; walls: the wallpaper folder; sameShape; index; ratio: the screen's}
function shufflePool(o) {
    const files = o.favourites ? o.favouriteList : libraryPart(o.walls, o.walls, o.library).filter(p => !isVideo(p));
    return files.filter(p => {
        if (/[\x00-\x1f\x7f]/.test(p)) // switchwall.sh refuses such a name
            return false;
        const entry = o.index[p];
        if (o.sameShape && entry && entry.w > 0 && !likeScreen(entry.w, entry.h, o.ratio))
            return false;
        return o.favourites || standsLike(p, entry, o.ratio);
    });
}

// Up to ten of the pool in a random order, to take the first that is still there: not the one that is on, and not the
// ones shown last (half of the pool, 50 at most). recent: the latest last. random: a function like Math.random
function nextOnes(pool, current, recent, random) {
    const keep = Math.min(Math.floor(pool.length / 2), 50);
    const shown = {};
    for (const p of keep ? recent.slice(-keep) : [])
        shown[p] = true;
    const left = pool.filter(p => !shown[p] && !samePicture(p, current));
    const picked = [];
    while (left.length && picked.length < 10)
        picked.push(left.splice(Math.min(left.length - 1, Math.floor(random() * left.length)), 1)[0]);
    return picked;
}
