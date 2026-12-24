pragma Singleton
import QtQuick
import Quickshell

Singleton {
    readonly property var locale: Qt.locale("en_US")

    function tr(text) {
        return text;
    }

    function formatTime(date) {
        return locale.toString(date, "hh:mm");
    }

    function formatDate(date, kind) {
        return locale.toString(date, "ddd");
    }
}
