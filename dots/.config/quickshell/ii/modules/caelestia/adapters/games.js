.pragma library

// caelestia4: whether a window is a game, for BackgroundMute.qml (and node, in tools/tests/hypr-gaming). `win` is a
// window as `hyprctl clients -j` gives it, `regex` the pattern of caelestia.backgroundMute.classes. A window with
// Hyprland's "game" tag is one too: hypr/hyprland/gaming.lua adds it to native Steam games and Minecraft. A tag from a
// window rule ends in *, one from a dispatcher doesn't.
// Not a window with the name of a Windows program, though: under plain Wine all of them have the tag, a music player or
// a chat as much as a game, and those must be heard while another window has the focus. The pattern can still name them.
function isGame(win, regex) {
    if (!win)
        return false;
    if (regex.test(win.class ?? ""))
        return true;
    if (/\.exe$/i.test(win.class ?? ""))
        return false;
    const tags = win.tags;
    if (!tags || typeof tags !== "object")
        return false;
    for (let i = 0; i < (tags.length ?? 0); i++)
        if (tags[i] === "game" || tags[i] === "game*")
            return true;
    return false;
}
