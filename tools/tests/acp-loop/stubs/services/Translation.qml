pragma Singleton
import QtQuick
import Quickshell

Singleton {
    readonly property var locale: Qt.locale("en_US")
    property string languageCode: "en_US" // the shell's language; chat.qml changes it

    function tr(text) {
        return text;
    }

    function formatTime(date) {
        return locale.toString(date, "hh:mm");
    }

    function formatDate(date, kind) {
        return locale.toString(date, "ddd");
    }

    function formatDayTime(date) {
        const time = formatTime(date);
        return date.toDateString() === new Date().toDateString() ? time : formatDate(date) + " " + time;
    }
}
