#!/usr/bin/env node
// caelestia4: tests of services/calendar/*.js. Usage: tools/tests/calendar/run.sh (which runs it in several time zones).
// The lunar dates and leap months below are known from published calendars, not taken from what the code under test gives.
"use strict";
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const DIR = path.join(__dirname, "../../../dots/.config/quickshell/ii/services/calendar");
// QML's .import lines become the modules given here
function load(file, names, modules = {}) {
    const text = fs.readFileSync(path.join(DIR, file), "utf8");
    assert.ok(text.startsWith(".pragma library\n"), `${file} is a library`);
    const imports = [...text.matchAll(/^\.import "(.+)" as (\w+)$/gm)].map(m => m[2]);
    assert.deepStrictEqual(imports, Object.keys(modules), `${file} imports ${imports}`);
    return new Function(...imports, text.replace(/^\.(pragma|import) .*$/gm, "") + `\nreturn { ${names.join(", ")} };`)(...Object.values(modules));
}
const D = load("days.js", ["number", "date", "key", "parse", "step", "isWeekend", "weekOfRow"]);
const L = load("lunar.js", ["toLunar", "fromLunar", "months"], { Days: D });
const H = load("holidays.js", ["countries", "forYear"], { Days: D, Lunar: L });
const E = load("events.js", ["parseLine", "isEvent", "sortDay", "startsAt", "tellBy", "dueAt", "nextDue", "due"], { Days: D });
const ok = name => console.log("ok: " + name);
const same = (got, want, name) => { assert.deepStrictEqual(got, want, name); ok(name); };

// ---- days
{
    let n = D.number(1975, 12, 31);
    for (const at = new Date(Date.UTC(1976, 0, 1)); at.getUTCFullYear() < 2101; at.setUTCDate(at.getUTCDate() + 1)) {
        n++;
        const date = [at.getUTCFullYear(), at.getUTCMonth() + 1, at.getUTCDate()];
        assert.strictEqual(D.number(...date), n);
        assert.deepStrictEqual(D.date(n), date);
        assert.strictEqual(D.isWeekend(D.key(...date)), [0, 6].includes(at.getUTCDay()));
    }
    ok("every day of 1976 to 2100: its number, back, and its weekend");
    same([D.step("2028-02-28", 1), D.step("2027-01-01", -1), D.step("2026-03-31", 7)], ["2028-02-29", "2026-12-31", "2026-04-07"], "steps over a month's and a year's end");
    same(["2026-02-29", "2026-13-01", "2026-1-1", "x", ""].map(D.parse), [null, null, null, null, null], "days there aren't");
}

// ---- week numbers: by the day in the middle of the row
{
    const cases = [
        // rows from Monday: ISO 8601
        ["2026-12-28", 53], ["2027-01-04", 1], ["2025-12-29", 1], ["2026-04-20", 17], ["2024-12-30", 1], ["2020-12-28", 53],
        // rows from Sunday: the week that Monday to Saturday are in, not that of the Sunday before them
        ["2026-12-27", 53], ["2027-01-03", 1], ["2025-12-28", 1], ["2026-04-19", 17], ["2026-01-04", 2],
        // and from Saturday
        ["2026-04-18", 17]
    ];
    same(cases.map(([day]) => D.weekOfRow(day)), cases.map(c => c[1]), "week numbers of rows from Monday, Sunday and Saturday");
}

// ---- the lunar calendar
{
    const tet = { 1985: "1-21", 2007: "2-17", 2020: "1-25", 2021: "2-12", 2022: "2-1", 2023: "1-22", 2024: "2-10", 2025: "1-29",
        2026: "2-17", 2027: "2-6", 2028: "1-26", 2029: "2-13", 2030: "2-2" };
    same(Object.keys(tet).map(y => L.fromLunar(Number(y), 1, 1).join("-")), Object.entries(tet).map(([y, d]) => `${y}-${d}`), "the first day of Tet");
    same([1985, 2007, 2030].map(y => L.fromLunar(y, 1, 1, false, 8).join("-")), ["1985-2-20", "2007-2-18", "2030-2-3"],
        "China's calendar (UTC+8) in the years when it differs");
    // New moons within minutes of midnight in China
    same([[2012, 8, 17], [2018, 11, 7], [2018, 11, 8]].map(d => { const l = L.toLunar(...d, 8); return `${l.day}/${l.month}`; }), ["1/7", "30/9", "1/10"],
        "months that begin right after midnight");
    const leaps = {};
    for (let y = 1985; y <= 2034; y++)
        for (const m of L.months(y, 7).filter(m => m.leap))
            leaps[m.year] = m.month;
    same([1985, 1987, 2020, 2023, 2025, 2028, 2031, 2033].map(y => leaps[y]), [2, 7, 4, 2, 6, 5, 3, 11], "leap months");
    same([1984, 2022, 2024, 2026, 2027, 2034].map(y => leaps[y]), Array(6).fill(undefined), "years without one");
    same([L.toLunar(2025, 7, 25), L.toLunar(2025, 6, 25), L.toLunar(2025, 1, 28)],
        [{ day: 1, month: 6, leap: true, year: 2025 }, { day: 1, month: 6, leap: false, year: 2025 }, { day: 29, month: 12, leap: false, year: 2024 }],
        "a day in a leap month, in the month before it, and the last of a year");
    let n = 0;
    for (let day = D.number(2020, 1, 1); day <= D.number(2050, 12, 31); day++, n++) {
        const date = D.date(day);
        const l = L.toLunar(...date);
        assert.deepStrictEqual(L.fromLunar(l.year, l.month, l.day, l.leap), date);
    }
    ok(`there and back for ${n} days`);
    for (let y = 1977; y <= 2099; y++)
        assert.ok(L.months(y, 7).every(m => m.days === 29 || m.days === 30) && [12, 13].includes(L.months(y, 7).length), `the months of ${y}`);
    ok("every month has 29 or 30 days, every year 12 or 13 months");
    same([L.toLunar(1975, 12, 31), L.toLunar(2100, 1, 1), L.fromLunar(2100, 1, 1), L.fromLunar(2026, 6, 1, true), L.fromLunar(2025, 1, 31)],
        [null, null, null, null, null], "outside the years it is for, and days there aren't");
}

