pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * caelestia4: the shell's side of scripts/caelestia4/shell-guard.sh, which brings the last good version of the shell back
 * when a new one doesn't start (caelestia4-shell.service runs it; the copy in ~/.local/lib/caelestia4 is used here too).
 * - A version that has run for goodAfterMs is a good one: the script keeps a copy of it, unless it has one. It checks
 *   itself that this process is the unit's, so a test or a `qs -c ii` in a terminal never counts.
 * - After a return it says so once, in a notification (${stateDir}/returned.json, `seen`).
 */
Singleton {
    id: root

    property int goodAfterMs: 45000
    property int noticeDelayMs: 3000
    readonly property string guardPath: `${Quickshell.env("HOME")}/.local/lib/caelestia4/shell-guard.sh`
    readonly property string stateDir: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia4/shell-guard`
    property var lastGood: null // Date of the last good version, for Nexus > Updates
    property string keptAs // where the version is that was replaced and not told about yet, "" when there is none
    property int tries

    // The singleton is made on first use: shell.qml calls load() at start
    function load(): void {
    }

    // The copy is made while the shell runs: read again when somebody looks
    function refresh(): void {
        goodTime.reload();
    }

    function runGuard(args: list<string>): void {
        Quickshell.execDetached(["/bin/sh", "-c", '[ -r "$1" ] && exec /bin/bash "$@"; :', "sh", root.guardPath, ...args]);
    }

    Timer {
        interval: root.goodAfterMs
        running: Config.ready
        onTriggered: root.runGuard(["good", String(Quickshell.processId)])
    }

    // The shell itself shows notifications, and isn't ready to in its first moment: tried again when notify-send fails
    Timer {
        id: noticeTimer

        interval: root.noticeDelayMs
        running: Config.ready && root.keptAs !== ""
        onTriggered: {
            const kept = root.keptAs.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
            notice.exec(["notify-send", "-u", "critical", "-a", "caelestia4", "--",
                Translation.tr("The new version of the shell didn't start"),
                Translation.tr("The last good version is back. The new one was kept in %1").arg(kept)]);
        }
    }

    Process {
        id: notice

        onExited: exitCode => {
            root.tries += 1;
            if (exitCode === 0) {
                root.keptAs = "";
                root.runGuard(["seen"]);
            } else if (root.tries < 10) {
                noticeTimer.restart();
            }
        }
    }

    FileView {
        path: `${root.stateDir}/returned.json`
        printErrors: false
        onLoaded: {
            try {
                const last = JSON.parse(text());
                if (last?.seen === false && typeof last.keptAs === "string")
                    root.keptAs = last.keptAs;
            } catch (e) {
                console.warn("[ShellGuard] returned.json can't be read");
            }
        }
    }

    FileView {
        id: goodTime

        path: `${root.stateDir}/good/time`
        printErrors: false
        onLoaded: {
            const at = new Date(text().trim());
            root.lastGood = isNaN(at.getTime()) ? null : at;
        }
        onLoadFailed: root.lastGood = null
    }
}
