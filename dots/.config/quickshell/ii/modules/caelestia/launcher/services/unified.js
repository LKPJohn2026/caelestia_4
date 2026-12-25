.pragma library
// caelestia4: the launcher's mixed list (AppList.qml, search.unified): which app, window, setting or sum matches a text
// typed without a prefix, and in what order they are shown. Pure functions, no imports, so
// tools/tests/launcher-search/test.js can load this file in node.

// As nexus/navpane/SearchIndex.qml's fold(): lowercase, accents off, \u0111 to d, full-width letters as the usual ones
function fold(s) {
    return String(s ?? "").replace(/[\uff01-\uff9f]+/g, m => m.normalize("NFKC")).normalize("NFD")
        .replace(/[\u0300-\u036f]/g, "").replace(/[\u0111\u0110]/g, "d").normalize("NFC").toLowerCase();
}

// Letters of the scripts written without spaces between the words (as SearchIndex has them)
const CJK = /[\u3005-\u3007\u3040-\u30fa\u30fc-\u30ff\u3400-\u9fff\uac00-\ud7a3]/;

// What is between two words. (QML's regular expressions have no \p{...}: one never matches, though it does in node)
const BETWEEN = /(?:[\s!-\/:-@\[-`{-\u00bf\u2000-\u2bff\u3000-\u3004\u3008-\u3030\u30fb\ufe0f]|[\ud83c-\ud83e][\udc00-\udfff])+/;

// Whether a name really has what was typed, as opposed to the letters somewhere in it ("vsc" in "Visual Studio Code"):
// each typed word starts a word of the name, or the name holds the whole text. Inside a word that takes three letters:
// two are found in half of all window titles. In Japanese, Chinese and Korean two are a word
function strong(name, query) {
    const n = fold(name), q = fold(query).trim().replace(/\s+/g, " ");
    if (n === "" || q === "") return false;
    if (n.startsWith(q)) return true;
    const starts = n.split(BETWEEN);
    const starting = q.split(" ").every(word => {
        if (n.split(/\s+/).some(w => w.startsWith(word))) return true;
        const parts = word.split(BETWEEN).filter(p => p !== "");
        return parts.length > 0 && parts.every(p => starts.some(w => w.startsWith(p)));
    });
    if (starting) return true;
    return q.length >= (CJK.test(q) ? 2 : 3) && n.includes(q);
}

// Whether every typed word is somewhere in a file's name, as launcher-files.py looks for it
function holds(name, query) {
    const n = fold(name);
    return fold(query).split(/\s+/).every(word => n.includes(word));
}

// File names are searched from three letters on, or two in Japanese, Chinese and Korean, where that is a word
function longEnough(query) {
    const q = String(query ?? "").trim();
    return q.length >= (CJK.test(q) ? 2 : 3);
}

// ---- maths

const FUNCTIONS = /\b(sqrt|sin|cos|tan|ln|log|abs)(?=\s*\()/g;

// The units a conversion may name, as they are typed (lower case), and the name Qalculate has for each. Only these: "7
// days to die" is a game, and "3 people in rome" no sum. A single c or f is a temperature here (Qalculate's c is the
// speed of light), and an m is a metre
const UNITS = (() => {
    const out = Object.create(null);
    const add = (name, words) => words.split(" ").forEach(w => out[w] = name);
    for (const same of ["km", "m", "cm", "mm", "nm", "ft", "in", "yd", "kg", "g", "mg", "lb", "oz", "ml", "cl", "pt", "s", "min", "h", "ha",
        "bar", "psi", "atm", "cal", "kcal", "bit", "deg", "rad"])
        out[same] = same;
    add("km", "kilometer kilometers kilometre kilometres");
    add("m", "meter meters metre metres");
    add("cm", "centimeter centimeters centimetre centimetres");
    add("mi", "mi mile miles");
    add("ft", "foot feet");
    add("in", "inch inches");
    add("yd", "yard yards");
    add("kg", "kilo kilos kilogram kilograms");
    add("g", "gram grams");
    add("lb", "lbs pound pounds");
    add("oz", "ounce ounces");
    add("t", "t ton tons tonne tonnes");
    add("celsius", "c \u00b0c celsius");
    add("fahrenheit", "f \u00b0f fahrenheit");
    add("K", "k kelvin");
    add("L", "l liter liters litre litres");
    add("gallon", "gal gallon gallons");
    add("pint", "pint pints");
    add("cup", "cup cups");
    add("km/h", "km/h kmh kph");
    add("mph", "mph");
    add("m/s", "m/s");
    add("s", "sec secs second seconds");
    add("min", "mins minute minutes");
    add("h", "hr hrs hour hours");
    add("day", "day days");
    add("week", "week weeks");
    add("month", "month months");
    add("year", "year years");
    add("byte", "b byte bytes");
    add("kB", "kb");
    add("MB", "mb");
    add("GB", "gb");
    add("TB", "tb");
    add("KiB", "kib");
    add("MiB", "mib");
    add("GiB", "gib");
    add("TiB", "tib");
    add("J", "j joule joules");
    add("kJ", "kj");
    add("Wh", "wh");
    add("kWh", "kwh");
    add("W", "w watt watts");
    add("kW", "kw");
    add("hp", "hp");
    add("Pa", "pa");
    for (const code of ["usd", "eur", "gbp", "jpy", "cny", "krw", "twd", "hkd", "vnd", "thb", "sgd", "myr", "idr", "php", "inr", "aud", "nzd", "cad", "chf",
        "sek", "nok", "dkk", "pln", "czk", "huf", "try", "ils", "zar", "brl", "mxn"])
        out[code] = code.toUpperCase();
    return out;
})();

// The text with the signs the calculator knows
function plainSigns(text) {
    return String(text ?? "").trim().replace(/\u00d7/g, "*").replace(/[\u00f7\u2215]/g, "/").replace(/\u2212/g, "-");
}

// The text as the calculator takes it when it is a sum or a conversion, else "". A sum has two numbers with an operator
// between them, or a function: not "2048", "7zip" or a date ("2026-12-25"), which are names of things
function maths(text) {
    const t = plainSigns(text);
    if (t.length > 200 || /^\d{4}-\d{1,2}(-\d{1,2})?$/.test(t)) return "";
    const conversion = /^(-?\d[\d.,]*)\s*(\S+)\s+(?:to|in)\s+(\S+)$/i.exec(t);
    if (conversion) {
        const from = UNITS[conversion[2].toLowerCase()], to = UNITS[conversion[3].toLowerCase()];
        return from && to ? conversion[1] + " " + from + " to " + to : "";
    }
    const lower = t.toLowerCase();
    const bare = lower.replace(FUNCTIONS, " ").replace(/\bpi\b/g, "3");
    if (!/^[\d\s.,()+\-*/^%]+$/.test(bare) || !/[\d)%]$/.test(bare)) return "";
    const sum = /[\d)%]\s*[+\-*/^]\s*[(+\-\s]*[.,]?\d/.test(bare);
    const call = lower.search(FUNCTIONS) >= 0 && /\d/.test(bare);
    return sum || call ? lower : "";
}

// What is taken for a sum when nothing else matches: any text that begins with a digit, as end-4's search does. maths()
// can't know them all ("5!", "2 m + 30 cm", "0xff+1"), and the row above the others is what Enter does: not a command
function maybeMaths(text) {
    const t = plainSigns(text);
    return t.length <= 200 && /^\d/.test(t) ? t : "";
}

// ---- the list

function rows(kind, list) {
    return (list ?? []).filter(r => r).map(r => ({ "key": r.key, "kind": kind, "result": r.result }));
}

function appRow(entry) {
    return { "key": "app:" + entry.id, "kind": "app", "entry": entry };
}

const STRONG_APPS = 5;

// The rows for a text, best first. sources: apps ([DesktopEntry], in the app search's order), maths ({ key, result } or
// null), windows, settings, files ([{ key, result }], each in its own order), fallback (a function that makes such a
// list, called only when nothing else is there). perKind: how many windows, settings and files.
// An app whose name has the typed words comes first, as it did when the list held only apps, so Enter keeps its
// meaning; one that only has the letters comes after the windows and settings that have the words. Files are the one
// source that answers late: they are never put above the first row, so Enter right after typing does what the list
// shows. Each row: { key, kind, entry (an app) or result (E4ResultItem's fields) }, each key once
function merge(sources, query, perKind) {
    const apps = (sources.apps ?? []).filter(e => e);
    const good = apps.filter(e => strong(e.name, query)).slice(0, STRONG_APPS);
    const others = apps.filter(e => good.indexOf(e) < 0);
    const windows = rows("window", sources.windows).slice(0, perKind);
    const settings = rows("setting", sources.settings).slice(0, perKind);
    const files = rows("file", sources.files).slice(0, perKind);
    let list = rows("maths", [sources.maths]).concat(good.map(appRow), windows, settings);
    if (list.length === 0 && others.length > 0)
        list = [appRow(others.shift())];
    else if (list.length === 0)
        list = rows("fallback", sources.fallback ? sources.fallback() : []);
    list = list.concat(files, others.map(appRow));
    const seen = {};
    return list.filter(r => seen[r.key] ? false : seen[r.key] = true);
}
