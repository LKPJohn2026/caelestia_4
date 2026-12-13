.pragma library
// caelestia4: how much of a monitor its windows cover, for the video wallpaper's auto-pause (Hypr.wallpaperCovered).
// Pure, so tools/tests/wallpaper-covered checks it in node.

// A list of at least n numbers. Not Array.isArray: a list read from a QVariantMap (lastIpcObject) is a Qt sequence,
// which isn't a JS array but has a length and indexes
function pair(list, n) {
    if (!list || typeof list !== "object" || !(list.length >= n))
        return false;
    for (let i = 0; i < n; i++) {
        if (typeof list[i] !== "number")
            return false;
    }
    return true;
}

// The monitor's room in layout coordinates: its box (pixels / scale, sides swapped when turned 90 or 270 degrees)
// less the reserved space at its edges (the bar's exclusive zone): { x, y, w, h }, or null without a usable box
function usableArea(mon) {
    if (!mon || !(mon.scale > 0) || !(mon.width > 0) || !(mon.height > 0))
        return null;
    const turned = (mon.transform ?? 0) % 2 === 1;
    const w = (turned ? mon.height : mon.width) / mon.scale;
    const h = (turned ? mon.width : mon.height) / mon.scale;
    const r = pair(mon.reserved, 4) ? mon.reserved : [0, 0, 0, 0];
    const area = { x: (mon.x ?? 0) + (r[0] || 0), y: (mon.y ?? 0) + (r[1] || 0), w: w - (r[0] || 0) - (r[2] || 0), h: h - (r[1] || 0) - (r[3] || 0) };
    return area.w > 0 && area.h > 0 ? area : null;
}

// The part (0..1) of the area the boxes cover together, overlaps counted once: [{ x, y, w, h }], clipped to the area.
// Sweeps the columns between the boxes' left and right edges and adds up each column's covered height
function coveredFraction(area, boxes) {
    if (!area || !(area.w > 0) || !(area.h > 0))
        return 0;
    const clipped = [];
    for (const b of boxes || []) {
        const x1 = Math.max(area.x, b.x), y1 = Math.max(area.y, b.y);
        const x2 = Math.min(area.x + area.w, b.x + b.w), y2 = Math.min(area.y + area.h, b.y + b.h);
        if (x2 > x1 && y2 > y1)
            clipped.push({ x1, y1, x2, y2 });
    }
    if (clipped.length === 0)
        return 0;
    // (no flatMap: QML's JavaScript engine hasn't got it)
    const edges = [];
    for (const b of clipped)
        edges.push(b.x1, b.x2);
    const xs = [...new Set(edges)].sort((a, b) => a - b);
    let covered = 0;
    for (let i = 0; i + 1 < xs.length; i++) {
        const left = xs[i], right = xs[i + 1];
        const spans = clipped.filter(b => b.x1 <= left && b.x2 >= right).map(b => [b.y1, b.y2]).sort((a, b) => a[0] - b[0]);
        let height = 0, top = -Infinity, bottom = -Infinity;
        for (const [y1, y2] of spans) {
            if (y1 > bottom) {
                height += bottom - top > 0 ? bottom - top : 0;
                top = y1;
                bottom = y2;
            } else if (y2 > bottom) {
                bottom = y2;
            }
        }
        height += bottom - top > 0 ? bottom - top : 0;
        covered += height * (right - left);
    }
    return Math.min(1, covered / (area.w * area.h));
}

// A window's box from its Hyprland JSON ({ at: [x, y], size: [w, h] }), or null when it isn't drawn (unmapped, or a
// hidden tab of a group)
function windowBox(ipc) {
    if (!ipc || ipc.mapped === false || ipc.hidden === true || !pair(ipc.at, 2) || !pair(ipc.size, 2))
        return null;
    return { x: ipc.at[0], y: ipc.at[1], w: ipc.size[0], h: ipc.size[1] };
}