// ---- holidays
{
    same(H.countries(), ["VN"], "the countries");
    const list = { "2025-01-01": ["newYear"], "2025-01-28": ["tetEve"], "2025-01-29": ["tet1"], "2025-01-30": ["tet2"], "2025-01-31": ["tet3"],
        "2025-04-07": ["hungKings"], "2025-04-30": ["reunification"], "2025-05-01": ["labour"], "2025-09-02": ["national"] };
    const sorted = o => Object.fromEntries(Object.entries(o).sort());
    same(sorted(H.forYear("VN", 2025)), sorted(list), "Vietnam 2025, with no Culture Day yet");
    same([2026, 2027].map(y => H.forYear("VN", y)[`${y}-11-24`]), [["culture"], ["culture"]], "the Culture Day from 2026 on");
    const kings = y => Object.entries(H.forYear("VN", y)).find(([, k]) => k.includes("hungKings"))[0];
    same([2023, 2024, 2026, 2027].map(kings), ["2023-04-29", "2024-04-18", "2026-04-26", "2027-04-16"], "the Hung Kings' day, 2023 with a leap month before it");
    same(H.forYear("XX", 2026), {}, "a country that isn't there");
    same(H.forYear("VN", 2100), { "2100-01-01": ["newYear"], "2100-04-30": ["reunification"], "2100-05-01": ["labour"], "2100-09-02": ["national"], "2100-11-24": ["culture"] },
        "past the lunar calendar's years the others are left");
}

// ---- a typed line
{
    const t = (time, end, title) => ({ time, end, title });
    const cases = [
        ["14:00 dentist", t("14:00", "", "dentist")], ["9:30 call", t("09:30", "", "call")], ["14h họp", t("14:00", "", "họp")],
        ["14h30 họp", t("14:30", "", "họp")], ["2pm tea", t("14:00", "", "tea")], ["2:30 PM tea", t("14:30", "", "tea")], ["2 pm tea", t("14:00", "", "tea")],
        ["12am x", t("00:00", "", "x")], ["12pm x", t("12:00", "", "x")], ["9:00-10:30 gym", t("09:00", "10:30", "gym")],
        ["9:00 – 10:30 gym", t("09:00", "10:30", "gym")], ["9-10h gym", t("09:00", "10:00", "gym")], ["2-4pm gym", t("14:00", "16:00", "gym")],
        ["11-1pm lunch", t("11:00", "13:00", "lunch")], ["14h-15h30 họp", t("14:00", "15:30", "họp")], ["10:00-9:00 x", t("10:00", "", "x")],
        ["2:00-4pm gym", t("14:00", "16:00", "gym")], ["9:00-5pm work", t("09:00", "17:00", "work")], ["08:00-10pm x", t("08:00", "22:00", "x")],
        ["9-10am x", t("09:00", "10:00", "x")], ["12-2am x", t("00:00", "02:00", "x")], ["13-2pm x", t("13:00", "14:00", "x")],
        // Vietnamese's times of the day
        ["2h chiều đi khám", t("14:00", "", "đi khám")], ["2h30 Chiều: họp", t("14:30", "", "họp")], ["2:30 chiều họp", t("14:30", "", "họp")],
        ["7h tối ăn tối", t("19:00", "", "ăn tối")], ["6h sáng chạy bộ", t("06:00", "", "chạy bộ")], ["11h trưa ăn", t("11:00", "", "ăn")],
        ["12h trưa ăn", t("12:00", "", "ăn")], ["1h trưa ăn", t("13:00", "", "ăn")], ["10h đêm x", t("22:00", "", "x")], ["2h đêm bóng đá", t("02:00", "", "bóng đá")],
        ["14h chiều họp", t("14:00", "", "họp")], ["2h-4h chiều họp", t("14:00", "16:00", "họp")], ["2-4h chiều họp", t("14:00", "16:00", "họp")],
        ["9h sáng - 2h chiều họp", t("09:00", "14:00", "họp")], ["11h-1h chiều ăn", t("11:00", "13:00", "ăn")], ["3h-7h tối x", t("15:00", "19:00", "x")],
        ["10h-2h đêm x", t("22:00", "", "x")], ["14:00-1h đêm x", t("14:00", "", "x")], ["2h chiều - 4h họp", t("14:00", "16:00", "họp")], ["2h chiều", { error: "title" }],
        // the word belongs to what follows
        ["2h tối đa", t("02:00", "", "tối đa")], ["8h sáng tạo nội dung", t("08:00", "", "sáng tạo nội dung")], ["9h chiềux", t("09:00", "", "chiềux")],
        // which midnight, and hours that aren't in that part of the day: better no time than a wrong one
        ["12h đêm pháo hoa", t("", "", "12h đêm pháo hoa")], ["14h sáng x", t("", "", "14h sáng x")],
        ["  14:00 :  a  b ", t("14:00", "", "a  b")], ["１４：００ 歯医者", t("14:00", "", "歯医者")],
        // no time in these
        ["3 eggs", t("", "", "3 eggs")], ["9-10 people", t("", "", "9-10 people")], ["25:00 x", t("", "", "25:00 x")], ["14:75 x", t("", "", "14:75 x")],
        ["13pm x", t("", "", "13pm x")], ["14hours of sleep", t("", "", "14hours of sleep")], ["14:00:30 x", t("", "", "14:00:30 x")], ["lunch at 14:00", t("", "", "lunch at 14:00")],
        ["2pmx", t("", "", "2pmx")],
        // whatever else is in it stays as it is
        ["8:00 a \"b\" $(c) `d` <b>e</b> & 'f'", t("08:00", "", "a \"b\" $(c) `d` <b>e</b> & 'f'")], ["a\tb\nc\u0007d", t("", "", "a b c d")],
        ["", { error: "title" }], ["   ", { error: "title" }], ["14:00", { error: "title" }], ["9:00-10:00 ", { error: "title" }]
    ];
    for (const [line, want] of cases)
        assert.deepStrictEqual(E.parseLine(line), want, JSON.stringify(line));
    ok(`${cases.length} typed lines`);
    assert.strictEqual([...E.parseLine("8:00 " + "🎂".repeat(300)).title].length <= 200, true);
    assert.ok(!/[\ud800-\udbff]$/.test(E.parseLine("🎂".repeat(300)).title));
    ok("a long title is cut, never inside a character");
}

