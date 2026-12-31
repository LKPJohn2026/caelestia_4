import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.adapters

// Test-only (run.sh)
ShellRoot {
    id: root

    property int failures: 0

    function check(ok: bool, what: string): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            failures++;
    }

    function card(summary: string): var {
        return Notifs.list.find(n => n.summary === summary) ?? null;
    }

    function start(): void {
        if (!Notifs.loaded)
            return;
        GlobalConfig.notifs.expire = true;
        GlobalConfig.notifs.defaultExpireTimeout = 500;
        console.log("READY");
    }

    Component.onCompleted: start()

    Connections {
        target: Notifs
        function onLoadedChanged(): void {
            root.start();
        }
    }

    Timer {
        running: root.card("usual") !== null && root.card("Game is waiting") !== null
        interval: 2000
        onTriggered: {
            const notice = root.card("Game is waiting");
            root.check(!root.card("usual").popup, "a popup without a time of its own has gone by now");
            root.check(notice.popup, `the notice of the waiting game is still on the screen (its time: ${notice.expireTimeout} ms)`);
            root.check(notice.timer.interval === notice.expireTimeout && notice.expireTimeout > 20 * 86400 * 1000, "and stays for weeks");
            root.check(notice.actions.map(a => a.text).join() === "Start now,Don't start", "with its buttons");
            console.log("NOTICE DONE", root.failures);
            Qt.quit();
        }
    }
}
