#!/usr/bin/env node
// caelestia4: tests for the launcher's mixed list, modules/caelestia/launcher/services/unified.js. Nothing but node.
// Usage: tools/tests/launcher-search/run.sh
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const file = path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/launcher/services/unified.js");
const src = fs.readFileSync(file, "utf8");
const U = new Function(src.replace(/^\.pragma library\s*/, "") + "\nreturn { fold, strong, holds, longEnough, maths, maybeMaths, merge, appRow };")();
let n = 0;
const ok = name => { n++; console.log("ok: " + name); };

{
    assert.ok(src.startsWith(".pragma library\n"));
    assert.ok(!/^\s*\.import\b|\brequire\(|^\s*import\b/m.test(src), "imports nothing");
    assert.ok(!/\(\?<[=!]|\?\?=|flatMap|Array\.isArray|\\p\{/i.test(src.replace(/\/\/.*$/gm, "")), "only what QML's JavaScript has");
    ok("unified.js is a pure library");
}

// ---- strong: the words, not only the letters
{
    const yes = [["Firefox", "fire"], ["Firefox", "f"], ["Visual Studio Code", "code"], ["Visual Studio Code", "st co"], ["Visual Studio Code", "code vis"],
        ["Độ trong suốt", "do trong"], ["Độ trong suốt", "Độ"], ["Đồng hồ", "dong"], ["GNOME Text Editor", "text ed"], ["LibreOffice Writer", "office"],
        ["7-Zip", "zip"], ["7-Zip", "7-z"], ["7-Zip", "zi"], ["(new) Notes", "ne"], ["a·bc", "bc"], ["\ud83d\udd25Fire", "fi"], ["foo.txt - Kate", "foo.txt"], ["org.kde.kate", "kate"], ["画面の設定", "設定"], ["設定", "設"], ["배경 화면", "화면"],
        ["ＷｉＦｉ", "wifi"], ["C++ notes", "c++"], ["Straße", "str"]];
    const no = [["Visual Studio Code", "vsc"], ["Firefox", "ox"], ["Firefox", "refx"], ["Canvas - Draw", "vs"], ["Firefox", "firefox x"], ["Firefox", ""],
        ["Firefox", "  "], ["", "a"], [undefined, "a"], ["Files", "i"], ["画面の設定", "設"], ["Kate", "+"]];
    for (const [name, q] of yes) assert.strictEqual(U.strong(name, q), true, `"${q}" is in "${name}"`);
    for (const [name, q] of no) assert.strictEqual(U.strong(name, q), false, `"${q}" is not a word of "${name}"`);
    ok("strong: a word's start or the whole text, without accents and case, in every script");
}

// ---- files: which of the last rows still match, and from how many letters on they are searched
{
    assert.ok(U.holds("Annual Report 2026.pdf", "2026 rep") && U.holds("Độ trong suốt.txt", "trong DO") && !U.holds("report.pdf", "report x"));
    for (const [q, want] of [["", false], ["ab", false], [" ab ", false], ["abc", true], ["設", false], ["設定", true], ["화면", true], [undefined, false]])
        assert.strictEqual(U.longEnough(q), want, String(q));
    ok("files: every word somewhere in the name, from three letters (two in scripts without spaces)");
}

// ---- maths
{
    const sums = { "1/2": "1/2", "2+2": "2+2", " 12 * 3 ": "12 * 3", "3×4÷2": "3*4/2", "2^10": "2^10", "(1+2)*3": "(1+2)*3", "5 - -3": "5 - -3", "1,5+2": "1,5+2",
        "200*15%": "200*15%", "sqrt(16)": "sqrt(16)", "Sin(0.5)": "sin(0.5)", "2*sqrt(9)": "2*sqrt(9)", "sqrt(abs(-4))": "sqrt(abs(-4))", "2*pi*3": "2*pi*3",
        "(1+2": "(1+2", "10−4": "10-4", ".5+.5": ".5+.5" };
    for (const t in sums) assert.strictEqual(U.maths(t), sums[t], t);
    const conversions = { "5 km to mi": "5 km to mi", "5km in miles": "5 km to mi", "30 c to f": "30 celsius to fahrenheit", "30°C in °F": "30 celsius to fahrenheit",
        "100 usd to eur": "100 USD to EUR", "2 GB to mb": "2 GB to MB", "1.5 hours in min": "1.5 h to min", "-40 F to C": "-40 fahrenheit to celsius",
        "90 kph to mph": "90 km/h to mph", "3 ft in in": "3 ft to in" };
    for (const t in conversions) assert.strictEqual(U.maths(t), conversions[t], t);
    for (const t of ["", "  ", "2048", "7zip", "3d-viewer", "firefox", "2026-12-25", "2026-12", "3.14", "50%", "-5", "+84 123", "1+", "1/2 cup of tea", "7 days to die",
        "3 people in rome", "c++", "sin", "sqrt()", "log(file)", "a+b", "5 km to", "5 km to foo", "8-bit", "4*x", "constructor(1)", "5 constructor to km",
        "$(id)+1", "`1+1`", "1+1; rm", "1".repeat(300) + "+1", undefined, null])
        assert.strictEqual(U.maths(t), "", String(t).slice(0, 30));
    ok("maths: sums, functions and conversions between known units; no name, number, date or version");

    // With nothing else to show, a text that begins with a digit is worked out: end-4's search does the same
    for (const [t, want] of [["5!", "5!"], [" 2 m + 30 cm ", "2 m + 30 cm"], ["12×30=", "12*30="], ["2048", "2048"], ["1+1", "1+1"], ["zzqq 5", ""], ["-5!", ""],
        ["", ""], ["1".repeat(300), ""], [undefined, ""]])
        assert.strictEqual(U.maybeMaths(t), want, String(t).slice(0, 30));
    ok("maybeMaths: any text that begins with a digit");
}

// ---- merge
{
    const app = (id, name) => ({ id, name });
    const row = (key, name) => ({ key, result: { name } });
    const keys = (s, q, per) => U.merge(s, q, per ?? 3).map(r => r.key).join(" ");
    const windows = [row("win:0x1", "Fire safety"), row("win:0x2", "b")], settings = [row("set:e4:fire", "Fire")];
    const files = [row("file:/a", "a"), row("file:/b", "b")], calc = row("calc", "2");
    const fallback = () => [row("fb:0", "run"), row("fb:1", "web")];
    const never = () => assert.fail("the fallback was made although something matched");

    const all = { maths: calc, apps: [app("weak", "Foil Rex"), app("firefox", "Firefox"), app("fire", "Fire")], windows, settings, files, fallback: never };
    assert.strictEqual(keys(all, "fire"), "calc app:firefox app:fire win:0x1 win:0x2 set:e4:fire file:/a file:/b app:weak");
    assert.strictEqual(keys(Object.assign({}, all, { maths: null }), "fire"), "app:firefox app:fire win:0x1 win:0x2 set:e4:fire file:/a file:/b app:weak",
                       "an app that has the word comes first");
    ok("the order: the sum, apps with the words, windows, settings, files, the other apps");

    const weak = { apps: [app("code", "Visual Studio Code"), app("x", "Vesicle")], windows: [], settings: [], files, fallback: never };
    assert.strictEqual(keys(weak, "vsc"), "app:code file:/a file:/b app:x", "only fuzzy apps: the first stays first, before the files");
    assert.strictEqual(keys(Object.assign({}, weak, { settings }), "vsc"), "set:e4:fire file:/a file:/b app:code app:x", "a setting with the word goes before them");

    assert.strictEqual(keys({ apps: [], windows: [], settings: [], files, fallback }, "zzz"), "fb:0 fb:1 file:/a file:/b", "nothing else: the fallback, then files");
    assert.strictEqual(keys({ maths: calc, apps: [], fallback: never }, "1+1"), "calc");
    assert.strictEqual(keys({ apps: [], files }, "zzz"), "file:/a file:/b", "files alone");
    assert.strictEqual(keys({}, "zzz"), "");
    // Files answer late: with and without them the first row is the same, whatever else there is
    for (const s of [all, weak, Object.assign({}, weak, { settings }), { apps: [], fallback }, { maths: calc }, { windows }])
        for (const q of ["fire", "vsc"])
            assert.strictEqual(U.merge(Object.assign({}, s, { files }), q, 3)[0].key, U.merge(Object.assign({}, s, { files: [] }), q, 3)[0].key);
    ok("files never take the first row; the fallback is made only when nothing else is there");

    const many = Array.from({ length: 9 }, (_, i) => app("a" + i, "Fire " + i));
    assert.strictEqual(keys({ apps: many, windows }, "fire"), "app:a0 app:a1 app:a2 app:a3 app:a4 win:0x1 win:0x2 app:a5 app:a6 app:a7 app:a8", "five apps above the windows");
    assert.strictEqual(keys({ apps: [], windows, settings, files }, "fire", 1), "win:0x1 set:e4:fire file:/a", "perKind of each");
    assert.strictEqual(keys({ apps: [app("a", "Fire"), app("a", "Fire 2"), null], windows: [windows[0], windows[0]] }, "fire"), "app:a win:0x1", "each key once");
    const one = U.merge({ apps: [app("a", "Fire")], windows }, "fire", 3);
    assert.deepStrictEqual([one[0].kind, one[0].entry.name, one[0].result], ["app", "Fire", undefined]);
    assert.deepStrictEqual([one[1].kind, one[1].entry, one[1].result.name], ["window", undefined, "Fire safety"]);
    ok("five apps, perKind of the others, each key once, and the shape of a row");
}
console.log(`launcher-search: ${n} groups passed`);
