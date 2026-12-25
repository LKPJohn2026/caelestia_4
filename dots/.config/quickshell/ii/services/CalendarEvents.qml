pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import "calendar/days.js" as Days
import "calendar/lunar.js" as Lunar
import "calendar/holidays.js" as Holidays
import "calendar/events.js" as Events

/**
 * caelestia4: what the calendars show beside the days: the user's own events (Directories.calendarPath), public holidays
 * and Vietnamese lunar dates, all worked out on this computer (services/calendar/). It also reminds of the events, so
 * shell.qml loads it with no calendar on the screen. Days are "yyyy-MM-dd" keys (days.js).
 * - The file is written whole at each change. One that can't be read is never written over: it is moved aside first, and
 *   until that has worked nothing is saved.
 * - Reminders follow DateTime's clock, which ticks once a minute for the whole shell; there is no timer here. At each
 *   minute one number is compared. The clock is the real time, so a reminder that fell into a suspend comes after it.
 * - An event's title goes into the notification's body only: the lock screen shows apps and summaries, never bodies.
 */
Singleton {
    id: root

    property var events: []
    property bool loaded // the file was read, or there is none yet: changes can be saved
    property var drafts: ({}) // {day: text typed for it}: a dashboard that closes when the pointer leaves keeps it

    readonly property var byDate: {
        const out = {};
        for (const e of root.events)
            out[e.date] = [...(out[e.date] ?? []), e];
        for (const day in out)
            out[day] = Events.sortDay(out[day]);
        return out;
    }

    readonly property var options: Config.options.calendar
    // The country whose holidays are marked, "" for none. Automatic: Vietnam's, when the system's region or the shell's
    // language says so
    readonly property string country: {
        const wanted = root.options.holidays;
        if (wanted !== "auto")
            return Holidays.countries().includes(wanted) ? wanted : "";
        const region = Quickshell.env("LC_ALL") || Quickshell.env("LC_TIME") || Quickshell.env("LANG") || "";
        return /_VN\b/.test(region) || Translation.languageCode === "vi_VN" ? "VN" : "";
    }
    property var holidayYears: ({}) // {"country/year": {day: [key, ...]}}, filled as years are looked at

    readonly property int remindMinutes: root.options.remindMinutes
    readonly property int minute: Math.floor(DateTime.clock.date.getTime() / 60000)
    readonly property real nextDueAt: root.loaded ? Events.nextDue(root.events, root.remindMinutes) : Infinity

    // The singleton is made on first use: shell.qml calls load() at start
    function load(): void {
    }

    // ---- days

    // The day a Date is in, here
    function dayOf(d: date): string {
        return Days.key(d.getFullYear(), d.getMonth() + 1, d.getDate());
    }

    function today(): string {
        return root.dayOf(DateTime.clock.date);
    }

    // What is left of today: its holidays, then the events that aren't over, [{time, title, holiday}]
    readonly property var ahead: {
        const now = Qt.formatTime(DateTime.clock.date, "HH:mm");
        const day = root.today();
        return [...root.holidaysOn(day).map(k => ({
                        time: "",
                        title: root.holidayName(k),
                        holiday: true
                    })), ...root.eventsOn(day).filter(e => !e.time || (e.end || e.time) >= now).map(e => ({
                        time: root.timeText(e),
                        title: e.title,
                        holiday: false
                    }))];
    }

    // At noon, for the texts: no time zone's summer time begins or ends then
    function dateOf(day: string): date {
        const [y, m, d] = Days.parse(day);
        return new Date(y, m - 1, d, 12);
    }

    function eventsOn(day: string): var {
        return root.byDate[day] ?? [];
    }

    function holidaysOn(day: string): var {
        if (root.country === "")
            return [];
        const year = `${root.country}/${day.slice(0, 4)}`;
        // (only kept, not announced: a binding that asks isn't run again for it)
        if (!root.holidayYears[year])
            root.holidayYears[year] = Holidays.forYear(root.country, Number(day.slice(0, 4)));
        return root.holidayYears[year][day] ?? [];
    }

    function holidayName(key: string): string {
        switch (key) {
        case "newYear":
            return Translation.tr("New Year's Day");
        case "tetEve":
            return Translation.tr("Tet: New Year's Eve");
        case "tet1":
        case "tet2":
        case "tet3":
            return Translation.tr("Tet: day %1").arg(key.slice(3));
        case "hungKings":
            return Translation.tr("Hung Kings' Festival");
        case "reunification":
            return Translation.tr("Reunification Day");
        case "labour":
            return Translation.tr("Labour Day");
        case "national":
            return Translation.tr("National Day");
        case "culture":
            return Translation.tr("Vietnam Culture Day");
        }
        return key;
    }

    // A small number for under a day: the lunar day, with the month on the first of one ("1/3")
    function lunarShort(day: string): string {
        const l = Lunar.toLunar(...Days.parse(day));
        return !l ? "" : l.day === 1 ? `1/${l.month}` : String(l.day);
    }

    function lunarText(day: string): string {
        const l = Lunar.toLunar(...Days.parse(day));
        if (!l)
            return "";
        return (l.leap ? Translation.tr("Lunar date: %1 (leap month)") : Translation.tr("Lunar date: %1")).arg(`${l.day}/${l.month}`);
    }

    // "14:00", "14:00 – 15:30" or "All day", as the clock is set
    function timeText(event: var): string {
        const one = t => Translation.formatTime(new Date(2000, 0, 1, ...t.split(":").map(Number)));
        if (!event.time)
            return Translation.tr("All day");
        return event.end ? `${one(event.time)} – ${one(event.end)}` : one(event.time);
    }

    // What a screen reader says for a day
    function spoken(day: string): string {
        const count = root.eventsOn(day).length;
        const parts = [Translation.formatDate(root.dateOf(day), "weekdayMonthDay"), ...root.holidaysOn(day).map(k => root.holidayName(k))];
        if (count > 0)
            parts.push(count === 1 ? Translation.tr("1 event") : Translation.tr("%1 events").arg(count));
        return parts.join(", ");
    }

    // ---- changes

    // Adds what was typed for a day. "" when it was, else what is wrong: "title" (nothing but a time) or "file"
    function add(day: string, line: string): string {
        if (!root.loaded)
            return "file";
        const parsed = Events.parseLine(line);
        if (parsed.error)
            return parsed.error;
        const now = DateTime.clock.date.getTime();
        const event = {
            id: `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`,
            date: day,
            time: parsed.time,
            end: parsed.end,
            title: parsed.title,
            remindedAt: 0
        };
        // Written down after it began, or a day's own event after eight: nothing to remind of
        if (Events.tellBy(event) <= now)
            event.remindedAt = now;
        root.save([...root.events, event]);
        root.remindIfDue();
        return "";
    }

    function errorText(error: string): string {
        return error === "title" ? Translation.tr("Write what the event is") : error === "file" ? Translation.tr("The calendar can't be saved right now") : "";
    }

    // Takes an event out, and returns it for restore()
    function remove(id: string): var {
        const event = root.events.find(e => e.id === id) ?? null;
        if (event && root.loaded)
            root.save(root.events.filter(e => e.id !== id));
        return event;
    }

    function restore(event: var): void {
        if (root.loaded && !root.events.some(e => e.id === event.id))
            root.save([...root.events, event]);
    }

    function setDraft(day: string, text: string): void {
        if (text)
            root.drafts[day] = text;
        else
            delete root.drafts[day];
    }

    function save(list: var): void {
        root.events = list;
        file.setText(JSON.stringify({
            version: 1,
            events: list
        }, null, 2));
    }

    // ---- reminders

    onMinuteChanged: root.remindIfDue()
    onNextDueAtChanged: Qt.callLater(root.remindIfDue)

    function remindIfDue(): void {
        const now = DateTime.clock.date.getTime();
        if (!Config.ready || !(root.nextDueAt <= now))
            return;
        const found = Events.due(root.events, now, root.remindMinutes);
        const marked = [...found.remind, ...found.late].map(e => e.id);
        // Saved before it is said: a shell that ends in between must not say it again and again
        root.save(root.events.map(e => marked.includes(e.id) ? Object.assign({}, e, {
                remindedAt: now
            }) : e));
        if (found.remind.length > 3)
            root.notify(Translation.tr("%1 events are due").arg(found.remind.length), "");
        else
            for (const e of Events.sortDay(found.remind))
                root.notify(root.reminderText(e), e.title);
    }

    // With the day when that isn't today: reminded a day ahead, or after a night with the computer off
    function reminderText(event: var): string {
        const day = event.date === root.today() ? "" : Translation.formatDate(root.dateOf(event.date), "weekdayMonthDay");
        if (!event.time)
            return day ? Translation.tr("Reminder · %1").arg(day) : Translation.tr("Reminder · today");
        return Translation.tr("Reminder · %1").arg([day, root.timeText(event)].filter(t => t).join(" · "));
    }

    function notify(summary: string, text: string): void {
        // (the notification server reads markup in a body, and notify-send itself \n, \t and the like)
        const body = text.replace(/\\/g, "\\\\").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        Quickshell.execDetached(["notify-send", "-a", Translation.tr("Calendar"), "--", summary, body]);
    }

    // ---- the file

    function readFile(text: string): void {
        let data = null;
        try {
            data = JSON.parse(text);
        } catch (e) {}
        if (data?.version !== 1 || !(data.events instanceof Array)) {
            const now = new Date();
            const kept = `${Directories.calendarPath}.broken-${Qt.formatDateTime(now, "yyyyMMdd-hhmmss")}`;
            console.warn("[CalendarEvents] the file can't be read: moving it aside");
            aside.kept = kept;
            aside.exec(["mv", "-T", "--", Directories.calendarPath, kept]);
            return;
        }
        root.events = data.events.filter(e => Events.isEvent(e));
        root.loaded = true;
        Qt.callLater(root.remindIfDue);
    }

    Process {
        id: aside

        property string kept

        onExited: exitCode => {
            if (exitCode !== 0) {
                console.warn(`[CalendarEvents] it couldn't be moved (${exitCode}): nothing is saved`);
                return;
            }
            root.loaded = true;
            root.notify(Translation.tr("Calendar"), Translation.tr("The calendar file couldn't be read. It was kept as %1, and a new one was started").arg(kept.split("/").pop()));
        }
    }

    Connections {
        function onReadyChanged(): void {
            root.remindIfDue();
        }

        target: Config
    }

    FileView {
        id: file

        path: Directories.calendarPath
        printErrors: false
        onLoaded: {
            if (!root.loaded)
                root.readFile(text());
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                root.loaded = true;
            else
                console.warn(`[CalendarEvents] the file can't be opened (${FileViewError.toString(error)}): nothing is saved`);
        }
        onSaveFailed: error => console.warn(`[CalendarEvents] saving failed (${FileViewError.toString(error)})`)
    }
}
