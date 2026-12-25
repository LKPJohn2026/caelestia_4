pragma Singleton
import QtQuick
import Quickshell

// English as it is
Singleton {
    property string languageCode: "en_US"
    function tr(text) { return String(text ?? ""); }
    function formatTime(date) { return Qt.formatTime(date, "hh:mm"); }
    function formatDate(date, kind) { return Qt.formatDate(date, "yyyy-MM-dd"); }
}
