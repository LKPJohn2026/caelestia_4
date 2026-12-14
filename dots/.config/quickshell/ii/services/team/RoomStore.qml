import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// caelestia4: the only QML that runs the room log command (scripts/caelestia4/team-room.py). The command owns the
// files; this only asks. Arguments are fixed words and ids; a post's text goes on stdin, never in argv (argv is
// readable by every program of the user). Every call ends once, with the command's answer or with
// { ok: false, why: "no-answer" } when it gave none in time: that case is unknown, not a refusal, because the
// command may have finished its write before it was lost.
Scope {
    id: root

    readonly property var command: ["python3", "-I", Directories.scriptPath.replace(/^file:\/\//, "") + "/caelestia4/team-room.py"]
    readonly property int patience: 8000 // ms; the command's own lock wait is 5 s

    Component {
        id: jobComponent
        Process {
            id: job
            property string input: ""
            property var done
            property bool ended: false
            stdinEnabled: true
            stdout: StdioCollector { id: out }
            onStarted: {
                if (job.input !== "") job.write(job.input);
                job.stdinEnabled = false; // closes stdin: the command reads to the end
            }
            function finish(answer) {
                if (job.ended) return;
                job.ended = true;
                limit.stop();
                const cb = job.done;
                job.done = null;
                if (cb) cb(answer);
                job.destroy();
            }
            onExited: (code, status) => {
                let answer = null;
                try { answer = JSON.parse(out.text.trim()); } catch (_) { answer = null; }
                if (answer === null || typeof answer !== "object" || typeof answer.ok !== "boolean" || (answer.ok && code !== 0))
                    answer = { ok: false, why: "no-answer" };
                job.finish(answer);
            }
            property Timer limit: Timer {
                interval: root.patience
                running: true
                onTriggered: {
                    job.signal(9);
                    job.finish({ ok: false, why: "no-answer" });
                }
            }
        }
    }

    function run(args, input, done) {
        const job = jobComponent.createObject(root, { command: root.command.concat(args), input: input ?? "", done: done });
        job.running = true;
    }
}
