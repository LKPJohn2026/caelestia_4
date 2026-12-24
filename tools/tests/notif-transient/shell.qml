import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.adapters
import qs.modules.common as E4C
import qs.modules.end4pc.services

ShellRoot {
    id: root
    property int failures: 0
    property QtObject fading: null
    function check(ok, label) {
        if (!ok) {
            console.error("FAIL", label);
            ++failures;
        }
    }

    // Out of the history, whose length the rest of the test counts on
    function drop(prefix: string): void {
        for (const n of Notifs.list.filter(n => n.summary.startsWith(prefix)))
            n.close();
    }

    Timer {
        running: Notifs.loaded
        interval: 50
        onTriggered: {
            GlobalConfig.utilities.toasts.dndChanged = false;
            GlobalConfig.notifs.fullscreen = NotifsFullscreen.Off;
            console.log("READY");
        }
    }

    // The island consumes the shared popup list even when no popup window is built.
    Timer {
        interval: 50
        repeat: true
        running: true
        property int step: 0
        onTriggered: {
            const island = End4PcNotifications;
            const latest = island.newestPopup(island.popupList);
            if (step === 0 && latest?.summary === "battery") {
                // Only the selected popup is drawn. The buried one expires unseen.
                latest.popupShown = true;
                island.holdExpiry(latest, true);
                ++step;
                interval = 550;
            } else if (step === 1) {
                root.check(latest?.summary === "battery", "island hover");
                island.holdExpiry(latest, false);
                ++step;
                interval = 1100;
            } else if (step === 2) {
                root.check(!Notifs.list.some(n => n.summary === "battery"), "expired transient remained");
                root.check(latest?.summary === "transient", "island popup missing");
                latest.popupShown = true;
                root.fading = latest;
                island.dismissPopup(latest);
                ++step;
                interval = 55;
            } else if (step === 3) {
                root.check(root.fading?.summary === "transient" && !Notifs.list.includes(root.fading),
                           "island text missing during fade or still listed");
                for (const n of Notifs.popups)
                    n.popupShown = true;
                ShellState.opened = true;
                console.log("REPLACE");
                ++step;
                interval = 50;
            } else if (step === 4 && Notifs.list.some(n => n.summary === "saved")) {
                // Opening the sidebar takes all remaining popups down.
                Notifs.list.forEach(n => n.popup = false);
                ShellState.opened = false;
                Notifs.dnd = true;
                console.log("DND");
                ++step;
            } else if (step === 5 && Notifs.list.some(n => n.summary === "dnd-end")) {
                root.check(!Notifs.popups.length, "ordinary popup in Do not disturb");
                console.log("URGENT");
                step = 50;
            } else if (step === 50 && Notifs.list.some(n => n.summary === "urgent-end")) {
                root.check(Notifs.popups.map(n => n.summary).join() === "urgent-urgent", "urgent popup in Do not disturb");
                root.drop("urgent-");
                E4C.Config.options.notifications.urgentInDnd = false;
                console.log("URGENTOFF");
                step = 51;
            } else if (step === 51 && Notifs.list.some(n => n.summary === "urgentoff-end")) {
                root.check(!Notifs.popups.length, "urgent popup in Do not disturb, switched off");
                root.drop("urgentoff-");
                E4C.Config.options.notifications.urgentInDnd = true;
                step = 52;
            } else if (step === 52) {
                step = 5;
                Notifs.dnd = false;
                Hypr.monitors = {values: [{activeWorkspace: {toplevels: {values: [{lastIpcObject: {fullscreen: 2}}]}}}]};
                console.log("FULLSCREEN");
                ++step;
            } else if (step === 6 && Notifs.list.some(n => n.summary === "fullscreen-end")) {
                root.check(!Notifs.popups.length, "a popup over a fullscreen app");
                step = 60;
            } else if (step === 60) {
                // One tick later: the history is cut to its limit after the event that made it too long, and on a busy
                // machine this timer can come between the two
                root.drop("fullscreen-urgent");
                step = 7;
                interval = 1300;
            } else if (step === 7) {
                root.check(!Notifs.list.some(n => n.summary === "oldest"), "unseen transient escaped history limit");
                root.check(!root.fading, "island data retained after fade");
                for (const name of ["sidebar", "dnd", "fullscreen", "buried"])
                    root.check(Notifs.history.some(n => n.summary === name && !n.popup), name + " warning lost");
                root.check(!Notifs.list.some(n => n.isTransient), "shown transient remained listed");
                console.log("TRANSIENT DONE", root.failures);
                Qt.quit();
            }
        }
    }
}
