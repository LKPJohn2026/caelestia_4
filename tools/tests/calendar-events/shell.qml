// caelestia4: services/CalendarEvents.qml run for real, offscreen. One case per start ($CE_CASE); time only moves when a
// step sets the clock. A step waits for a line in the stubs' log ($CE_LOG), then acts. run.sh compares the log, the file
// and the SAYS lines.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

ShellRoot {
    id: root

    readonly property var cal: CalendarEvents
    property int at: 0

    function say(...what) { console.log("SAYS " + what.join(" ")); }
    function clock(day, hour, minute) { DateTime.clock.date = new Date(2026, 3, day, hour, minute); }
    function quit() { console.log("LOOP DONE"); Qt.quit(); }

    // [the line to wait for ("" for none), what to do then]
    readonly property var cases: ({
        first: [
            ["", () => {
                say("add", cal.add("2026-04-26", "14:00 dentist <b>& D:\\new"), cal.add("2026-04-26", "14:00"), cal.add("2026-04-26", "08:00 past"), cal.add("2026-04-27", "tomorrow"));
                say("events", cal.eventsOn("2026-04-26").map(e => e.time + e.title).join("|"));
                clock(26, 13, 49);
                // (nothing is due: were something said now, it would be in the log before the next line)
                clock(26, 13, 50);
            }],
            ["dentist", () => { clock(26, 13, 51); clock(26, 15, 0); clock(27, 8, 0); }],
            ["tomorrow", () => {
                const gone = cal.remove(cal.eventsOn("2026-04-27")[0].id);
                say("removed", gone.title, cal.eventsOn("2026-04-27").length);
                cal.restore(gone);
                cal.restore(gone);
                say("restored", cal.eventsOn("2026-04-27").length);
                cal.add("2026-04-27", "9:00-10:00 last");
                clock(27, 8, 50);
            }],
            ["last", quit]
        ],
        // What was told before isn't told again; what is a day late is only marked; four at once are one
        again: [
            ["", () => { clock(27, 9, 0); clock(28, 12, 0); for (const t of ["a", "b", "c", "d"]) cal.add("2026-04-28", "13:00 " + t); clock(28, 12, 55); }],
            ["events are due", () => { say("marked", cal.events.every(e => e.remindedAt > 0)); quit(); }]
        ],
        off: [
            ["", () => { cal.add("2026-04-26", "14:00 quiet"); clock(26, 14, 30); say("due", cal.nextDueAt); Config.options.calendar.remindMinutes = 0; }],
            ["quiet", quit]
        ],
        morning: [
            ["", () => {
                clock(26, 0, 30);
                cal.add("2026-04-26", "flowers");
                clock(26, 7, 59);
                clock(26, 8, 0);
            }],
            ["flowers", () => {
                cal.add("2026-04-26", "too late");
                cal.add("2026-04-28", "2h chiều khám");
                say("clock", cal.eventsOn("2026-04-28").map(e => e.time + e.title).join("|"));
                cal.remove(cal.eventsOn("2026-04-28")[0].id);
                Config.options.calendar.remindMinutes = 1440;
                cal.add("2026-04-27", "14:00 doctor");
                clock(26, 14, 0);
            }],
            ["doctor", () => {
                Config.options.calendar.remindMinutes = 10;
                cal.add("2026-04-27", "23:00 train");
                // (the computer was off at 22:50)
                clock(28, 9, 0);
            }],
            ["train", quit]
        ],
        broken: [
            ["couldn't be read", () => { say("after", cal.add("2026-04-26", "new")); quit(); }]
        ],
        stuck: [
            ["mv", () => { say("add", cal.add("2026-04-26", "x"), cal.events.length); quit(); }]
        ],
        holidays: [
            ["", () => {
                say("auto", cal.country, cal.holidaysOn("2026-04-26").join());
                Config.options.calendar.holidays = "none";
                say("none", cal.country, cal.holidaysOn("2026-04-26").length);
                Translation.languageCode = "vi_VN";
                Config.options.calendar.holidays = "auto";
                say("language", cal.country, cal.holidayName(cal.holidaysOn("2026-02-18")[0]), cal.lunarShort("2026-04-17"), cal.lunarText("2025-07-25"));
                say("spoken", cal.spoken("2026-09-02"));
                quit();
            }]
        ]
    })
    readonly property var steps: cases[Quickshell.env("CE_CASE")]

    function next() {
        steps[at][1]();
        at += 1;
        if (at < steps.length)
            waiter.look(steps[at][0]);
    }

    Component.onCompleted: {
        cal.load();
        ready.start();
    }
    // The file is read beside this; the cases that begin with a line in the log wait for that instead
    Timer {
        id: ready
        interval: 10
        onTriggered: {
            if (root.steps[0][0] !== "")
                waiter.look(root.steps[0][0]);
            else if (root.cal.loaded)
                root.next();
            else
                ready.restart();
        }
    }
    Process {
        id: waiter
        function look(line) {
            command = ["sh", "-c", 'until grep -qsF -- "$2" "$1"; do sleep 0.05; done', "sh", Quickshell.env("CE_LOG"), line];
            running = true;
        }
        onExited: root.next()
    }
}
