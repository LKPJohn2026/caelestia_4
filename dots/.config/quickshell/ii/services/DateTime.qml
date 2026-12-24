pragma Singleton
pragma ComponentBehavior: Bound
import qs
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * A nice wrapper for date and time strings.
 */
Singleton {
    id: root

    property var clock: SystemClock {
        id: clock
        precision: {
            if (Config.options.time.secondPrecision || GlobalStates.screenLocked)
                return SystemClock.Seconds;
            return SystemClock.Minutes;
        }
    }
    // caelestia4: in the chosen language and its order (Translation), not the system's (Qt.locale()). `time` is the whole
    // text to show; a clock that draws its parts takes Translation.timeParts(), as 午後3:04 has the marker first
    property string time: Translation.formatTime(clock.date)
    property string shortDate: Translation.formatPattern(clock.date, Config.options?.time.shortDateFormat ?? "dd/MM")
    property string date: {
        const pattern = Config.options?.time.dateWithYearFormat ?? "dd/MM/yyyy";
        return Translation.formatPattern(clock.date, pattern === "dd/MM/yyyy" ? Translation.datePatterns.numericYear : pattern);
    }
    property string longDate: Translation.formatPattern(clock.date, Config.options?.time.dateFormat ?? "ddd, dd/MM")
    property string collapsedCalendarFormat: Translation.formatDate(clock.date, "weekdayMonthDay")
    // caelestia4: from end4-pC, for pcwidgets' pixel clock (one glyph per digit)
    readonly property bool use12HourFormat: (Config.options?.time.format ?? "hh:mm").toLowerCase().indexOf("ap") !== -1
    readonly property int hour24: clock.date.getHours()
    readonly property int hour12: (hour24 % 12 === 0) ? 12 : hour24 % 12
    readonly property string hourStr: (use12HourFormat ? hour12 : hour24).toString().padStart(2, "0")
    readonly property string minuteStr: clock.date.getMinutes().toString().padStart(2, "0")
    readonly property string digitH0: hourStr.charAt(0)
    readonly property string digitH1: hourStr.charAt(1)
    readonly property string digitM0: minuteStr.charAt(0)
    readonly property string digitM1: minuteStr.charAt(1)
    // caelestia4: in the language's units; days, hours and minutes
    readonly property string uptime: Translation.duration(uptimeTotalMinutes * 60, 3)
    // caelestia4: the one /proc/uptime reader. SysInfo (dashboard "up %1") and the pcwidgets user card build their own
    // uptime text from these instead of their own FileView or `cat` process. uptimeTotalMinutes changes once a minute,
    // so minute-resolution bindings re-evaluate only then.
    property int uptimeSeconds: 0
    readonly property int uptimeTotalMinutes: Math.floor(uptimeSeconds / 60)

    Timer {
        interval: 10
        running: true
        repeat: true
        onTriggered: {
            fileUptime.reload();
            const textUptime = fileUptime.text();
            const uptimeSeconds = Number(textUptime.split(" ")[0] ?? 0);
            if (!isNaN(uptimeSeconds))
                root.uptimeSeconds = Math.floor(uptimeSeconds);
            interval = Config.options?.resources?.updateInterval ?? 3000;
        }
    }

    FileView {
        id: fileUptime

        path: "/proc/uptime"
    }
}
