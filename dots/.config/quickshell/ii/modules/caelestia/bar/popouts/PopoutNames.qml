pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Caelestia.Config

// caelestia4: which popouts Content.qml can show, known without a Content. Content lives in a Loader that is
// inactive until the first popout opens, so "is there a popout called X" cannot be asked of it before that (the first
// hover after the shell starts would always be refused). A preset's end-4 bar asks here before it opens one
// (drawers/BarPopoutDriver.qml, modules/end4pc/bar/PopoutControl.qml).
Singleton {
    id: root

    // Content.qml's fixed popouts, by name (tools/tests/end4pc-static pins the two lists together)
    readonly property list<string> names: ["activewindow", "network", "wirelesspassword", "bluetooth", "battery", "audio", "kblayout", "lockstatus", "privacy", "updates", "passwordlesssudo", "ailimits"]

    // The tray icons that get a menu popout: the one rule for Content.qml's list and for whoever asks beforehand
    function trayEligible(item: var): bool {
        return !!item && item.hasMenu && item.status !== Status.Passive && !GlobalConfig.bar.tray.hiddenIcons.includes(item.id);
    }

    function trayName(item: var): string {
        return `traymenu-${item.id}`;
    }

    function has(name: string): bool {
        for (let i = 0; i < root.names.length; i++) {
            if (root.names[i] === name)
                return true;
        }
        if (!name.startsWith("traymenu-"))
            return false;
        const items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++) {
            if (root.trayName(items[i]) === name)
                return root.trayEligible(items[i]);
        }
        return false;
    }
}
