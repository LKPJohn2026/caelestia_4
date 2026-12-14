import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// Only the fixed supervisor crosses the process boundary. The private
// request is written once on stdin after admission, never passed in argv.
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
            property var receive: null
            property bool released: false
            property bool granted: false
            stdinEnabled: receive !== null
            function finish(code) {
                if (!done) return;
                const cb = done;
                done = null;
                if (code !== 0) result.ok = false;
                cb(result);
                destroy();
            }
            property var result: ({ ok: false })
            stdout: SplitParser {
                onRead: data => {
                    let frame;
                    try { frame = JSON.parse(data); } catch (_) { return; }
                    if (frame?.ready === true && job.startedPair && !job.released) {
                        job.released = true;
                        // A pair waits for both independent pipes before releasing either brief.
                        job.startedPair(input => {
                            if (!job.receive) return;
                            if (input) job.write(JSON.stringify(input) + "\n");
                            else job.stdinEnabled = false;
                        });
                    } else if (job.receive && job.released && frame?.confirm === true && !job.granted) {
                        job.granted = true;
                        // Room turns must first reserve the exact preview on disk.
                        // A delayed answer can only unblock this one live pipe.
                        const grant = job.receive(frame);
                        const finishGrant = allowed => {
                            if (!job || !job.done || !job.stdinEnabled) return;
                            if (allowed === true) job.write("send\n");
                            job.stdinEnabled = false;
                        };
                        if (typeof grant === "function") grant(finishGrant);
                        else finishGrant(grant);
                    } else if (job.receive && (job.granted || frame?.outcome) && typeof frame?.ok !== "boolean") job.receive(frame);
                    else if (typeof frame?.ok === "boolean") job.result = frame;
                }
            }
            onExited: code => finish(code)
            onRunningChanged: if (!running && done) finish(1)
        }
    }

    function runHelper(args, ready, done, receive = null) {
        const job = commandComponent.createObject(root, {
            command: helper.concat(args), startedPair: ready, done: done, receive: receive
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
