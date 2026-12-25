// caelestia4: a sixth run of services/acp/AcpClient.qml against the stub agent (run.sh, after terminal.qml), for
// Phase 3's computer-use slice of the client (p3-spec.md F4, the acp-loop steps of part L and critique C1-C3, C5, C8).
// Checks: panic.json as agent-panic.py reads it (the timeout wrapper's pid and start time, the hands entries,
// stopYdotool only with computer use on, 0600 in a 0700 folder, rewritten when the options change and with rootPid 0
// after the agent's end); a listed hands request offers once and no only, is still allowed (C3) and taints "hands"
// only once it completed; the strong state lasts 5 s after the call; refused at once while the screen is locked (at
// its arrival, and when it locks under a held box), by the shell's lock, by Hyprlock the shell started and by a
// hyprlock started outside it (a fake lock program, run.sh), with nothing refused coming back on unlock, and while the
// chat holds outside text; a Bash ydotool call is an input-command whose always
// is off; a load replaying hands calls is no breach (C1), nor a call a deny rule failed (C2); with computer use on the
// clear-context auto plan option is off (C5); a call that ran with no request stops the agent, blocks the hands
// servers (denied at the next start until allowed again) with a line and a critical notification; panic(true) cancels
// the held request, stops the agent, the built-in turn and runs agent-panic.py once (its stamp gives a line and
// "Start ydotool again", hidden while ydotool.service is active), a second panic within 3 s does nothing, panic(false)
// runs no script (C8); the panic's match kills the server's own program only, not a process that names it in an
// argument; with no agent the lock is neither polled for nor kept. Prints PASS/FAIL lines and "HANDS DONE fails=N".
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services
import qs.services.acp

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property int shStep: -1
    property real since: Date.now()
    property var mark: ({})
    readonly property string log: Quickshell.env("STUB_LOG")
    readonly property string tag: "c4hands-" + Math.random().toString(36).slice(2, 10)
    readonly property string other: "c4other-" + Math.random().toString(36).slice(2, 10)
    readonly property string panicJson: Quickshell.env("XDG_RUNTIME_DIR") + "/caelestia4-temp/acp/panic.json"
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
    // Interface lines ever shown (a load clears the chat; these are counted over the whole run)
    property var seen: []
    property var seenIds: ({})
    function lines(part) { return root.seen.filter(t => t.includes(part)).length; }
    function permMsg() { return all().find(m => AcpClient.pendingPermission(m) !== null); }
    function view() { const m = permMsg(); return m === undefined ? null : AcpClient.pendingPermission(m); }
    function option(v, id) { return v.options.find(o => o.optionId === id); }
    function answer(id) {
        const m = permMsg();
        const v = AcpClient.pendingPermission(m);
        return AcpClient.answerPermission(m, id, v.key, v.at);
    }
    function idle() { return AcpClient.ready && !AcpClient.busy; }
    // One after another: exec() alone would end the command still running, half way through what it writes
    function sh(argv) {
        shellCmd.next.push(argv);
        if (shellCmd.ended) shellCmd.go();
    }
    // The stub log (what the client sent, and the notes of the stub, the stub notify-send, systemctl and hands-stop)
    function catLog() { return ["cat", root.log]; }
    function parsed(out) {
        const res = [];
        for (const l of out.split("\n")) {
            if (l.trim() === "") continue;
            try {
                res.push(JSON.parse(l));
            } catch (e) {}
        }
        return res;
    }
    function cancels(out) { return root.parsed(out).filter(m => m.method === "session/cancel").length; }
    function outcomes(out) {
        return root.parsed(out).filter(m => m._stub === "permission")
            .map(m => m.outcome?.optionId ?? m.outcome?.outcome);
    }
    function notes(out, key) { return root.parsed(out).filter(m => m[key] !== undefined).map(m => m[key]); }
    // agent-panic.py's notification (the client's own breach one says "without asking")
    function scriptNotes(out) {
        return root.notes(out, "_notify")
            .filter(a => a.includes("Agent stopped") && !a.join(" ").includes("without asking"));
    }
    function sessionMetas(out, method) {
        return root.parsed(out).filter(m => m.method === method).map(m => JSON.stringify(m.params._meta ?? null));
    }
    function meta(ask, deny) {
        return JSON.stringify({ "claudeCode": { "options": { "allowDangerouslySkipPermissions": false,
            "settings": { "permissions": { "ask": ask, "deny": deny } } } } });
    }
    // panic.json, its mode and its folder's, and the timeout wrapper's start time from /proc
    function panicArgv() {
        return ["bash", "-c", 'cat "$1" 2>/dev/null; echo; '
            + 'stat -c %a "$1" "$(dirname "$1")" 2>/dev/null | tr "\\n" " "; '
            + 'echo; [ "$2" -gt 1 ] && sed "s/.*) //" "/proc/$2/stat" 2>/dev/null | cut -d" " -f20; true',
            "bash", root.panicJson, String(AcpClient.agentPid)];
    }
    function panicDoc(out) {
        try {
            return JSON.parse(out.split("\n")[0]);
        } catch (e) {
            return null;
        }
    }
    // Runs the program given and never reaps it: once it ends it stays a zombie until this parent exits, 6 s later
    readonly property string zombieParent: "import subprocess, sys, time\n"
        + "p = subprocess.Popen([sys.argv[1]])\n"
        + "while True:\n"
        + "    try:\n"
        + "        st = open('/proc/%d/stat' % p.pid).read().rsplit(')', 1)[1].split()[0]\n"
        + "    except OSError:\n"
        + "        break\n"
        + "    if st == 'Z':\n"
        + "        break\n"
        + "    time.sleep(0.2)\n"
        + "time.sleep(6)\n"

    // The word in two halves: pgrep must not find this bash's own command line
    function pgrep(word) {
        return ["bash", "-c", 'pgrep -f -- "$1$2" >/dev/null && echo alive || echo gone', "bash", word.slice(0, 4),
            word.slice(4)];
    }

    property var plan: [
        { name: "setup", run: () => {
            const agents = Config.options.ai.acp.agents.slice();
            agents[0] = Object.assign({}, agents[0], { "claudeMeta": true });
            Config.options.ai.acp.agents = agents;
            Config.options.ai.acp.handsServers = [{ "name": "handsy", "stop": "hands-stop now", "match": root.tag }];
            Config.options.ai.acp.computerUse = true;
            // The hands server's process (a script named as the match, run by python3), one that only holds the match
            // in an argument (an editor or a grep on a file of that name) and one that matches nothing: those two must
            // survive the panic
            Quickshell.execDetached(["bash", "-c", 'printf "import time\\ntime.sleep(120)\\n" > "$1/$2.py" && '
                + 'exec python3 -I "$1/$2.py" "$3"', "bash", Quickshell.env("XDG_RUNTIME_DIR"), root.tag, root.log]);
            Quickshell.execDetached(["python3", "-I", "-c", "import time; time.sleep(120)",
                "notes-" + root.tag + ".txt", root.log]);
            Quickshell.execDetached(["python3", "-I", "-c", "import time; time.sleep(120)", root.other, root.log]);
            check(AcpClient.hands.present === false && AcpClient.handsBlocked === false, "no hands before a session");
            check(AcpClient.ensureStarted(), "the agent starts");
        } },
        { name: "ready", wait: () => root.idle() && AcpClient.agentPid > 1, sh: () => root.panicArgv(),
            until: out => root.panicDoc(out)?.rootPid === AcpClient.agentPid, run: out => {
            const d = root.panicDoc(out), rest = out.split("\n");
            check(d.version === 1 && d.rootPid > 1, "panic.json names the agent's timeout wrapper: " + d.rootPid);
            check(String(d.startedAt) === rest[2].trim() && d.startedAt > 0,
                "with its start time from /proc (field 22): " + d.startedAt + " " + rest[2]);
            check(JSON.stringify(d.hands) === JSON.stringify([{ "name": "handsy", "stop": ["hands-stop", "now"],
                "match": root.tag }]), "the hands entries, stop split on spaces: " + JSON.stringify(d.hands));
            check(d.stopYdotool === true, "stopYdotool with computer use on");
            check(rest[1].trim() === "600 700", "panic.json 0600 in a 0700 folder: " + rest[1]);
            // ---- a listed hands request: once and no only, taints "hands" and is still allowed (C3)
            AcpClient.sendUserMessage("hands");
        } },
        { name: "hands box", wait: () => root.view() !== null, run: () => {
            const v = root.view();
            check(v.hands === "listed" && v.server?.name === "handsy", "the box: listed, server handsy: " + v.hands);
            check(option(v, "allow-once").allowed && !option(v, "allow-always").allowed && option(v, "reject").allowed,
                "once and no only: " + JSON.stringify(v.options.map(o => o.allowed)));
            check(v.refusedWhy === "", "not refused");
            check(JSON.stringify(AcpClient.taintReasons) === '[]',
                "no taint before the first call ran (announced is not read): " + AcpClient.taintReasons);
            const h = AcpClient.hands;
            check(h.present && h.kind === "listed" && h.server === "handsy" && !h.active,
                "hands present, not active yet: " + JSON.stringify(h));
            check(root.answer("allow-always") === false, "always refused by answerPermission");
            check(root.answer("allow-once"), "allow once taken");
            check(AcpClient.hands.active, "active once approved");
        } },
        { name: "hands ran", wait: () => root.idle() && root.last().content === "Clicked.", run: () => {
            check(AcpClient.hands.active, "still active right after the call ended");
            check(JSON.stringify(AcpClient.taintReasons) === '["hands"]',
                "once it completed: tainted hands only: " + AcpClient.taintReasons);
            root.mark.ended = Date.now();
        } },
        { name: "hands calm", wait: () => !AcpClient.hands.active, run: () => {
            const t = Date.now() - root.mark.ended;
            check(t > 3000 && t < 6500, "the strong state ends about 5 s after the call: " + t + " ms");
            // ---- the screen locks under a held box: refused at once
            AcpClient.sendUserMessage("hands");
        } },
        { name: "lock box", wait: () => root.view() !== null, run: () => {
            GlobalStates.screenLocked = true;
            check(root.view() === null && root.lines("Refused: the screen is locked") === 1,
                "locked under the box: refused at once with a line");
        } },
        { name: "locked", wait: () => root.idle(), run: () => {
            // ---- a request arriving while locked
            AcpClient.sendUserMessage("hands");
        } },
        { name: "locked new", wait: () => root.idle() && root.lines("Refused: the screen is locked") === 2,
            sh: () => root.catLog(), until: out => root.outcomes(out).length >= 3, run: out => {
            check(JSON.stringify(root.outcomes(out)) === '["allow-once","reject","reject"]',
                "the agent got reject_once both times: " + root.outcomes(out));
            GlobalStates.screenLocked = false;
            // ---- Hyprlock started by the shell's lock() (lock.useHyprlock): screenLocked stays false there
            AcpClient.sendUserMessage("hands");
        } },
        { name: "hyprlock box", wait: () => root.view() !== null, run: () => {
            check(!AcpClient.screenLocked && root.view().refusedWhy === "", "unlocked: the box is held");
            GlobalStates.hyprlockAt = Date.now();
            check(root.view() === null && root.lines("Refused: the screen is locked") === 3,
                "the shell starts Hyprlock under the box: refused at once with a line");
        } },
        { name: "hyprlock new", wait: () => root.idle(), run: () => AcpClient.sendUserMessage("hands") },
        { name: "hyprlock refused", wait: () => root.idle() && root.lines("Refused: the screen is locked") === 4,
            sh: () => root.catLog(), until: out => root.outcomes(out).length >= 5, run: out => {
            check(JSON.stringify(root.outcomes(out).slice(3)) === '["reject","reject"]',
                "under Hyprlock the agent got reject_once both times: " + root.outcomes(out));
        } },
        // No hyprlock ever ran: once the shell's start is 10 s old, the lock is off again
        { name: "hyprlock off", wait: () => !AcpClient.screenLocked, run: () => {
            check(Date.now() - GlobalStates.hyprlockAt >= 10000, "Hyprlock counted as up until it could have started: "
                + (Date.now() - GlobalStates.hyprlockAt) + " ms");
            check(root.view() === null && root.permMsg() === undefined, "unlocking brings no refused box back");
            // ---- a hyprlock the shell did not start (hypridle, a bind): found by its process
            AcpClient.sendUserMessage("hands");
        } },
        { name: "outside box", wait: () => root.view() !== null, run: () => {
            check(root.view().refusedWhy === "", "the box is held");
            // Started by a parent that does not reap it when it ends (CI's container init doesn't either): a zombie
            // named like the lock is left for 6 s, which must not count as a lock
            Quickshell.execDetached(["python3", "-I", "-c", root.zombieParent, Quickshell.env("FAKE_LOCK")]);
            root.mark.lockAt = Date.now();
        } },
        { name: "outside lock", wait: () => root.view() === null, run: () => {
            const t = Date.now() - root.mark.lockAt;
            check(AcpClient.screenLocked && root.lines("Refused: the screen is locked") === 5 && t < 3000,
                "a hyprlock started outside the shell: the held box refused with a line in " + t + " ms");
        } },
        { name: "outside new", wait: () => root.idle(), run: () => AcpClient.sendUserMessage("hands") },
        { name: "outside refused", wait: () => root.idle() && root.lines("Refused: the screen is locked") === 6,
            sh: () => root.catLog(), until: out => root.outcomes(out).length >= 7, run: out => {
            check(JSON.stringify(root.outcomes(out).slice(5)) === '["reject","reject"]',
                "while it runs a new request is refused too: " + root.outcomes(out));
            Quickshell.execDetached(["pkill", "-x", "--", Quickshell.env("FAKE_LOCK").replace(/.*\//, "")]);
            root.mark.unlockAt = Date.now();
        } },
        { name: "outside unlocked", wait: () => !AcpClient.screenLocked, run: () => {
            const t = Date.now() - root.mark.unlockAt;
            check(t < 4000, "it ended and is a zombie until its parent goes: unlocked in " + t + " ms, not after 6 s");
            check(root.view() === null && root.permMsg() === undefined
                && root.lines("Refused: the screen is locked") === 6,
                "it ended: nothing refused comes back, nothing new is refused");
            // ---- an input command in Bash: its always is off even untainted by outside text
            AcpClient.sendUserMessage("bash-input");
        } },
        { name: "bash box", wait: () => root.view() !== null && root.view().hands !== null, run: () => {
            const v = root.view();
            check(v.hands === "input-command" && v.command === "ydotool type hi", "input-command: " + v.hands);
            check(option(v, "allow-once").allowed && !option(v, "allow-always").allowed, "always off for it");
            check(root.answer("allow-always") === false, "always refused by answerPermission");
            check(root.answer("reject"), "No taken");
        } },
        { name: "tainted", wait: () => root.idle(), run: () => {
            // ---- outside text comes into the chat under a held box: refused at once
            AcpClient.sendUserMessage("hands");
        } },
        { name: "taint box", wait: () => root.view() !== null, run: () => {
            check(AcpClient.addTaint("clipboard"), "clipboard taint");
            check(root.view() === null && root.lines("Refused: this chat holds content") === 1,
                "tainted under the box: refused at once with a line");
        } },
        { name: "taint arrives", wait: () => root.idle(), run: () => {
            // ---- and a request arriving in the tainted chat
            AcpClient.sendUserMessage("hands");
        } },
        { name: "tainted refused", wait: () => root.idle() && root.lines("Refused: this chat holds content") === 2,
            sh: () => root.catLog(), until: out => root.outcomes(out).length >= 10, run: out => {
            check(JSON.stringify(root.outcomes(out).slice(8)) === '["reject","reject"]',
                "rejected at once while tainted: " + root.outcomes(out));
            check(root.lines("start a new session (/new)") === 2, "the line says how to use them");
            // ---- a load replays the hands calls (pending -> completed with no request): no breach (C1)
            root.mark.sid = AcpClient.sessionsData.current?.sessionId ?? "";
            check(root.mark.sid !== "", "the session is stored");
            AcpClient.stopAgent();
        } },
        { name: "load", wait: () => !AcpClient.procAlive, run: () => {
            check(AcpClient.loadSession(root.mark.sid), "load asked");
        } },
        { name: "loaded", wait: () => root.idle() && AcpClient.taintReasons.includes("loaded-chat"), run: () => {
            check(root.lines("without asking") === 0 && AcpClient.procAlive && !AcpClient.handsBlocked,
                "no breach on the replay; the agent runs");
            check(AcpClient.hands.breaches === 0 && AcpClient.hands.present, "breaches 0, hands present");
            // ---- computer use off: a new session denies handsy; its call failed by the rule is no breach (C2)
            Config.options.ai.acp.computerUse = false;
            AcpClient.newSession();
        } },
        { name: "denied new", wait: () => root.idle() && AcpClient.taintReasons.length === 0,
            sh: () => root.panicArgv(),
            until: out => root.panicDoc(out)?.stopYdotool === false, run: out => {
            check(root.panicDoc(out).rootPid === AcpClient.agentPid,
                "panic.json rewritten at once for the option (no ydotool), same agent");
            AcpClient.sendUserMessage("hands-denied");
        } },
        { name: "denied", wait: () => root.idle() && root.last().content === "The tool was denied.",
            sh: () => root.catLog(),
            until: out => true, run: out => {
            const metas = root.sessionMetas(out, "session/new");
            check(metas[metas.length - 1] === root.meta(root.bashAsk, ["mcp__handsy"]), "session/new denied handsy");
            check(root.lines("without asking") === 0 && AcpClient.procAlive && !AcpClient.handsBlocked,
                "no breach for a call the deny rule failed");
            // ---- computer use on: the clear-context auto option of a plan is off (C5); the send restarts the agent
            Config.options.ai.acp.computerUse = true;
            AcpClient.sendUserMessage("plan-clear");
        } },
        { name: "plan box", wait: () => root.view() !== null, run: () => {
            const v = root.view();
            check(!option(v, "exit-plan-clear-auto").allowed && option(v, "exit-plan-default").allowed,
                "exit-plan-clear-auto off with computer use on: " + JSON.stringify(v.options.map(o => o.allowed)));
            check(root.answer("exit-plan-clear-auto") === false, "and refused by answerPermission");
            check(root.answer("reject"), "No taken");
        } },
        { name: "planned", wait: () => root.idle(), sh: () => root.catLog(), until: out => true, run: out => {
            root.mark.cancels = root.cancels(out);
            root.mark.exits = root.notes(out, "_stub").filter(n => n === "exit").length;
            // ---- a hands call that ran with no request: the agent is stopped, the servers blocked
            AcpClient.sendUserMessage("hands-noask");
        } },
        { name: "breach", wait: () => root.lines("ran without asking you (mcp__handsy__pointer_click)") === 1,
            run: () => {
            check(AcpClient.handsBlocked, "hands blocked");
            check(AcpClient.status === "off", "the agent is being stopped: " + AcpClient.status);
            root.mark.breachAt = Date.now();
        } },
        { name: "breach end", wait: () => !AcpClient.procAlive, sh: () => root.catLog(),
            until: out => root.notes(out, "_stub").filter(n => n === "exit").length > root.mark.exits, run: out => {
            check(Date.now() - root.mark.breachAt < 5000, "the stub ended");
            check(root.cancels(out) > root.mark.cancels, "session/cancel sent");
            const n = root.notes(out, "_notify").filter(a => a.join(" ").includes("without asking"));
            check(n.length === 1 && n[0].includes("critical") && n[0].includes("caelestia4"),
                "one critical notification: " + JSON.stringify(n));
            // ---- the next start denies handsy, whatever computer use says
            AcpClient.sendUserMessage("pong");
        } },
        { name: "blocked start", wait: () => root.idle() && root.last().content === "pong", sh: () => root.catLog(),
            until: out => true, run: out => {
            const m = root.sessionMetas(out, "session/load");
            check(m[m.length - 1] === root.meta(root.bashAsk, ["mcp__handsy"]), "blocked: denied at the next load");
            AcpClient.allowHands();
            check(!AcpClient.handsBlocked, "allowed again");
            check(root.lines("Computer-use tools are allowed again in a new session (/new)") === 1,
                "the line says it applies in a new session");
            AcpClient.sendUserMessage("pong");
        } },
        { name: "allowed", wait: () => root.idle() && root.last().content === "pong"
                && root.lines("computer-use settings changed") >= 2, sh: () => root.catLog(), until: out => true,
            run: out => {
            const m = root.sessionMetas(out, "session/load");
            check(m[m.length - 1] === root.meta(root.bashAsk.concat(["mcp__handsy"]), []),
                "allowed again: asked at the restart");
            AcpClient.newSession(); // no outside text: the next hands box is held, not refused
        } },
        { name: "fresh", wait: () => root.idle() && AcpClient.taintReasons.length === 0, run: () => {
            AcpClient.sendUserMessage("hands");
        } },
        // ---- the panic, from the IPC or the chip menu: a held request cancelled, the agent stopped, the script run
        { name: "panic box", wait: () => root.view() !== null, sh: () => root.catLog(), until: out => true,
            run: out => {
            root.mark.cancels = root.cancels(out);
            root.mark.pid = AcpClient.agentPid;
            check(AcpClient.panic(true), "panic(true)");
            root.mark.panicAt = Date.now();
            check(AcpClient.status === "off" && AcpClient.handsBlocked && Ai.stops === 1,
                "stopped at once, hands blocked, the built-in turn stopped");
            check(root.lines("Stopped by the panic key. Computer-use") === 1, "the line");
            check(AcpClient.panic(true) === false && AcpClient.panic(false) === false,
                "a second panic within 3 s: nothing");
            check(Ai.stops === 1, "nothing more stopped");
        } },
        { name: "panic gone", wait: () => !AcpClient.procAlive && root.lines("Stopped by the panic key: ") === 1,
            sh: () => root.pgrep(root.tag + ".py"), until: out => out.trim() === "gone", run: () => {
            const t = Date.now() - root.mark.panicAt;
            check(true, "the agent gone and the stamp read, after " + t + " ms"); // (how long is the machine's matter)
            const l = all().filter(m => m.content.startsWith("Stopped by the panic key: ")).map(m => m.content)[0];
            check(l.includes("handsy") && l.includes("ydotool"), "the stamp's line: " + l);
            check(AcpClient.ydotoolStopped, "Start ydotool again offered (ydotool.service is not active)");
        } },
        { name: "panic other", sh: () => root.pgrep(root.other), until: out => true, run: out => {
            check(out.trim() === "alive", "a process that does not match the hands entry survives");
            root.mark.pgone = root.mark.pid;
        } },
        { name: "panic bystander", sh: () => root.pgrep("notes-" + root.tag), until: out => true, run: out => {
            check(out.trim() === "alive", "a process that only holds the match text in an argument survives");
        } },
        { name: "panic pid", sh: () => ["bash", "-c", '[ -e "/proc/$1" ] && echo alive || echo gone', "bash",
                String(root.mark.pid)], until: out => out.trim() === "gone", run: () => {} },
        { name: "panic log", wait: () => Date.now() - root.mark.panicAt > 2000, sh: () => root.catLog(),
            until: out => true, run: out => {
            check(root.cancels(out) > root.mark.cancels, "session/cancel sent");
            check(root.parsed(out).some(m => m.result?.outcome?.outcome === "cancelled"),
                "the held request: cancelled");
            check(root.scriptNotes(out).length === 1, "agent-panic.py ran once: " + root.scriptNotes(out).length);
            const sys = root.notes(out, "_systemctl").map(a => a.join(" "));
            check(JSON.stringify(sys) === '["--user stop ydotool.service"]',
                "ydotool stopped (computer use on): " + sys);
            check(JSON.stringify(root.notes(out, "_hands_stop")) === '[["now"]]', "the hands stop command ran");
            check(root.notes(out, "_is_active").some(a => a.join(" ") === "--user is-active --quiet ydotool.service"),
                "the service was asked about before the button was offered");
            AcpClient.startYdotool();
            check(!AcpClient.ydotoolStopped, "the button goes once used");
        } },
        // ---- the same stamp written again (a watch event with nothing new): no second line
        { name: "stamp again", sh: () => ["bash", "-c", 'cp -- "$1" "$1.t" && mv -f -- "$1.t" "$1" && echo done',
                "bash", root.panicJson.replace(/panic\.json$/, "panic.stamp")], until: out => out.trim() === "done",
            run: () => { root.mark.again = Date.now(); } },
        { name: "stamp again read", wait: () => Date.now() - root.mark.again > 1000, run: () => {
            check(root.lines("Stopped by the panic key: ") === 1, "an old stamp read again says nothing");
        } },
        { name: "panic reset", sh: () => root.panicArgv(), until: out => root.panicDoc(out)?.rootPid === 0,
            run: out => {
            check(Date.now() - root.mark.panicAt >= 2500, "rootPid 0 written only after the script read it");
        } },
        { name: "ydotool start", sh: () => root.catLog(), until: out => root.notes(out, "_systemctl").length === 2,
            run: out => {
            check(root.notes(out, "_systemctl")[1].join(" ") === "--user start ydotool.service",
                "started on the click");
        } },
        // ---- ydotool started some other way: the button goes, when it would show and when asked (the chat opening)
        { name: "ydotool active", sh: () => ["bash", "-c", ': > "$1.ydotool-active" && echo done', "bash", root.log],
            until: out => out.trim() === "done", run: () => {
            AcpClient.ydotoolStopped = true; // as a stamp sets it
        } },
        { name: "ydotool hidden", wait: () => !AcpClient.ydotoolStopped, run: () => {
            check(true, "the button would show while ydotool.service is active: hidden at once");
        } },
        { name: "ydotool inactive", sh: () => ["bash", "-c", 'rm -f -- "$1.ydotool-active" && echo done', "bash",
                root.log], until: out => out.trim() === "done", run: () => {
            AcpClient.ydotoolStopped = true;
            root.mark.inactive = Date.now();
        } },
        { name: "ydotool kept", wait: () => Date.now() - root.mark.inactive > 1000, sh: () => ["bash", "-c",
                ': > "$1.ydotool-active" && echo done', "bash", root.log], until: out => out.trim() === "done",
            run: () => {
            check(AcpClient.ydotoolStopped, "not active: the button stays");
            AcpClient.checkYdotool();
        } },
        { name: "ydotool started", wait: () => !AcpClient.ydotoolStopped, sh: () => ["bash", "-c",
                'rm -f -- "$1.ydotool-active" && echo done', "bash", root.log], until: out => out.trim() === "done",
            run: () => {
            check(true, "started outside the shell, asked again: the button goes");
        } },
        // ---- the bind's panic (false): no script
        { name: "bind start", wait: () => Date.now() - root.mark.panicAt > 3200, run: () => {
            AcpClient.allowHands();
            AcpClient.sendUserMessage("pong");
        } },
        { name: "bind panic", wait: () => root.idle() && root.last().content === "pong", run: () => {
            check(AcpClient.panic(false), "panic(false)");
            root.mark.panicAt = Date.now();
            check(Ai.stops === 2, "the built-in turn stopped again");
        } },
        { name: "bind ended", wait: () => !AcpClient.procAlive && Date.now() - root.mark.panicAt > 2000,
            sh: () => root.catLog(), until: out => true, run: out => {
            check(root.scriptNotes(out).length === 1 && root.lines("Stopped by the panic key: ") === 1,
                "no agent-panic.py run from the bind path");
            check(AcpClient.handsBlocked, "hands blocked");
        } },
        // ---- no agent, computer use on: a lock is not polled for and not kept (nothing to refuse)
        { name: "idle lock", wait: () => AcpClient.status === "off" && !AcpClient.procAlive, run: () => {
            check(!AcpClient.lockWatch && !AcpClient.handsBoxHeld, "no agent: the lock is not watched");
            Quickshell.execDetached([Quickshell.env("FAKE_LOCK")]);
            GlobalStates.hyprlockAt = Date.now();
            check(!AcpClient.hyprlockUp, "the shell starts Hyprlock with no agent: nothing kept");
            root.mark.idleLock = Date.now();
        } },
        { name: "idle lock polled", wait: () => Date.now() - root.mark.idleLock > 2500, run: () => {
            check(!AcpClient.hyprlockUp && !AcpClient.screenLocked,
                "a hyprlock running with no agent: no poll found it");
            Quickshell.execDetached(["pkill", "-x", "--", Quickshell.env("FAKE_LOCK").replace(/.*\//, "")]);
            GlobalStates.hyprlockAt = 0;
        } },
        // ---- computer use off: the script leaves ydotool alone
        { name: "off start", wait: () => Date.now() - root.mark.panicAt > 3200, run: () => {
            Config.options.ai.acp.computerUse = false;
            AcpClient.allowHands();
            AcpClient.sendUserMessage("pong");
        } },
        { name: "off ready", wait: () => root.idle() && root.last().content === "pong", sh: () => root.panicArgv(),
            until: out => root.panicDoc(out)?.rootPid === AcpClient.agentPid, run: out => {
            check(root.panicDoc(out).stopYdotool === false, "stopYdotool false with computer use off");
            check(AcpClient.panic(true), "panic(true)");
        } },
        { name: "off panic", wait: () => !AcpClient.procAlive && root.lines("Stopped by the panic key: ") === 2,
            sh: () => root.catLog(), until: out => root.scriptNotes(out).length >= 2, run: out => {
            check(root.scriptNotes(out).length === 2, "the script ran");
            check(root.notes(out, "_systemctl").length === 2, "ydotool left alone");
            check(!AcpClient.ydotoolStopped, "no ydotool button");
            const before = Ai.stops;
            const stamp = JSON.stringify({ version: 1, at: AcpClient.stampAt + 4000, stopped: [] });
            AcpClient.onStamp(stamp);
            AcpClient.onStamp(stamp);
            check(Ai.stops === before + 1, "a fresh external panic stops built-in work once");
            AcpClient.onStamp(JSON.stringify({ version: 1, at: AcpClient.stampAt + 1, builtinRotated: true }));
            check(Ai.stops === before + 1, "a delayed helper stamp leaves a fresh turn alone");
            Ai.stale = true;
            AcpClient.onStamp(JSON.stringify({ version: 1, at: AcpClient.stampAt + 1, builtinRotated: true }));
            check(Ai.stops === before + 2, "an old turn is stopped by a rotated generation");
        } },
        { name: "end", wait: () => !AcpClient.procAlive, run: () => {
            Quickshell.execDetached(["pkill", "-f", "--", root.other]);
            Quickshell.execDetached(["pkill", "-f", "--", "notes-" + root.tag]);
        } },
    ]

    Connections {
        target: AcpClient
        function onMessageIDsChanged() {
            for (const id of AcpClient.messageIDs) {
                if (root.seenIds[id]) continue;
                root.seenIds[id] = true;
                const m = AcpClient.messageByID[id];
                if (m && m.role === "interface") root.seen = [...root.seen, m.content];
            }
        }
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
                console.log("HANDS DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 30000) {
                root.check(false, "timeout at " + step.name + "\n" + root.texts().slice(-1500));
                Quickshell.execDetached(["pkill", "-f", "--", root.tag]);
                Quickshell.execDetached(["pkill", "-f", "--", root.other]);
                console.log("HANDS DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (step.wait && !step.wait()) return;
            if (step.sh) {
                if (!shellCmd.ended) return;
                if (root.shStep !== root.at || !step.until(shellCmd.out)) {
                    root.shStep = root.at;
                    root.sh(step.sh());
                    return;
                }
            }
            const out = shellCmd.out;
            root.at += 1;
            root.since = Date.now();
            step.run(out);
        }
    }
}
