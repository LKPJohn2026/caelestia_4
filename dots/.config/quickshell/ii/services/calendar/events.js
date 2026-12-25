.pragma library
.import "days.js" as Days
// caelestia4: the calendar's own events: reading a typed line, their order, and when each is to be reminded of. Pure
// functions (the caller gives the time it is), so tools/tests/calendar can load this in node.
// An event: {id, date: "yyyy-MM-dd", time: "HH:mm" or "" for all day, end: "HH:mm" or "", title, remindedAt: epoch ms or 0}

const TITLE_MAX = 200;
const ALL_DAY_AT = "08:00"; // when a day's own events are reminded of
const LATE_MS = 24 * 3600 * 1000;

// What stands after an hour and says which half of the day it is in: am and pm, and Vietnamese's times of the day (2h chiều
// is 14:00). Each gives the hour in 24, or -1 where the two don't fit. 12 at night is one of those: it can be meant as
// this day's end, which would be the next day's 0:00
const HALVES = {
    "a": h => h < 1 || h > 12 ? -1 : h % 12,
    "p": h => h < 1 || h > 12 ? -1 : h % 12 + 12,
    "sáng": h => h < 12 ? h : -1,
    "trưa": h => h >= 1 && h <= 3 ? h + 12 : h >= 10 && h <= 15 ? h : -1,
    "chiều": h => h < 1 ? -1 : h < 12 ? h + 12 : h,
    "tối": h => h < 5 || h === 12 ? -1 : h < 12 ? h + 12 : h,
    "đêm": h => h === 12 ? -1 : h > 5 && h < 12 ? h + 12 : h
};

// A time as people write one: 14:00, 9:30 pm, 14h, 14h30, 2pm, 2h chiều. A number alone isn't one ("3 eggs"), and some
// of those words begin another one ("tối đa" is "at most")
const TIME = "(\\d{1,2})(?::(\\d\\d)(?: ?([ap])m)?|h(\\d\\d)?| ?([ap])m)(?![\\w:])"
    + "(?: ?(sáng|trưa|chiều|tối|đêm)(?=[\\s,.:;–-]|$)(?! (?:đa|thiểu|ưu|tạo|kiến|tác)(?:\\s|$)))?";
const START = new RegExp(`^${TIME}`, "i");
// The first of two may leave out what the second says: 9-10h, 2-4pm
const RANGE = new RegExp(`^(?:${TIME}|(\\d{1,2})) ?[-–] ?${TIME}`, "i");

// Minutes since midnight, -1 for a time there isn't (25:00, 14:75, 13pm)
function minutes(hour, minute, half) {
    const h = half ? HALVES[half.toLowerCase()](Number(hour)) : Number(hour);
    const m = Number(minute || 0);
    return h < 0 || h > 23 || m > 59 ? -1 : h * 60 + m;
}

// When something begins whose end alone says the half of the day: 2-4pm at 14:00, 11-1pm at 11:00, 10h-2h đêm at 22:00.
// The last such time before the end, else the evening before it. 02:00 with its zero, and 13 and up, say it themselves
function beginningOf(hour, minute, end) {
    const at = minutes(hour, minute);
    if (at < 0 || at >= 780 || /^0/.test(hour))
        return at;
    const later = at < 720 ? at + 720 : at;
    return later < end ? later : at < end ? at : at < 720 ? later : at - 720;
}

function clock(mins) {
    return `${String(Math.floor(mins / 60)).padStart(2, "0")}:${String(mins % 60).padStart(2, "0")}`;
}

function cleanTitle(text) {
    const line = String(text ?? "").replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029]+/g, " ").trim();
    return [...line].slice(0, TITLE_MAX).join("").trim();
}

// {time, end, title} of a typed line, or {error: "title"} when it says nothing. What isn't a time stays in the title
function parseLine(text) {
    const line = cleanTitle(text);
    // Input methods type full-width digits and colons: each is one character, so what follows is at the same place
    const head = line.replace(/[\uff10-\uff19\uff1a]/g, c => String.fromCharCode(c.charCodeAt(0) - 0xfee0));
    let time = -1;
    let end = -1;
    let length = 0;
    const range = RANGE.exec(head);
    if (range) {
        const half = range[3] ?? range[5] ?? range[6];
        const endHalf = range[10] ?? range[12] ?? range[13];
        const hour = range[1] ?? range[7];
        const minute = range[2] ?? range[4];
        end = minutes(range[8], range[9] ?? range[11], endHalf);
        time = endHalf && !half && end >= 0 ? beginningOf(hour, minute, end) : minutes(hour, minute, half);
        // 2h chiều - 4h ends in the afternoon too
        if (half && !endHalf && end >= 0 && end <= time && end + 720 > time && end < 720)
            end += 720;
        if (time >= 0 && end >= 0)
            length = range[0].length;
        else
            time = -1;
    }
    const start = length ? null : START.exec(head);
    if (start) {
        end = -1;
        time = minutes(start[1], start[2] ?? start[4], start[3] ?? start[5] ?? start[6]);
        if (time >= 0)
            length = start[0].length;
    }
    const title = length ? line.slice(length).replace(/^[\s,:;–-]+/, "") : line;
    if (!title)
        return { error: "title" };
    return { time: time < 0 ? "" : clock(time), end: time >= 0 && end > time ? clock(end) : "", title };
}

function isTime(text) {
    return typeof text === "string" && /^([01]\d|2[0-3]):[0-5]\d$/.test(text);
}

// Whether something read from the file is an event this can show
function isEvent(e) {
    return e !== null && typeof e === "object" && typeof e.id === "string" && e.id !== "" && typeof e.date === "string"
        && Days.parse(e.date) !== null && (e.time === "" || isTime(e.time)) && (e.end === "" || isTime(e.end))
        && typeof e.title === "string" && e.title !== "" && typeof e.remindedAt === "number";
}

// All day first, then by time
function sortDay(list) {
    return [...list].sort((a, b) => a.time < b.time ? -1 : a.time > b.time ? 1 : 0);
}

// (the computer's own time: an event at nine is at nine wherever that is)
function startsAt(event) {
    const [y, m, d] = Days.parse(event.date);
    const [hour, minute] = (event.time || "00:00").split(":").map(Number);
    return new Date(y, m - 1, d, hour, minute).getTime();
}

// From when on a reminder comes too late to be one. An event without a time has no beginning, only its hour to remind
function tellBy(event) {
    return startsAt(event.time ? event : { date: event.date, time: ALL_DAY_AT });
}

// When to remind of it, epoch ms; null when reminders are off (minutesBefore below 0)
function dueAt(event, minutesBefore) {
    if (minutesBefore < 0)
        return null;
    return event.time ? tellBy(event) - minutesBefore * 60000 : tellBy(event);
}

// The first reminder still to come or overdue, epoch ms; Infinity when there is none
function nextDue(events, minutesBefore) {
    return events.reduce((first, e) => {
        const at = e.remindedAt ? null : dueAt(e, minutesBefore);
        return at === null ? first : Math.min(first, at);
    }, Infinity);
}

// What is to be reminded of now, and what is too old for it (the computer was off): that one is only marked
function due(events, now, minutesBefore) {
    const waiting = events.filter(e => {
        const at = e.remindedAt ? null : dueAt(e, minutesBefore);
        return at !== null && at <= now;
    });
    return { remind: waiting.filter(e => now - startsAt(e) < LATE_MS), late: waiting.filter(e => now - startsAt(e) >= LATE_MS) };
}
