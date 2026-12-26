// caelestia4: a fourth run of services/acp/AcpClient.qml against the stub agent (run.sh, after stops.qml), for
// Phase 3's first client slice (p3-spec.md F1, F2, F5): the usage meter, the session's _meta and taint from outside.
// Checks: the _meta of session/new, load and resume as acp.js sessionMetaOptions makes it (bypass off, the ask rules,
// the hands servers denied while computer use is off or blocked, a bad or own server name skipped, nothing for an agent
// without claudeMeta); the usage meter (pill, level, tooltip with the reset times filled in, cost and limits shown or
// not at once); computer use turned on while the session is in auto mode moves it out, and auto is refused from then
// on; a send after the options changed restarts the agent, loads the session with the new _meta, says so and keeps the
// session's taint; addTaint names its reason, refuses an unknown one, waits for the session a queued message goes to,
// and is dropped with that message. Prints PASS/FAIL lines and "OPTIONS DONE fails=N".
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
    // acp.js HANDS_BASH_ASK and ROOT_BASH_ASK, written out again here: a change there must be a change here
    readonly property var bashAsk: ["Bash(ydotool *)", "Bash(wtype *)", "Bash(dotool *)", "Bash(dotoolc *)",
        "Bash(wlrctl *)", "Bash(xdotool *)", "Bash(hyprctl dispatch *)", "Bash(hyprctl --batch *)",
        "Bash(hyprctl eval *)", "Bash(hyprctl repl *)", "Bash(hyprctl keyword *)", "Bash(hyprctl plugin *)",
        "Bash(hyprctl -*)", "Bash(qs *)", "Bash(quickshell *)", "Bash(sudo *)", "Bash(sudoedit *)", "Bash(pkexec *)",
        "Bash(run0 *)", "Bash(doas *)", "Bash(su *)"]

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    function all() { return AcpClient.messageIDs.map(id => AcpClient.messageByID[id]); }
    function last() { const m = all(); return m[m.length - 1]; }
    function texts() { return all().map(m => m.role + ": " + m.content).join("\n---\n"); }
    function lines(part) { return all().filter(m => m.role === "interface" && m.content.includes(part)).length; }
    // One after another: exec() alone would end the command still running, half way through what it writes
    function sh(argv) {
        shellCmd.next.push(argv);
        if (shellCmd.ended) shellCmd.go();
    }
    // The stub log's messages of a method, parsed (one per line)
    function readLog(method) {
        sh(["bash", "-c", 'grep -F -- "\\"method\\":\\"$2\\"" "$1" || true', "bash", root.log, method]);
    }
    function logged() {
        return shellCmd.out.trim() === "" ? [] : shellCmd.out.trim().split("\n").map(l => JSON.parse(l));
    }
    function modeSets() { return root.logged().filter(m => m.params?.configId === "mode"); }
    function lastMeta() {
        const l = logged();
        return l.length === 0 ? "none" : JSON.stringify(l[l.length - 1].params._meta ?? null);
    }
    function meta(ask, deny) {
        return JSON.stringify({ "claudeCode": { "options": { "allowDangerouslySkipPermissions": false,
            "settings": { "permissions": { "ask": ask, "deny": deny } } } } });
    }
    function setAgent(fields) {
        const agents = Config.options.ai.acp.agents.slice();
        agents[0] = Object.assign({}, agents[0], fields);
        Config.options.ai.acp.agents = agents;
    }
    function idle() { return AcpClient.ready && !AcpClient.busy; }
    function tip() { return AcpClient.usageTooltip.split("\n"); }

    property var plan: [
        { name: "setup", run: () => {
            root.setAgent({ "claudeMeta": true });
            // Entries as ai.acp.handsServers holds them, a plain name, the shell's own server and a bad name
            Config.options.ai.acp.handsServers = [{ "name": "handsy", "stop": "handsy stop", "match": "handsy-srv" },
                "plainy", { "name": "caelestia4" }, { "name": "bad name" }, { "stop": "x" }];
            check(AcpClient.usageView.pillText === "" && AcpClient.usageTooltip === "", "no usage before a session");
            check(AcpClient.ensureStarted(), "the agent starts");
        } },
        { name: "ready", wait: () => root.idle(), run: () => root.readLog("session/new") },
        { name: "new meta", wait: () => shellCmd.ended, run: () => {
            check(root.lastMeta() === root.meta(root.bashAsk, ["mcp__handsy", "mcp__plainy"]),
                "session/new: bypass off, ask rules, hands servers denied (computer use off): " + root.lastMeta());
            check(!root.lastMeta().includes("caelestia4") && !root.lastMeta().includes("bad name"),
                "the shell's own server and a bad name are skipped");
            // ---- the usage meter
            AcpClient.sendUserMessage("usage");
        } },
        { name: "usage", wait: () => root.idle() && root.last().role === "assistant", run: () => {
            const v = AcpClient.usageView;
            check(AcpClient.usageText === "4%", "usageText kept: " + AcpClient.usageText);
            check(v.pillText === "4% · 5h 81% · 0.03 USD", "the pill: context, five-hour use, cost: " + v.pillText);
            check(v.level === "warn", "level warn at 81%: " + v.level);
            const t = root.tip();
            check(t[0] === "Context: 38,249 of 1,000,000 tokens", "tooltip context: " + t[0]);
            check(/^5-hour limit: 81%, resets (\w+ )?\d\d:\d\d$/.test(t[1]),
                "tooltip five-hour window with its reset time: " + t[1]);
            check(/^7-day limit: 28%, resets \w+ \d\d:\d\d$/.test(t[2]),
                "tooltip seven-day window with its weekday: " + t[2]);
            check(t[3] === "Cost so far: 0.03 USD (equivalent; since the agent started)", "tooltip cost: " + t[3]);
            check(t[4] === "Last turn: 2 in, 4 out, 42,001 cached" && t.length === 5, "tooltip last turn: " + t[4]);
            check(!AcpClient.usageTooltip.includes("%1"), "no time left unfilled");
            const told = GlobalStates.claudeLimits;
            check(Math.round(told?.limits.fiveHour.utilization * 100) === 81 && Math.round(told.limits.sevenDay.utilization * 100) === 28
                && Date.now() - told.at < 60000 && told.at <= Date.now(), "the bar's AI limits are told of both windows, with the time");
            // The options apply at once, with no new update from the agent
            Config.options.ai.acp.usage.showCost = false;
            check(AcpClient.usageView.pillText === "4% · 5h 81%" && !AcpClient.usageTooltip.includes("Cost"),
                "showCost off: " + AcpClient.usageView.pillText);
            Config.options.ai.acp.usage.showLimits = false;
            check(AcpClient.usageView.pillText === "4%" && !AcpClient.usageTooltip.includes("limit"),
                "showLimits off: " + AcpClient.usageView.pillText);
            check(AcpClient.usageView.level === "warn", "the level still counts the limits");
            Config.options.ai.acp.usage.showCost = true;
            Config.options.ai.acp.usage.showLimits = true;
            AcpClient.sendUserMessage("usage 0.93");
        } },
        { name: "usage high", wait: () => root.idle() && AcpClient.usageView.pillText.includes("93%"), run: () => {
            check(AcpClient.usageView.level === "high", "level high at 93%: " + AcpClient.usageView.level);
            // ---- taint from outside
            check(AcpClient.addTaint("xyz") === false && !AcpClient.taintReasons.includes("xyz"),
                "an unknown reason is refused");
            check(AcpClient.addTaint("notification") === true, "a notification taints");
            check(AcpClient.taintReasons.includes("notification") && AcpClient.tainted,
                "the session holds it: " + AcpClient.taintReasons);
            check(lines("content from outside (a notification)") === 1, "named in a line: " + root.last().content);
            const w = AcpClient.taintWords;
            check(w["crash-log"] === "a crash log" && w.clipboard === "the clipboard" && w.selection === "the text you selected"
                && w.hands === "your screen, read by computer-use tools", "the new reasons have their words");
            // ---- auto mode with computer use off: allowed
            check(AcpClient.modes.some(m => m.id === "auto"), "auto offered with computer use off");
            check(AcpClient.setMode("auto"), "auto set with computer use off");
        } },
        { name: "auto", wait: () => AcpClient.currentMode === "auto", run: () => {
            root.readLog("session/set_config_option");
        } },
        { name: "auto log", wait: () => shellCmd.ended, run: () => {
            root.mark.sets = root.modeSets().length;
            // ---- computer use turned on: out of auto now, and auto refused from then on
            Config.options.ai.acp.computerUse = true;
        } },
        { name: "guarded", wait: () => AcpClient.currentMode === "default" && root.idle(), run: () => {
            check(!AcpClient.modes.some(m => m.id === "auto"), "auto no longer offered");
            check(AcpClient.setMode("auto") === false, "auto refused while computer use is on");
            root.readLog("session/set_config_option");
        } },
        { name: "guarded log", wait: () => shellCmd.ended, run: () => {
            const l = root.modeSets();
            check(l.length === root.mark.sets + 1 && l[l.length - 1].params.value === "default",
                "the session was moved to default by the client: " + l.length);
            // ---- the next send restarts the agent and loads the session with the new _meta
            root.mark.inits = 0;
            root.readLog("initialize");
        } },
        { name: "inits", wait: () => shellCmd.ended, run: () => {
            root.mark.inits = root.logged().length;
            root.mark.taints = JSON.stringify(AcpClient.taintReasons);
            check(AcpClient.sendUserMessage("pong"), "a send after the change is taken");
        } },
        { name: "restarted", wait: () => root.idle() && root.last().content === "pong", run: () => {
            check(root.lines("computer-use settings changed") === 1,
                "a line says the agent was restarted: " + root.texts().slice(-500));
            check(AcpClient.taintReasons.includes("notification")
                && JSON.stringify(AcpClient.taintReasons) === root.mark.taints,
                "the session's taint goes with it, exactly (its own reload is no loaded chat, so computer use still "
                + "works in it): " + AcpClient.taintReasons + " was " + root.mark.taints);
            check(!AcpClient.modes.some(m => m.id === "auto") && AcpClient.setMode("auto") === false,
                "a session started with computer use on refuses auto");
            root.readLog("initialize");
        } },
        { name: "restart log", wait: () => shellCmd.ended, run: () => {
            check(root.logged().length === root.mark.inits + 1, "a new agent process: " + root.logged().length);
            root.readLog("session/load");
        } },
        { name: "load meta", wait: () => shellCmd.ended, run: () => {
            check(root.lastMeta() === root.meta(root.bashAsk.concat(["mcp__handsy", "mcp__plainy"]), []),
                "session/load: the hands servers asked, none denied, with computer use on: " + root.lastMeta());
            // ---- blocked (after a breach or a panic): denied again at the next start
            AcpClient.handsBlocked = true;
            AcpClient.sendUserMessage("pong");
        } },
        { name: "blocked", wait: () => root.idle() && root.last().content === "pong"
                && root.lines("computer-use settings changed") === 1, run: () => {
            root.readLog("session/load");
        } },
        { name: "blocked meta", wait: () => shellCmd.ended, run: () => {
            check(root.lastMeta() === root.meta(root.bashAsk, ["mcp__handsy", "mcp__plainy"]),
                "blocked: denied again: " + root.lastMeta());
            AcpClient.handsBlocked = false;
            // ---- resume (an agent with no session/load) carries it too
            AcpClient.stopAgent();
            root.setAgent({ "command": Config.stubCommand("STUB_LOAD=0") });
        } },
        { name: "resume start", wait: () => !AcpClient.procAlive, run: () => {
            check(!AcpClient.ensureStarted(), "a changed command after idle shutdown needs explicit selection");
            AcpClient.setAgent("Stub");
        } },
        { name: "resumed", wait: () => root.idle(), run: () => root.readLog("session/resume") },
        { name: "resume meta", wait: () => shellCmd.ended, run: () => {
            check(root.lastMeta() === root.meta(root.bashAsk.concat(["mcp__handsy", "mcp__plainy"]), []),
                "session/resume carries the _meta: " + root.lastMeta());
            // ---- an agent without claudeMeta: no _meta (changed while it runs: the next send restarts it)
            root.setAgent({ "claudeMeta": false });
            AcpClient.sendUserMessage("pong");
        } },
        { name: "no meta", wait: () => root.idle() && root.last().content === "pong"
                && root.lines("computer-use settings changed") >= 1, run: () => {
            root.readLog("session/resume");
        } },
        { name: "no meta log", wait: () => shellCmd.ended, run: () => {
            check(root.lastMeta() === "null", "no _meta for an agent without claudeMeta: " + root.lastMeta());
            // ---- taint before the agent is ready: the session the queued message goes to gets it
            AcpClient.stopAgent();
        } },
        { name: "pending", wait: () => !AcpClient.procAlive, run: () => {
            check(AcpClient.addTaint("clipboard"), "the clipboard taint taken while the agent is off");
            check(AcpClient.sendUserMessage("pong"), "and the message queued");
        } },
        { name: "pending sent", wait: () => root.idle() && root.last().content === "pong", run: () => {
            check(AcpClient.taintReasons.includes("clipboard"),
                "the session it went to holds the taint: " + AcpClient.taintReasons);
            check(root.lines("the clipboard") === 1, "named in a line");
            AcpClient.stopAgent();
        } },
        // ---- a queued message dropped (Stop while starting): its taint goes with it
        { name: "drop", wait: () => !AcpClient.procAlive, run: () => {
            check(AcpClient.addTaint("crash-log"), "a crash-log taint taken while the agent is off");
            AcpClient.sendUserMessage("pong");
            AcpClient.stopTurn();
            check(root.lines("Not sent") >= 1, "the message was not sent");
        } },
        { name: "drop start", wait: () => !AcpClient.procAlive && AcpClient.status === "off",
            run: () => AcpClient.ensureStarted() },
        { name: "drop ready", wait: () => root.idle(), run: () => {
            check(!AcpClient.taintReasons.includes("crash-log"),
                "the dropped message's taint is not added: " + AcpClient.taintReasons);
            // ---- a new session started with computer use on (still on): auto hidden and refused
            AcpClient.newSession();
        } },
        { name: "fresh", wait: () => root.idle() && !AcpClient.taintReasons.includes("loaded-chat"), run: () => {
            check(!AcpClient.modes.some(m => m.id === "auto") && AcpClient.setMode("auto") === false,
                "a new session with computer use on refuses auto");
            AcpClient.stopAgent();
        } },
        // ---- the queued message lost when the agent ends at its start: its taint goes with it
        { name: "exit early", wait: () => !AcpClient.procAlive, run: () => {
            root.setAgent({ "command": Config.stubCommand("STUB_EXIT_EARLY=1") });
            AcpClient.setAgent("Stub");
            check(AcpClient.addTaint("crash-log"), "a crash-log taint taken before a start that fails");
            AcpClient.sendUserMessage("pong");
        } },
        { name: "exited", wait: () => !AcpClient.procAlive && AcpClient.status === "error", run: () => {
            check(root.lines("Your message was not sent") === 1, "the message was not sent");
            root.setAgent({ "command": Config.stubCommand("") });
            AcpClient.setAgent("Stub");
        } },
        { name: "exited ready", wait: () => root.idle(), run: () => {
            check(!AcpClient.taintReasons.includes("crash-log"),
                "its taint is not added to the next session: " + AcpClient.taintReasons);
            AcpClient.stopAgent();
        } },
        // ---- the AI policy turned off while the message waits for the start: its taint goes with it
        { name: "policy", wait: () => !AcpClient.procAlive, run: () => {
            check(AcpClient.addTaint("crash-log"), "a crash-log taint taken before a start");
            AcpClient.sendUserMessage("pong");
            Config.options.policies.ai = 2;
        } },
        { name: "policy off", wait: () => !AcpClient.procAlive && AcpClient.status !== "starting", run: () => {
            check(root.lines("no longer allows this agent") === 1, "the policy stopped the start");
            Config.options.policies.ai = 1;
            AcpClient.ensureStarted();
        } },
        { name: "policy ready", wait: () => root.idle(), run: () => {
            check(!AcpClient.taintReasons.includes("crash-log"),
                "its taint is not added either: " + AcpClient.taintReasons);
            AcpClient.stopAgent();
        } },
        { name: "draft start", wait: () => !AcpClient.procAlive, run: () => {
            // The previous policy denial held the draft without tainting the next session.
            check(AcpClient.heldDraft?.text === "pong", "revoked start keeps its draft");
            AcpClient.heldDraft = null;
            AcpClient.addTaint("clipboard");
            check(AcpClient.sendUserMessage("held-marker"), "queued while starting");
            Config.options.ai.acp.agent = "Missing";
            check(AcpClient.heldDraft?.text === "held-marker" && AcpClient.heldDraft.reasons.includes("clipboard")
                && !AcpClient.queuedText && AcpClient.agentName === "Stub", "default change holds text and reasons");
            // A second default change must not retarget the draft while the same launch is pending.
            const held = AcpClient.heldDraft;
            Config.options.ai.acp.agent = "Stub";
            check(AcpClient.heldDraft === held && held?.agent === "Stub" && !AcpClient.queuedText,
                "returning to the original default leaves the draft held for the same recipient");
            Config.options.ai.acp.agent = "Missing";
        } },
        { name: "draft ready", wait: () => root.idle(), run: () => root.readLog("session/prompt") },
        { name: "draft log", wait: () => shellCmd.ended, run: () => {
            check(!shellCmd.out.includes("held-marker"), "held draft did not reach the agent");
            AcpClient.heldDraft = null;
            const agents = Config.options.ai.acp.agents.slice();
            agents[1] = Object.assign({}, agents[1], { local: true });
            Config.options.ai.acp.agents = agents;
            Config.options.policies.ai = 2;
            check(!AcpClient.ready && !AcpClient.sendUserMessage("refused-marker"),
                "a local default cannot authorize the bound non-local process");
        } },
        { name: "restart bound", wait: () => !AcpClient.procAlive, run: () => {
            Config.options.policies.ai = 1;
            check(AcpClient.ensureStarted() && AcpClient.agentName === "Stub", "restart retains the original recipient");
        } },
        { name: "revoke command", wait: () => root.idle(), run: () => {
            root.setAgent({ command: "/nonexistent/changed" });
            check(!AcpClient.ready && !AcpClient.sendUserMessage("revoked-marker"), "changed command requires explicit selection");
            root.readLog("session/prompt");
        } },
        { name: "revoked log", wait: () => shellCmd.ended && !AcpClient.procAlive, run: () => {
            check(!shellCmd.out.includes("refused-marker") && !shellCmd.out.includes("revoked-marker"),
                "no prompt went to a revoked or replaced agent");
        } },
        { name: "select Stub again", run: () => {
            root.setAgent({ command: Config.stubCommand(""), claudeMeta: false });
            AcpClient.setAgent("Stub");
        } },
        { name: "replace during options restart", wait: () => root.idle(), run: () => {
            root.setAgent({ claudeMeta: true });
            check(AcpClient.sendUserMessage("options-marker") && AcpClient.restartAfterExit, "queued for options restart");
            root.setAgent({ command: Config.stubCommand("STUB_LOAD=0") });
            check(AcpClient.needsSelection && AcpClient.heldDraft?.text === "options-marker",
                "options restart holds the draft if the command changes before exit");
        } },
        { name: "reselect", wait: () => !AcpClient.procAlive || root.idle(), run: () => {
            AcpClient.heldDraft = null;
            AcpClient.setAgent("Stub");
        } },
        { name: "replace during switch", wait: () => root.idle(), run: () => {
            const agents = Config.options.ai.acp.agents;
            Config.options.ai.acp.agents = agents.concat([{ name: "Other", command: Config.stubCommand("") }]);
            AcpClient.setAgent("Other");
            check(AcpClient.sendUserMessage("switch-marker") && AcpClient.restartAfterExit, "queued for switch");
            Config.options.ai.acp.agents = agents.concat([{ name: "Other", command: Config.stubCommand("STUB_LOAD=0") }]);
            check(AcpClient.needsSelection && AcpClient.heldDraft?.text === "switch-marker",
                "switch holds the draft if the new command changes before exit");
        } },
        { name: "replacement log", wait: () => !AcpClient.procAlive || root.idle(), run: () => root.readLog("session/prompt") },
        { name: "check replacement", wait: () => shellCmd.ended, run: () => {
            check(!shellCmd.out.includes("options-marker") && !shellCmd.out.includes("switch-marker"),
                "neither replacement receives a queued prompt");
            AcpClient.stopAgent();
        } },
        { name: "bad directory", wait: () => !AcpClient.procAlive, run: () => {
            Config.options.ai.acp.agents = Config.options.ai.acp.agents.concat([{
                name: "BadDir", command: Config.stubCommand(""), cwd: "/nonexistent/acp-stub"
            }]);
            AcpClient.setAgent("BadDir");
        } },
        { name: "retry after failed spawn", wait: () => AcpClient.status === "error", run: () => {
            check(!AcpClient.procAlive, "a failed spawn releases the process slot");
            AcpClient.setAgent("Stub");
        } },
        { name: "retry ready", wait: () => root.idle(), run: () => {
            check(root.idle() && AcpClient.agentName === "Stub", "switch after spawn failure starts Stub");
            AcpClient.stopAgent();
        } },
        // ---- stopped and started again while the folders of the first start are still being made: one agent, that answers
        { name: "starts before", wait: () => !AcpClient.procAlive, run: () => root.readLog("initialize") },
        { name: "start, stop, start", wait: () => shellCmd.ended, run: () => {
            root.mark = { "starts": root.logged().length };
            AcpClient.ensureStarted();
            AcpClient.stopAgent();
            check(AcpClient.ensureStarted(), "started again at once after a stop");
        } },
        { name: "start, stop, start: ready", wait: () => root.idle(), run: () => root.readLog("initialize") },
        { name: "starts after", wait: () => shellCmd.ended, run: () => {
            check(root.mark.starts > 0 && root.logged().length === root.mark.starts + 1,
                "one agent was started for it: " + root.mark.starts + ", then " + root.logged().length);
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
                console.log("OPTIONS DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 30000) {
                root.check(false, "timeout at " + step.name + "\n" + root.texts().slice(-1500));
                console.log("OPTIONS DONE fails=" + root.fails);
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
