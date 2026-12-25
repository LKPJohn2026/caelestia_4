.pragma library
// caelestia4: which colour of text can be read on a part of the wallpaper. Pure (the picture comes in as the brightness
// map WallpaperTone.qml keeps, colours as numbers from 0 to 1), so tools/tests/wallpaper-tone checks it in node.
// Brightness is WCAG 2's relative luminance everywhere, since HSL's lightness says little about it: pure yellow and
// pure blue both have 0.5.

// What small text needs (WCAG AA). The date and the quote under a clock are small, so everything is held to it. On an
// even background black or white always gets there: where both do equally badly they still give 4.58
const TARGET = 4.5;
// How much better the other side has to be before text that is being dragged changes from light to dark or back
const STAY = 1.2;

// sRGB's transfer curve, and back
function toLinear(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
}

function fromLinear(v) {
    return v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055;
}

function luminance(r, g, b) {
    return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b);
}

// The luminance of a colour given as hue, saturation and lightness (as Qt's hslHue etc.; a grey's hue is -1)
function hslLuminance(h, s, l) {
    const a = s * Math.min(l, 1 - l);
    const channel = n => {
        const k = (n + Math.max(0, h) * 12) % 12;
        return l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1));
    };
    return luminance(channel(0), channel(8), channel(4));
}

function contrast(l1, l2) {
    return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}

// The value at which `share` of the weight is reached; items: [value, weight]
function percentile(items, share) {
    const sorted = items.slice().sort((a, b) => a[0] - b[0]);
    const goal = share * sorted.reduce((sum, item) => sum + item[1], 0);
    let seen = 0;
    for (const item of sorted) {
        seen += item[1];
        if (seen >= goal - 1e-9)
            return item[0];
    }
    return sorted[sorted.length - 1][0];
}

// How bright the picture is under a rectangle: {mean, low, high, typical}. The rectangle is in the box the picture fills, cropped
// around its middle (Image.PreserveAspectCrop, what the wallpaper renderer does too). low and high leave out the darkest
// and the brightest tenth, so a few stars don't make a night sky a mixed background. typical is the middle of the
// brightness as contrast counts it (the mean of the logarithms), so half black and half white is a dark grey. A rectangle that hangs out of the
// box counts with the part inside, one that is all outside with the edge next to it. null without a grid or a box
function patch(grid, boxW, boxH, x, y, w, h) {
    if (!grid || !(boxW > 0) || !(boxH > 0) || !isFinite(x + y + w + h))
        return null;
    const scale = Math.max(boxW / grid.width, boxH / grid.height);
    // [first cell, last cell, start, end] along one side, start and end in cells
    const range = (pos, size, box, full, cells) => {
        const toCells = p => (p - (box - full * scale) / 2) / scale / full * cells;
        const inside = p => Math.max(0, Math.min(box, p));
        let start = toCells(inside(pos)), end = toCells(inside(pos + Math.max(0, size)));
        start = Math.max(0, Math.min(cells, start));
        end = Math.max(start, Math.min(cells, end));
        const first = Math.min(cells - 1, Math.floor(start));
        return [first, Math.max(first, Math.min(cells - 1, Math.ceil(end) - 1)), start, end];
    };
    const [left, right, x0, x1] = range(x, w, boxW, grid.width, grid.cols);
    const [top, bottom, y0, y1] = range(y, h, boxH, grid.height, grid.rows);
    // (a cell counts with the part of it that is under the rectangle; a rectangle with no width takes its cell whole)
    const part = (cell, start, end) => end > start ? Math.min(cell + 1, end) - Math.max(cell, start) : 1;

    const low = [], high = [];
    let sum = 0, logs = 0, area = 0;
    for (let row = top; row <= bottom; row++) {
        for (let col = left; col <= right; col++) {
            const weight = part(col, x0, x1) * part(row, y0, y1);
            const i = row * grid.cols + col;
            low.push([grid.low[i], weight]);
            high.push([grid.high[i], weight]);
            sum += grid.mean[i] * weight;
            logs += Math.log(grid.mean[i] + 0.05) * weight;
            area += weight;
        }
    }
    return { mean: sum / area, low: percentile(low, 0.1), high: percentile(high, 0.9), typical: Math.exp(logs / area) - 0.05 };
}

// The patch as seen through a card of one colour (its luminance) that is `opacity` solid. Exact for greys: the screen
// mixes the sRGB values, not the light, and only the luminance of what is behind is known here
function over(patch, plate, opacity) {
    const mix = v => toLinear(fromLinear(v) * (1 - opacity) + fromLinear(plate) * opacity);
    return { mean: mix(patch.mean), low: mix(patch.low), high: mix(patch.high), typical: mix(patch.typical) };
}

// The worst contrast on the patch of light ink (against its brightest part) or dark ink (against its darkest), below 1
// when the ink is on the wrong side of it
function worst(side, ink, patch) {
    return side === "light" ? (ink + 0.05) / (patch.high + 0.05) : (patch.low + 0.05) / (ink + 0.05);
}

// The side that can do better on the patch: the one with the better worst case, or, where the patch is so mixed that
// neither can be read everywhere, the one that is right for more of it (the halo does the rest). prevSide ("" for none): the side it has now, kept until the other is clearly
// better, so text dragged over a middling background doesn't flicker
function sideFor(patch, prevSide) {
    let light = worst("light", 1, patch), dark = worst("dark", 0, patch);
    if (Math.max(light, dark) < TARGET) {
        light = contrast(1, patch.typical);
        dark = contrast(0, patch.typical);
    }
    if (prevSide === "light")
        return dark >= light * STAY ? "dark" : "light";
    if (prevSide === "dark")
        return light >= dark * STAY ? "light" : "dark";
    return light >= dark ? "light" : "dark";
}

// The lightness for text of this hue and saturation on the patch: {side: "light" or "dark", lightness, halo}. It starts
// at start[side] and goes towards white or black only as far as the target needs. halo: not even white or black gets
// there, the patch is too mixed, so the text needs something of the opposite brightness around it
function ink(h, s, start, patch, target, prevSide) {
    const side = sideFor(patch, prevSide);
    const reaches = l => worst(side, hslLuminance(h, s, l), patch) >= target;
    let near = start[side], far = side === "light" ? 1 : 0;
    if (reaches(near))
        return { side: side, lightness: near, halo: false };
    if (!reaches(far))
        return { side: side, lightness: far, halo: true };
    // (luminance only goes up with lightness, so there is one place where it starts to reach)
    while (Math.abs(far - near) > 1 / 1024) {
        const middle = (near + far) / 2;
        if (reaches(middle))
            far = middle;
        else
            near = middle;
    }
    return { side: side, lightness: far, halo: false };
}

// The same for a colour that has its own lightness: {keep: true, ...} when it can be read on the patch as it is
function keepOrInk(h, s, l, patch, target) {
    const own = hslLuminance(h, s, l);
    for (const side of ["light", "dark"])
        if (worst(side, own, patch) >= target)
            return { keep: true, side: side, lightness: l, halo: false };
    return Object.assign({ keep: false }, ink(h, s, { light: l, dark: l }, patch, target, ""));
}
