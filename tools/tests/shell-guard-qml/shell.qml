// caelestia4: services/ShellGuard.qml run for real, offscreen, with no waiting times (both delays are 0). The stubs write
// what was called to $SG_LOG; this waits for the line that ends the case ($SG_LAST) and prints what run.sh compares.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

ShellRoot {
    id: root

    function done() {
        console.log("PID " + Quickshell.processId);
        console.log("KEPT " + (ShellGuard.keptAs || "nothing"));
        console.log("GOOD " + (ShellGuard.lastGood ? ShellGuard.lastGood.toISOString() : "none"));
        console.log("LOOP DONE");
        Qt.quit();
    }

    Component.onCompleted: {
        ShellGuard.goodAfterMs = 0;
        ShellGuard.noticeDelayMs = 0;
        ShellGuard.load();
        before.running = true;
    }

    // Before the options are read nothing may be called: the log is looked at after a process of its own has come and gone
    Process {
        id: before
        command: ["sh", "-c", 'cat "$1" 2>/dev/null', "sh", Quickshell.env("SG_LOG")]
        stdout: StdioCollector { id: early }
        onExited: {
            console.log("EARLY " + (early.text.trim() || "nothing"));
            Config.ready = true;
            last.running = true;
        }
    }
    Process {
        id: last
        command: ["sh", "-c", 'until grep -qs "$2" "$1"; do sleep 0.05; done', "sh", Quickshell.env("SG_LOG"), Quickshell.env("SG_LAST")]
        // (the last good version's time comes from a file that is read beside all this)
        onExited: ShellGuard.lastGood ? root.done() : wait.restart()
    }
    Timer {
        id: wait
        interval: 20
        onTriggered: ShellGuard.lastGood ? root.done() : wait.restart()
    }
}
