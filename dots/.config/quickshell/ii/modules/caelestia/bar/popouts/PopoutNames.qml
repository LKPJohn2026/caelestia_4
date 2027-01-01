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

    // The name of a tray icon's menu popout: one icon's own, for as long as it is there, whatever the order or the pins.
    // Not simply its id: Chromium and Electron apps all call theirs "chrome_status_icon_1", and one name for two icons
    // opens both menus over each other. The tray says nothing else that tells two such icons apart, so the first icon
    // with an id gets "traymenu-<id>", the next "traymenu2-<id>" and so on. A number is never given again: an open
    // popout of an icon that left must not become another one's
    readonly property var trayNames: new Map() // icon -> its name
    readonly property var trayCounts: new Map() // id -> how many icons were named with it
    function trayName(item: var): string {
        // Nobody's: Content asks once more for a popout that goes, its icon already gone (null, or an object without an
        // id where a script still holds it)
        if (item?.id === undefined)
            return "traymenu";
        let name = root.trayNames.get(item);
        if (name === undefined) {
            const n = (root.trayCounts.get(item.id) ?? 0) + 1;
            root.trayCounts.set(item.id, n);
            name = `traymenu${n > 1 ? n : ""}-${item.id}`;
            root.trayNames.set(item, name);
        }
        return name;
    }
    Connections {
        target: SystemTray.items
        // (after the lists of icons have changed, so nobody asks for its name any more)
        function onObjectRemovedPost(object: var): void {
            root.trayNames.delete(object);
        }
    }

    function has(name: string): bool {
        for (let i = 0; i < root.names.length; i++) {
            if (root.names[i] === name)
                return true;
        }
        if (!name.startsWith("traymenu"))
            return false;
        const items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++) {
            if (root.trayName(items[i]) === name)
                return root.trayEligible(items[i]);
        }
        return false;
    }
}
