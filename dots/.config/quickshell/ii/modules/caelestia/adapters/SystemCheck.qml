pragma Singleton

// caelestia4 ADAPTER: SystemCheck
// What Nexus > System check shows: the last result of scripts/caelestia4/system-check.py, which only looks. It runs when
// somebody asks: the page when the last result is old, or its button. No timer, nothing at the shell's start, and the
// result is kept in memory only. It also starts the repairs: the script's own (--repair, no password), or a fixed command in
// a terminal. Each is followed by a new check, which tells whether it helped.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common as E4C // caelestia4: keep (end-4's config.json: systemCheck.ignored)

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/caelestia4/system-check.py")
    readonly property int oldAfterMs: 10 * 60 * 1000

    property var results: [] // [{id, state, items: [{key, detail}], values}], in the order they are shown
    property var checkedAt: null // Date
    property bool failed // the last run gave nothing that could be read
    readonly property bool running: proc.running
    readonly property var ignored: [...(E4C.Config.options.systemCheck.ignored ?? [])]
    // What needs a look, without what the user doesn't want to see again
    readonly property var found: results.filter(r => root.bad(r) && !ignored.includes(r.id))

    // The repair at work, {id, key}: one at a time
    property var repairing: null
    readonly property bool busy: running || repairing !== null
    property bool awaitingTerminal

    // How a repair ended: "fixed", "still" (it ran, and the check finds the same), "gone" (there was nothing to repair any
    // more), "unknown" (this time the check couldn't tell) or "failed", with the reason
    signal repairEnded(outcome: string, reason: string)

    function bad(result: var): bool {
        return result.state === "problem" || result.state === "notice";
    }

    // What the check after a repair says about it
    function outcome(results: var, id: string, key: string): string {
        const now = results.find(r => r.id === id);
        if (!now || now.state === "unknown")
            return "unknown";
        return bad(now) && now.items.some(i => i.key === key) ? "still" : "fixed";
    }

    function check(): void {
        proc.running = true;
    }

    function checkIfOld(): void {
        if (!checkedAt || Date.now() - checkedAt.getTime() > oldAfterMs)
            check();
    }

    function repair(id: string, key: string): void {
        if (busy)
            return;
        repairing = {
            id,
            key
        };
        repairProc.command = ["python3", "-I", script, "--repair", id, key];
        repairProc.running = true;
    }

    // `start` opens a terminal through SystemUpdates; the check follows when it is closed
    function repairInTerminal(start: var): void {
        if (busy || SystemUpdates.terminalOpen)
            return;
        start();
        awaitingTerminal = SystemUpdates.terminalOpen;
    }

    // tools/fonts-install.sh of the clone. A folder with a quote in its name can't be written into the command
    function installFonts(): void {
        const clone = SystemUpdates.caelestia4.path ?? "";
        if (clone && !clone.includes("'"))
            repairInTerminal(() => SystemUpdates.runInTerminal(`'${clone}/tools/fonts-install.sh'`));
    }

    function mergeFiles(): void {
        repairInTerminal(() => SystemUpdates.runInTerminal("pacdiff -s"));
    }

    function endRepair(outcome: string, reason: string): void {
        repairing = null;
        repairEnded(outcome, reason);
    }

    function setIgnored(id: string, on: bool): void {
        const others = ignored.filter(i => i !== id);
        E4C.Config.options.systemCheck.ignored = on ? [...others, id] : others;
    }

    Process {
        id: proc

        command: ["python3", "-I", root.script]
        stdout: StdioCollector {
            onStreamFinished: {
                let data = null;
                try {
                    data = JSON.parse(text);
                } catch (e) {}
                root.failed = data?.version !== 1;
                if (!root.failed) {
                    root.results = data.results;
                    root.checkedAt = new Date(data.checked);
                }
                const last = root.repairing;
                if (root.failed)
                    root.repairing = null;
                else if (last)
                    root.endRepair(root.outcome(root.results, last.id, last.key), "");
            }
        }
    }

    Process {
        id: repairProc

        stderr: StdioCollector {
            id: reason
        }
        onExited: code => {
            if (code !== 0)
                root.endRepair(code === 3 ? "gone" : "failed", reason.text.trim().replace(/^system-check: /, ""));
            root.check();
        }
    }

    Connections {
        function onTerminalOpenChanged(): void {
            if (SystemUpdates.terminalOpen || !root.awaitingTerminal)
                return;
            root.awaitingTerminal = false;
            root.check();
        }

        target: SystemUpdates
    }
}
