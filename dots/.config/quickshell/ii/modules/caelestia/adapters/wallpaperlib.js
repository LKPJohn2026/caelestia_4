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

// What "random" draws from: with the folder shown inside the wallpaper folder (walls), every file of the library under
// it, subfolders too, but not the pictures presets bring (walls/presets) unless that is where the user is; elsewhere,
// or with a search or an empty library, the files of the folder itself (shown)
function randomPool(folder, walls, library, shown, searching) {
    const here = String(folder ?? "").replace(/\/+$/, "");
    const top = String(walls ?? "").replace(/\/+$/, "");
    const presets = top + "/presets";
    if (!searching && top && (here === top || isInside(here, top))) {
        const inPresets = here === presets || isInside(here, presets);
        const pool = library.filter(p => isInside(p, here) && (inPresets || !isInside(p, presets)));
        if (pool.length)
            return pool;
    }
    return shown;
}

// One of them, not the one that is on when there is another; "" when there is none. random: a number from 0 up to 1
function pick(pool, current, random) {
    const others = pool.filter(p => !samePicture(p, current));
    const from = others.length ? others : pool;
    return from.length ? from[Math.min(from.length - 1, Math.floor(random * from.length))] : "";
}
