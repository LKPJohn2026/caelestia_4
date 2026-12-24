pragma Singleton

import QtQuick
import Caelestia.I18n

// caelestia4: a setting's value as the UI says it, for the rows (RowSetting) and the settings search (SearchIndex):
// option labels, On/Off, units ("12 px"), durations in their best unit ("5 min"), quoted text. In one place, because
// the search had its own copy, which missed the days and the durations. Every text is read through Tr when called, so
// a binding that calls these follows the language
QtObject {
    id: root

    // `entry`: the registry entry; `s`: its Setting (its same() compares values), or null
    function format(entry: var, v: var, s: var): string {
        if (v === undefined || v === null)
            return "";
        const opt = (entry?.options ?? []).find(o => s ? s.same(o.value, v) : String(o.value) === String(v));
        if (opt)
            return Tr.tr(opt.label);
        if (typeof v === "boolean" || entry?.type === "bool")
            return v ? Tr.trCtx("On", "setting value") : Tr.trCtx("Off", "setting value");
        if (typeof v === "number" && entry?.type === "duration")
            return formatDuration(v, entry?.unit ?? "ms");
        if (typeof v === "number") {
            const n = String(Math.round(v * (entry?.scale ?? 1) * 100) / 100);
            switch (entry?.unit) {
            case "ms":
                return Tr.tr("%1 ms").arg(n);
            case "s":
                return Tr.tr("%1 s").arg(n);
            case "min":
                return Tr.tr("%1 min").arg(n);
            case "days":
                return Tr.trN("%n day", "%n days", Number(n));
            case "%":
                return Tr.tr("%1 %").arg(n);
            case "px":
                return Tr.tr("%1 px").arg(n);
            case "K":
                return Tr.tr("%1 K").arg(n);
            case "pt":
                return Tr.tr("%1 pt").arg(n);
            case "°":
                return Tr.tr("%1°").arg(n);
            }
            return n;
        }
        if (typeof v === "string")
            return v.length ? "“" + v + "”" : Tr.trCtx("empty", "an empty text setting");
        if (Array.isArray(v))
            return v.length ? Tr.trN("%n item", "%n items", v.length) : Tr.trCtx("none", "an empty list setting");
        return "";
    }

    // Durations (DurationRow). Milliseconds in each unit; the largest unit, not below `unit`, that holds `v` (in
    // `unit`) a whole number of times
    readonly property var durationUnits: ({
            ms: 1,
            s: 1000,
            min: 60000,
            h: 3600000
        })

    function bestDurationUnit(v: real, unit: string): string {
        const ms = v * (durationUnits[unit] ?? 1);
        const order = ["h", "min", "s", "ms"];
        for (const u of order) {
            if (durationUnits[u] < (durationUnits[unit] ?? 1))
                break;
            if (ms !== 0 && Math.abs(ms) >= durationUnits[u] && Math.abs(ms % durationUnits[u]) < 1e-6)
                return u;
        }
        return unit;
    }

    function durationUnitText(u: string): string {
        switch (u) {
        case "ms":
            return Tr.trCtx("ms", "unit after a number");
        case "s":
            return Tr.trCtx("s", "unit after a number");
        case "min":
            return Tr.trCtx("min", "unit after a number");
        case "h":
            return Tr.trCtx("h", "unit after a number");
        }
        return u;
    }

    function formatDuration(v: real, unit: string): string {
        const u = bestDurationUnit(v, unit);
        const n = Math.round(v * (durationUnits[unit] ?? 1) / durationUnits[u] * 100) / 100;
        // TRANSLATORS: a duration, e.g. "5 min": %1 the number, %2 the unit
        return Tr.trCtx("%1 %2", "a duration").arg(n).arg(durationUnitText(u));
    }
}
