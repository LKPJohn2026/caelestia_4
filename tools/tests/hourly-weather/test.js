// caelestia4: unit tests of modules/caelestia/utils/hourly.js, run by run.sh with node (offline, no clock).
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const shell = process.argv[2];
const H = {};
vm.createContext(H);
vm.runInContext(fs.readFileSync(path.join(shell, "modules/caelestia/utils/hourly.js"), "utf8").replace(/^\.pragma library\s*$/m, ""), H);

let failed = 0;
function same(got, want, what) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) failed++;
    console.log(`${ok ? "ok" : "FAIL"}: ${what}${ok ? "" : `: got ${JSON.stringify(got)}, wanted ${JSON.stringify(want)}`}`);
}

// An answer as Open-Meteo sends it: `days` days from 25 December, 00:00 there. Hour i has i degrees and i % 101 %, and it is light from
// 7:00 to 17:00
function answer(offset, days = 7) {
    const time = [], temperature_2m = [], precipitation_probability = [], weather_code = [], is_day = [];
    for (let i = 0; i < days * 24; i++) {
        time.push(new Date(Date.UTC(2026, 11, 25, i)).toISOString().slice(0, 16));
        temperature_2m.push(i + 0.5);
        precipitation_probability.push(i % 101);
        weather_code.push(i % 4);
        is_day.push(i % 24 >= 7 && i % 24 < 17 ? 1 : 0);
    }
    return { utc_offset_seconds: offset, hourly: { time, temperature_2m, precipitation_probability, weather_code, is_day } };
}
// The moment a clock at the location says this
const at = (offset, day, h, min) => Date.UTC(2026, 11, day, h, min) - offset * 1000;
const now = (list, ms) => list[H.firstIndex(list, ms)];

for (const [zone, offset] of [["Tokyo", 32400], ["New York", -18000], ["Kolkata", 19800], ["London", 0]]) {
    const list = H.parse(answer(offset), 168);
    same(list.length, 168, `${zone}: all 7 days are kept`);
    const e = now(list, at(offset, 25, 13, 40));
    same([e.y, e.mo, e.d, e.h, e.tempC, e.weatherCode], [2026, 12, 25, 13, 13.5, 1], `${zone}: at 13:40 there it is the hour of 13:00`);
    same(e.precipChance, 14, `${zone}: its chance of rain is the one Open-Meteo gives at 14:00`);
    same(now(list, at(offset, 25, 13, 59)).h, 13, `${zone}: 13:59 is still 13:00`);
    same(now(list, at(offset, 25, 14, 0)).h, 14, `${zone}: 14:00 is the next one`);
    const later = now(list, at(offset, 28, 0, 5));
    same([later.d, later.h], [28, 0], `${zone}: an answer of 3 days ago still has the hour`);
    same(H.firstIndex(list, at(offset, 31, 23, 59)), 167, `${zone}: the last hour`);
    same(H.firstIndex(list, at(offset, 32, 0, 0)), -1, `${zone}: nothing once the last hour is over`);
    same(H.firstIndex(list, at(offset, 33, 9, 0)), -1, `${zone}: nothing from an answer of 8 days ago`);
    same(H.firstIndex(list, at(offset, 24, 23, 0)), 0, `${zone}: the first hour when none has begun`);
}

const chances = answer(0, 1);
chances.hourly.precipitation_probability = [5, null, 0, 30, ...Array(20).fill(7)];
delete chances.hourly.precipitation_probability[10];
const list = H.parse(chances, 168);
same(list.slice(0, 3).map(e => e.precipChance), [null, 0, 30], "a chance that isn't known is null, and 0 stays 0");
same([list[9].precipChance, list[23].precipChance], [null, 7], "one that is missing is null; the last hour has its own");
delete chances.hourly.precipitation_probability;
same(H.parse(chances, 168).map(e => e.precipChance).filter(c => c !== null), [], "no chances at all");

const gap = answer(0, 1);
gap.hourly.temperature_2m[13] = null;
same(H.parse(gap, 168).length, 23, "an hour without a temperature is left out");
same(now(H.parse(gap, 168), at(0, 25, 13, 40)).h, 12, "and the one before it stands for it");
const day = H.parse(answer(32400, 1), 24);
same(day.filter(e => !e.night).map(e => e.h), [7, 8, 9, 10, 11, 12, 13, 14, 15, 16], "the dark hours are night");
const unsaid = answer(0, 1);
delete unsaid.hourly.is_day;
same(H.parse(unsaid, 24).some(e => e.night), false, "an answer that doesn't say so has none");
same(["clear_day", "partly_cloudy_day", "rainy"].map(i => H.iconAt(i, true)), ["clear_night", "partly_cloudy_night", "rainy"], "no sun at night");
same(["clear_day", "partly_cloudy_day", "rainy"].map(i => H.iconAt(i, false)), ["clear_day", "partly_cloudy_day", "rainy"], "the day's icons stay");
// Their names are in another file, and what is asked for in a third
const read = file => fs.readFileSync(path.join(shell, "modules/caelestia", file), "utf8");
same(["clear_day", "partly_cloudy_day"].filter(i => !read("utils/Icons.qml").includes(`"${i}"`)), [], "the icons with a sun are called so");
const asked = /"hourly=([^"]*)"/.exec(read("adapters/Weather.qml"))[1].split(",");
same(Object.keys(answer(0).hourly).filter(k => k !== "time" && !asked.includes(k)), [], "all that is read is asked for");
same(H.parse(answer(0), 5).length, 5, "no more than asked for");
const bare = answer(0, 1);
delete bare.utc_offset_seconds;
same(H.parse(bare, 1)[0].epoch, Date.UTC(2026, 11, 25), "no offset counts as none");
same([H.parse({}, 9), H.parse(null, 9), H.parse({ hourly: {} }, 9), H.parse({ hourly: { time: ["x"], temperature_2m: [1] } }, 9)], [[], [], [], []], "an answer without hours");
same([H.firstIndex([], 0), H.firstIndex(undefined, 0)], [-1, -1], "no list, no hour");

process.exit(failed ? 1 : 0);
