.pragma library

// caelestia4: which part of a workspace an overview tile shows. Pure functions, tested by tools/tests/overview-strip.
// In the scrolling layout the windows stand in a strip that runs past the screen's edges. A tile as wide as the screen
// had those columns on top of the others at its edges, so it shows the whole strip instead, smaller.

// area: the monitor's box in logical pixels, windows: [{ x, y, w, h, floating }] in the same coordinates.
// Returns { x, width, wide }: the range from left to right to show, wide when it is more than the monitor's own. A
// column counts from 2 px outside on (less is a border or a rounded number). Floating windows never count: one that was
// dragged half off the screen stays at the edge, as before. Nor does a window above or below the screen: Hyprland parks
// one there while another fills its column
function fit(area, windows) {
    let left = area.x;
    let right = area.x + area.w;
    for (const w of windows) {
        if (w.floating || !(w.w > 0) || !(w.y < area.y + area.h && w.y + w.h > area.y))
            continue;
        if (w.x < area.x - 2)
            left = Math.min(left, w.x);
        if (w.x + w.w > area.x + area.w + 2)
            right = Math.max(right, w.x + w.w);
    }
    const wide = left < area.x || right > area.x + area.w;
    return { x: left, width: wide ? right - left : area.w, wide: wide };
}

// The room above the windows in a tile: a wide strip is drawn smaller than the tile is high, and stands in its middle
function top(tileHeight, areaHeight, ratio, wide) {
    return wide ? Math.max(0, (tileHeight - areaHeight * ratio) / 2) : 0;
}
