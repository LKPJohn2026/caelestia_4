.pragma library
// caelestia4: days as plain numbers and as "yyyy-MM-dd" keys, for the calendar (services/CalendarEvents.qml). No Date
// objects: neither the computer's time zone nor summer time can move a day. tools/tests/calendar loads this in node.

// The Julian day number: an integer that goes up by one from day to day. 0 in it, modulo 7, is a Monday
function number(y, m, d) {
    const a = Math.floor((14 - m) / 12);
    const years = y + 4800 - a;
    return d + Math.floor((153 * (m + 12 * a - 3) + 2) / 5) + 365 * years + Math.floor(years / 4)
        - Math.floor(years / 100) + Math.floor(years / 400) - 32045;
}

// [y, m, d] of such a number
function date(day) {
    const a = day + 32044;
    const b = Math.floor((4 * a + 3) / 146097);
    const c = a - Math.floor(146097 * b / 4);
    const d = Math.floor((4 * c + 3) / 1461);
    const e = c - Math.floor(1461 * d / 4);
    const m = Math.floor((5 * e + 2) / 153);
    return [100 * b + d - 4800 + Math.floor(m / 10), m + 3 - 12 * Math.floor(m / 10), e - Math.floor((153 * m + 2) / 5) + 1];
}

function key(y, m, d) {
    return `${String(y).padStart(4, "0")}-${String(m).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
}

// [y, m, d] of a key, null when it isn't one or there is no such day
function parse(text) {
    const m = /^(\d{4})-(\d\d)-(\d\d)$/.exec(String(text));
    if (!m)
        return null;
    const parts = [Number(m[1]), Number(m[2]), Number(m[3])];
    return date(number(...parts)).join() === parts.join() ? parts : null;
}

function step(text, days) {
    return key(...date(number(...parse(text)) + days));
}

function isWeekend(text) {
    return number(...parse(text)) % 7 > 4;
}

// The number of the week whose row in the calendar begins with this day. The day in the middle of the row decides: for
// weeks from Monday that is Thursday, which makes it the ISO 8601 number; a row from Sunday gets the number of the week
// that most of its days are in, not that of its Sunday, which ISO counts to the week before
function weekOfRow(first) {
    const middle = number(...parse(first)) + 3;
    const thursday = middle - middle % 7 + 3;
    return Math.floor((thursday - number(date(thursday)[0], 1, 1)) / 7) + 1;
}
