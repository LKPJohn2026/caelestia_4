// caelestia4: the third run of services/acp/AcpClient.qml against the stub agent (run.sh, after guards.qml), in a copy
// whose idle stop run.sh shortened to IDLE_MS (a sed on the copy; the shipped file keeps 20 minutes). The stub is
// chatty (STUB_CHATTY_MS): it sends notifications while no turn runs, which must not keep the agent alive. Checks the
// idle stop and its line, measured from the turn's end; no idle stop during a long turn or an open question; a prompt
// answered "Authentication required" stops the agent, and the next message starts it again; a prompt longer than the
// relay's line cap is refused before it is sent (counted as an agent that escapes non-ASCII writes it back), and one
// under it comes back whole after a load; a chat cleared while a tainted session loads shows no taint line. Prints
// PASS/FAIL lines and "STOPS DONE fails=N".
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services.acp

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property real t0: 0
    property real since: Date.now()
    property var mark: ({})
    property int offWhileBusy: 0 // the agent seen off while a turn ran
    readonly property int idleMs: parseInt(Quickshell.env("IDLE_MS"))
    readonly property string log: Quickshell.env("STUB_LOG")
    readonly property string idleLine: "with nothing to do"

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
    function countLog(patterns) {
        sh(["bash", "-c", 'for p in "${@:2}"; do grep -cF -- "$p" "$1"; done', "bash", root.log].concat(patterns));
    }
    function counts() { return shellCmd.out.trim().split("\n").map(n => parseInt(n)); }
    function setStub(env) {
        const agents = Config.options.ai.acp.agents.slice();
        agents[0] = Object.assign({}, agents[0], { "command": Config.stubCommand(env) });
        Config.options.ai.acp.agents = agents;
    }

    function taintLines() { return lines("content from outside"); }

    Connections {
        target: AcpClient
        function onStatusChanged() {
            if (AcpClient.status === "off" && root.mark.watchTurn) root.offWhileBusy += 1;
        }
        // The replay of a load taints the session: the chat is cleared right then (/clear while it loads)
        function onTaintReasonsChanged() {
            if (root.mark.clearOnReplay && AcpClient.setupPending && AcpClient.taintReasons.length > 0) {
                root.mark.clearOnReplay = false;
                root.mark.clearedInLoad = true;
                Qt.callLater(AcpClient.clearMessages);
            }
        }
    }

    property var plan: [
        { name: "setup", run: () => {
            check(root.idleMs >= 1000 && root.idleMs <= 5000, "the idle stop shortened in this copy: " + root.idleMs + " ms");
            root.setStub("STUB_CHATTY_MS=150");
            check(AcpClient.ensureStarted(), "the agent starts (chatty)");
        } },
        // ---- idle: the agent's own notifications don't count
        { name: "ready", wait: () => AcpClient.ready && !AcpClient.busy, run: () => { root.t0 = Date.now(); } },
        // the stub's chatter reaches the client (its command list is replaced by one "chatty" command)
        { name: "chatter", wait: () => AcpClient.commands.some(c => c.name === "chatty"), run: () => {} },
        { name: "idle stop", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => {
            const took = Date.now() - root.t0;
            check(took >= root.idleMs - 300 && took < root.idleMs + 3000, "a chatty agent is stopped once idle: " + took + " ms");
            check(last().role === "interface" && last().content.includes(root.idleLine) && lines(root.idleLine) === 1, "the idle stop's line: " + last().content);
            // a turn longer than the idle limit: never stopped while it runs
            root.mark.watchTurn = true;
            AcpClient.sendUserMessage("slow");
        } },
        { name: "slow", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            root.mark.watchTurn = false;
            check(root.offWhileBusy === 0, "not stopped during a turn longer than the idle limit");
            check(last().role === "assistant" && last().content.includes("400"), "the slow turn ran to its end: " + last().content.slice(-40));
            root.t0 = Date.now();
        } },
        { name: "slow idle", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => {
            const took = Date.now() - root.t0;
            check(took >= root.idleMs - 300, "idle counted from the turn's end: " + took + " ms");
            check(lines(root.idleLine) === 2, "a second idle line");
            root.mark.watchTurn = true;
            AcpClient.sendUserMessage("perm");
        } },
        // ---- an open question longer than the idle limit: not stopped
        { name: "perm", wait: () => permMsg() !== undefined, run: () => {} },
        { name: "perm wait", wait: () => Date.now() - root.since > root.idleMs + 1000, run: () => {
            check(AcpClient.ready && AcpClient.procAlive && permMsg() !== undefined, "still running with the question open");
            const v = AcpClient.pendingPermission(permMsg());
            check(AcpClient.answerPermission(permMsg(), v.options.find(o => o.kind === "reject_once").optionId, v.key, v.at), "No clicked");
        } },
        { name: "perm done", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            root.mark.watchTurn = false;
            check(root.offWhileBusy === 0, "not stopped while the question was open");
            // ---- signed out at a prompt: the agent is stopped, the login text kept
            root.t0 = Date.now();
            AcpClient.sendUserMessage("login");
        } },
        { name: "login", wait: () => AcpClient.status !== "ready" && !AcpClient.busy, run: () => {
            check(Date.now() - root.t0 < root.idleMs - 300, "stopped at the answer, not by the idle stop: " + (Date.now() - root.t0) + " ms");
            check(AcpClient.status === "off", "status off, so the next message starts it again: " + AcpClient.status);
            check(last().role === "interface" && last().content.includes("LOGIN-TEXT"), "the not-signed-in line is the last: " + last().content);
            countLog(['"method":"initialize"']);
        } },
        { name: "login log", wait: () => shellCmd.ended && !AcpClient.procAlive, run: () => {
            root.mark.inits = counts()[0];
            check(AcpClient.sendUserMessage("pong"), "the next message is taken");
        } },
        { name: "login again", wait: () => AcpClient.ready && !AcpClient.busy && last().role === "assistant", run: () => {
            check(last().content === "pong", "and answered by a started agent: " + last().content);
            // The load cleared the chat: a line says the refused message was not answered
            check(lines("Your last message was not answered") === 1, "after the load, a line says the last message was not answered: " + texts().slice(0, 400));
            countLog(['"method":"initialize"']);
        } },
        { name: "login again log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === root.mark.inits + 1, "a new agent process: " + counts()[0]);
            // ---- a prompt past the relay's line cap (maxLineKiB 256 here)
            root.mark.count = all().length;
            check(AcpClient.sendUserMessage("x" + "Q".repeat(300 * 1024)) === false, "a 300 KiB prompt is refused");
            check(all().length === root.mark.count + 1 && last().role === "interface" && /\b30\d KiB\b/.test(last().content) && last().content.includes("255 KiB"), "with its size and the limit: " + last().content.slice(0, 200));
            // 140 K characters, 280 KiB in UTF-8, 840 KiB escaped: bytes count, not characters
            check(AcpClient.sendUserMessage("é".repeat(140 * 1024)) === false && /\b84\d KiB\b/.test(last().content), "a prompt of 140 K two-byte characters is refused: " + last().content.slice(0, 200));
            // 60,000 three-byte characters: 176 KiB in UTF-8, under the cap, but 352 KiB as the stub writes it back
            // (\uXXXX, Python's default): it would be dropped on a load
            check(AcpClient.sendUserMessage("vi " + "ệ".repeat(60000)) === false && /\b35\d KiB\b/.test(last().content), "a prompt under the cap in UTF-8 but over it escaped is refused: " + last().content.slice(0, 200));
            check(!all().some(m => m.role === "user" && m.content.length > 100000), "neither shown as the user's");
            // Under the cap (and under the 200,000 characters a message of the chat holds): sent, and back on a load
            check(AcpClient.sendUserMessage("big " + "y".repeat(195000)), "a 190 KiB prompt is sent");
        } },
        { name: "big vi", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            // 40,000 three-byte characters: 235 KiB escaped, under the cap
            check(AcpClient.sendUserMessage("vi2 " + "ệ".repeat(40000)), "a non-ASCII prompt under the cap escaped is sent");
        } },
        { name: "big", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            // The stub logs JSON in ASCII: non-ASCII as \uXXXX
            countLog(["QQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQ", "\\u00e9\\u00e9\\u00e9\\u00e9", "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyy",
                "vi \\u1ec7\\u1ec7\\u1ec7", "vi2 \\u1ec7\\u1ec7\\u1ec7"]);
        } },
        { name: "big log", wait: () => shellCmd.ended, run: () => {
            const c = counts();
            check(c[0] === 0 && c[1] === 0 && c[3] === 0, "the refused prompts never reached the agent: " + c);
            check(c[2] === 1 && c[4] === 1, "the 190 KiB one and the non-ASCII one under the cap did: " + c);
            AcpClient.stopAgent();
        } },
        { name: "reload", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => AcpClient.ensureStarted() },
        { name: "loaded", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(all().some(m => m.role === "user" && m.content.startsWith("big ") && m.content.length === 4 + 195000), "the 190 KiB prompt comes back whole on a load");
            check(all().some(m => m.role === "user" && m.content === "vi2 " + "ệ".repeat(40000)), "the non-ASCII prompt comes back whole on a load");
            check(!texts().includes("too large"), "no line dropped on the load");
            check(taintLines() === 1 && lines(AcpClient.taintWords["loaded-chat"]) === 1, "one taint line for the load: " + taintLines());
            AcpClient.sendUserMessage("fetch");
        } },
        // ---- a load with a fetch in it: one taint line naming both, not one per replayed tool call
        { name: "fetched", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(taintLines() === 2 && lines(AcpClient.taintWords.web) === 1, "the fetch adds its line: " + taintLines());
            AcpClient.stopAgent();
        } },
        { name: "reload 2", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => AcpClient.ensureStarted() },
        { name: "loaded 2", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(taintLines() === 1 && lines(AcpClient.taintWords.web) === 1 && lines(AcpClient.taintWords["loaded-chat"]) === 1,
                "after the load, one taint line names the page and the load: " + taintLines() + " " + texts().slice(-600));
            AcpClient.stopAgent();
        } },
        // ---- /clear while that session loads: a new session, no taint line in the cleared chat
        { name: "reload 3", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => {
            root.mark.clearOnReplay = true;
            AcpClient.ensureStarted();
        } },
        { name: "cleared in load", wait: () => root.mark.clearedInLoad && AcpClient.ready && !AcpClient.busy, run: () => {
            check(!AcpClient.tainted && AcpClient.taintReasons.length === 0, "the new session is not tainted: " + AcpClient.taintReasons);
            check(taintLines() === 0, "and the cleared chat has no taint line: " + texts().slice(0, 600));
            AcpClient.stopAgent();
        } },
        { name: "end", wait: () => !AcpClient.procAlive, run: () => {} },
    ]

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
                console.log("STOPS DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 20000) {
                root.check(false, "timeout at " + step.name + "\n" + root.texts().slice(-1500));
                console.log("STOPS DONE fails=" + root.fails);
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
