.pragma library

// caelestia4: Open-Meteo's hourly forecast (adapters/Weather.qml) as a list for the dashboard's weather page.
// Pure functions, tested by tools/tests/hourly-weather. The hours in the answer are the location's own ("timezone=auto"),
// which needn't be this PC's: a Date may never read them as local time.

const HOUR = 3600000;

// The answer's hours, at most `limit`, from the location's midnight on. Of each: `epoch` is the real moment it starts, in
// ms; y, mo (from 1), d and h are what a clock at the location says then; precipChance is null when it isn't known; night is
// whether it is dark there.
function parse(json, limit) {
    const times = json?.hourly?.time;
    if (!times)
        return [];
    const offset = Number(json.utc_offset_seconds ?? 0) * 1000;
    // Not Number() alone: it makes 0 out of null, and Open-Meteo sends null for what it doesn't know
    const value = (name, i) => {
        const v = json.hourly[name]?.[i];
        return typeof v === "number" && isFinite(v) ? v : null;
    };
    const list = [];
    for (let i = 0; i < times.length && list.length < limit; i++) {
        const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)/.exec(String(times[i]));
        const tempC = value("temperature_2m", i);
        if (!m || tempC === null)
            continue;
        const [y, mo, d, h, min] = m.slice(1).map(Number);
        list.push({
            epoch: Date.UTC(y, mo - 1, d, h, min) - offset,
            y: y,
            mo: mo,
            d: d,
            h: h,
            tempC: tempC,
            // Open-Meteo's chance is the one of the hour BEFORE its time, so what is said at 14:00 is about 13:00 to 14:00
            precipChance: value("precipitation_probability", i + 1 < times.length ? i + 1 : i),
            weatherCode: value("weather_code", i),
            night: value("is_day", i) === 0
        });
    }
    return list;
}

// The icon of a clear or partly cloudy hour has a sun in it (Icons.getWeatherIcon); at night it is a moon
function iconAt(icon, night) {
    const dark = {
        clear_day: "clear_night",
        partly_cloudy_day: "partly_cloudy_night"
    };
    return night && dark[icon] || icon;
}

// The entry of the hour it is now: the last one that has begun, the first when none has. -1 when there is none, or when
// all of them are over
function firstIndex(list, nowMs) {
    if (!(list?.length > 0) || nowMs >= list[list.length - 1].epoch + HOUR)
        return -1;
    let found = 0;
    for (let i = 1; i < list.length && list[i].epoch <= nowMs; i++)
        found = i;
    return found;
}
