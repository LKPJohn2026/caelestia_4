// caelestia4: the real Apps page of Nexus, alone in a window (see run.sh). Waits until the page and the app TERM_PICK
// are there, prints what the Terminal row shows ("TERM before=..."), picks that app in the row as a click in its list
// does, and prints the row again ("TERM after=..."). With TERM_PICK2 that app is picked next, on the same page, and the
// row printed once more ("TERM again=..."). Then Caelestia's own setting before the first choice and now
// ("TERM option=...|..."), each message on screen ("TERM toast=...") and "TERM DONE"
import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import qs.modules.caelestia.nexus
import qs.modules.caelestia.nexus.pages

ShellRoot {
    id: root

    readonly property string pick: Quickshell.env("TERM_PICK")
    readonly property string pick2: Quickshell.env("TERM_PICK2") || ""
    property int ticks: 0
    property int stage: 0
    property string optionBefore

    function find(item, test) {
        if (test(item))
            return item;
        for (const child of item.children) {
            const f = find(child, test);
            if (f)
                return f;
        }
        return null;
    }
    function row() {
        return page.item ? find(page.item, x => x.setting === "x:apps.terminal" && x.status !== undefined) : null;
    }
    function app(id) {
        const all = DesktopEntries.applications.values;
        for (let i = 0; i < all.length; i++)
            if (all[i].id === id)
                return all[i];
        return null;
    }

    NexusState {
        id: nexusState
    }

    FloatingWindow {
        implicitWidth: 900
        implicitHeight: 900
        visible: true

        Loader {
            id: page
            anchors.fill: parent
            sourceComponent: AppsPage {
                nState: nexusState
            }
        }
    }

    // Time for the page to read its lists, and later to write them: both are files of a made-up home, a second each
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            root.ticks += 1;
            if (root.stage === 0) {
                if (root.row() && root.app(root.pick)) {
                    root.stage = 1;
                    root.ticks = 0;
                } else if (root.ticks > 300) {
                    console.log("TERM FAIL the page's Terminal row or the app " + root.pick + " did not appear");
                    Qt.quit();
                }
            } else if (root.stage === 1 && root.ticks >= 10) {
                console.log("TERM before=" + root.row().status);
                root.optionBefore = GlobalConfig.general.apps.terminal.join(" ");
                root.row().selected(root.app(root.pick));
                root.stage = 2;
                root.ticks = 0;
            } else if (root.stage === 2 && root.ticks >= 15) {
                console.log("TERM after=" + root.row().status);
                root.stage = 3;
                root.ticks = 0;
                if (root.pick2)
                    root.row().selected(root.app(root.pick2));
            } else if (root.stage === 3 && (!root.pick2 || root.ticks >= 15)) {
                if (root.pick2)
                    console.log("TERM again=" + root.row().status);
                console.log(`TERM option=${root.optionBefore}|${GlobalConfig.general.apps.terminal.join(" ")}`);
                for (let i = 0; i < Toaster.toasts.length; i++)
                    console.log(`TERM toast=${Toaster.toasts[i].title} / ${Toaster.toasts[i].message}`);
                console.log("TERM DONE");
                Qt.quit();
            }
        }
    }
}
