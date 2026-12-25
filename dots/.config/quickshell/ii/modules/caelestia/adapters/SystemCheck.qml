pragma Singleton

// caelestia4 ADAPTER: SystemCheck
// What Nexus > System check shows: the last result of scripts/caelestia4/system-check.py, which only looks. It runs when
// somebody asks: the page when the last result is old, or its button. No timer, nothing at the shell's start, and the
// result is kept in memory only.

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

    function bad(result: var): bool {
        return result.state === "problem" || result.state === "notice";
    }

    function check(): void {
        proc.running = true;
    }

    function checkIfOld(): void {
        if (!checkedAt || Date.now() - checkedAt.getTime() > oldAfterMs)
            check();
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
                if (root.failed)
                    return;
                root.results = data.results;
                root.checkedAt = new Date(data.checked);
            }
        }
    }
}
