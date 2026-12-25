// caelestia4: services/acp/AcpClient.qml run for real, offscreen, against the stub agent (tools/tests/acp-stub) under
// the real relay and with the real shell-mcp.py. A plan of steps, each waiting for the client's state, then acting.
// What the client sent is read back from the stub's log ($STUB_LOG, one JSON line per message it got). Prints
// PASS/FAIL/NOTE lines and "LOOP DONE fails=N". Run by run.sh.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.services.acp

ShellRoot {
    id: root
    property int fails: 0
    property int at: 0
    property real t0: 0
    property real since: Date.now()
    property var mark: ({}) // values kept between steps
    property var bypassTry: null // what a prompt sent while the session was in bypassPermissions got
    property var host: null // the reload test's client (AcpHost: AcpClient.qml as a plain type, made by run.sh)
    readonly property string log: Quickshell.env("STUB_LOG")
    readonly property string home: Quickshell.env("HOME")
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string shellJson: root.home + "/.config/caelestia/shell.json"
    readonly property string sessionsJson: root.home + "/.local/state/quickshell/user/ai/acp/sessions.json"

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    function client() { return root.host ?? AcpClient; }
    function all() { const c = root.client(); return c.messageIDs.map(id => c.messageByID[id]); }
    function last() { const m = all(); return m[m.length - 1]; }
    function texts() { return all().map(m => m.role + ": " + m.content).join("\n---\n"); }
    // The chat's lines that say it holds content from outside (naming part, when given)
    function taintLines(part) {
        return all().filter(m => m.role === "interface" && m.content.includes("content from outside") && m.content.includes(part)).length;
    }
    function interfaceLines(part) { return all().filter(m => m.role === "interface" && m.content.includes(part)).length; }
    function permMsg() { return all().find(m => root.client().pendingPermission(m) !== null); }
    // One after another: exec() alone would end the command still running, half way through what it writes
    function sh(argv) {
        shellCmd.next.push(argv);
        if (shellCmd.ended) shellCmd.go();
    }
    // One count per pattern (fixed strings) of lines in the stub's log, one per line of shellCmd.out
    function countLog(patterns) {
        sh(["bash", "-c", 'for p in "${@:2}"; do grep -cF -- "$p" "$1"; done', "bash", root.log].concat(patterns));
    }
    function counts() { return shellCmd.out.trim().split("\n").map(n => parseInt(n)); }
    // The stub's command with STUB_* settings (the same name, so the stored session still belongs to it)
    function setStub(env) {
        const agents = Config.options.ai.acp.agents.slice();
        agents[0] = Object.assign({}, agents[0], { "command": Config.stubCommand(env) });
        Config.options.ai.acp.agents = agents;
    }
    // qs's resident memory in KiB (the shell's parent is qs)
    function rss() { sh(["bash", "-c", "ps -o rss= -p $PPID"]); }

    // A prompt sent while the agent has put the session in bypassPermissions must be refused for that reason
    Connections {
        target: AcpClient
        function onCurrentModeChanged() {
            if (AcpClient.currentMode !== "bypassPermissions" || root.bypassTry !== null) return;
            const sent = AcpClient.sendUserMessage("while-in-bypass");
            root.bypassTry = { "sent": sent, "line": root.last()?.content ?? "" };
        }
    }

    Component {
        id: hostComponent
        AcpHost {}
    }

    property var plan: [
        { name: "start", run: () => {
            check(AcpClient.ensureStarted(), "the agent starts");
            Config.options.ai.acp.agent = "Missing";
            check(AcpClient.agentName === "Stub", "starting: default change keeps the launch label " + AcpClient.agentName);
            Config.options.ai.acp.agent = "Stub";
        } },
        { name: "ready", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(AcpClient.currentMode === "default", "start mode moved to default: " + AcpClient.currentMode);
            check(!AcpClient.modes.some(m => /bypass/i.test(m.id)), "bypassPermissions is never offered");
            countLog(['"clientCapabilities":{}', '"method":"session/new"', '"name":"caelestia4"', '"configId":"mode","value":"default"']);
        } },
        { name: "start log", wait: () => shellCmd.ended, run: () => {
            const c = counts();
            check(c[0] === 1, "initialize sends clientCapabilities {}: " + c[0]);
            check(c[1] === 1 && c[2] === 1, "session/new carries the caelestia4 MCP entry: " + c[1] + " " + c[2]);
            check(c[3] === 1, "the start mode is set (from auto): " + c[3]);
            Config.options.ai.acp.agent = "Missing";
            check(AcpClient.agentName === "Stub" && AcpClient.agent.name === "Stub" && AcpClient.modelId === "acp:Stub",
                "ready: visible and bound agent agree " + AcpClient.agentName + "/" + AcpClient.agent.name);
            check(AcpClient.sendUserMessage("pong") === true, "pong sent");
            check(AcpClient.sendUserMessage("second-while-busy") === false, "a second message while busy is refused");
        } },
        { name: "pong", wait: () => !AcpClient.busy, run: () => {
            const answers = all().filter(m => m.role === "assistant");
            check(answers.length === 1 && last().done && last().content === "pong", "pong: one assistant message: " + last().content);
            // The finished reply is linked to the question it answered
            const asked = all().filter(m => m.part === "question"), linked = AcpClient.answerLink(last());
            check(asked.length === 1 && asked[0].content === "pong" && last().part === "answer" && last().outcome === "complete"
                && last().turnId !== "" && last().turnId === asked[0].turnId, "link: question and reply share a turn: " + last().part + "/" + last().outcome);
            check(linked.ok && linked.link.source === "acp" && AcpClient.linkValid(linked.link), "link: the reply answers the question: " + linked.why);
            check(all().filter(m => m.part === "note").every(m => AcpClient.answerLink(m).why === "not-answer"), "link: our own lines are never an answer");
            root.mark.link = linked.link;
            check(AcpClient.sessionTitle === "Pong reply request" && AcpClient.usageText === "4%", "title and context: " + AcpClient.sessionTitle + " " + AcpClient.usageText);
            countLog(["second-while-busy", '"method":"session/prompt"']);
            Config.options.ai.acp.agent = "Stub";
        } },
        { name: "busy log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 0, "the refused message never reached the agent");
            check(counts()[1] === 1, "one prompt reached Stub after a default change");
            AcpClient.sendUserMessage("think");
        } },
        { name: "think", wait: () => !AcpClient.busy, run: () => {
            const t = all().find(m => m.content.startsWith("<think>"));
            check(t !== undefined && (t.content.match(/<\/think>/g) ?? []).length === 1 && !t.content.includes("```"), "the thought in one <think> block, its fence broken: " + JSON.stringify(t?.content));
            AcpClient.sendUserMessage("perm");
        } },
        { name: "perm reject", wait: () => permMsg() !== undefined, run: () => {
            const v = AcpClient.pendingPermission(permMsg());
            check(v.options.length === 2 && v.kind === "execute" && v.options.map(o => o.kind).join() === "allow_once,reject_once", "exactly the agent's 2 options: " + JSON.stringify(v.options));
            check(AcpClient.answerPermission(permMsg(), "nope", v.key, v.at) === false, "an option the agent did not offer is refused");
            check(AcpClient.answerPermission(permMsg(), v.options.find(o => o.kind === "reject_once").optionId) === false, "a click with no view of the request is refused");
            check(AcpClient.answerPermission(permMsg(), v.options.find(o => o.kind === "reject_once").optionId, v.key, v.at + 1) === false, "a click on another request's view is refused");
            check(AcpClient.answerPermission(permMsg(), v.options.find(o => o.kind === "reject_once").optionId, v.key, v.at), "No clicked");
        } },
        { name: "perm reject done", wait: () => !AcpClient.busy, run: () => {
            check(all().some(m => m.content.includes(AcpClient.statusWords.failed)), "the tool message says failed");
            countLog(['"optionId":"reject"']);
        } },
        { name: "reject log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] >= 1, "the stub got reject");
            AcpClient.sendUserMessage("perm");
        } },
        { name: "perm allow", wait: () => permMsg() !== undefined, run: () => {
            const v = AcpClient.pendingPermission(permMsg());
            AcpClient.answerPermission(permMsg(), v.options.find(o => o.kind === "allow_once").optionId, v.key, v.at);
        } },
        { name: "perm allow done", wait: () => !AcpClient.busy, run: () => {
            check(all().some(m => m.content.includes(AcpClient.statusWords.completed) && m.content.includes("stub-marker.txt")), "allow once: completed with its output");
            AcpClient.sendUserMessage("withdraw");
        } },
        { name: "withdraw", wait: () => !AcpClient.busy, run: () => {
            check(permMsg() === undefined, "a withdrawn request: its box is gone");
            countLog(['"result":{"outcome":{"outcome":"cancelled"}}']);
        } },
        { name: "withdraw log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 1, "a withdrawn request is answered cancelled: " + counts()[0]);
            AcpClient.sendUserMessage("slow");
        } },
        { name: "slow", wait: () => Date.now() - root.since > 600, run: () => { AcpClient.stopTurn(); root.t0 = Date.now(); } },
        { name: "slow done", wait: () => !AcpClient.busy, run: () => {
            check(Date.now() - root.t0 < 3000, "Stop ends the turn quickly: " + (Date.now() - root.t0) + " ms");
            check(last().content === "Stopped.", "the stopped line: " + last().content);
            const cut = all().filter(m => m.part === "answer" && m.turnId === AcpClient.turnId);
            check(cut.length > 0 && cut.every(m => m.done && m.outcome === "stopped" && AcpClient.answerLink(m).why === "not-complete"),
                "link: what a stopped turn had written is never an answer (" + cut.length + " replies)");
            countLog(['"method":"session/cancel"']);
        } },
        { name: "cancel log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 1, "session/cancel sent: " + counts()[0]);
            AcpClient.sendUserMessage("slow-lies");
            root.mark.t = Date.now();
        } },
        // The agent answers the cancelled prompt "end_turn": what the user stopped is still not an answer
        { name: "slow lies", wait: () => Date.now() - root.mark.t > 600, run: () => { AcpClient.stopTurn(); } },
        { name: "slow lies done", wait: () => !AcpClient.busy, run: () => {
            const cut = all().filter(m => m.part === "answer" && m.turnId === AcpClient.turnId);
            check(cut.length > 0 && cut.every(m => m.done && m.outcome === "stopped" && !AcpClient.answerLink(m).ok),
                "link: a stopped turn the agent calls end_turn stays stopped: " + cut.map(m => m.outcome).join());
            AcpClient.sendUserMessage("open-tool");
        } },
        // A turn that "ended" with a tool call still open, a reply over the size cap, a chunk after the end, and a
        // reply deleted while the turn ran: none of them leaves a complete answer behind
        { name: "open tool", wait: () => !AcpClient.busy, run: () => {
            const mine = all().filter(m => m.turnId === AcpClient.turnId);
            const reply = mine.filter(m => m.part === "answer");
            check(mine.some(m => m.part === "tool") && reply.length === 1 && reply[0].outcome === "partial" && !AcpClient.answerLink(reply[0]).ok,
                "link: an answer with a tool call that never ended is not complete: " + reply.map(m => m.outcome).join());
            AcpClient.sendUserMessage("long-reply");
        } },
        { name: "long reply", wait: () => !AcpClient.busy, run: () => {
            const reply = all().filter(m => m.turnId === AcpClient.turnId && m.part === "answer");
            check(reply.length === 1 && reply[0].outcome === "partial" && !AcpClient.answerLink(reply[0]).ok,
                "link: a reply cut at the client's size cap is not complete: " + reply.map(m => m.outcome).join());
            AcpClient.sendUserMessage("late-chunk");
        } },
        { name: "late chunk sent", wait: () => !AcpClient.busy, run: () => {
            const reply = all().filter(m => m.turnId === AcpClient.turnId && m.part === "answer")[0];
            root.mark.late = AcpClient.answerLink(reply);
            root.mark.lateReply = reply;
            check(root.mark.late.ok && reply.content === "abc", "link: the reply is complete when its turn ends: " + reply.content);
            // Review on an agent's reply: the same preview, from the agent's chat; the late chunk then closes it
            root.mark.clip = [];
            AssistantReview.writeClipboard = text => { root.mark.clip.push(text); };
            check(!AssistantReview.canReview(AcpClient, reply), "review: off by default, also for an agent's reply");
            Config.options.ai.review.enabled = true;
            const opened = AssistantReview.open(AcpClient, reply);
            const p = AssistantReview.preview;
            check(opened && p.source === "acp" && p.text.includes("late-chunk") && !p.text.includes("abc"), "review: a second opinion on an agent's reply holds the question only");
            AssistantReview.setAction("check-answer");
            check(AssistantReview.preview.text.includes("abc") && root.mark.clip.length === 0 && AcpClient.busy === false, "review: check this answer holds the reply; nothing copied, no turn started");
        } },
        { name: "late chunk", wait: () => root.mark.lateReply.content !== "abc", timeout: 4000, run: () => {
            const reply = root.mark.lateReply;
            check(reply.content.includes("extra") && reply.outcome === "partial" && reply.revision === 1
                && !AcpClient.linkValid(root.mark.late.link) && !AcpClient.answerLink(reply).ok,
                "link: text that arrives after the end kills the link: " + reply.outcome + " rev " + reply.revision);
            check(AssistantReview.preview === null && AssistantReview.closedWhy !== "" && AssistantReview.copy() !== "copied" && root.mark.clip.length === 0
                && !AssistantReview.canReview(AcpClient, reply), "review: the reply changed under the preview, so it closed and nothing can be copied");
            Config.options.ai.review.enabled = false;
            AcpClient.sendUserMessage("two-replies");
        } },
        { name: "two replies", wait: () => all().filter(m => m.turnId === AcpClient.turnId && m.part === "answer").length === 2, run: () => {
            const ids = AcpClient.messageIDs;
            const second = all().filter(m => m.turnId === AcpClient.turnId && m.part === "answer")[1];
            AcpClient.removeMessage(ids.findIndex(id => AcpClient.messageByID[id] === second));
        } },
        { name: "two replies done", wait: () => !AcpClient.busy, run: () => {
            const reply = all().filter(m => m.turnId === AcpClient.turnId && m.part === "answer");
            check(reply.length === 1 && reply[0].content === "first reply" && reply[0].outcome === "partial" && !AcpClient.answerLink(reply[0]).ok,
                "link: with the last reply deleted mid-turn, the earlier one is not promoted: " + reply.map(m => m.outcome).join());
            AcpClient.sendUserMessage("unknown");
        } },
        { name: "unknown", wait: () => !AcpClient.busy, run: () => countLog(['"code":-32601']) },
        { name: "unknown log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 3, "unknown requests: three -32601 answers: " + counts()[0]);
            check(AcpClient.ready, "unknown updates: still running");
            rss();
        } },
        { name: "rss before", wait: () => shellCmd.ended, run: () => {
            root.mark.rss = parseInt(shellCmd.out);
            AcpClient.sendUserMessage("huge");
        } },
        { name: "huge", wait: () => !AcpClient.busy, run: () => {
            check(texts().includes("too large"), "a 20 MiB line: the message-too-large line");
            const reply = all().filter(m => m.turnId === AcpClient.turnId && m.part === "answer");
            check(reply.length === 1 && reply[0].content === "pong" && reply[0].outcome === "partial" && !AcpClient.answerLink(reply[0]).ok,
                "link: a turn that lost a message to the size cap has no complete answer: " + reply.map(m => m.outcome).join());
            AcpClient.sendUserMessage("pong");
        } },
        { name: "huge pong", wait: () => !AcpClient.busy, run: () => {
            check(last().role === "assistant" && last().content === "pong", "pong after the huge line");
            rss();
        } },
        { name: "rss after", wait: () => shellCmd.ended, run: () => {
            const grown = parseInt(shellCmd.out) - root.mark.rss;
            check(grown < 64 * 1024, "qs grew under 64 MiB: " + Math.round(grown / 1024) + " MiB");
            AcpClient.sendUserMessage("huge-response");
        } },
        // The stub answers an error (and its huge answer) before it marks itself idle: a prompt sent at once can be
        // refused by the stub as "while another one runs". 300 ms keeps the run from depending on that race
        { name: "huge-response", wait: () => !AcpClient.busy && Date.now() - root.since > 300, run: () => {
            check(last().role === "interface" && last().content.includes("message too large") && !AcpClient.busy, "a 20 MiB answer: the prompt fails cleanly: " + last().content);
            // (signed out at a prompt stops the agent: stops.qml)
            AcpClient.sendUserMessage("refusal");
        } },
        { name: "refusal", wait: () => !AcpClient.busy, run: () => {
            check(last().role === "interface" && last().content.includes("refused"), "a refusal: its line: " + last().content);
            AcpClient.sendUserMessage("bypass");
        } },
        { name: "bypass", wait: () => !AcpClient.busy && AcpClient.currentMode === "default", run: () => {
            check(root.bypassTry !== null && root.bypassTry.sent === false && root.bypassTry.line.includes("does not ask"), "in bypassPermissions: a prompt is refused: " + JSON.stringify(root.bypassTry));
            check(AcpClient.currentMode === "default", "moved back out of bypassPermissions");
            countLog(["while-in-bypass", '"configId":"mode","value":"default"']);
        } },
        { name: "bypass log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 0 && counts()[1] === 2, "the refused prompt never sent, the mode set back: " + shellCmd.out.trim());
            check(AcpClient.sendUserMessage("shell-set c:appearance.anim.durations.scale 0.5"), "sends again once the mode is back");
        } },
        { name: "shell-set perm", wait: () => permMsg() !== undefined, run: () => {
            const v = AcpClient.pendingPermission(permMsg());
            check(v.settings !== null && v.settings.id === "c:appearance.anim.durations.scale" && String(v.settings.value) === "0.5", "the settings line: " + JSON.stringify(v.settings));
            AcpClient.answerPermission(permMsg(), v.options.find(o => o.kind === "allow_once").optionId, v.key, v.at);
        } },
        { name: "shell-set done", wait: () => !AcpClient.busy, run: () => sh(["cat", root.shellJson]) },
        { name: "shell-set file", wait: () => shellCmd.ended, run: () => {
            let scale = null;
            try { scale = JSON.parse(shellCmd.out).appearance.anim.durations.scale; } catch (e) {}
            check(scale === 0.5, "an approved shell-set changes the config: " + shellCmd.out.replace(/\s+/g, ""));
            AcpClient.sendUserMessage("shell-set-auto c:appearance.anim.durations.scale 0.25");
        } },
        { name: "shell-set-auto", wait: () => !AcpClient.busy, run: () => sh(["cat", root.shellJson]) },
        { name: "shell-set-auto file", wait: () => shellCmd.ended, run: () => {
            let scale = null;
            try { scale = JSON.parse(shellCmd.out).appearance.anim.durations.scale; } catch (e) {}
            check(scale === 0.5 && texts().includes("Shell refused"), "with no permission request (the agent's auto path): refused, file unchanged: " + scale);
            AcpClient.sendUserMessage("fetch");
        } },
        { name: "fetch", wait: () => !AcpClient.busy, run: () => {
            check(AcpClient.tainted && AcpClient.taintReasons.indexOf("web") >= 0, "a web fetch taints the session");
            check(taintLines(AcpClient.taintWords.web) === 1 && taintLines("") === 1, "and one line in the chat says so: " + taintLines(""));
            AcpClient.sendUserMessage("fetch");
        } },
        { name: "fetch again", wait: () => !AcpClient.busy, run: () => {
            check(taintLines("") === 1, "a second fetch adds no line: " + taintLines(""));
            AcpClient.sendUserMessage("perm-always");
        } },
        { name: "always", wait: () => permMsg() !== undefined, run: () => {
            const v = AcpClient.pendingPermission(permMsg());
            const a = v.options.find(o => o.kind === "allow_always");
            check(a !== undefined && a.allowed === false, "tainted: the always option is not allowed");
            check(AcpClient.answerPermission(permMsg(), a.optionId, v.key, v.at) === false, "tainted: a click on always is refused");
            AcpClient.stopTurn();
        } },
        { name: "always stop", wait: () => !AcpClient.busy, run: () => {
            sh(["bash", "-c", 'stat -c %a "$1" "$(dirname "$1")"; cat "$1"', "bash", root.sessionsJson]);
        } },
        { name: "sessions file", wait: () => shellCmd.ended, run: () => {
            const lines = shellCmd.out.split("\n");
            check(lines[0] === "600" && lines[1] === "700", "sessions.json 0600 in a 0700 folder: " + lines.slice(0, 2));
            let data = null;
            try { data = JSON.parse(lines.slice(2).join("\n")); } catch (e) {}
            check(data?.current?.agent === "Stub" && typeof data?.current?.sessionId === "string", "sessions.json holds the current session");
            root.mark.sid = data?.current?.sessionId ?? "";
            AcpClient.stopAgent();
        } },
        // The agent ends (it was stopped) and starts again: the stored session is loaded
        { name: "restart", wait: () => AcpClient.status === "off" && Date.now() - root.since > 500, run: () => AcpClient.ensureStarted() },
        { name: "loaded", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(AcpClient.tainted && AcpClient.taintReasons.indexOf("loaded-chat") >= 0, "a loaded session is tainted");
            check(taintLines(AcpClient.taintWords["loaded-chat"]) === 1, "and the loaded chat says so in a line: " + texts().slice(-300));
            check(taintLines("") === 1, "one taint line for the load, not one per replayed tool call: " + taintLines(""));
            check(all().some(m => m.role === "user" && m.content === "pong"), "the replay rebuilds the messages: " + all().length);
            // A replay shows the same text under the same session id; its endings were never seen, so nothing links
            const replayed = all().filter(m => m.part === "answer");
            check(replayed.length > 0 && replayed.every(m => m.turnId === "" && m.outcome === "" && !AcpClient.answerLink(m).ok),
                "link: no replayed reply is linked: " + replayed.map(m => AcpClient.answerLink(m).why).join());
            check(!AcpClient.linkValid(root.mark.link), "link: the link from before the reload is dead");
            countLog(['"method":"session/load"', '"sessionId":"' + root.mark.sid + '"']);
        } },
        { name: "load log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 1, "session/load sent with the stored id: " + shellCmd.out.trim());
            AcpClient.sendUserMessage("hang-cancel");
        } },
        { name: "hang", wait: () => Date.now() - root.since > 500, run: () => { root.t0 = Date.now(); AcpClient.stopTurn(); } },
        { name: "hang restart", wait: () => AcpClient.ready && !AcpClient.busy && texts().includes("10 seconds"), run: () => {
            check(Date.now() - root.t0 > 9000, "a cancel the agent ignores: restarted after 10 s: " + (Date.now() - root.t0) + " ms");
            countLog(['"method":"session/load"']);
        } },
        { name: "hang log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 2, "and the session loaded again: " + counts()[0]);
            Config.options.ai.acp.agent = "Missing";
            check(AcpClient.agentName === "Stub", "the old agent remains visible until an explicit switch");
            AcpClient.refreshSaved();
            check(AcpClient.savedSessions.some(e => e.sessionId === AcpClient.sess.id)
                && AcpClient.savedSessions.every(e => e.agent === "Stub"), "saved sessions stay with Stub");
            AcpClient.setAgent("Missing");
            check(AcpClient.agentName === "Missing" && !AcpClient.ready, "explicit switch leaves Stub");
        } },
        { name: "missing", wait: () => AcpClient.status === "error", run: () => {
            check(last().content.includes("INSTALL-TEXT"), "an agent that is not installed: the install text: " + last().content);
            // A name no agent has (an old config): setAgent refuses it, so it is set as the config would have it
            Config.options.ai.acp.agent = "Ghost";
            check(AcpClient.agentName === "Missing", "a failed switch never falls back to the default");
            root.host = hostComponent.createObject(root); // a fresh client uses the new default
        } },
        { name: "ghost", wait: () => root.host.agentName === "Ghost" && !root.host.procAlive, run: () => {
            root.mark.ghost = interfaceLines("No agent is named Ghost");
            // The sidebar opening and switching to the agent ask for a start in the same moment
            check(root.host.ensureStarted() === false && root.host.ensureStarted() === false,
                "a name no agent has: ensureStarted refuses");
            check(interfaceLines("No agent is named Ghost") === root.mark.ghost + 1,
                "two starts in one moment: the refusal is said once: " + (interfaceLines("No agent is named Ghost") - root.mark.ghost));
            check(root.host.status === "error", "and the status is error");
        } },
        { name: "ghost retry", wait: () => Date.now() - root.since > 1700, run: () => {
            root.host.ensureStarted();
            check(interfaceLines("No agent is named Ghost") === root.mark.ghost + 2,
                "a retry later than 1.5 s: said again: " + (interfaceLines("No agent is named Ghost") - root.mark.ghost));
            root.host.destroy();
            root.host = null;
            AcpClient.setAgent("Stub");
        } },
        { name: "back", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            AcpClient.sendUserMessage("slow");
        } },
        { name: "clear mid", wait: () => Date.now() - root.since > 500, run: () => AcpClient.clearMessages() },
        { name: "cleared", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(all().length === 0, "a chat cleared during a turn stays empty: " + texts().slice(0, 300));
            countLog(['"method":"session/new"']);
        } },
        { name: "new log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 2, "and a new session follows: " + counts()[0]);
            AcpClient.sendUserMessage("pong");
        } },
        { name: "pong new", wait: () => !AcpClient.busy, run: () => {
            check(last().role === "assistant" && all().length === 2, "pong in the new session: " + all().length);
            const fresh = AcpClient.answerLink(last());
            check(fresh.ok && AcpClient.linkValid(fresh.link) && !AcpClient.linkValid(root.mark.link), "link: a new session links anew, the old link stays dead");
            // STUB_LOAD=0: the agent can only resume
            AcpClient.stopAgent();
            root.setStub("STUB_LOAD=0");
        } },
        { name: "resume", wait: () => AcpClient.status === "off" && Date.now() - root.since > 500, run: () => AcpClient.setAgent("Stub") },
        { name: "resumed", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(texts().includes("Earlier messages of this session are not shown"), "no loadSession: resumed, with the not-shown line");
            check(AcpClient.tainted, "a resumed session is tainted");
            countLog(['"method":"session/resume"', '"method":"session/new"']);
        } },
        { name: "resume log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 1 && counts()[1] === 2, "session/resume sent, no new session: " + shellCmd.out.trim());
            AcpClient.stopAgent();
            root.setStub("");
        } },
        // A stored id the agent does not know (written once the client's own writes are over: they would undo it)
        { name: "unknown id edit", wait: () => !AcpClient.procAlive && !AcpClient.saving(), run: () => {
            sh(["python3", "-I", "-c", "import json, sys\np = sys.argv[1]\nd = json.load(open(p))\nd['current']['sessionId'] = '00000000-0000-4000-8000-000000000000'\njson.dump(d, open(p, 'w'))", root.sessionsJson]);
        } },
        { name: "unknown id", wait: () => shellCmd.ended && AcpClient.status === "off" && Date.now() - root.since > 500, run: () => AcpClient.setAgent("Stub") },
        { name: "unknown id new", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(!AcpClient.tainted && all().length === 0, "a stored id the agent does not know: a fresh session");
            countLog(['"method":"session/new"', '"sessionId":"00000000-0000-4000-8000-000000000000"']);
        } },
        { name: "unknown id log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 3 && counts()[1] === 1, "tried once, then session/new: " + shellCmd.out.trim());
            AcpClient.stopAgent();
        } },
        // /load of saved sessions (review R5): one from another folder loads in that folder, one whose folder is gone
        // is refused and kept, an error that may pass keeps the entry, and only "not found" forgets it
        { name: "index edit", wait: () => AcpClient.status === "off" && !AcpClient.procAlive && !AcpClient.saving() && Date.now() - root.since > 500, run: () => {
            root.mark.projA = root.home + "/projA";
            root.mark.workDir = AcpClient.workDir;
            const entries = [
                { "agent": "Stub", "sessionId": root.mark.sid, "cwd": root.mark.projA, "title": "from projA" },
                { "agent": "Stub", "sessionId": "deadbeef-gone", "cwd": root.home + "/gone-folder", "title": "gone folder" },
                { "agent": "Stub", "sessionId": "fa11fa11-0000-4000-8000-000000000000", "cwd": AcpClient.workDir, "title": "transient" },
                { "agent": "Stub", "sessionId": "00000000-0000-4000-8000-000000000001", "cwd": AcpClient.workDir, "title": "unknown" }];
            sh(["python3", "-I", "-c", "import json, os, sys\np, a, e = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])\nos.makedirs(a, exist_ok=True)\nd = json.load(open(p))\nids = [x['sessionId'] for x in e]\nd['sessions'] = e + [x for x in d['sessions'] if x.get('sessionId') not in ids]\nd['current'] = None\njson.dump(d, open(p, 'w'))",
                root.sessionsJson, root.mark.projA, JSON.stringify(entries)]);
        } },
        { name: "index start", wait: () => shellCmd.ended, run: () => AcpClient.ensureStarted() },
        { name: "index ready", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            const ids = AcpClient.savedSessions.map(e => e.sessionId);
            check(["deadbeef-gone", "fa11fa11-0000-4000-8000-000000000000", "00000000-0000-4000-8000-000000000001", root.mark.sid].every(i => ids.includes(i)),
                "/load lists the saved sessions of every folder: " + ids.join(" "));
            root.mark.gone = interfaceLines("The folder of this session is gone");
            check(AcpClient.loadSession("deadbeef-gone") === true, "/load of a session whose folder is gone: checked");
        } },
        { name: "gone folder", wait: () => interfaceLines("The folder of this session is gone") === root.mark.gone + 1, run: () => {
            check(AcpClient.savedSessions.some(e => e.sessionId === "deadbeef-gone"), "its folder is gone: the entry stays");
            countLog(['"sessionId":"deadbeef-gone"']);
        } },
        { name: "gone log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 0, "and it is never sent to the agent: " + counts()[0]);
            check(AcpClient.loadSession(root.mark.sid) === true, "/load of a session saved in another folder");
        } },
        { name: "other folder", wait: () => AcpClient.ready && !AcpClient.busy && AcpClient.sess?.id === root.mark.sid, run: () => {
            check(all().some(m => m.role === "user" && m.content === "pong"), "the other folder's session is replayed");
            // The cwd the stub got with the last session/load of that id
            sh(["python3", "-I", "-c", "import json, sys\ncwd = ''\nfor l in open(sys.argv[1]):\n    try: m = json.loads(l)\n    except ValueError: continue\n    if m.get('method') == 'session/load' and m['params'].get('sessionId') == sys.argv[2]: cwd = m['params'].get('cwd')\nprint(cwd)",
                root.log, root.mark.sid]);
        } },
        { name: "other folder log", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === root.mark.projA, "session/load carries the entry's own folder, not the agent's: " + shellCmd.out.trim());
            AcpClient.sendUserMessage("pong");
        } },
        { name: "other folder stored", wait: () => !AcpClient.busy, run: () => {
            check(AcpClient.savedSessions.find(e => e.sessionId === root.mark.sid)?.cwd === root.mark.projA,
                "stored again with its own folder: " + AcpClient.savedSessions.find(e => e.sessionId === root.mark.sid)?.cwd);
            AcpClient.stopAgent();
            sh(["touch", root.log + ".slow-mv"]); // (run.sh's mv: from now on a file is 0.7 s on its way to the disk)
        } },
        // The agent stopped and started again (as the idle stop does): the current session opens in its own folder. And
        // what was saved just before is still in the list, though the file on disk doesn't have it yet
        { name: "other folder restart", wait: () => AcpClient.status === "off" && !AcpClient.saving() && shellCmd.ended && Date.now() - root.since > 500, run: () => {
            AcpClient.sessionsData.sessions = [{ "agent": "Stub", "sessionId": "1a7e1a7e-0000-4000-8000-000000000000", "cwd": AcpClient.workDir, "title": "late" }]
                .concat(AcpClient.sessionsData.sessions);
            AcpClient.saveSessions();
            AcpClient.ensureStarted();
        } },
        { name: "other folder again", wait: () => AcpClient.ready && !AcpClient.busy, run: () => {
            check(AcpClient.sess?.id === root.mark.sid, "after a restart the session of the other folder is loaded again: " + AcpClient.sess?.id);
            check(AcpClient.savedSessions.some(e => e.sessionId === "1a7e1a7e-0000-4000-8000-000000000000"), "a session saved right before the restart isn't lost");
            sh(["rm", "-f", root.log + ".slow-mv"]);
            sh(["python3", "-I", "-c", "import json, sys\ncwd = ''\nfor l in open(sys.argv[1]):\n    try: m = json.loads(l)\n    except ValueError: continue\n    if m.get('method') == 'session/load' and m['params'].get('sessionId') == sys.argv[2]: cwd = m['params'].get('cwd')\nprint(cwd)",
                root.log, root.mark.sid]);
        } },
        { name: "other folder again log", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === root.mark.projA, "in its own folder: " + shellCmd.out.trim());
            root.mark.transient = interfaceLines("could not be loaded");
            check(AcpClient.loadSession("fa11fa11-0000-4000-8000-000000000000") === true, "/load of a session the agent fails to open for now");
        } },
        { name: "transient", wait: () => AcpClient.ready && !AcpClient.busy && interfaceLines("could not be loaded") === root.mark.transient + 1
            && AcpClient.sess !== null && AcpClient.sess.id !== "fa11fa11-0000-4000-8000-000000000000", run: () => {
            check(AcpClient.savedSessions.some(e => e.sessionId === "fa11fa11-0000-4000-8000-000000000000"),
                "an error that may pass (-32603): the entry stays in /load");
            check(texts().includes("Internal error: try again") && texts().includes("It stays in /load"), "and the chat says why: " + last()?.content);
            check(AcpClient.savedSessions.some(e => e.sessionId === root.mark.sid), "the other entries stay too");
            check(AcpClient.loadSession("00000000-0000-4000-8000-000000000001") === true, "/load of a session the agent does not know");
        } },
        { name: "not found", wait: () => AcpClient.ready && !AcpClient.busy && !AcpClient.savedSessions.some(e => e.sessionId === "00000000-0000-4000-8000-000000000001")
            && AcpClient.sess !== null && AcpClient.sess.id !== "00000000-0000-4000-8000-000000000001", run: () => {
            check(AcpClient.savedSessions.some(e => e.sessionId === "fa11fa11-0000-4000-8000-000000000000"),
                "not found (-32002): only that entry is forgotten");
            countLog(['"sessionId":"00000000-0000-4000-8000-000000000001"']);
        } },
        { name: "not found log", wait: () => shellCmd.ended, run: () => {
            check(counts()[0] === 1, "tried once: " + counts()[0]);
            AcpClient.sendUserMessage("pong"); // stored, for the reload below
        } },
        { name: "stored", wait: () => !AcpClient.busy, run: () => {
            AcpClient.stopAgent();
            root.setStub("STUB_VERSION=2");
        } },
        { name: "version", wait: () => AcpClient.status === "off" && Date.now() - root.since > 500, run: () => AcpClient.setAgent("Stub") },
        { name: "version stop", wait: () => AcpClient.status === "error" && !AcpClient.procAlive, run: () => {
            check(texts().includes("another ACP version"), "protocol version 2: stopped with the version line: " + last().content);
            root.setStub("");
            Config.options.policies.ai = 2;
            check(AcpClient.ensureStarted() === false && last().content.includes("Local models only"), "policies.ai 2, the agent not local: refused: " + last().content);
            check(AcpClient.status === "error", "and not started");
            Config.options.policies.ai = 1;
            // The reload: a client made and destroyed as the shell's reload does (AcpHost), its agent with a child
            // that ignores TERM
            root.setStub("STUB_SPAWN_CHILD=1 STUB_IGNORE_TERM=1");
            root.host = hostComponent.createObject(root);
            root.host.ensureStarted();
        } },
        { name: "host ready", wait: () => root.host.ready && !root.host.busy, run: () => {
            check(root.host.tainted && all().some(m => m.role === "user" && m.content === "pong"), "a new client loads the stored session");
            root.host.sendUserMessage("slow");
            sh(["bash", "-c", `grep -F '"_stub":"child"' "$1" | tail -1`, "bash", root.log]);
        } },
        { name: "host pids", wait: () => shellCmd.ended && Date.now() - root.since > 300, run: () => {
            let note = null;
            try { note = JSON.parse(shellCmd.out); } catch (e) {}
            check(note !== null && note.pid > 1 && note.stub > 1, "the stub's child: " + shellCmd.out.trim());
            root.mark.pids = note === null ? [] : [note.stub, note.pid];
            root.host.destroy();
            root.host = null;
            root.t0 = Date.now();
            // Gone: no such process, or a zombie (a container's pid 1 may never reap it)
            sh(["bash", "-c", 'for _ in $(seq 1 45); do left=0; for p in "$@"; do s=$(ps -o stat= -p "$p"); [[ -n $s && $s != Z* ]] && left=1; done; [[ $left == 0 ]] && { echo gone; exit 0; }; sleep 0.1; done; echo left', "bash"].concat(root.mark.pids.map(String)));
        } },
        { name: "host gone", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "gone" && Date.now() - root.t0 < 4500, "the client destroyed: the stub and its group gone within 4 s (" + (Date.now() - root.t0) + " ms)");
            root.setStub("");
            root.host = hostComponent.createObject(root);
            root.host.ensureStarted();
        } },
        { name: "host 2", wait: () => root.host.ready && !root.host.busy, run: () => {
            check(root.host.tainted && root.host.taintReasons.indexOf("loaded-chat") >= 0, "after the reload: the session loaded, tainted");
            check(taintLines(root.host.taintWords["loaded-chat"]) === 1, "after the reload: one line says the chat holds content from outside");
            check(taintLines("") === 1, "after the reload: no other taint line: " + taintLines(""));
            // The stub stores a turn when it ends: "slow", cut by the reload, is not in it
            check(all().some(m => m.role === "user" && m.content === "pong") && all().some(m => m.role === "assistant" && m.content === "pong"), "after the reload: the replay rebuilds the messages: " + all().length);
            countLog(['"method":"session/load"']);
        } },
        { name: "host 2 log", wait: () => shellCmd.ended, run: () => {
            // restart, hang restart, back from Missing, the unknown id, the /loads of the saved sessions (other
            // folder and its restart, transient, not found; the gone folder is never sent), the two clients
            check(counts()[0] === 10, "session/load by each new client: " + counts()[0]);
            root.host.stopAgent();
        } },
        // A client that hasn't started its agent yet: a new chat asked for then keeps the list of saved ones
        { name: "host 2 stop", wait: () => root.host.status === "off" && !root.host.procAlive && !root.host.saving() && Date.now() - root.since > 300, run: () => {
            root.host.destroy();
            root.host = hostComponent.createObject(root);
            root.host.startNewSession();
        } },
        { name: "new before the first start", wait: () => !root.host.saving(), run: () => {
            sh(["python3", "-I", "-c", "import json, sys\nd = json.load(open(sys.argv[1]))\nprint(d['current'], len(d['sessions']) > 2)", root.sessionsJson]);
        } },
        { name: "new before the first start log", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out.trim() === "None True", "a new chat before the first start keeps the saved sessions: " + shellCmd.out.trim());
        } },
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
                console.log("LOOP DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            if (Date.now() - root.since > 20000) {
                root.check(false, "timeout at " + step.name + "\n" + root.texts().slice(-1500));
                console.log("LOOP DONE fails=" + root.fails);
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