// ---- events
const event = (date, time, more) => Object.assign({ id: date + time, date, time, end: "", title: "x", remindedAt: 0 }, more);
{
    const good = event("2026-04-26", "09:00");
    const bad = [null, 1, [], {}, event("2026-02-30", ""), event("2026-04-26", "9:00"), event("2026-04-26", "24:00"), event("2026-04-26", "", { title: "" }),
        event("2026-04-26", "", { end: "x" }), event("2026-04-26", "", { id: "" }), event("2026-04-26", "", { remindedAt: "0" }), event("2026-04-26", undefined)];
    same([E.isEvent(good), ...bad.map(E.isEvent)], [true, ...bad.map(() => false)], "what counts as an event in the file");
    same(E.sortDay([event("2026-04-26", "14:00"), event("2026-04-26", ""), event("2026-04-26", "09:00")]).map(e => e.time), ["", "09:00", "14:00"], "all day first, then by time");
}

// ---- reminders, with a made-up now
{
    const at = (d, h, m = 0) => new Date(2026, 3, d, h, m).getTime();
    const timed = event("2026-04-26", "14:00");
    const allDay = event("2026-04-26", "");
    same([E.dueAt(timed, 10), E.dueAt(timed, 0), E.dueAt(timed, 1440), E.dueAt(allDay, 10), E.dueAt(timed, -1), E.dueAt(allDay, -1)],
        [at(26, 13, 50), at(26, 14), at(25, 14), at(26, 8), null, null], "when to remind");
    same([E.tellBy(timed), E.tellBy(allDay)], [at(26, 14), at(26, 8)], "until when");
    const done = event("2026-04-25", "10:00", { remindedAt: 5 });
    same([E.nextDue([timed, allDay, done], 10), E.nextDue([done], 10), E.nextDue([timed], -1), E.nextDue([], 10)], [at(26, 8), Infinity, Infinity, Infinity], "the next one");
    const due = (now, minutes = 10, list = [timed]) => { const d = E.due(list, now, minutes); return [d.remind.length, d.late.length]; };
    same([due(at(26, 13, 49)), due(at(26, 13, 50)), due(at(26, 16)), due(at(27, 13, 59)), due(at(27, 14)), due(at(27, 15))],
        [[0, 0], [1, 0], [1, 0], [1, 0], [0, 1], [0, 1]], "before, at, after two hours of suspend, and a day late");
    same([due(at(26, 15), 10, [done]), due(at(26, 15), -1), due(at(26, 7, 59), 10, [allDay]), due(at(26, 8), 10, [allDay]), due(at(27, 0), 10, [allDay])],
        [[0, 0], [0, 0], [0, 0], [1, 0], [0, 1]], "told already, turned off, all day");
}
