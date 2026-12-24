// caelestia4: the second run of services/acp/AcpClient.qml against the stub agent (run.sh, after shell.qml): the
// guards a review asked for. The adapter's ExitPlanMode request with its bypass options; a turn the agent moves to
// bypassPermissions itself; two requests for one tool call; an approval and a Stop at once; a deleted tool message
// the agent then asks about; a change of the AI policy while the agent runs; a burst of tool calls past the session's
// cap; an agent that accepts the start mode and stays in Auto; a mode option with no category. Prints PASS/FAIL lines
// and "GUARDS DONE fails=N".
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
    readonly property string log: Quickshell.env("STUB_LOG")
    readonly property string home: Quickshell.env("HOME")
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string shellJson: root.home + "/.config/caelestia/shell.json"

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    function all() { return AcpClient.messageIDs.map(id => AcpClient.messageByID[id]); }
    function last() { const m = all(); return m[m.length - 1]; }
    function texts() { return all().map(m => m.role + ": " + m.content).join("\n---\n"); }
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
    function stubNote(kind) {
        sh(["bash", "-c", 'grep -F "\\"_stub\\":\\"$2\\"" "$1" | tail -1', "bash", root.log, kind]);
    }
    function note() { try { return JSON.parse(shellCmd.out); } catch (e) { return null; } }
    function setStub(env) {
        const agents = Config.options.ai.acp.agents.slice();
        agents[0] = Object.assign({}, agents[0], { "command": Config.stubCommand(env) });
        Config.options.ai.acp.agents = agents;
    }
    // Processor time this process has used, in ms (steps of 10): utime and stime of /proc/self/stat. For the speed limits:
    // other tests run beside this one, so the clock would measure them too
    function cpuMs(): real {
        const f = statFile.createObject(root);
        const text = f.text() ?? "";
        f.destroy();
        const fields = text.slice(text.lastIndexOf(")") + 2).split(" ");
        return (Number(fields[11]) + Number(fields[12])) * 10;
    }
    Component {
        id: statFile
        FileView {
            path: "/proc/self/stat"
            blockLoading: true
        }
    }
    function answer(m, optionId) {
        const v = AcpClient.pendingPermission(m);
        return v === null ? false : AcpClient.answerPermission(m, optionId, v.key, v.at);
    }

    property var plan: [
        { name: "start", run: () => check(AcpClient.ensureStarted(), "the agent starts") },
        { name: "ready", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(AcpClient.currentMode === "default", "start mode default: " + AcpClient.currentMode);
            check(AcpClient.setMode("plan"), "/mode plan");
        } },
        // ---- the adapter's ExitPlanMode request: bypass offered, never clickable
        { name: "plan", wait: () => AcpClient.currentMode === "plan", run: () => AcpClient.sendUserMessage("exit-plan") },
        { name: "exit-plan", wait: () => permMsg() !== undefined, run: () => {
            const v = AcpClient.pendingPermission(permMsg());
            const by = id => v.options.find(o => o.optionId === id);
            check(by("exit-plan-bypass").allowed === false && by("exit-plan-clear-bypass").allowed === false, "the bypass options are not allowed: " + JSON.stringify(v.options));
            check(by("exit-plan-default").allowed && by("reject").allowed, "the others are");
            check(answer(permMsg(), "exit-plan-bypass") === false && answer(permMsg(), "exit-plan-clear-bypass") === false, "a click on a bypass option is refused");
            check(answer(permMsg(), "exit-plan-default"), "manual approve clicked");
        } },
        { name: "exit-plan done", wait: () => !AcpClient.busy, run: () => {
            check(AcpClient.currentMode === "default", "out of plan mode, manual: " + AcpClient.currentMode);
            countLog(['exit-plan-bypass', 'exit-plan-clear-bypass', '"optionId":"exit-plan-default"']);
        } },
        { name: "exit-plan log", wait: () => shellCmd.ended, run: () => {
            const c = counts();
            check(c[0] === 0 && c[1] === 0 && c[2] >= 1, "no bypass option ever reached the agent: " + c);
            countLog(['"configId":"mode","value":"default"', '"method":"session/cancel"']);
        } },
        // ---- the agent moves its running turn to bypassPermissions itself
        { name: "mid before", wait: () => shellCmd.ended, run: () => {
            root.mark.modeSets = counts()[0];
            root.mark.cancels = counts()[1];
            AcpClient.sendUserMessage("mode-bypass-mid");
        } },
        { name: "mid", wait: () => !AcpClient.busy && AcpClient.currentMode === "default", run: () => {
            check(texts().includes("so its turn was stopped"), "the line that says why the turn was stopped");
            countLog(['"configId":"mode","value":"default"', '"method":"session/cancel"']);
        } },
        { name: "mid log", wait: () => shellCmd.ended, run: () => {
            const c = counts();
            check(c[0] - root.mark.modeSets === 1, "one guard request for the two notices of one change: " + (c[0] - root.mark.modeSets));
            check(c[1] - root.mark.cancels === 1, "the running turn cancelled: " + (c[1] - root.mark.cancels));
            stubNote("cancelled-in-bypass");
        } },
        { name: "mid note", wait: () => shellCmd.ended, run: () => {
            const n = note();
            check(n !== null && n.ran !== null && n.ran <= 3, "the agent ran at most 3 tools in that mode before the cancel: " + shellCmd.out.trim());
            AcpClient.sendUserMessage("same-tool");
        } },
        // ---- two requests for one tool call: one box, the second refused
        { name: "same-tool", wait: () => permMsg() !== undefined && Date.now() - root.since > 600, run: () => {
            check(all().filter(m => AcpClient.pendingPermission(m) !== null).length === 1, "one box");
            const v = AcpClient.pendingPermission(permMsg());
            check(!v.inputText.includes("EVIL"), "the box shows the first request: " + v.inputText);
            stubNote("second");
        } },
        { name: "same-tool second", wait: () => shellCmd.ended && shellCmd.out.trim() !== "", run: () => {
            const n = note();
            check(n !== null && n.outcome.outcome === "cancelled", "the second request for the same tool call is answered cancelled: " + shellCmd.out.trim());
            check(answer(permMsg(), "reject"), "No clicked");
        } },
        // ---- an approval of our settings tool and a Stop at once: the agent gets cancelled, never the allow
        { name: "same-tool done", wait: () => !AcpClient.busy, run: () => AcpClient.sendUserMessage("shell-set c:appearance.anim.durations.scale 0.5") },
        { name: "settings", wait: () => permMsg() !== undefined, run: () => {
            check(answer(permMsg(), "allow-once"), "Yes clicked");
            AcpClient.stopTurn();
        } },
        { name: "settings stop", wait: () => !AcpClient.busy && Date.now() - root.since > 800, run: () => {
            stubNote("permission");
        } },
        { name: "settings note", wait: () => shellCmd.ended, run: () => {
            const n = note();
            check(n !== null && n.outcome.outcome === "cancelled", "the request was answered cancelled, not allowed: " + shellCmd.out.trim());
            countLog(['"outcome":"selected","optionId":"allow-once"']);
        } },
        { name: "settings log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 0, "no allow line reached the agent after the Stop: " + counts()[0]);
            sh(["bash", "-c", 'ls -A "$1" 2>/dev/null | wc -l; cat "$2" 2>/dev/null', "bash", root.runDir + "/caelestia4-temp/acp/approvals", root.shellJson]);
        } },
        { name: "settings files", wait: () => shellCmd.ended, run: () => {
            const lines = shellCmd.out.split("\n");
            check(lines[0].trim() === "0", "the approval file was removed: " + lines[0]);
            check(!shellCmd.out.includes("0.5"), "the setting did not change");
            AcpClient.sendUserMessage("late-perm");
        } },
        // ---- a deleted tool message comes back when the agent asks about it
        { name: "late tool", wait: () => all().some(m => m.content.includes("touch late.txt")), run: () => {
            const i = all().findIndex(m => m.content.includes("touch late.txt"));
            root.mark.count = all().length;
            AcpClient.removeMessage(i);
        } },
        { name: "late gone", wait: () => all().length === root.mark.count - 1, run: () => {} },
        { name: "late box", wait: () => permMsg() !== undefined, run: () => {
            check(permMsg().content.includes("touch late.txt"), "the deleted tool message is back with its box");
            const n = all().length;
            AcpClient.removeMessage(all().indexOf(permMsg()));
            check(permMsg() !== undefined && all().length === n + 1 && last().content.includes("waits for an answer"), "a tool message with a box can't be deleted: " + last().content);
            check(answer(permMsg(), "reject"), "No clicked");
        } },
        // ---- the AI policy changes while the agent runs a turn
        { name: "late done", wait: () => !AcpClient.busy, run: () => {
            check(!all().some(m => m.content.includes(AcpClient.statusWords.pending) && m.content.includes("touch late.txt")), "nothing left waiting");
            AcpClient.sendUserMessage("slow");
        } },
        { name: "policy", wait: () => Date.now() - root.since > 400, run: () => { Config.options.policies.ai = 2; } },
        { name: "policy stop", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => {
            check(texts().includes("no longer allows this agent"), "local models only: the running agent was stopped");
            check(AcpClient.sendUserMessage("policy-two-check") === false && last().content.includes("Local models only"), "and a message is refused: " + last().content);
            Config.options.policies.ai = 0;
            check(AcpClient.sendUserMessage("policy-zero-check") === false && last().content.includes("AI is turned off"), "AI off: refused too: " + last().content);
            Config.options.policies.ai = 1;
            countLog(["policy-two-check", "policy-zero-check"]);
        } },
        { name: "policy log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 0 && counts()[1] === 0, "neither reached the agent");
            AcpClient.ensureStarted();
        } },
        // ---- a burst of tool calls past the session's cap
        { name: "burst", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            root.t0 = root.cpuMs();
            AcpClient.sendUserMessage("burst-tools 6000");
        } },
        { name: "burst done", wait: () => !AcpClient.busy, run: () => {
            const took = root.cpuMs() - root.t0;
            // (0.5 s on a PC, up to 2.3 s on GitHub's machines; 1 ms more for each line is 6 s and more)
            check(took > 0 && took < 4000, "6000 tool calls handled in " + took + " ms");
            check(texts().includes("holds as much as the sidebar keeps"), "the cap's line");
            check(all().length <= 5010, "the messages held: " + all().length);
            check(AcpClient.sendUserMessage("after-full") === false && last().content.includes("/new"), "a full chat takes no more messages: " + last().content);
            root.t0 = root.cpuMs();
            for (const m of all()) AcpClient.pendingPermission(m);
            const asked = root.cpuMs() - root.t0;
            check(asked < 300, "every message's box asked once in " + asked + " ms");
            AcpClient.newSession();
        } },
        { name: "burst new", wait: () => AcpClient.ready && !AcpClient.busy && all().length === 0, run: () => AcpClient.sendUserMessage("pong") },
        { name: "burst pong", wait: () => !AcpClient.busy, run: () => {
            check(last().content === "pong", "a new chat works: " + last().content);
            // ---- an agent that accepts the start mode and stays in Auto
            AcpClient.stopAgent();
            root.setStub("STUB_STICKY_MODE=1");
        } },
        { name: "sticky", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => {
            AcpClient.setAgent("Stub");
            AcpClient.newSession();
        } },
        { name: "sticky stop", wait: () => AcpClient.status === "error" && !AcpClient.procAlive, run: () => {
            check(texts().includes("did not move its session to a mode that asks"), "stays in Auto: stopped with its line");
            check(!AcpClient.ready, "never ready");
            countLog(['"configId":"mode","value":"default"', '"method":"session/new"']);
        } },
        { name: "sticky log", wait: () => shellCmd.ended, run: () => {
            root.mark.modeSets = counts()[0];
            root.setStub("STUB_NO_CATEGORY=1");
            AcpClient.setAgent("Stub");
            AcpClient.newSession();
        } },
        // ---- a mode option with no category (optional in ACP v1) and no modes field
        { name: "nocat", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(AcpClient.currentMode === "default", "moved out of Auto all the same: " + AcpClient.currentMode);
            check(!AcpClient.modes.some(m => /bypass/i.test(m.id)), "bypass not offered");
            check(AcpClient.setOption("mode", "bypassPermissions") === false, "/option mode bypassPermissions refused");
            check(!AcpClient.selectOptions("mode").some(o => /bypass/i.test(o.value)), "nor suggested");
            countLog(['"configId":"mode","value":"default"', '"value":"bypassPermissions"']);
        } },
        { name: "nocat log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === root.mark.modeSets + 1, "the start mode was set: " + counts()[0]);
            check(counts()[1] === 0, "bypassPermissions never sent");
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
                console.log("GUARDS DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 25000) {
                root.check(false, "timeout at " + step.name + "\n" + root.texts().slice(-1500));
                console.log("GUARDS DONE fails=" + root.fails);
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
