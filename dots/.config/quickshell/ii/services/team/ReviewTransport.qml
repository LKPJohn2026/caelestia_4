import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// Only the fixed local simulation helper crosses the process boundary.
// Never include a prompt, a reply, a decision or a worker-supplied path.
Scope {
    id: root

    readonly property var helper: ["python3", "-I", Directories.scriptPath.replace(/^file:\/\//, "") + "/caelestia4/team-workers.py"]

    function shutdown(instance) {
        Quickshell.execDetached(helper.concat(["stop", instance, "all", "interrupted"]));
    }

    Component {
        id: commandComponent
        Process {
            id: job
            property var startedPair
            property var done
            property var result: ({ ok: false })
            stdout: SplitParser {
                onRead: data => {
                    let frame;
                    try { frame = JSON.parse(data); } catch (_) { return; }
                    if (frame?.ready === true && job.startedPair) job.startedPair();
                    else if (typeof frame?.ok === "boolean") job.result = frame;
                }
            }
            onExited: code => {
                if (code !== 0) result.ok = false;
                done(result);
                destroy();
            }
        }
    }

    function runHelper(args, ready, done) {
        const job = commandComponent.createObject(root, {
            command: helper.concat(args), startedPair: ready, done: done
        });
        job.running = true;
    }

    // As for Single, always read a fresh file. A queued watcher can be later
    // than the first click on a shell that has just become responsive again.
    Component {
        id: runtimeFile
        FileView {
            blockLoading: true
            printErrors: false
        }
    }

    function readRuntime(name) {
        const file = runtimeFile.createObject(root, { path: Directories.tempBase + "/" + name });
        const value = file.text().trim();
        file.destroy();
        return value;
    }

    function readEpoch() {
        return readRuntime("acp/builtin.epoch") || "initial";
    }

    function registry() {
        try { return JSON.parse(readRuntime("team/state.json")); } catch (_) { return null; }
    }
}
