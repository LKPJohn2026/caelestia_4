.pragma library
.import "days.js" as Days
// caelestia4: the Vietnamese lunar calendar, worked out on this computer. Pure functions, no QML and no Date objects, so
// neither the time zone of the computer nor summer time can move a day, and tools/tests/calendar can load it in node.
//
// The rules: a month begins on the day of the new moon, seen from Vietnam (UTC+7; China's calendar uses UTC+8, so the two
// differ now and then). The month that holds the winter solstice is the 11th. Between two 11th months there are 12 or 13
// others; with 13, the first one in which the sun enters no new sector of 30 degrees is the leap month, and takes the
// number of the month before it.
// The new moon and the sun's longitude are from J. Meeus, Astronomical Algorithms (2nd edition), chapters 49 and 25.
// Days are the numbers of days.js.

const FIRST_YEAR = 1976;
const LAST_YEAR = 2099;
const VIETNAM = 7;

const NEW_MOON = 2451550.09766; // that of 6 January 2000, k = 0
const MONTH = 29.530588861;

const sin = degrees => Math.sin(degrees * Math.PI / 180);

// ---- the sky

// The formulas run on an even time that the turning earth falls behind: by about a minute now, in days. (A fit for these
// years; a few seconds more or less don't matter here)
function clockDelay(julian) {
    const t = (julian - 2451545) / 365.25;
    return (62.92 + 0.32217 * t + 0.005589 * t * t) / 86400;
}

// Each row: size in days, then how often the sun's anomaly, the moon's anomaly and the moon's latitude go into the angle
const MOON_TERMS = [
    [-0.40720, 0, 1, 0], [0.17241, 1, 0, 0], [0.01608, 0, 2, 0], [0.01039, 0, 0, 2], [0.00739, -1, 1, 0],
    [-0.00514, 1, 1, 0], [0.00208, 2, 0, 0], [-0.00111, 0, 1, -2], [-0.00057, 0, 1, 2], [0.00056, 1, 2, 0],
    [-0.00042, 0, 3, 0], [0.00042, 1, 0, 2], [0.00038, 1, 0, -2], [-0.00024, -1, 2, 0], [-0.00007, 2, 1, 0],
    [0.00004, 0, 2, -2], [0.00004, 3, 0, 0], [0.00003, 1, 1, -2], [0.00003, 0, 2, 2], [-0.00003, 1, 1, 2],
    [0.00003, -1, 1, 2], [-0.00002, -1, 1, -2], [-0.00002, 1, 3, 0], [0.00002, 0, 4, 0]
];
// The planets' part: size, angle at k = 0, degrees for each new moon
const PLANET_TERMS = [
    [0.000325, 299.77, 0.107408], [0.000165, 251.88, 0.016321], [0.000164, 251.83, 26.651886],
    [0.000126, 349.42, 36.412478], [0.000110, 84.66, 18.206239], [0.000062, 141.74, 53.303771],
    [0.000060, 207.14, 2.453732], [0.000056, 154.84, 7.306860], [0.000047, 34.52, 27.261239],
    [0.000042, 207.19, 0.121824], [0.000040, 291.34, 1.844379], [0.000037, 161.72, 24.198154],
    [0.000035, 239.56, 25.513099], [0.000023, 331.55, 3.592518]
];

// The day, in the time zone tz (hours east of UTC), of the k-th new moon after that of January 2000
function newMoonDay(k, tz) {
    const t = k / 1236.85;
    const sun = 2.5534 + 29.10535670 * k - 0.0000014 * t * t;
    const moon = 201.5643 + 385.81693528 * k + 0.0107582 * t * t + 0.00001238 * t * t * t;
    const latitude = 160.7108 + 390.67050284 * k - 0.0016118 * t * t - 0.00000227 * t * t * t;
    const node = 124.7746 - 1.56375588 * k + 0.0020672 * t * t;
    // (the earth's path grows rounder, and the sun's terms smaller with it)
    const rounder = 1 - 0.002516 * t - 0.0000074 * t * t;
    let at = NEW_MOON + MONTH * k + 0.00015437 * t * t - 0.000000150 * t * t * t - 0.00017 * sin(node);
    for (const [size, s, m, l] of MOON_TERMS)
        at += size * Math.pow(rounder, Math.min(2, Math.abs(s))) * sin(s * sun + m * moon + l * latitude);
    for (const [size, start, step] of PLANET_TERMS)
        at += size * sin(start + step * k - (step === 0.107408 ? 0.009173 * t * t : 0));
    return Math.floor(at - clockDelay(at) + 0.5 + tz / 24);
}

// Which twelfth of its yearly path the sun is in when the day begins: 0 from the spring equinox, 9 from the winter solstice
function sunSector(day, tz) {
    const midnight = day - 0.5 - tz / 24;
    const t = (midnight + clockDelay(midnight) - 2451545) / 36525;
    const anomaly = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;
    const longitude = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        + (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(anomaly) + (0.019993 - 0.000101 * t) * sin(2 * anomaly)
        + 0.000289 * sin(3 * anomaly) - 0.00569 - 0.00478 * sin(125.04 - 1934.136 * t);
    return Math.floor(longitude / 30) - 12 * Math.floor(longitude / 360);
}

// ---- the calendar

// The new moon (its k) that begins the month with the winter solstice of a year
function month11(year, tz) {
    const end = Days.number(year, 12, 31);
    let k = Math.floor((end - NEW_MOON) / MONTH) + 1;
    while (newMoonDay(k, tz) > end)
        k--;
    // The sun is past the solstice when it begins: the month before holds it
    return sunSector(newMoonDay(k, tz), tz) >= 9 ? k - 1 : k;
}

const known = {};

// From the 11th month of the year before to the month before the next 11th: [{start, days, month, leap, year}]
function months(year, tz) {
    const key = `${year}/${tz}`;
    if (known[key])
        return known[key];
    const first = month11(year - 1, tz);
    const count = month11(year, tz) - first;
    const starts = [];
    for (let i = 0; i <= count; i++)
        starts.push(newMoonDay(first + i, tz));
    const out = [];
    let month = 10;
    let leapFound = count < 13;
    for (let i = 0; i < count; i++) {
        const leap = !leapFound && i > 0 && sunSector(starts[i], tz) === sunSector(starts[i + 1], tz);
        if (leap)
            leapFound = true;
        else
            month = month % 12 + 1;
        out.push({ start: starts[i], days: starts[i + 1] - starts[i], month, leap, year: month > 10 ? year - 1 : year });
    }
    known[key] = out;
    return out;
}

// {day, month, leap, year} of a date, null outside the years this is right for
function toLunar(y, m, d, tz = VIETNAM) {
    if (!(y >= FIRST_YEAR && y <= LAST_YEAR))
        return null;
    const day = Days.number(y, m, d);
    for (const year of [y, y + 1]) {
        const found = months(year, tz).find(x => day >= x.start && day < x.start + x.days);
        if (found)
            return { day: day - found.start + 1, month: found.month, leap: found.leap, year: found.year };
    }
    return null;
}

// [y, m, d] of a day of the lunar calendar, null when there is no such day, or outside those years
function fromLunar(year, month, day, leap = false, tz = VIETNAM) {
    if (!(year >= FIRST_YEAR && year <= LAST_YEAR))
        return null;
    const found = months(month > 10 ? year + 1 : year, tz).find(x => x.year === year && x.month === month && x.leap === leap);
    return found && day >= 1 && day <= found.days ? Days.date(found.start + day - 1) : null;
}
