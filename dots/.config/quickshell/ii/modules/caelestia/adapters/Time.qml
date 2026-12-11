pragma Singleton

import QtQuick
import Quickshell
import Caelestia.I18n

Singleton {
    id: root

    // caelestia4: number of live Refs from seconds displays (components/misc/Ref.qml)
    property int refCount: 0
    property alias enabled: clock.enabled
    readonly property date date: clock.date
    readonly property int hours: clock.hours
    readonly property int minutes: clock.minutes
    readonly property int seconds: clock.seconds

    readonly property string timeStr: format(Units.twelveHourClock ? "hh:mm:A" : "hh:mm")
    readonly property list<string> timeComponents: timeStr.split(":")
    readonly property string hourStr: timeComponents[0] ?? ""
    readonly property string minuteStr: timeComponents[1] ?? ""
    readonly property string amPmStr: timeComponents[2] ?? ""

    function format(fmt: string): string {
        return Tr.formatDateTime(clock.date, fmt);
    }

    SystemClock {
        id: clock

        // caelestia4: tick every second only while something shows seconds. The seconds parts of the bar clock and
        // the dashboard clock hold a Ref on this singleton (per screen, so a screen's own config counts); everything
        // else shows hours, minutes or the date
        precision: root.refCount > 0 ? SystemClock.Seconds : SystemClock.Minutes
    }

    // caelestia4: Qt timers stop counting during suspend, so after a resume (or a wall-clock jump) the minute tick can
    // be up to 60 s late. A cheap check every 10 s (no process) re-reads the time when the shown minute is wrong.
    Timer {
        running: root.refCount === 0 && clock.enabled
        repeat: true
        interval: 10000
        onTriggered: {
            const now = new Date();
            const shown = clock.date;
            if (now.getMinutes() !== shown.getMinutes() || now.getHours() !== shown.getHours()
                    || now.getDate() !== shown.getDate()) {
                clock.enabled = false;
                clock.enabled = true;
            }
        }
    }
}
