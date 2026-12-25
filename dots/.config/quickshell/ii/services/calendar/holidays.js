.pragma library
.import "days.js" as Days
.import "lunar.js" as Lunar
// caelestia4: public holidays by country, worked out here: no list is fetched. Only keys; CalendarEvents.holidayName() has
// their names. A country is one function in COUNTRIES. tools/tests/calendar loads this in node.
//
// Days off that a government adds from year to year (the rest of the Tet week, the second day at Vietnam's National Day,
// a day in lieu of a weekend) aren't known in advance, so they aren't in here. The law can change too: look once a year.

const COUNTRIES = {
    // Labour Code 2019, article 112; the Culture Day by Resolution 28/2026/QH16, in force since 1 July 2026
    "VN": year => {
        const tet = Lunar.fromLunar(year, 1, 1);
        const kings = Lunar.fromLunar(year, 3, 10);
        const list = [["newYear", [year, 1, 1]], ["reunification", [year, 4, 30]], ["labour", [year, 5, 1]],
            ["national", [year, 9, 2]]];
        if (tet) {
            const first = Days.number(...tet);
            list.push(["tetEve", Days.date(first - 1)], ["tet1", tet], ["tet2", Days.date(first + 1)], ["tet3", Days.date(first + 2)]);
        }
        if (kings)
            list.push(["hungKings", kings]);
        if (year >= 2026)
            list.push(["culture", [year, 11, 24]]);
        return list;
    }
};

function countries() {
    return Object.keys(COUNTRIES);
}

// {"yyyy-MM-dd": [key, ...]}, empty for a country that isn't here
function forYear(country, year) {
    const out = {};
    for (const [name, date] of COUNTRIES[country] ? COUNTRIES[country](year) : []) {
        const key = Days.key(...date);
        out[key] = [...(out[key] ?? []), name];
    }
    return out;
}
