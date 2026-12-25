pragma Singleton

import QtQuick

// caelestia4: which launcher was typed in last, as each screen has its own (AppList.qml). What searches for them (Maths,
// NexusSettings, end-4's LauncherSearch) is there once, and that list's text is in it
QtObject {
    property var list: null
}
