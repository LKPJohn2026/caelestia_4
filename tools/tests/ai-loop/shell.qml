// caelestia4: drives services/Ai.qml in Quickshell's own engine (tools/tests/ai-loop/run.sh): the real Ai.qml and
// services/ai with real Process, FileView, Timer and bindings, against a stand-in server on 127.0.0.1 (server.py) and
// stub singletons (stubs/). Offscreen, so nothing is shown. Each step waits for a state, then checks and acts.
// Prints PASS/FAIL lines and "LOOP DONE fails=N".
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.services.team
import qs.modules.common

ShellRoot {
    id: root

    readonly property int port: parseInt(Quickshell.env("STUB_PORT"))
    readonly property string sleepTag: Quickshell.env("AI_LOOP_SLEEP_TAG") // ends the length of every long sleep (server.py)
    property int fails: 0
    property int at: 0
    property real since: Date.now()
    property var saved: ({})

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok) root.fails += 1;
    }
    function all() { return Ai.messageIDs.map(id => Ai.messageByID[id]); }
    function last() { const m = all(); return m[m.length - 1]; }
    function pending() { return all().filter(m => m.functionPending)[0]; }
    function outputs() { return all().filter(m => m.role === "user" && m.functionName.length > 0); }
    function idleWith(textPart) { return !Ai.busy && (last()?.done ?? false) && (last()?.content ?? "").includes(textPart); }
    // A shell line run beside the test (its stdout in shellCmd.out once it has ended)
    function sh(script) { shellCmd.out = ""; shellCmd.ended = false; shellCmd.exec(["bash", "-c", script]); }
    readonly property string rulesDir: Quickshell.env("HOME") + "/.config/illogical-impulse/ai"
    // The shell's own peak memory (kB): its child's parent is the qs process
    readonly property string peakMemory: 'sed -n "s/^VmHWM:[[:space:]]*\\([0-9]*\\) kB/\\1/p" /proc/$PPID/status'

    function requestsSoFar() {
        // A reused FileView can still return the previous snapshot immediately after reload().
        const log = requestLog.createObject(root);
        const lines = log.text().split("\n").filter(line => line.length > 0);
        log.destroy();
        return lines;
    }

    // Keep the actual card across turns. The stub's command is harmless even on a failing build.
    function staleCard(label, options) {
        let card, requests, messages;
        return [
            { name: label + " send", run: () => {
                Ai.clearMessages();
                Ai.sendUserMessage(options.command ? "S1 uname" : "S8 note");
            } },
            { name: label + " pending", wait: () => !Ai.busy && pending() !== undefined, run: () => {
                card = pending();
                requests = requestsSoFar().length;
                if (options.model) {
                    Ai.currentModelId = "gem";
                    Ai.currentModelId = "test";
                } else if (options.backend) {
                    Config.options.ai.backend = "acp";
                    Config.options.ai.backend = "builtin";
                } else if (options.restore) {
                    Ai.saveChat("pendingchat");
                    Ai.loadChat("pendingchat");
                    card = last();
                    check(all().length === 2 && card.functionCall?.name === "save_note", label + ": loaded the saved note request");
                } else {
                    if (options.stop) Ai.stopTurn();
                    check(Ai.sendUserMessage(label, options.tainted ? "notification" : ""), label + ": replacement accepted");
                    requests++;
                }
                check(!card.functionPending && card.approvalExpired, label + ": card expired");
            } },
            { name: label + " click", wait: () => options.restore || options.backend || options.model || idleWith("plain reply"), run: () => {
                check(Ai.turnTainted === !!options.tainted, label + ": expected taint in the new turn");
                messages = all().length;
                // Exercise both handlers independently of the UI flag. Even a stale pending
                // flag must not let a decision through to the new turn's taint check.
                if (options.reject || options.tainted) card.functionPending = true;
                if (options.reject) Ai.rejectCommand(card);
                else Ai.approveCommand(card);
                check(!Ai.isBusy(), label + ": no command or request started");
                check(all().length === messages && outputs().length === 0, label + ": no new message or tool result");
            } },
            { name: label + " result", wait: () => !Ai.isBusy(), run: () => {
                check(requestsSoFar().length === requests, label + ": no automatic request");
                sh(`test ! -s "${Ai.notesPath}" && echo empty`);
            } },
            { name: label + " notes", wait: () => shellCmd.ended, run: () => {
                check(shellCmd.out === "empty\n" && Ai.notesText === "", label + ": notes file stays empty");
                if (shellCmd.out !== "empty\n") Ai.clearNotes(true);
            } },
            { name: label + " cleanup", wait: () => Ai.notesText === "", run: () => { card = null; } },
        ];
    }

    property var plan: [
        // The rules folder did not exist at the start: Ai.qml makes it, and a rules file written afterwards is read
        // (a singleton is made when first used: Ai.busy makes it)
        { name: "rules folder", run: () => Ai.busy || sh(`for i in $(seq 1 50); do [ -d "${root.rulesDir}" ] && break; sleep 0.1; done; [ -d "${root.rulesDir}" ] && echo made; [ -e "${root.rulesDir}/command-rules.json" ] || echo no-file`) },
        { name: "rules file", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out === "made\nno-file\n" && Ai.commandRules === null, "rules: the folder is made at the start, no rules yet: " + JSON.stringify(shellCmd.out));
            sh(`echo '{"deny": ["rm *"], "allow": ["uname -r"]}' > "${root.rulesDir}/command-rules.json"`);
        } },
        { name: "rules read", wait: () => Ai.commandRules !== null, run: () => check(true, "rules: a file written after the start is read") },
        { name: "models", wait: () => Ai.models["stubby_2b"] !== undefined && Ai.models["test"] !== undefined, run: () => {
            check(Ai.models["stubby_2b"].is_ollama === true && Ai.modelHasTools(Ai.models["stubby_2b"]), "an Ollama model with the tools capability gets tools");
            check(!Ai.modelHasTools(Ai.models["plain_1b"]) && !Ai.modelHasTools(Ai.models["cli-only_1b"]), "one without it, or with nothing known, does not");
            check(JSON.stringify(Ai.toolModes(Ai.models["plain_1b"])) === '["search","none"]', "tool modes without functions: " + JSON.stringify(Ai.toolModes(Ai.models["plain_1b"])));
            check(Ai.toolsForRequest(Ai.models["plain_1b"]).length === 0 && Ai.toolsForRequest(Ai.models["stubby_2b"]).length === 4, "tools sent only to the able model");
            Ai.currentModelId = "test";
            check(Ai.currentTool === "functions" && JSON.stringify(Ai.availableTools) === '["functions","search","none"]', "tool modes of the test model: " + JSON.stringify(Ai.availableTools));
            check(Ai.commandRules !== null && JSON.stringify(Ai.commandRules.allow) === '["uname -r"]', "the rules file was read: " + JSON.stringify(Ai.commandRules));
            check(Ai.requestPrompt().includes("SYS app=FakeAppidb distro=TestOS") && Ai.requestPrompt().includes("## This desktop") && Ai.requestPrompt().includes("/agents/skills/caelestia4/SKILL.md"), "the request's prompt");
            Ai.clearMessages(); // the start-up advice about the default model's API key
            check(Ai.busy === false && Ai.turnTainted === false && all().length === 0, "idle and clean at the start");
        } },

        // S1: a command with no allow rule asks; Approve runs it, the output goes back, the reply comes
        { name: "S1 send", run: () => { check(Ai.sendUserMessage("S1 uname") === true, "S1: sent"); check(Ai.isBusy(), "S1: busy while the request runs"); } },
        { name: "S1 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            const m = pending();
            check(m.functionCall.args.command === "uname -m" && m.done, "S1: waits for approval with the command in functionCall.args");
            check(m.content.includes("**Command execution request**") && outputs().length === 0, "S1: nothing ran yet");
            check(Ai.turnTainted === false && Ai.turn.steps === 0, "S1: turn clean, no step yet");
            check(Ai.tokenCount.total === 120, "S1: usage read from the chunk with no choices: " + Ai.tokenCount.total);
            Ai.approveCommand(m);
            check(Ai.isBusy(), "S1: busy while the command runs");
            check(Ai.sendUserMessage("too early") === false && last().role === "interface", "S1: a message right after Approve is refused");
        } },
        { name: "S1 done", wait: () => idleWith("all done"), run: () => {
            const out = outputs()[0];
            check(out !== undefined && /^(x86_64|aarch64|\w+)\n\[\[ Command exited with code 0 \(0\) \]\]\n$/.test(out.functionResponse), "S1: output and exit line: " + JSON.stringify(out?.functionResponse));
            check(out.content.includes("<think>") && out.content.includes("```"), "S1: output shown in a fenced think block");
            check(Ai.turn.steps === 1 && Ai.turnTainted === true && Ai.turn.taintReasons.join() === "command-output", "S1: one step, tainted by the output");
            check(Ai.turn.tokens === 240, "S1: the turn's tokens add up: " + Ai.turn.tokens);
            // The final answer is linked to the question, not to the tool output (user role) right before it
            const m = all(), linked = Ai.answerLink(m[4]);
            check(m.map(x => x.part).join() === "question,answer,tool,note,answer" && m.every(x => x.part === "note" || x.turnId === Ai.turnId),
                "S1 link: each message says what it is, in one turn: " + m.map(x => x.part).join());
            check(m[1].outcome === "partial" && m[4].outcome === "complete", "S1 link: the step that asked for the tool is partial, the reply complete: " + m[1].outcome + "," + m[4].outcome);
            check(linked.ok && linked.link.questionId === String(Ai.messageIDs[0]) && linked.link.answerId === String(Ai.messageIDs[4]), "S1 link: the reply answers the question: " + JSON.stringify(linked.why));
            check(Ai.answerLink(m[1]).why === "not-complete" && Ai.answerLink(m[2]).why === "not-answer" && Ai.answerLink(m[3]).why === "not-answer", "S1 link: the step, the tool output and the note are refused");
            check(all().map(m => m.role).join() === "user,assistant,user,interface,assistant", "S1: user, call, output, (the refused message's note), reply: " + all().map(m => m.role + ":" + m.content.slice(0, 60)).join(" | "));
        } },

        // S2: Stop while a command runs: the command and what it started end, nothing follows
        { name: "S2 send", run: () => { Ai.clearMessages(); check(all().length === 0 && !Ai.turnTainted, "clear resets the chat and the turn"); Ai.sendUserMessage("S2 sleep"); } },
        { name: "S2 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => { Ai.approveCommand(pending()); root.saved.t = Date.now(); } },
        { name: "S2 guard", wait: () => Date.now() - root.saved.t > 500, run: () => {
            check(Ai.busy && Ai.isBusy(), "S2: the command is running");
            const before = all().length;
            check(Ai.sendUserMessage("second") === false && all().length === before + 1 && last().role === "interface", "S2: a second message is refused while busy");
            Ai.stopTurn();
            root.saved.t = Date.now();
        } },
        { name: "S2 stopped", wait: () => !Ai.busy, timeout: 3000, run: () => {
            check(Date.now() - root.saved.t < 2500, "S2: stopped within " + (Date.now() - root.saved.t) + " ms");
            check(outputs()[0].functionResponse.includes("[[ Stopped by the user ]]") && !outputs()[0].functionResponse.includes("late"), "S2: the output says so: " + JSON.stringify(outputs()[0].functionResponse));
            check(Ai.turn.stopped === "user" && all().filter(m => m.role === "assistant").length === 1, "S2: no further request");
        } },

        // S3: the time limit (3 s here), stderr, then the model is told and answers
        { name: "S3 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S3 timeout"); } },
        { name: "S3 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => { Ai.approveCommand(pending()); root.saved.t = Date.now(); } },
        { name: "S3 done", wait: () => idleWith("all done"), timeout: 9000, run: () => {
            const text = outputs()[0].functionResponse;
            check(text.includes("before") && text.includes("to-stderr") && !text.includes("late"), "S3: stdout and stderr before the limit: " + JSON.stringify(text));
            check(text.includes("ran longer than the limit of 3 seconds"), "S3: the limit is in the result");
            check(Date.now() - root.saved.t > 2800 && Date.now() - root.saved.t < 6500, "S3: ended after about 3 s: " + (Date.now() - root.saved.t));
        } },
        // ... and the output cap (400 here)
        { name: "S3b send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S3 long"); } },
        { name: "S3b pending", wait: () => !Ai.busy && pending() !== undefined, run: () => Ai.approveCommand(pending()) },
        { name: "S3b done", wait: () => idleWith("all done"), run: () => {
            const text = outputs()[0].functionResponse;
            check(text.startsWith("1\n2\n3\n") && /characters left out/.test(text) && text.includes("5000\n[[ Command exited with code 0") && text.length < 460, "S3b: capped output: " + text.length);
        } },

        // S4: Stop while the reply streams
        { name: "S4 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S4 slow"); } },
        { name: "S4 streaming", wait: () => Ai.busy && last().role === "assistant" && last().content.includes("start"), run: () => {
            check(!last().done && Ai.stoppable, "S4: the streaming reply is stoppable");
            Ai.stopTurn();
            root.saved.t = Date.now();
        } },
        { name: "S4 stopped", wait: () => !Ai.busy, timeout: 4000, run: () => {
            const replies = all().filter(m => m.role === "assistant");
            check(Date.now() - root.saved.t < 3000 && replies.length === 1 && replies[0].done && !replies[0].thinking, "S4: the request ended, its message is done (" + (Date.now() - root.saved.t) + " ms)");
            check(last().role === "interface" && last().content === "Stopped.", "S4: the chat says it was stopped");
            Ai.sendUserMessage("S4 same chat");
        } },
        { name: "S4 new chat", wait: () => idleWith("plain reply"), run: () => {
            Ai.clearMessages();
            Ai.sendUserMessage("S4 new chat");
        } },
        { name: "S4 new reply", wait: () => idleWith("plain reply"), run: () => {
            check(all().length === 2, "S4: only the new exchange is visible");
        } },

        // S5: a tool that needs no approval can't loop: 3 follow-up requests here
        { name: "S5 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S5 loop"); } },
        { name: "S5 capped", wait: () => !Ai.busy && last().role === "interface", timeout: 12000, run: () => {
            check(last().content.includes("3 follow-up requests"), "S5: stopped at the step cap: " + last().content);
            check(all().filter(m => m.role === "assistant").length === 4 && outputs().length === 4, "S5: 4 requests, 4 results");
            check(outputs()[0].functionResponse.includes("borderless") && outputs()[0].functionResponse.length <= 2000 + 60, "S5: the config, capped at 5x the limit: " + outputs()[0].functionResponse.length);
            check(Ai.turnTainted === false, "S5: the user's own config does not taint");
        } },

        // S6: the user's rules. An allowed read-only command runs unasked in a clean chat, and asks once the chat is tainted
        { name: "S6 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S6 uname"); } },
        { name: "S6 allowed", wait: () => idleWith("all done"), run: () => {
            check(pending() === undefined && outputs().length === 1 && /exited with code 0/.test(outputs()[0].functionResponse), "S6: ran without asking");
            check(all()[1].content.includes("**Command run without asking** (Read-only; `allow rule: uname -r`)"), "S6: the chat says which rule: " + JSON.stringify(all()[1].content));
            Ai.sendUserMessage("S6 uname");
        } },
        { name: "S6 tainted", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            check(Ai.turnTainted && outputs().length === 1, "S6: the same command asks in a chat that holds command output");
            Ai.rejectCommand(pending());
            check(!Ai.busy && outputs().length === 2 && outputs()[1].shellNote === true && outputs()[1].functionResponse === "Command rejected by user", "S6: rejected, the turn ends");
        } },
        // S10: that chat saved and loaded again: it starts tainted, and its calls and results still pair up in a request
        { name: "S10 save", run: () => { Ai.saveChat("looptest"); root.saved.t = Date.now(); } },
        { name: "S10 load", wait: () => Date.now() - root.saved.t > 700, run: () => {
            Ai.clearMessages();
            check(!Ai.turnTainted && all().length === 0, "S10: cleared");
            Ai.loadChat("looptest");
            check(all().map(m => m.role).join() === "user,assistant,user,assistant,user,assistant,user", "S10: the chat is back: " + all().map(m => m.role).join());
            check(Ai.turnTainted && Ai.turn.taintReasons.join() === "loaded-chat", "S10: a loaded chat with command output starts tainted: " + Ai.turn.taintReasons.join());
            check(all()[6].shellNote === true && all()[2].shellNote === false && pending() === undefined, "S10: what the shell wrote itself is still marked");
            Ai.sendUserMessage("S10 loaded");
        } },
        { name: "S10 done", wait: () => idleWith("plain reply"), run: () => check(Ai.turnTainted, "S10: still tainted in the next turn") },
        // S21: a hand-off's text sent (AiChat passes its reason: Ai.sendUserMessage(text, reason)): the turn is
        // tainted before its first request, the message keeps the reason, the next turn is tainted too, and a saved
        // chat keeps it
        { name: "S21 send", run: () => {
            Ai.clearMessages();
            Ai.sendUserMessage("S6 uname", "notification");
            check(Ai.turnTainted && Ai.turn.taintReasons.join() === "notification",
                "S21: tainted 'notification' at once: " + Ai.turn.taintReasons.join());
            check(all()[0].handoffTaint === "notification", "S21: the message keeps its reason");
        } },
        { name: "S21 asks", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            check(outputs().length === 0, "S21: the allowed command asks in that turn");
            Ai.rejectCommand(pending());
            Ai.sendUserMessage("S6 uname");
        } },
        { name: "S21 next", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            check(Ai.turn.taintReasons.includes("notification"), "S21: the next turn is still tainted 'notification': "
                + Ai.turn.taintReasons.join());
            Ai.rejectCommand(pending());
            Ai.saveChat("handofftest");
            root.saved.t = Date.now();
        } },
        { name: "S21 load", wait: () => Date.now() - root.saved.t > 700, run: () => {
            Ai.clearMessages();
            Ai.loadChat("handofftest");
            check(all()[0].handoffTaint === "notification" && all()[2].handoffTaint === "",
                "S21: saved and loaded with its reason, and only on that message");
            Ai.clearMessages();
        } },


        { name: "S6 deny", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S6 rm"); } },
        { name: "S6 denied", wait: () => !Ai.busy && outputs().length === 1, run: () => {
            check(pending() === undefined && outputs()[0].functionResponse.includes("Refused by your rules (deny rule: rm *)"), "S6: denied by rule: " + outputs()[0].functionResponse);
            check(all().filter(m => m.role === "assistant").length === 1 && !Ai.turnTainted, "S6: nothing ran, no further request, a refusal does not taint");
        } },

        // Keep the old card to simulate a queued click even after the UI hides Approve.
        { name: "S8 Stop send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S8 note"); } },
        { name: "S8 Stop pending", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            root.saved.oldNote = pending();
            check(Ai.notesText === "" && root.saved.oldNote.content.includes("**Note request**"), "S8 Stop: idle with a pending note");
            check(Ai.stoppable && !Ai.isBusy(), "S8 Stop: pending is stoppable while idle");
            Ai.stopTurn();
            check(!Ai.stoppable, "S8 Stop: no work or approval left to stop");
            check(!root.saved.oldNote.functionPending, "S8 Stop: Stop expires the card");
            check(Ai.sendUserMessage("S8 after Stop"), "S8 Stop: a follow-up is accepted");
        } },
        { name: "S8 Stop stale click", wait: () => idleWith("plain reply"), run: () => {
            Ai.approveCommand(root.saved.oldNote);
        } },
        { name: "S8 Stop result", wait: () => !Ai.busy, run: () => {
            check(Ai.notesText === "", "S8 Stop: stale approval leaves notes empty, got " + JSON.stringify(Ai.notesText));
            if (Ai.notesText !== "") Ai.clearNotes(true);
        } },
        { name: "S8 Stop cleanup", wait: () => Ai.notesText === "", run: () => { delete root.saved.oldNote; } },

        ...staleCard("S8 stale Reject", { stop: true, reject: true }),
        ...staleCard("S8 replacement", {}),
        ...staleCard("S8 tainted replacement", { tainted: true }),
        ...staleCard("S8 stale command", { stop: true, command: true }),
        ...staleCard("S8 restore", { restore: true }),
        ...staleCard("S8 backend switch", { backend: true }),
        ...staleCard("S8 model switch", { model: true }),

        { name: "S8 reject first", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S8 note"); } },
        { name: "S8 reject then approve", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            const card = pending();
            Ai.rejectCommand(card);
            Ai.approveCommand(card);
            check(!card.functionPending && !Ai.isBusy() && outputs().length === 1 && outputs()[0].functionResponse === "Note rejected by user",
                "S8: Reject then Approve only rejects");
        } },

        // S8: a note waits for approval, is saved as one line, and is in the next request's prompt
        { name: "S8 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S8 note"); } },
        { name: "S8 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            check(Ai.notesText === "" && pending().content.includes("**Note request**"), "S8: nothing saved before approval");
            const card = pending();
            Ai.approveCommand(card);
            Ai.rejectCommand(card);
            Ai.approveCommand(card);
            check(!card.functionPending && all().filter(m => m.role === "interface").length === 0 && outputs().length === 1 && outputs()[0].functionResponse === "Note saved",
                "S8: Approve then Reject and a second Approve only saves once");
        } },
        { name: "S8 saved", wait: () => idleWith("all done") && Ai.notesText.length > 0, run: () => {
            check(/^- \d{4}-\d{2}-\d{2}: likes Helix\n$/.test(Ai.notesText), "S8: the note as one dated line: " + JSON.stringify(Ai.notesText));
            check(Ai.requestPrompt().includes("## Notes the user saved") && Ai.requestPrompt().includes("likes Helix"), "S8: the note is in the prompt");
            Ai.sendUserMessage("S8 again");
        } },
        { name: "S8 again", wait: () => idleWith("plain reply"), run: () => {
            Ai.clearNotes(false);
            check(last().content.includes("/notes clear confirm") && Ai.notesText.length > 0, "S8: clearing asks first");
            Ai.clearNotes(true);
        } },
        { name: "S8 cleared", wait: () => Ai.notesText === "", run: () => {
            check(true, "S8: notes cleared");
            check(!Ai.turnTainted, "S8: a note and plain replies don't taint");
            Ai.saveChat("plainchat");
            root.saved.t = Date.now();
        } },
        { name: "S8 reload", wait: () => Date.now() - root.saved.t > 700, run: () => {
            Ai.clearMessages();
            Ai.loadChat("plainchat");
            check(all().length >= 5 && !Ai.turnTainted && Ai.turn.taintReasons.length === 0 && all()[0].content === "S8 note", "S8: that chat, loaded again, is not tainted (" + all().length + " messages, first: " + all()[0].content + ")");
            Ai.sendUserMessage("two-a");
        } },
        // Load a chat by another name after two replies (each wrote lastSession): that chat, not lastSession
        { name: "S8 two replies", wait: () => idleWith("plain reply") && all().length >= 2 && last().content === "plain reply" && all()[all().length - 2].content === "two-a", run: () => Ai.sendUserMessage("two-b") },
        { name: "S8 other chat", wait: () => idleWith("plain reply") && all()[all().length - 2].content === "two-b", run: () => {
            Ai.loadChat("looptest");
            check(all().map(m => m.role).join() === "user,assistant,user,assistant,user,assistant,user" && all()[0].content === "S6 uname", "S8: after two replies, another chat loads as itself: " + all().map(m => m.content.slice(0, 12)).join("|"));
        } },

        // No AcpClient in this shell. Exercise the independent helper, including the first panic.
        { name: "panic note", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S8 note"); } },
        { name: "panic pending", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            root.saved.oldNote = pending();
            sh(`python3 -I "${Ai.panicHelper}"`);
        } },
        { name: "panic expired", wait: () => shellCmd.ended && !Ai.stoppable, run: () => {
            Ai.approveCommand(root.saved.oldNote);
            check(root.saved.oldNote.approvalExpired && !Ai.isBusy() && !Ai.notesText, "panic: first event expires idle card");
            Ai.clearMessages();
            Ai.sendUserMessage("S18 detach");
        } },
        { name: "panic command", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            Ai.approveCommand(pending());
            root.saved.t = Date.now();
        } },
        { name: "panic helper", wait: () => Date.now() - root.saved.t > 500, run: () => {
            check(Ai.isBusy(), "panic: built-in command running");
            root.saved.requests = requestsSoFar().length;
            sh(`python3 -I "${Ai.panicHelper}"`);
        } },
        { name: "panic gone", wait: () => shellCmd.ended && !Ai.isBusy(), run: () => {
            check(outputs()[0].functionResponse.includes("[[ Stopped by the user ]]") && Ai.turn.stopped === "user"
                && requestsSoFar().length === root.saved.requests, "panic: command stopped without follow-up");
        } },

        { name: "panic descendants", run: () => sh(`pgrep -x -a sleep | grep -cE ' 33\\.[123]${root.sleepTag}$'`) },
        { name: "panic detached", wait: () => shellCmd.ended, run: () => {
            check(shellCmd.out === "0\n", "panic: no detached children remain");
        } },
        { name: "panic request", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S4 panic"); } },
        { name: "panic streaming", wait: () => Ai.busy && last().content.includes("start"), run: () => {
            root.saved.requests = requestsSoFar().length;
            sh(`python3 -I "${Ai.panicHelper}"`);
        } },
        { name: "panic request gone", wait: () => shellCmd.ended && !Ai.isBusy(), run: () => {
            check(Ai.turn.stopped === "user" && requestsSoFar().length === root.saved.requests,
                "panic: streaming request stopped without follow-up");
            Ai.sendUserMessage("fresh after panic");
        } },
        { name: "panic recovery", wait: () => idleWith("plain reply"), run: () => {
            check(Ai.turn.stopped === "", "panic: explicit new message works");
        } },

        // S9: arguments that are not JSON: the model is told, nothing runs
        { name: "S9 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S9 bad"); } },
        { name: "S9 done", wait: () => idleWith("all done"), run: () => {
            check(outputs().length === 1 && outputs()[0].functionResponse.startsWith("Error: the arguments are not valid JSON. Nothing was run."), "S9: reported: " + outputs()[0].functionResponse);
            check(pending() === undefined && outputs()[0].shellNote === true, "S9: no approval box");
        } },

        // S11: a local model (its address is answered by the stand-in server): told once that its context is small
        // ... not when the first reply came with the tools off: then it is checked after a reply with them on
        { name: "S11 none", run: () => { Ai.clearMessages(); Ai.currentModelId = "stubby_2b"; Config.options.ai.tool = "none"; Ai.sendUserMessage("S11 none"); root.saved.t = Date.now(); } },
        { name: "S11 none done", wait: () => !Ai.isBusy() && last()?.content === "plain reply" && Date.now() - root.saved.t > 1200, run: () => {
            check(!all().some(m => m.content.includes("context of")), "S11: no note while the tools are off");
            Config.options.ai.tool = "functions";
            Ai.sendUserMessage("S11 ollama");
        } },
        { name: "S11 note", wait: () => !Ai.isBusy() && all().some(m => m.role === "interface" && m.content.includes("context of 4096 tokens")), run: () => {
            check(all().filter(m => m.role === "assistant" && m.content === "plain reply").length === 2, "S11: the local model answered, and the chat says its context is small");
            Ai.sendUserMessage("S11 ollama");
            root.saved.t = Date.now();
        } },
        { name: "S11 once", wait: () => !Ai.isBusy() && Date.now() - root.saved.t > 1200, run: () => {
            check(all().filter(m => m.role === "interface" && m.content.includes("context of")).length === 1 && all().filter(m => m.role === "assistant").length === 3, "S11: said once per model");
            Ai.currentModelId = "test";
        } },

        // S7: the sandbox, when bubblewrap works here
        { name: "S7 on", run: () => { Config.options.ai.sandbox.enable = true; Config.options.ai.toolOutputLimit = 4000; root.saved.t = Date.now(); } },
        { name: "S7 probe", wait: () => Ai.bwrapAvailable || Date.now() - root.saved.t > 2000, run: () => {
            check(Ai.sandboxOn, "S7: the sandbox setting is seen");
            if (!Ai.bwrapAvailable) { console.log("NOTE S7: bubblewrap is not available here, the sandbox run is skipped"); root.saved.skip = true; return; }
            Ai.clearMessages();
            Ai.sendUserMessage("S7 sandbox");
        } },
        { name: "S7 pending", wait: () => root.saved.skip || (!Ai.busy && pending() !== undefined), run: () => { if (!root.saved.skip) { check(Ai.sandboxActive, "S7: the box would say sandboxed"); Ai.approveCommand(pending()); } } },
        { name: "S7 done", wait: () => root.saved.skip || idleWith("all done"), run: () => {
            Config.options.ai.toolOutputLimit = 400;
            if (root.saved.skip) { Config.options.ai.sandbox.enable = false; return; }
            const text = outputs()[0].functionResponse;
            console.log("S7 output: " + JSON.stringify(text));
            const line = label => (text.split("\n").filter(l => l.startsWith(label + "="))[0] ?? "").slice(label.length + 1);
            check(line("home") === "read-only" && line("documents") === "read-only", "S7: the home and a visible folder are read-only");
            check(line("readme") === "plain text" && line("hypr") === "monitor=,preferred,auto,1", "S7: a visible folder and ~/.config can be read");
            check(line("entries") === "[.config .local Documents dotfiles ]", "S7: the home shows its visible entries, ~/.config and the way to the scratch folder: " + line("entries"));
            check([".ssh", ".codex", ".local/share", ".cache", ".aws"].every(p => line(p) === "absent"), "S7: every other dot entry is not there");
            check(line("gh") === "0 linked-aws=0", "S7: a private child of ~/.config is empty, and so is a private place's real folder when it is linked: " + line("gh"));
            check(line("wayland") === "[] runtime=[]", "S7: the session's environment is gone");
            check(line("pwd").endsWith("/.local/state/quickshell/user/ai/sandbox") && line("scratch") === "writable", "S7: starts in its own folder and can write there");
            check(line("net") === "1", "S7: only the loopback interface");
            check(line("ipc.sock").startsWith("error:"), "S7: a socket in a dot folder can't be reached: " + line("ipc.sock"));
            check(line("env1") === "0", "S7: bubblewrap's own process (PID 1 inside) does not hold the shell's environment: " + line("env1"));
            check(line("decoys") === "0", "S7: keys and logins under ~/.config (sops, kdeconnect, containers, obs-studio, syncthing) are emptied: " + line("decoys"));
            check(line("left") === "0" && line("run") === "read-only", "S7: the scratch folder starts empty, /run can't be written: " + line("left") + " " + line("run"));
            console.log("NOTE S7: a socket in a visible folder, from the sandbox: app.sock=" + line("app.sock"));
            Config.options.ai.sandbox.enable = false;
        } },

        // S12: output with no line break, without end: the shell reads at most the byte cap, and its memory stays put
        { name: "S12 memory", run: () => { Ai.clearMessages(); sh(root.peakMemory); } },
        { name: "S12 send", wait: () => shellCmd.ended, run: () => { root.saved.mem = parseInt(shellCmd.out); Ai.sendUserMessage("S12 forever"); } },
        { name: "S12 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => { Ai.approveCommand(pending()); root.saved.t = Date.now(); } },
        { name: "S12 done", wait: () => idleWith("all done"), timeout: 12000, run: () => {
            const text = outputs()[0].functionResponse;
            check(text.startsWith("abcdefgh") && text.includes("[[ Stopped: the command printed more than 1048576 bytes, the rest was not read ]]") && text.length < 520, "S12: the result says the output was cut: " + JSON.stringify(text.slice(-120)));
            check(Date.now() - root.saved.t < 2500, "S12: the command was ended at the cap, not by the time limit: " + (Date.now() - root.saved.t) + " ms");
            sh(root.peakMemory);
        } },
        { name: "S12 memory after", wait: () => shellCmd.ended, run: () => {
            const grew = parseInt(shellCmd.out) - root.saved.mem;
            check(grew >= 0 && grew < 64 * 1024, "S12: the shell's peak memory grew by " + grew + " kB (the cap is 1024 kB)");
        } },

        // S13: an attached file taints the turn; a note is then refused, and the user can add one by hand
        { name: "S13 send", run: () => { Ai.clearMessages(); Ai.attachFile(Quickshell.env("HOME") + "/Documents/readme"); Ai.sendUserMessage("S13 attach"); } },
        { name: "S13 done", wait: () => idleWith("plain reply"), run: () => {
            check(Ai.turnTainted && Ai.turn.taintReasons.indexOf("attachment") >= 0, "S13: an attached file taints the turn: " + Ai.turn.taintReasons.join());
            Ai.sendUserMessage("S8 note");
        } },
        { name: "S13 note", wait: () => !Ai.busy && outputs().length === 1, run: () => {
            check(pending() === undefined && outputs()[0].shellNote === true && outputs()[0].functionResponse.includes("/notes add TEXT") && Ai.notesText === "", "S13: no note from a tainted chat: " + outputs()[0].functionResponse);
            Ai.notesCommand(["add", "likes", "", "Vim\n"]);
        } },
        { name: "S13 by hand", wait: () => Ai.notesText.length > 0, run: () => {
            check(/^- \d{4}-\d{2}-\d{2}: likes Vim\n$/.test(Ai.notesText) && last().content.includes("likes Vim"), "S13: /notes add keeps the user's own line: " + JSON.stringify(Ai.notesText));
            Ai.notesCommand(["clear", "confirm"]);
        } },
        { name: "S13 cleared", wait: () => Ai.notesText === "", run: () => check(true, "S13: /notes clear confirm deletes them") },

        // S14: an OpenAI-format reply that cites sources taints the turn, and its chat when loaded again
        { name: "S14 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S14 cited"); } },
        { name: "S14 done", wait: () => idleWith("cited reply"), run: () => {
            const reply = all().filter(m => m.role === "assistant")[0];
            check(Ai.turnTainted && Ai.turn.taintReasons.join() === "search" && reply.annotationSources.length === 2, "S14: cited sources taint: " + Ai.turn.taintReasons.join() + " " + JSON.stringify(reply.annotationSources));
        } },

        // S19: a reply in Perplexity's current format, its sources only in search_results: it taints the turn, so the
        // next command asks even with an allow rule, and a note is refused
        { name: "S19 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S19 perplexity"); } },
        { name: "S19 done", wait: () => idleWith("searched answer"), run: () => {
            const reply = all().filter(m => m.role === "assistant")[0];
            check(Ai.turnTainted && Ai.turn.taintReasons.join() === "search" && reply.annotationSources.length === 1, "S19: search_results taint: " + Ai.turnTainted + " " + JSON.stringify(reply.annotationSources));
            Ai.sendUserMessage("S6 uname");
        } },
        { name: "S19 asks", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            check(Ai.turnTainted && outputs().length === 0, "S19: an allow-rule command asks after that reply");
            Ai.rejectCommand(pending());
            Ai.sendUserMessage("S8 note");
        } },
        { name: "S19 note", wait: () => !Ai.busy && outputs().length === 2, run: () => {
            check(pending() === undefined && outputs()[1].functionResponse.includes("/notes add TEXT") && Ai.notesText === "", "S19: no note after that reply: " + outputs()[1].functionResponse);
        } },

        // S17: a command that writes the cut mark itself, to the wrapper's own stderr (/proc/$PPID/fd/2): not a cut
        { name: "S17 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S17 fake cut"); } },
        { name: "S17 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => Ai.approveCommand(pending()) },
        { name: "S17 done", wait: () => idleWith("all done"), run: () => {
            const text = outputs()[0].functionResponse;
            check(text.includes("visible-line") && text.includes("[[ Command exited with code 0") && !text.includes("bytes, the rest was not read"), "S17: no cut is reported: " + JSON.stringify(text));
        } },

        // S18: Stop ends children in a session of their own and after a double fork (run.sh looks for them after)
        { name: "S18 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S18 detach"); } },
        { name: "S18 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => { Ai.approveCommand(pending()); root.saved.t = Date.now(); } },
        { name: "S18 stop", wait: () => Date.now() - root.saved.t > 700, run: () => { check(Ai.isBusy(), "S18: the command runs"); Ai.stopTurn(); root.saved.t = Date.now(); } },
        { name: "S18 stopped", wait: () => !Ai.busy, timeout: 4000, run: () => {
            check(Date.now() - root.saved.t < 3000 && outputs()[0].functionResponse.includes("[[ Stopped by the user ]]"), "S18: stopped within " + (Date.now() - root.saved.t) + " ms");
            sh(`pgrep -x -a sleep | grep -cE ' 33\\.[123]${root.sleepTag}$'`);
        } },
        { name: "S18 left", wait: () => shellCmd.ended, run: () => check(shellCmd.out === "0\n", "S18: nothing left running: " + JSON.stringify(shellCmd.out)) },

        // S20: a command that sends SIGSTOP to its own `timeout` holds back the TERM of Stop; KILL follows 5 s later
        { name: "S20 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S20 sigstop"); } },
        { name: "S20 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => { Ai.approveCommand(pending()); root.saved.t = Date.now(); } },
        { name: "S20 stop", wait: () => Date.now() - root.saved.t > 1500, run: () => { check(Ai.isBusy(), "S20: the command runs"); Ai.stopTurn(); root.saved.t = Date.now(); } },
        { name: "S20 stopped", wait: () => !Ai.busy, timeout: 10000, run: () => {
            check(Date.now() - root.saved.t < 8000, "S20: no longer busy after " + (Date.now() - root.saved.t) + " ms");
            sh(`sleep 0.5; pgrep -x -a sleep | grep -c ' 33\\.4${root.sleepTag}$'`);
        } },
        { name: "S20 left", wait: () => shellCmd.ended, run: () => check(shellCmd.out === "0\n", "S20: nothing left running: " + JSON.stringify(shellCmd.out)) },

        // S22: local models only. An online model chosen before the policy sends nothing, and the next local one does
        { name: "S22 online", run: () => {
            Ai.clearMessages();
            Ai.currentModelId = "online";
            root.saved.sent = requestsSoFar().length;
            check(Ai.modelList.indexOf("online") >= 0 && Ai.modelList.indexOf("gemini-3.8-flash") >= 0, "S22: every model is listed while online ones are allowed");
            Config.options.policies.ai = 2;
            check(["online", "far_cloud", "gemini-3.8-flash"].every(id => Ai.modelList.indexOf(id) < 0) && Ai.modelList.indexOf("test") >= 0 && Ai.modelList.indexOf("stubby_2b") >= 0,
                "S22: with local models only the online ones are not: " + Ai.modelList.join());
            check(Ai.sendUserMessage("S22 private") === false && !Ai.isBusy() && all().length === 1 && last().content.startsWith("Online models disallowed"),
                "S22: a message to the online model is refused and not added: " + JSON.stringify(last()?.content));
            Ai.currentModelId = "far_cloud";
            check(Ai.sendUserMessage("S22 private") === false && !Ai.isBusy(), "S22: nor to one that Ollama passes on");
            Ai.currentModelId = "gemini-3.8-flash";
            check(Ai.sendUserMessage("S22 private") === false && !Ai.isBusy(), "S22: nor to one that is no longer there");
            Ai.currentModelId = "test";
            check(Ai.sendUserMessage("S1 uname") === true, "S22: a model on this machine is asked");
        } },
        { name: "S22 tool", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            check(requestsSoFar().length === root.saved.sent + 1, "S22: one request in all");
            // the policy's answer can change while a tool runs: here the model does
            Ai.models["test"].endpoint = "http://localhost.example:" + root.port + "/v1/chat/completions";
            Ai.approveCommand(pending());
        } },
        { name: "S22 follow-up", wait: () => !Ai.isBusy() && last().role === "interface", run: () => {
            check(outputs().length === 1 && last().content.startsWith("Online models disallowed") && requestsSoFar().length === root.saved.sent + 1,
                "S22: the tool's result is not sent on: " + JSON.stringify(last().content));
            Ai.models["test"].endpoint = "http://127.0.0.1:" + root.port + "/v1/chat/completions";
            Config.options.policies.ai = 1;
        } },

        // S16: a command still running when the chat is cleared does not taint the new, empty chat
        { name: "S16 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("S16 clear"); } },
        { name: "S16 pending", wait: () => !Ai.busy && pending() !== undefined, run: () => { Ai.approveCommand(pending()); root.saved.t = Date.now(); } },
        { name: "S16 clear", wait: () => Date.now() - root.saved.t > 400, run: () => { check(Ai.isBusy(), "S16: the command runs"); Ai.clearMessages(); root.saved.t = Date.now(); } },
        { name: "S16 after", wait: () => !Ai.isBusy() && Date.now() - root.saved.t > 800, run: () => {
            check(!Ai.turnTainted && all().length === 0, "S16: the cleared chat stays empty and clean: " + Ai.turnTainted + " " + all().length);
        } },

        // SG: the legacy Gemini format. Two calls in one reply: the first is the one acted on, by name too
        { name: "SG send", run: () => { Ai.clearMessages(); Ai.currentModelId = "gem"; Ai.sendUserMessage("SG two"); } },
        { name: "SG pending", wait: () => !Ai.busy && pending() !== undefined, run: () => {
            const m = pending();
            check(m.functionCall.name === "run_shell_command" && m.functionName === "run_shell_command", "SG: the first call, by call and by name: " + m.functionCall.name + " / " + m.functionName);
            Ai.approveCommand(m);
        } },
        { name: "SG done", wait: () => idleWith("all done"), run: () => {
            // ... a search in search mode taints, and still does when that chat is loaded again (its queries are saved)
            Ai.clearMessages();
            Config.options.ai.tool = "search";
            Ai.sendUserMessage("SG search");
        } },
        { name: "SG searched", wait: () => idleWith("searched reply"), run: () => {
            check(Ai.turnTainted && Ai.turn.taintReasons.join() === "search", "SG: search mode taints: " + Ai.turn.taintReasons.join());
            Config.options.ai.tool = "functions";
            Ai.saveChat("searchchat");
            root.saved.t = Date.now();
        } },
        { name: "SG load", wait: () => Date.now() - root.saved.t > 700, run: () => {
            Ai.clearMessages();
            Ai.loadChat("searchchat");
            check(all().length === 2 && Ai.turnTainted && Ai.turn.taintReasons.join() === "loaded-chat", "SG: the searched chat, loaded again, is tainted: " + all().length + " " + Ai.turn.taintReasons.join());
            Ai.currentModelId = "test";
        } },

        // What the server was sent
        // L: a finished answer is linked to its question; the link ends with an edit, a deletion, another chat, and
        // when the answer is made again. Stopped, failed and cut replies are never linked
        { name: "L1 send", run: () => { Ai.clearMessages(); Ai.sendUserMessage("L1 plain"); } },
        { name: "L1 link", wait: () => idleWith("plain reply"), run: () => {
            const m = all();
            root.saved.link = Ai.answerLink(m[1]).link;
            check(root.saved.link !== null && Ai.linkValid(root.saved.link), "L1: a plain reply is linked to its question");
            check(root.saved.link.chat === Ai.chatToken && !JSON.stringify(root.saved.link).includes("plain reply"), "L1: the link names the chat by a token and holds no message text");
            check(root.saved.link.questionRev === 0 && root.saved.link.outcome === "complete", "L1: revisions start at 0, outcome complete");
            m[0].revision += 1; // what AiMessage.saveMessage does on an edit
            check(!Ai.linkValid(root.saved.link), "L1: editing the question ends the link");
            const again = Ai.answerLink(m[1]).link;
            check(again.questionRev === 1 && Ai.linkValid(again), "L1: a new link holds the new revision");
            m[1].revision += 1;
            check(!Ai.linkValid(again), "L1: editing the answer ends the link");
            root.saved.link = Ai.answerLink(m[1]).link;
            root.saved.turn = Ai.turnId;
            Ai.regenerate(1);
        } },
        { name: "L1 again", wait: () => idleWith("plain reply") && all().length === 2 && last().outcome === "complete", run: () => {
            const m = all();
            check(Ai.turnId !== root.saved.turn && m[0].turnId === Ai.turnId && m[1].turnId === Ai.turnId, "L1: asked again, question and new answer share the new turn");
            check(!Ai.linkValid(root.saved.link), "L1: the answer made again ends the old link, with the same text");
            root.saved.link = Ai.answerLink(m[1]).link;
            check(Ai.linkValid(root.saved.link), "L1: the new answer has a link of its own");
            Ai.saveChat("linktest");
            root.saved.t = Date.now();
        } },
        { name: "L2 load", wait: () => Date.now() - root.saved.t > 700, run: () => {
            Ai.loadChat("linktest");
            const m = all();
            check(m.length === 2 && m[0].part === "question" && m[1].part === "answer" && m[1].outcome === "complete" && m[0].revision === 1,
                "L2: the fields come back with a saved chat: " + m.map(x => x.part + ":" + x.outcome + ":" + x.revision).join());
            check(!Ai.linkValid(root.saved.link), "L2: a loaded chat is another chat: the old link is dead");
            const fresh = Ai.answerLink(m[1]);
            check(fresh.ok && Ai.linkValid(fresh.link), "L2: and it can be linked anew");
            Ai.removeMessage(0);
            check(!Ai.linkValid(fresh.link) && Ai.answerLink(all()[0]).why === "no-question", "L2: deleting the question ends it");
            Ai.clearMessages();
            Ai.sendUserMessage("L3 error");
        } },
        { name: "L3 error", wait: () => idleWith("quota used up"), run: () => {
            check(last().outcome === "error" && Ai.answerLink(last()).why === "not-complete", "L3: an error's text is not an answer: " + last().outcome);
            Ai.clearMessages();
            Ai.sendUserMessage("L4 cut");
        } },
        { name: "L4 cut", wait: () => idleWith("half a rep"), run: () => {
            check(last().done && last().outcome === "partial" && Ai.answerLink(last()).why === "not-complete", "L4: a stream that just ends is partial: " + last().outcome);
            Ai.clearMessages();
            Ai.sendUserMessage("L5 slow");
        } },
        { name: "L5 stop", wait: () => Ai.busy && last().content.includes("start"), run: () => {
            check(Ai.answerLink(last()).why === "not-done", "L5: a reply still coming is refused");
            Ai.stopTurn();
            const reply = all().filter(x => x.part === "answer")[0];
            check(reply.done && reply.outcome === "stopped" && Ai.answerLink(reply).why === "not-complete", "L5: a stopped reply is done, and never linked: " + reply.outcome);
        } },
        { name: "L5 idle", wait: () => !Ai.isBusy(), run: () => { Ai.clearMessages(); Ai.sendUserMessage("L6 length"); } },
        { name: "L6 length", wait: () => idleWith("cut by the provider"), run: () => {
            check(last().outcome === "partial" && Ai.answerLink(last()).why === "not-complete", "L6: a reply cut at the length limit is partial, [DONE] or not: " + last().outcome + " " + JSON.stringify(last().endReasons));
            Ai.clearMessages();
            Ai.sendUserMessage("L6 content_filter");
        } },
        { name: "L6 filter", wait: () => idleWith("cut by the provider"), run: () => {
            check(last().outcome === "partial" && !Ai.answerLink(last()).ok, "L6: a filtered reply is partial: " + last().outcome);
            const old = Ai.chatToken;
            Ai.clearMessages();
            check(typeof old === "string" && old !== "" && Ai.chatToken !== old, "L6: a cleared chat has a new token");
            Ai.sendUserMessage("L7 broken");
        } },
        { name: "L7 broken", wait: () => !Ai.busy && (last()?.done ?? false) && last().part === "answer", run: () => {
            check(last().outcome === "error" && !Ai.answerLink(last()).ok, "L7: a frame that cannot be read is not an answer, even before a clean stop: " + last().outcome + " " + JSON.stringify(last().content));
            Ai.clearMessages();
            Ai.sendUserMessage("L8 one");
        } },
        // L8: two turns; the second question is deleted and its answer made again. The new reply has no question
        // (never the first turn's), and the first turn's link is untouched
        { name: "L8 one", wait: () => idleWith("plain reply"), run: () => {
            root.saved.first = Ai.answerLink(all()[1]).link;
            Ai.sendUserMessage("L8 two");
        } },
        { name: "L8 two", wait: () => idleWith("plain reply") && all().length === 4, run: () => {
            Ai.removeMessage(2);
            Ai.regenerate(2);
        } },
        { name: "L8 again", wait: () => idleWith("plain reply") && all().length === 3 && last().outcome === "complete", run: () => {
            const m = all();
            check(Ai.answerLink(m[2]).why === "no-question", "L8: the answer made again after its question was deleted has no question: " + Ai.answerLink(m[2]).why);
            check(m[0].turnId === root.saved.first.turnId && Ai.linkValid(root.saved.first), "L8: the first turn's question and link are left alone");
            Ai.clearMessages();
            Ai.sendUserMessage("L9 think");
        } },
        { name: "L9 think", wait: () => !Ai.busy && (last()?.done ?? false) && last().part === "answer", run: () => {
            check(last().rawContent.includes("The user is asking") && last().outcome === "partial" && !Ai.answerLink(last()).ok,
                "L9: reasoning with no answer text is not a complete answer: " + last().outcome);
            Ai.clearMessages();
        } },

        // R: Review. Off by default; on, a linked answer can be previewed and its brief copied by a click of its
        // own. A chat that changed between the preview and the click copies nothing. The clipboard write is a
        // stand-in here (root.saved.clip), so the test never touches a real clipboard
        { name: "R send", run: () => {
            root.saved.clip = [];
            AssistantReview.writeClipboard = text => { root.saved.clip.push(text); };
            Ai.clearMessages();
            Ai.sendUserMessage("R1 plain");
        } },
        { name: "R off", wait: () => idleWith("plain reply"), run: () => {
            const m = all();
            check(Config.options.ai.review.enabled === false && !AssistantReview.canReview(Ai, m[1]) && AssistantReview.open(Ai, m[1]) === false
                && AssistantReview.preview === null, "R: off by default: no Review, and open() does nothing");
            Config.options.ai.review.enabled = true;
            check(AssistantReview.canReview(Ai, m[1]) && !AssistantReview.canReview(Ai, m[0]), "R: on: offered for the answer, not for the question");
            check(AssistantReview.open(Ai, m[1]) === true, "R: the preview opens");
            const p = AssistantReview.preview;
            check(p.action === "second-opinion" && p.text.includes("R1 plain") && !p.text.includes("plain reply"), "R: first view is the second opinion: the question, no answer");
            check(AssistantReview.copies === 0 && root.saved.clip.length === 0 && !AssistantReview.copied, "R: opening a preview copies nothing");
            AssistantReview.setAction("check-answer");
            const c = AssistantReview.preview;
            check(c.action === "check-answer" && c.text.includes("R1 plain") && c.text.includes("Answer to check (complete):") && c.text.includes("plain reply")
                && c.text !== p.text, "R: check this answer is another brief, with the whole answer");
            const at = m[1].content.indexOf("reply");
            AssistantReview.setRange(at, at + 5);
            const x = AssistantReview.preview;
            check(x.range.start === at && x.text.includes("an excerpt chosen by the user") && x.text.includes("```text\nreply\n```") && !x.text.includes("plain reply"),
                "R: a selection shares only that part");
            check(root.saved.clip.length === 0, "R: choosing and selecting copies nothing");
            check(AssistantReview.copy() === "copied" && AssistantReview.copied && AssistantReview.copies === 1 && root.saved.clip.length === 1
                && root.saved.clip[0] === x.text, "R: Copy review brief hands over exactly the previewed text, once");
            // The copied brief is now the selected one of the request list, under an id of its own; nothing started
            const planned = AssistantReview.planned, held = TeamController.snapshot();
            check(planned !== null && held.brief.id === planned.id && !held.brief.started && held.attempts.length === 0 && held.starts === 0, "R: the copied brief is the request list's selected brief; no review was started");
            check(AssistantReview.importReply("someone-else", "x").why === "stale-brief" && AssistantReview.importReply(planned.id, "a pasted reply").ok
                && TeamController.snapshot().imports.length === 1 && Ai.messageIDs.length === m.length && !Ai.busy, "R: a reply pasted for it is kept beside the chat, and the chat is untouched");
            root.saved.planned = planned;
            AssistantReview.setRange(0, 0);
            check(!AssistantReview.copied && AssistantReview.preview.range === null, "R: a changed preview no longer says Copied");
            // The answer is edited under the open preview: it closes, and a click that still arrives copies nothing
            const stale = AssistantReview.preview;
            m[1].content = "plain reply, edited";
            m[1].revision += 1;
            check(AssistantReview.preview === null && AssistantReview.closedWhy === "changed" && AssistantReview.closedAnswer === m[1], "R: an edit closes the preview and says so");
            check(AssistantReview.importReply(root.saved.planned.id, "late").why === "stale-brief" && TeamController.snapshot().imports.length === 1,
                "R: after the edit a reply for the old brief is refused");
            AssistantReview.preview = stale;
            check(AssistantReview.copy() === "changed" && AssistantReview.preview === null && root.saved.clip.length === 1, "R: a stale preview copies nothing");
            check(AssistantReview.open(Ai, m[1]) && AssistantReview.preview.text.includes("R1 plain"), "R: Review opens again on the edited chat");
            AssistantReview.setAction("check-answer");
            check(AssistantReview.preview.text.includes("plain reply, edited"), "R: and shows the text as it is now");
            // Turned off under an open preview
            Config.options.ai.review.enabled = false;
            check(AssistantReview.preview === null && AssistantReview.copy() === "refused" && root.saved.clip.length === 1, "R: turning the option off closes it");
            Config.options.ai.review.enabled = true;
            AssistantReview.open(Ai, m[1]);
            Ai.sendUserMessage("R2 next");
        } },
        { name: "R moved on", wait: () => idleWith("plain reply"), run: () => {
            check(AssistantReview.preview === null, "R: a new message closes the preview");
            const m = all();
            AssistantReview.open(Ai, m[1]);
            const kept = AssistantReview.preview;
            Ai.removeMessage(0);
            check(AssistantReview.preview === null && AssistantReview.closedWhy === "changed", "R: deleting the question closes it");
            AssistantReview.preview = kept;
            check(AssistantReview.copy() === "changed" && root.saved.clip.length === 1, "R: and nothing is copied for it");
            Ai.clearMessages();
            Ai.sendUserMessage("L6 length");
        } },
        { name: "R cut", wait: () => idleWith("cut by the provider"), run: () => {
            check(!AssistantReview.canReview(Ai, last()) && AssistantReview.open(Ai, last()) === false, "R: a cut reply is not offered for review");
            check(AssistantReview.copies === 1 && requestsSoFar().filter(l => l.includes("Answer to check") || l.includes("second opinion")).length === 0,
                "R: one copy in all, and no brief was ever sent to a model");
            Config.options.ai.review.enabled = false;
            Ai.clearMessages();
        } },

        { name: "isolated question", run: () => {
            Config.options.ai.review.enabled = true;
            TeamController.initialize();
            Ai.sendUserMessage("isolation question");
        } },
        { name: "isolated review", wait: () => idleWith("plain reply") && TeamController.cleanup === "ready", run: () => {
            const req = { action: "second-opinion", destination: TeamController.httpProfile().model,
                question: all()[0].content, answer: last().content, link: Ai.answerLink(last()).link };
            const p = TeamController.planHttp(Ai, req, () => Object.assign(TeamController.httpProfile(),
                { key: "fake-test-key", revision: 1 }));
            root.saved.single = [Ai.messageIDs.join(), Ai.turnId, Ai.currentModelId, Ai.busy].join("|");
            check(p.ok && TeamController.startHttp(p.id, req).ok, "isolated review starts");
        } },
        { name: "concurrent Single", wait: () => TeamController.snapshot().attempts[0]?.text === "review-only", run: () => {
            check(root.saved.single === [Ai.messageIDs.join(), Ai.turnId, Ai.currentModelId, Ai.busy].join("|"),
                "review leaves Single idle and unchanged");
            check(Ai.sendUserMessage("L5 slow"), "Single can send during review");
        } },
        { name: "independent stop", wait: () => Ai.busy && last()?.content === "start", run: () => {
            const row = TeamController.snapshot().attempts[0];
            check(!row.ended && TeamController.cancel(row.attempt).ok && Ai.busy, "review Stop leaves Single running");
        } },
        { name: "isolated cleanup", wait: () => !TeamController.round, run: () => {
            check(Ai.busy && all().every(m => !m.content.includes("review-only")) &&
                !requestsSoFar().some(l => l.includes("review-only") || l.includes("second opinion")),
                "no review text in Single or its requests");
            Ai.stopTurn();
            Config.options.ai.review.enabled = false;
        } },
        { name: "finish independent stop", wait: () => !Ai.busy, run: () => Ai.clearMessages() },

        { name: "requests", run: () => {
            const logged = requestsSoFar().map(line => JSON.parse(line));
            const sent = logged.filter(r => Array.isArray(r.messages)), gem = logged.filter(r => Array.isArray(r.contents));
            const first = sent[0], second = sent[1];
            check(first.stream === true && first.stream_options?.include_usage === true, "requests: usage is asked for");
            check(first.tools.map(t => t.function.name).join() === "get_shell_config,set_shell_config,run_shell_command,save_note", "requests: the tools: " + first.tools.map(t => t.function.name).join());
            check(first.messages[0].role === "system" && first.messages[0].content.startsWith("SYS app=FakeAppidb distro=TestOS\n\n## This desktop\n"), "requests: the system prompt, with the window class cleaned");
            const tool = second.messages[second.messages.length - 1], asked = second.messages[second.messages.length - 2];
            check(asked.role === "assistant" && asked.tool_calls?.[0]?.id === "call_stub1" && asked.tool_calls[0].function.arguments === '{"command":"uname -m"}', "requests: the call is sent back as it was made");
            check(tool.role === "tool" && tool.tool_call_id === "call_stub1" && tool.content.includes("exited with code 0"), "requests: the result answers it by id: " + JSON.stringify(tool));
            check(!sent.some(r => r.messages.some(m => String(m.content).includes("too early") || String(m.content).includes("still working"))), "requests: interface messages and refused input are never sent");
            const loaded = sent.filter(r => r.messages[r.messages.length - 1].content === "S10 loaded")[0].messages;
            check(loaded.map(m => m.role).join() === "system,user,assistant,tool,assistant,user,assistant,tool,user", "requests: a loaded chat's calls and results: " + loaded.map(m => m.role).join());
            check(loaded[2].tool_calls[0].id === loaded[3].tool_call_id && loaded[6].tool_calls[0].id === loaded[7].tool_call_id && loaded[7].content === "Command rejected by user"
                  && loaded[6].tool_calls[0].function.arguments === '{"command":"uname -r"}', "requests: ... pair up by id, with their arguments");
            const local = sent.filter(r => r.messages[r.messages.length - 1].content === "S11 ollama")[0];
            const localOff = sent.filter(r => r.messages[r.messages.length - 1].content === "S11 none")[0];
            check(localOff.model === "stubby:2b" && localOff.tools === undefined, "requests: no tools while they are off");
            check(local.model === "stubby:2b" && local.tools.length === 4, "requests: the local model with the tools capability is sent the tools");
            const stopped = sent.filter(r => r.messages.some(m => m.content === "S4 slow"));
            const fresh = sent.find(r => r.messages.some(m => m.content === "S4 new chat"));
            check(stopped.length === 2 && stopped[1].messages.some(m => m.role === "assistant" && m.content === "start")
                && stopped[1].messages.some(m => m.content === "S4 same chat"), "S4: only the explicit follow-up sends partial output");
            check(fresh?.messages.length === 2 && fresh.messages[0].role === "system", "S4: new chat sends no partial output");
            const afterStop = sent.filter(r => r.messages.some(m => m.content === "S8 after Stop"));
            check(afterStop.length === 1, "S8 Stop: only the follow-up request, got " + afterStop.length);
            const noted = sent.filter(r => r.messages.some(m => m.content === "S8 again"))[0];
            check(noted.messages[0].content.includes("## Notes the user saved") && /- \d{4}-\d{2}-\d{2}: likes Helix/.test(noted.messages[0].content), "requests: the saved note is in the next chat's prompt");
            const follow = gem.filter(r => r.contents.some(c => c.parts?.[0]?.functionResponse))[0];
            const n = follow?.contents.length ?? 0;
            check(n >= 2 && follow.contents[n - 2].parts[0].functionCall?.name === "run_shell_command" && follow.contents[n - 1].parts[0].functionResponse?.name === "run_shell_command",
                  "requests: Gemini: the call and its result are paired by the first call's name: " + JSON.stringify(follow?.contents.slice(-2)));
        } },
    ]

    Process {
        id: shellCmd
        property string out: ""
        property bool ended: false
        stdout: StdioCollector { onStreamFinished: shellCmd.out = text }
        onExited: Qt.callLater(() => shellCmd.ended = true) // after the output is in
    }

    Component {
        id: requestLog
        FileView {
            path: Quickshell.env("STUB_LOG")
            blockLoading: true
            printErrors: false
        }
    }

    Timer {
        interval: 50
        repeat: true
        running: true
        onTriggered: {
            if (root.at >= root.plan.length) {
                running = false;
                console.log("LOOP DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            const step = root.plan[root.at];
            let ready = true;
            try {
                ready = step.wait ? step.wait() : true;
            } catch (e) {
                root.check(false, step.name + ": wait threw " + e);
                root.at = root.plan.length;
                return;
            }
            if (!ready) {
                if (Date.now() - root.since > (step.timeout ?? 8000)) {
                    root.check(false, step.name + ": timed out; busy=" + Ai.busy + " last=" + JSON.stringify(root.last()?.content));
                    root.at = root.plan.length;
                }
                return;
            }
            try {
                step.run();
            } catch (e) {
                root.check(false, step.name + ": threw " + e);
            }
            root.at += 1;
            root.since = Date.now();
        }
    }
}
