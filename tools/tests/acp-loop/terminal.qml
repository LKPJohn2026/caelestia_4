// caelestia4: a fifth run of services/acp/AcpClient.qml against the stub agent (run.sh, after options.qml), for
// Phase 3's terminal hand-off (p3-spec.md F3): handOffToTerminal() and /load of a handed-off session. uwsm-app is a
// stub on PATH that only notes its argv and folder in the stub log; the stub agent notes its own end there too
// (STUB_NOTE_EXIT), so the order of the two is checked. The CLI's live registry is a folder of the made-up HOME
// (~/.claude/sessions) with records this test writes, naming a `sleep` it starts as the live holder.
// Checks: refused when the option is off, with no session, before the session's first prompt, with no terminal
// command or one without the session word, while a turn runs, and after a plan answer cleared the context (also
// after the session is loaded again); a hand-off ends the agent before uwsm-app runs, with the exact argv and folder,
// marks the entry handedOffAt (kept when another session is stored) and clears current, and nothing starts meanwhile;
// /load of it is refused while a live process of ours holds it (records under another name, for another session or
// of another user's process do not count), asked once when the registry cannot be read (a bad record, a link), and
// goes ahead once the holder is gone (the mark cleared); a tainted session needs a second /terminal; a live holder
// after the agent's end refuses the terminal, and a try after it goes ahead with the agent already off; after /new
// there is nothing to hand off. Prints PASS/FAIL lines and "TERMINAL DONE fails=N".
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services.acp

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property var mark: ({})
    readonly property string log: Quickshell.env("STUB_LOG")
    readonly property string home: Quickshell.env("HOME")
    readonly property string registry: root.home + "/.claude/sessions"
    readonly property string sessionsFile: root.home + "/.local/state/quickshell/user/ai/acp/sessions.json"
    readonly property string workDir: root.home + "/.local/state/quickshell/user/ai/acp/work"

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    function all() { return AcpClient.messageIDs.map(id => AcpClient.messageByID[id]); }
    function last() { const m = all(); return m[m.length - 1]; }
    function texts() { return all().map(m => m.role + ": " + m.content).join("\n---\n"); }
    function lines(part) { return all().filter(m => m.role === "interface" && m.content.includes(part)).length; }
    function permMsg() { return all().find(m => AcpClient.pendingPermission(m) !== null); }
    // One after another: exec() alone would end the command still running, half way through what it writes
    function sh(argv) {
        shellCmd.next.push(argv);
        if (shellCmd.ended) shellCmd.go();
    }
    // The whole stub log (the stub agent's lines, its notes and uwsm-app's), parsed
    function readLog() { root.sh(["cat", "--", root.log]); }
    function logged() {
        return shellCmd.out.trim() === "" ? [] : shellCmd.out.trim().split("\n").map(l => JSON.parse(l));
    }
    function uwsm(l) { return l.filter(m => Array.isArray(m._uwsm)); }
    function readSessions() { root.sh(["cat", "--", root.sessionsFile]); }
    function sessionsJson() {
        try { return JSON.parse(shellCmd.out); } catch (e) { return null; }
    }
    function entryOf(data, id) { return (data?.sessions ?? []).find(e => e.sessionId === id) ?? null; }
    // A record of the CLI's registry: <pid>.json naming the session
    function writeRecord(pid, id) {
        const rec = JSON.stringify({ "pid": pid, "sessionId": id, "procStart": "Thu Dec  3 10:00:00 2026" });
        root.sh(["bash", "-c", 'mkdir -p -- "$1" && printf "%s" "$3" > "$1/$2.json"', "bash", root.registry,
            String(pid), rec]);
    }
    // Records that name no live holder of ours: a live pid under another file name, a live pid for another session,
    // and pid 2 (the kernel's kthreadd: alive, not ours; absent in a pid namespace, which is fine)
    function writeDecoys(livePid, id) {
        const rec = (pid, sid) => JSON.stringify({ "pid": pid, "sessionId": sid });
        root.sh(["bash", "-c", 'printf "%s" "$3" > "$1/$2.json" && printf "%s" "$5" > "$1/$4.json" && '
            + 'printf "%s" "$6" > "$1/2.json"', "bash", root.registry,
            String(livePid + 100000), rec(livePid, id), String(livePid), rec(livePid, "another-session"), rec(2, id)]);
    }
    function setAgent(fields) {
        const agents = Config.options.ai.acp.agents.slice();
        agents[0] = Object.assign({}, agents[0], fields);
        Config.options.ai.acp.agents = agents;
    }
    function idle() { return AcpClient.ready && !AcpClient.busy; }
    function sid() { return AcpClient.sess?.id ?? ""; }

    property var plan: [
        { name: "setup", run: () => {
            root.setAgent({ "terminal": "claude --resume {session}" });
            // A .key file of the registry is never opened (garbage in it would make the registry unreadable)
            root.sh(["bash", "-c", 'mkdir -p -- "$1" && printf "not json" > "$1/4242.0123abcd.key"', "bash",
                root.registry]);
            Config.options.ai.acp.terminalHandoff = false;
            check(AcpClient.handOffToTerminal() === false && lines("Continuing in a terminal is off") === 1,
                "refused while the option is off");
            Config.options.ai.acp.terminalHandoff = true;
            check(AcpClient.handOffToTerminal() === false && lines("no session to continue") === 1,
                "refused with no session");
            check(!GlobalStates.agentStarted, "agentStarted is off before the first start");
            AcpClient.ensureStarted();
            check(GlobalStates.agentStarted, "the start sets GlobalStates.agentStarted (the bar reads busy from then on)");
        } },
        { name: "ready", wait: () => root.idle() && shellCmd.ended, run: () => {
            check(AcpClient.handOffToTerminal() === false && lines("no session to continue") === 2,
                "refused before the session's first prompt (the agent has not stored it)");
            AcpClient.sendUserMessage("pong");
        } },
        { name: "prompted", wait: () => root.idle() && root.last().role === "assistant", run: () => {
            root.setAgent({ "terminal": "" });
            check(AcpClient.handOffToTerminal() === false && lines("has no terminal command") === 1,
                "refused with no terminal command");
            root.setAgent({ "terminal": "claude --resume" });
            check(AcpClient.handOffToTerminal() === false && lines("has no terminal command") === 2,
                "refused with a terminal command that has no {session}");
            root.setAgent({ "terminal": "claude --resume {session}" });
            AcpClient.sendUserMessage("slow");
            check(AcpClient.handOffToTerminal() === false && lines("Stop the agent first (Stop), then hand off") === 1,
                "refused while a turn runs");
            check(AcpClient.procAlive && AcpClient.busy, "the turn goes on");
            AcpClient.stopTurn();
        } },
        // ---- a plan answer that clears the context
        { name: "stopped", wait: () => root.idle(), run: () => AcpClient.sendUserMessage("plan-clear") },
        { name: "plan box", wait: () => root.permMsg() !== undefined, run: () => {
            const m = root.permMsg();
            const v = AcpClient.pendingPermission(m);
            check(AcpClient.answerPermission(m, "exit-plan-clear-accept-edits", v.key, v.at), "the clear answer sent");
            check(AcpClient.sessionMark(root.sid(), "Stub", "contextCleared") === "true",
                "contextCleared is marked at the answer, before the turn ends (a crash or a panic may come first)");
        } },
        { name: "cleared", wait: () => root.idle() && root.last().content.includes("Plan answer"), run: () => {
            root.mark.cleared = root.sid();
            check(AcpClient.handOffToTerminal() === false && lines("its context was cleared by a plan") === 1,
                "refused after a plan answer cleared the context");
            check(AcpClient.procAlive, "the agent still runs");
            AcpClient.newSession();
        } },
        // ---- the hand-off
        { name: "fresh", wait: () => root.idle() && root.sid() !== root.mark.cleared, run: () => {
            check(AcpClient.taintReasons.length === 0, "a fresh session holds no outside text");
            AcpClient.sendUserMessage("pong");
        } },
        { name: "fresh pong", wait: () => root.idle() && root.last().role === "assistant", run: () => {
            root.mark.id = root.sid();
            check(AcpClient.handOffToTerminal() === true, "the hand-off goes ahead");
            check(AcpClient.handOffToTerminal() === true, "a second call while it is under way changes nothing");
            check(AcpClient.sendUserMessage("pong") === false && lines("the session is moving to a terminal") === 1,
                "nothing starts the agent while the hand-off waits for its end");
            check(AcpClient.loadSession(root.mark.id) === false && lines("the session is moving to a terminal") === 2
                && AcpClient.wantSession === "", "/load of it while it moves is refused, and nothing waits to load it");
            Config.options.policies.ai = 0;
        } },
        { name: "revoke before launch", wait: () => AcpClient.handoff === null, run: () => {
            check(lines("Continued in a terminal") === 0 && AcpClient.sessionMark(root.mark.id, "Stub", "handedOffAt") === "",
                "policy revocation during hand-off prevents launch and leaves the session available");
            check(!AcpClient.handOffToTerminal(), "policy revocation also blocks an idle hand-off");
            Config.options.policies.ai = 1;
            check(AcpClient.handOffToTerminal(), "a new explicit hand-off after policy recovery goes ahead");
        } },
        { name: "handed", wait: () => lines("Continued in a terminal") === 1, run: () => {
            check(lines("Continued in a terminal (session " + root.mark.id.slice(0, 8) + ")") === 1,
                "the line names the session's first 8 characters");
            check(AcpClient.wantSession === "" && AcpClient.wantNew, "the next start opens a new session");
            check(!AcpClient.procAlive && AcpClient.status === "off", "the agent is off");
            root.readLog();
        } },
        // uwsm-app is started detached: its note may land a moment after the line, so the log is read until it has it
        { name: "handed log", wait: () => {
            if (!shellCmd.ended) return false;
            if (root.uwsm(root.logged()).length > 0 || Date.now() - root.since > 5000) return true;
            root.readLog();
            return false;
        }, run: () => {
            const l = root.logged();
            const u = root.uwsm(l);
            check(u.length === 1, "uwsm-app ran once: " + u.length);
            const exitAt = l.map((m, i) => m._stub === "exit" ? i : -1).filter(i => i >= 0);
            const uAt = l.findIndex(m => Array.isArray(m._uwsm));
            check(exitAt.length > 0 && exitAt[exitAt.length - 1] < uAt, "the stub agent ended before uwsm-app ran");
            const want = ["-T", "--", "/bin/sh", "-c", 'cd -- "$1" && shift && exec "$@"', "sh", root.workDir,
                "claude", "--resume", root.mark.id];
            check(u.length === 1 && JSON.stringify(u[0]._uwsm) === JSON.stringify(want),
                "uwsm-app's argv: " + JSON.stringify(u[0]?._uwsm));
            check(u.length === 1 && u[0].cwd === root.workDir, "uwsm-app runs in the work folder: " + u[0]?.cwd);
            root.mark.uwsm = 1;
        } },
        { name: "index", wait: () => {
            if (shellCmd.ended) {
                const d = root.sessionsJson();
                if (d !== null && d.current === null && root.entryOf(d, root.mark.id)?.handedOffAt) return true;
                if (Date.now() - root.since > 5000) return true;
                root.readSessions();
            }
            return false;
        }, run: () => {
            const d = root.sessionsJson();
            const e = root.entryOf(d, root.mark.id);
            check(d !== null && d.current === null, "sessions.json: current is cleared");
            check(typeof e?.handedOffAt === "string" && !isNaN(Date.parse(e.handedOffAt)),
                "sessions.json: the entry has handedOffAt: " + e?.handedOffAt);
            // ---- another session stored meanwhile keeps the mark (sessions.json goes through acp.js cleanEntry)
            check(AcpClient.sendUserMessage("pong"), "the next message starts a new session");
        } },
        { name: "other", wait: () => root.idle() && root.last().role === "assistant" && root.sid() !== root.mark.id,
            run: () => root.readSessions() },
        { name: "other stored", wait: () => {
            if (shellCmd.ended) {
                const d = root.sessionsJson();
                if (d !== null && d.current?.sessionId === root.sid()) return true;
                if (Date.now() - root.since > 5000) return true;
                root.readSessions();
            }
            return false;
        }, run: () => {
            const d = root.sessionsJson();
            check(d?.current?.sessionId === root.sid() && d.sessions.length === 3, "the new session is stored");
            check(typeof root.entryOf(d, root.mark.id)?.handedOffAt === "string",
                "the handed-off entry keeps its mark");
            decoy.running = true;
            // ---- /load while a live process holds it in the registry
            sleeper.running = true;
        } },
        { name: "decoys", wait: () => decoy.running && decoy.processId > 0 && shellCmd.ended,
            run: () => root.writeDecoys(decoy.processId, root.mark.id) },
        { name: "holder", wait: () => sleeper.running && sleeper.processId > 0 && shellCmd.ended, run: () => {
            root.writeRecord(sleeper.processId, root.mark.id);
        } },
        { name: "holder written", wait: () => shellCmd.ended, run: () => {
            check(AcpClient.loadSession(root.mark.id) === true, "the load is checked first");
        } },
        { name: "load refused", wait: () => lines("This session is open in a terminal") === 1, run: () => {
            check(lines("This session is open in a terminal. Close it there first.") === 1, "the refusal line");
            check(root.sid() !== root.mark.id, "it was not loaded");
            sleeper.running = false;
        } },
        { name: "holder gone", wait: () => !sleeper.running, run: () => {
            check(AcpClient.loadSession(root.mark.id) === true, "the load goes ahead once the holder is gone");
        } },
        { name: "loaded", wait: () => root.idle() && root.sid() === root.mark.id, run: () => {
            check(AcpClient.taintReasons.includes("loaded-chat"), "the load is tainted: " + AcpClient.taintReasons);
            root.readSessions();
        } },
        { name: "mark cleared", wait: () => {
            if (shellCmd.ended) {
                const e = root.entryOf(root.sessionsJson(), root.mark.id);
                if (e !== null && e.handedOffAt === undefined) return true;
                if (Date.now() - root.since > 5000) return true;
                root.readSessions();
            }
            return false;
        }, run: () => {
            const e = root.entryOf(root.sessionsJson(), root.mark.id);
            check(e !== null && e.handedOffAt === undefined, "handedOffAt is cleared once loaded");
            // ---- a tainted session: asked first
            check(AcpClient.handOffToTerminal() === false, "a tainted session is not handed off at once");
            check(lines("This chat holds text from a loaded session. In a terminal your own permission settings "
                + "apply to it. Run /terminal again to continue.") === 1, "the confirm line");
            check(AcpClient.procAlive, "the agent still runs");
            // The terminal key never confirms (its global can be dispatched by any program): it only asks again
            check(AcpClient.handOffToTerminal(true) === false && lines("Run /terminal in the chat to continue.") === 1,
                "the key does not confirm a pending ask");
            check(AcpClient.procAlive && AcpClient.handoff === null, "nothing handed off by the key");
            // ---- confirmed, but a process still holds the session after the agent's end
            sleeper.running = true;
        } },
        { name: "holder 2", wait: () => sleeper.running && sleeper.processId > 0, run: () => {
            root.mark.holder = sleeper.processId;
            root.writeRecord(sleeper.processId, root.mark.id);
        } },
        { name: "holder 2 written", wait: () => shellCmd.ended, run: () => {
            check(AcpClient.handOffToTerminal() === true, "the second /terminal goes ahead");
        } },
        { name: "held", wait: () => lines("still held by a process") === 1, run: () => {
            check(lines("The agent's session is still held by a process (pid " + root.mark.holder
                + "); try again in a few seconds") === 1, "the refusal names the holder's pid");
            check(!AcpClient.procAlive, "the agent was stopped first");
            check(lines("Continued in a terminal") === 0, "no terminal opened");
            check(AcpClient.rawEntry(root.mark.id, "Stub") !== null
                && AcpClient.sessionMark(root.mark.id, "Stub", "handedOffAt") === "",
                "the session stays stored, not marked handed off");
            root.readLog();
        } },
        { name: "held log", wait: () => shellCmd.ended, run: () => {
            check(root.uwsm(root.logged()).length === 1, "uwsm-app did not run");
            sleeper.running = false;
        } },
        { name: "holder 2 gone", wait: () => !sleeper.running, run: () => {
            check(AcpClient.handOffToTerminal() === true, "a try once the holder is gone goes ahead (agent off)");
        } },
        { name: "handed 2", wait: () => lines("Continued in a terminal") === 1, run: () => root.readLog() },
        { name: "handed 2 log", wait: () => {
            if (!shellCmd.ended) return false;
            if (root.uwsm(root.logged()).length > 1 || Date.now() - root.since > 5000) return true;
            root.readLog();
            return false;
        }, run: () => {
            const u = root.uwsm(root.logged());
            check(u.length === 2 && u[1]._uwsm[u[1]._uwsm.length - 1] === root.mark.id,
                "uwsm-app ran once more, for the session: " + u.length);
            check(AcpClient.sessionsData.current === null, "current is cleared");
            // ---- the registry cannot be read: asked once
            root.sh(["bash", "-c", 'printf "not json" > "$1/12.json"', "bash", root.registry]);
        } },
        { name: "unreadable", wait: () => shellCmd.ended, run: () => {
            check(AcpClient.loadSession(root.mark.id) === true, "the load is checked");
        } },
        { name: "asked", wait: () => lines("If the terminal is closed") === 1, run: () => {
            check(lines("If the terminal is closed, run /load " + root.mark.id + " again") === 1, "the ask line");
            check(!AcpClient.procAlive, "nothing loaded yet");
            check(AcpClient.loadSession(root.mark.id) === true, "the second /load goes ahead");
        } },
        { name: "loaded 2", wait: () => root.idle() && root.sid() === root.mark.id, run: () => {
            check(AcpClient.loadConfirm === null && lines("If the terminal is closed") === 0,
                "the answer was used up, and not asked again (the load cleared the chat)");
            check(AcpClient.handOffToTerminal(true) === false && lines("Run /terminal in the chat to continue.") === 1,
                "the key asks first (tainted)");
            check(AcpClient.handOffToTerminal(true) === false && lines("Run /terminal in the chat to continue.") === 2,
                "a second key press does not confirm");
            check(AcpClient.handOffToTerminal() === true,
                "/terminal after the key's ask goes ahead (an unreadable registry does not stop it)");
        } },
        { name: "handed 3", wait: () => lines("Continued in a terminal") === 1 && !AcpClient.procAlive, run: () => {
            // A record that is a link (to a record that would free the session) is not followed: unreadable
            root.sh(["bash", "-c", 'rm -f -- "$1/12.json" && printf "%s" "$2" > "$1/../free.json" && '
                + 'ln -s ../free.json "$1/13.json"', "bash", root.registry,
                JSON.stringify({ "pid": 5, "sessionId": "another-session" })]);
        } },
        { name: "link", wait: () => shellCmd.ended, run: () => {
            check(AcpClient.loadSession(root.mark.id) === true, "the load is checked");
        } },
        { name: "link asked", wait: () => lines("If the terminal is closed") === 1, run: () => {
            check(lines("If the terminal is closed, run /load " + root.mark.id + " again") === 1,
                "a link in the registry makes it unreadable");
            check(AcpClient.loadSession(root.mark.id) === true, "the second /load goes ahead");
        } },
        { name: "loaded 3", wait: () => root.idle() && root.sid() === root.mark.id, run: () => {
            root.sh(["rm", "-f", "--", root.registry + "/13.json"]);
        } },
        // ---- the cleared context is remembered with the stored session
        { name: "cleared load", wait: () => shellCmd.ended, run: () => {
            check(AcpClient.loadSession(root.mark.cleared), "the cleared session loads");
        } },
        { name: "cleared loaded", wait: () => root.idle() && root.sid() === root.mark.cleared, run: () => {
            check(AcpClient.taintReasons.includes("loaded-chat"), "it is tainted (the cleared check comes first)");
            check(AcpClient.handOffToTerminal() === false && lines("its context was cleared by a plan") === 1,
                "still refused once loaded again (the load cleared the chat)");
            root.readLog();
        } },
        { name: "final log", wait: () => shellCmd.ended, run: () => {
            check(root.uwsm(root.logged()).length === 3, "uwsm-app ran only for the three hand-offs");
            AcpClient.stopAgent();
        } },
        // ---- with the agent off, /new means there is nothing to hand off
        { name: "off", wait: () => !AcpClient.procAlive, run: () => {
            AcpClient.newSession();
            check(AcpClient.handOffToTerminal() === false && lines("no session to continue") === 1,
                "after /new with the agent off, nothing is handed off");
            decoy.running = false;
        } },
        { name: "end", wait: () => !AcpClient.procAlive && !decoy.running, run: () => {} },
    ]

    // The live holder of the registry records: the test's own process
    Process {
        id: sleeper
        command: ["sleep", "300"]
    }
    // A live process of ours that the registry's decoy records name in ways that must not count
    Process {
        id: decoy
        command: ["sleep", "300"]
    }

    Process {
        id: shellCmd
        property string out: ""
        property bool ended: true
        property var next: []
        function go() {
            shellCmd.out = "";
            shellCmd.ended = false;
            shellCmd.exec(shellCmd.next.shift());
        }
        stdout: SplitParser { onRead: l => shellCmd.out += l + "\n" }
        onExited: {
            if (shellCmd.next.length > 0) shellCmd.go();
            else shellCmd.ended = true;
        }
    }

    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            const step = root.plan[root.at];
            if (!step) {
                console.log("TERMINAL DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 30000) {
                root.check(false, "timeout at " + step.name + "\n" + root.texts().slice(-1500));
                sleeper.running = false;
                decoy.running = false;
                console.log("TERMINAL DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (step.wait && !step.wait()) return;
            root.at += 1;
            root.since = Date.now();
            step.run();
        }
    }
}
