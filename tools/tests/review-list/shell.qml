// caelestia4: the Assistant's two pages, for real: SidebarLeftContent.qml and ReviewList.qml with the real
// TeamController. Two view items stand for the drawer and the detached window (or two monitors). The chat page is
// a stub that counts what making it does (services/Probe.qml). Prints PASS/FAIL lines and "LIST DONE fails=N".
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.caelestia.assistant
import qs.services
import qs.services.team

ShellRoot {
    id: root

    property int fails: 0
    property int step: 0
    property var mark: ({})
    function check(ok, what) { console.log((ok ? "PASS " : "FAIL ") + what); if (!ok) root.fails += 1; }

    // Every item under `item` (visible or not) whose objectName is `name`
    function all(item, name) {
        let out = [];
        if (!item) return out;
        if (item.objectName === name) out.push(item);
        for (const child of item.children ?? []) out = out.concat(all(child, name));
        // a Loader's and a Flickable's content are not among their children
        if (item.item && (item.children ?? []).indexOf(item.item) < 0) out = out.concat(all(item.item, name));
        if (item.contentItem && (item.children ?? []).indexOf(item.contentItem) < 0) out = out.concat(all(item.contentItem, name));
        return out;
    }
    function shown(item, name) { return all(item, name).filter(i => i.visible); }
    function texts(item, name) { return all(item, name).map(i => i.text); }
    // For a step's wait, when its first check is of something that comes a moment later: it goes on once that is so, or
    // after some 10 s, and then the check fails by its name
    function settled(so) { return so || ticker.waited >= 200; }
    function focusBack() { return !root.mark.focusWorks || root.mark.back.inputField.activeFocus; }
    function tabsLaidOut() {
        const entry = root.shown(drawer.item, "teamEntry")[0], tabs = root.shown(drawer.item, "assistantTabs")[0];
        return entry.width >= entry.implicitWidth && entry.x >= 0 && entry.x + entry.width <= entry.parent.width
            && tabs.width === tabs.parent.width && (entry.y + entry.height <= tabs.y || tabs.y + tabs.height <= entry.y);
    }

    // A chat with no way to send: all the controller needs of one
    QtObject {
        id: chat
        property string chatToken: "first"
        function linkValid(link) { return link.chat === chatToken && link.answerRev === chat.answerRev; }
        property int answerRev: 0
    }
    function request(question) {
        return { action: "second-opinion", destination: "clipboard", question: question ?? "Question",
            link: { source: "builtin", chat: chat.chatToken, questionId: "q", answerId: "a",
                turnId: "t", questionRev: 0, answerRev: chat.answerRev, outcome: "complete" } };
    }
    function copyBrief(question) { // what AssistantReview.copy() leaves behind, without a clipboard
        const r = root.request(question), p = TeamController.plan(chat, r);
        AssistantReview.planned = p.ok ? { "id": p.id, "request": r } : null;
        return p;
    }

    // The drawer in a window of its own, so keyboard focus is real (who holds it, where a key goes)
    Window {
        id: win
        width: 420; height: 900; visible: true
        Loader { id: drawer; anchors.fill: parent; active: false; sourceComponent: SidebarLeftContent { scopeRoot: root } }
    }
    function key(k) { // a key press to whatever holds the keyboard in the drawer's window, as the window would send it
        const to = win.activeFocusItem;
        if (to) keySender.send(to, k);
        return to;
    }
    QtObject {
        id: keySender
        function send(to, k) { if (to.objectName === "stubChatInput" && k === "return") Probe.submits += 1; else if (typeof to.insert === "function" && k !== "return") to.insert(to.cursorPosition, k); }
    }
    Item {
        width: 420; height: 900
        Loader { id: detached; anchors.fill: parent; active: false; sourceComponent: SidebarLeftContent { scopeRoot: root } }
    }
    readonly property var snap: TeamController.changes >= 0 ? TeamController.snapshot() : null
    Component.onCompleted: {
        // The startup expiry waits for the config file (Config.ready), so it sweeps by the user's Keep room logs for,
        // not the default 7 days
        TeamController.initialize();
        const before = TeamController.historyLoad, waited = TeamController.historyWaits;
        Config.ready = true;
        root.check(waited && !TeamController.historyWaits && TeamController.historyLoad === before + 1,
            "the startup expiry waits until the config is loaded, then runs once");
    }

    // Only the fixture's fake helper reads this marker.
    Process {
        id: marker
        property bool failCleanup: false
        command: [failCleanup ? "touch" : "unlink", Quickshell.env("XDG_RUNTIME_DIR") + "/unconfirmed"]
        onExited: code => root.check(code === 0, "fixture changed cleanup outcome")
    }
    // The fixture's own look at the rooms folder (and its mode), to make the command refuse
    Process {
        id: roomsCmd
        property var argv: []
        property string out: ""
        command: argv
        stdout: StdioCollector { onStreamFinished: roomsCmd.out = text }
    }
    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string rooms: Quickshell.env("XDG_STATE_HOME") + "/caelestia4/rooms"
    function sh(script, a, b, c) {
        roomsCmd.out = "";
        roomsCmd.argv = ["bash", "-c", script, "bash", a ?? "", b ?? "", c ?? ""];
        roomsCmd.running = true;
    }
    // Answer both waiting requests, one Allow and one Deny; on a refusal, say what the controller held
    function answerBoth(what) {
        const c = root.snap.cards, r1 = TeamController.decide(c[0], "allow"), r2 = TeamController.decide(c[1], "deny");
        if (!r1.ok || !r2.ok)
            console.log("answerBoth: " + JSON.stringify([r1, r2, c, TeamController.workers.map(w => [w.attempt, w.decision, w.phase, w.retiring, w.cleanup, w.generation]),
                TeamController.round ? [TeamController.round.ready, TeamController.round.pending] : null, TeamController.cleanup]));
        root.check(r1.ok && r2.ok, what);
    }
    function startRound() {
        const p = root.copyBrief();
        root.check(p.ok && TeamController.start(p.id, AssistantReview.planned.request).ok, "fresh explicit pair");
    }
    function checkViews(status) {
        for (const view of [drawer.item, detached.item]) {
            const lines = root.texts(view, "reviewAttempt");
            root.check(lines.length === 2 && lines.every(t => t.includes(status))
                && root.shown(view, "reviewCard").length === 0 && root.shown(view, "reviewStop").length === 0
                && root.shown(view, "reviewPost").length === 0, "both attempts show " + status + " without a card, Stop button or late post");
        }
    }

    property var copies: []
    readonly property var room: TeamController.nativeRoom
    property string first: ""
    property string made: ""
    property string said: ""
    property string heldSkip: ""
    property bool replaced: false
    function allTexts(item) {
        let out = [];
        if (!item) return out;
        if (item.visible !== false && typeof item.text === "string") out.push(item.text);
        for (const child of item.children ?? []) out = out.concat(texts(child));
        if (item.contentItem && (item.children ?? []).indexOf(item.contentItem) < 0) out = out.concat(texts(item.contentItem));
        return out;
    }
    property string expected: ""
    readonly property var steps: [
        // 0. Nothing has run and only the chat tab is on: the Team entry leads to the list and the rooms, and back
        { wait: () => root.snap.cleanup === "ready", run: () => {
            drawer.active = true;
            const entry = root.all(drawer.item, "teamEntry")[0], chatItem = root.all(drawer.item, "stubAiChat")[0];
            const starts = root.snap.starts;
            root.check(TeamController.page === "chat" && entry.visible && entry.activeFocusOnTab && root.shown(drawer.item, "assistantTabs").length === 0
                && root.snap.attempts.length === 0 && root.snap.cards.length === 0, "idle, with a single tab: the Team entry is shown and can be reached by keyboard");
            chatItem.draft = "half a\nquestion";
            entry.clicked();
            root.check(TeamController.page === "reviews" && root.shown(drawer.item, "reviewListBack").length === 1 && root.shown(drawer.item, "nativeList").length === 1
                && !entry.visible, "a click opens the review requests, with the shared rooms within reach");
            root.check(root.snap.starts === starts && root.snap.attempts.length === 0 && !TeamController.round && Probe.submits === 0 && root.copies.length === 0,
                "it starts, sends and copies nothing");
            root.shown(drawer.item, "reviewListBack")[0].clicked();
            const back = root.all(drawer.item, "stubAiChat");
            root.check(entry.visible && back.length === 1 && back[0] === chatItem && chatItem.draft === "half a\nquestion" && Probe.chats === 1 && Probe.destroyed === 0,
                "back in the chat: the same page with the same draft, and the entry again");
            Config.options.policies.ai = 2;
            root.check(entry.visible, "local-only AI keeps the entry");
            Config.options.policies.ai = 1;
            Config.options.ai.review.enabled = false;
            root.check(!entry.visible && !entry.activeFocusOnTab, "Review off: no entry");
            entry.clicked();
            root.check(TeamController.page === "chat" && chatItem.draft === "half a\nquestion", "and a late click on it opens nothing");
            Config.options.ai.review.enabled = true;
            root.check(entry.visible, "Review on again: the entry is back");
            drawer.active = false;
        } },
        // The steps below count from a shell whose chat page was never made
        // (the page is made without a parent, so it may go only when garbage is collected)
        { wait: () => { gc(); return Probe.destroyed === 1 && root.snap.cleanup === "ready"; }, run: () => {
            Probe.chats = 0;
            Probe.agentStarts = 0;
            Probe.destroyed = 0;
        } },
        // 1. A cold open on the list, with a hand-off staged, a dictated text waiting and two requests open
        { wait: () => root.snap.cleanup === "ready", run: () => {
            Probe.handoff = "CLIP-7";
            Probe.transcript = "VOICE-7";
            const p = root.copyBrief();
            root.check(p.ok && TeamController.start(p.id, AssistantReview.planned.request).ok, "two simulated reviews started");
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            root.check(TeamController.showReviews() && TeamController.page === "reviews", "the page is set before anything is shown");
            drawer.active = true;
            root.check(Probe.chats === 0 && Probe.agentStarts === 0 && Probe.handoff === "CLIP-7" && Probe.transcript === "VOICE-7",
                "opening on the list makes no chat page: no agent start, the hand-off and the dictated text stay");
            root.check(root.shown(drawer.item, "reviewCard").length === 2 && root.all(drawer.item, "stubAiChat").length === 0, "both requests are listed");
            // The log line names ai.review.keepDays, clamped to team-room.py's 1-30 as TeamController passes it
            const logLine = () => root.all(drawer.item, "reviewLogLine")[0]?.text ?? "";
            const days = [];
            for (const [set, want] of [[7, "for 7 days "], [1, "for 1 day "], [99, "for 30 days "], [0, "for 1 day "]]) {
                Config.options.ai.review.keepDays = set;
                days.push(logLine().includes(want) && TeamController.daysArgs.join(" ") === "--days " + (set > 30 ? 30 : set < 1 ? 1 : set));
            }
            Config.options.ai.review.keepDays = 7;
            root.check(days.every(d => d), "the log line and team-room.py's --days follow Keep room logs for (7, 1, 99 → 30, 0 → 1)");
            root.check(root.texts(drawer.item, "reviewCardAction").every(t => t === "read-brief")
                && root.shown(drawer.item, "reviewCardAnswer").map(b => b.text).join() === "Allow,Deny,Allow,Deny", "each with its exact action and its own answers");
            // closed and opened again, and the detached window beside it: still no chat page
            drawer.active = false;
            drawer.active = true;
            detached.active = true;
            root.check(Probe.chats === 0 && Probe.handoff === "CLIP-7" && Probe.transcript === "VOICE-7"
                && root.shown(drawer.item, "reviewCard").length === 2 && root.shown(detached.item, "reviewCard").length === 2,
                "closed, reopened and shown in a second view: the same two requests, still no chat page");
            // Looking answered nothing
            root.check(root.snap.cards.length === 2 && root.snap.attempts.every(a => a.answer === "" && a.ended === ""), "viewing answered nothing and stopped nothing");
            // 2. One click on one answer of one request
            const cards = root.shown(drawer.item, "reviewCard");
            root.mark.b = root.snap.cards[1];
            const deny = root.all(cards[1], "reviewCardAnswer").filter(b => b.text === "Deny")[0];
            deny.clicked();
            root.check(root.snap.cards.length === 1 && root.snap.cards[0].decision !== root.mark.b.decision
                && root.snap.attempts[1].answer === "deny" && root.snap.attempts[0].answer === "",
                "a click on the second request's Deny answers that request only");
            root.check(root.shown(drawer.item, "reviewCard").length === 1 && root.shown(detached.item, "reviewCard").length === 1, "and it is gone from both views");
            // the other view still holds the old card: its click is refused, in words, and nothing else changes
            const list = root.all(detached.item, "reviewListLoader")[0].item.children[0];
            list.answer(root.mark.b, "allow");
            root.check(list.notice !== "" && root.shown(detached.item, "reviewListNotice").length === 1 && root.snap.cards.length === 1
                && root.snap.attempts[1].answer === "deny", "a click on a request already answered is refused in words");
            detached.active = false;
        } },
        // 3. The first visit to the chat makes the chat page, once; going to the list and back keeps it
        { wait: () => root.snap.attempts[1].ended === "finished", run: () => {
            root.check(root.texts(drawer.item, "reviewPost").join() === "Simulated reply from fake-b." && root.texts(drawer.item, "reviewAttempt").length === 2, "the reviewer's post and both reviews' states are shown");
            root.all(drawer.item, "reviewListBack")[0].clicked();
            const made = root.all(drawer.item, "stubAiChat");
            root.check(TeamController.page === "chat" && Probe.chats === 1 && made.length === 1 && made[0].draft === "CLIP-7VOICE-7"
                && Probe.handoff === "" && Probe.transcript === "", "Back to chat makes the chat page once; it takes the hand-off and the dictated text once");
            root.check(root.all(drawer.item, "reviewListLoader")[0].item === null, "the list is gone while the chat is shown");
            root.mark.chatItem = made[0];
            win.requestActivate();
            made[0].forceActiveFocus();
            root.mark.focusWorks = win.active && made[0].inputField.activeFocus;
            root.check(root.mark.focusWorks, "the test window is active and the chat input holds the keyboard (the focus checks below are real)");
            made[0].draft = "line one\nline two";
            made[0].turn = "turn-7";
            made[0].reasons = ["clipboard", "crash-log"];
            Probe.recording = true;
            TeamController.showReviews();
            const kept = root.all(drawer.item, "stubAiChat");
            root.check(Probe.chats === 1 && Probe.destroyed === 0 && Probe.dictationCancels === 0 && kept.length === 1 && kept[0] === root.mark.chatItem
                && !root.all(drawer.item, "chatPagesLoader")[0].visible && root.shown(drawer.item, "reviewCard").length === 1,
                "going to the list keeps the chat page alive and hidden: nothing destroyed, the dictation not cancelled");
            kept[0].turn = "turn-7+delta"; // the turn goes on out of sight
            // The hidden chat holds no keyboard: a key goes nowhere near its input, and Enter sends nothing
            const loader = root.all(drawer.item, "chatPagesLoader")[0];
            root.check(!loader.enabled && !kept[0].inputField.activeFocus && win.activeFocusItem !== kept[0].inputField,
                "the hidden chat input does not hold the keyboard");
            root.key("x"); root.key("return");
            root.check(kept[0].draft === "line one\nline two" && Probe.submits === 0, "a key and Enter on the list do not reach the hidden draft");
            // a dictated text arrives late, while the import box has the keyboard
            const ibox = root.all(drawer.item, "reviewImportBox")[0];
            ibox.forceActiveFocus();
            kept[0].insertDictation(" LATE");
            root.check(kept[0].draft.includes("LATE") && !kept[0].inputField.activeFocus && (!root.mark.focusWorks || ibox.activeFocus),
                "a late dictated text lands in the hidden draft and leaves the keyboard on the import box");
            root.key("return");
            root.check(Probe.submits === 0, "Enter after it still sends nothing");
            kept[0].draft = "line one\nline two";
            TeamController.showChat();
            const back = root.all(drawer.item, "stubAiChat")[0];
            root.check(back === root.mark.chatItem && back.draft === "line one\nline two" && back.turn === "turn-7+delta" && back.reasons.join() === "clipboard,crash-log"
                && Probe.chats === 1 && Probe.agentStarts === 1 && root.all(drawer.item, "chatPagesLoader")[0].visible,
                "back in the chat: the same page, the same draft, turn and hand-off reasons");
            root.mark.back = back;
            Probe.recording = false;
        } },
        // (the keyboard moves a moment after the page does)
        { wait: () => settled(focusBack()), run: () => {
            root.check(focusBack(), "back in the chat the input has the keyboard again");
            // 4. A reply pasted for the copied brief
            TeamController.showReviews();
            const box = root.all(drawer.item, "reviewImportBox")[0], button = root.all(drawer.item, "reviewImportButton")[0];
            root.check(box.visible && button.disabled, "the copied brief offers an import, with nothing to import yet");
            box.text = "/agent demo\nreply-A";
            root.check(root.snap.imports.length === 0 && !button.disabled, "pasting stores nothing");
            button.clicked();
            root.check(root.snap.imports.length === 1 && root.snap.imports[0].text === "/agent demo\nreply-A" && root.snap.imports[0].source === "user-supplied"
                && root.snap.imports[0].briefId === AssistantReview.planned.id && box.text === "", "Import keeps the text once, for that brief, marked user-supplied");
            root.check(root.texts(drawer.item, "reviewImportLabel").join() === "Pasted by you. Not checked." && root.texts(drawer.item, "reviewImport").join() === "/agent demo\nreply-A"
                && Probe.chats === 1 && root.snap.attempts.every(a => !a.passed || a.reply === "complete"), "it is shown as pasted by the user, as plain text; nothing ran");
            // the brief changes under the form
            box.text = "reply for the first brief";
            const first = AssistantReview.planned.id;
            root.copyBrief("Another question");
            button.clicked();
            root.check(AssistantReview.planned.id !== first && root.snap.imports.length === 1 && root.snap.imports[0].briefId === first && root.all(drawer.item, "reviewListLoader")[0].item.children[0].notice !== "",
                "text pasted for one brief is not attached to the brief selected later; the earlier reply stays with its own brief");
            box.text = "";
            // stale context, one change at a time, straight at the controller
            const id = AssistantReview.planned.id, req = AssistantReview.planned.request;
            root.check(TeamController.importReply(id, req, "ok").ok && root.snap.imports.length === 2 && root.snap.imports[1].briefId === id, "a current import is taken, for the brief it names");
            chat.answerRev = 1; // the answer was edited: the link no longer holds
            root.check(TeamController.importReply(id, req, "late").why === "stale-brief", "refused after the answer changed");
            chat.answerRev = 0;
            Config.options.policies.ai = 2; // a setting moved: another policy revision
            root.check(TeamController.importReply(id, req, "late").ok === false, "refused after the policy revision moved");
            const again = root.copyBrief("Third question");
            const n = TeamController.importChars;
            root.check(TeamController.importReply(again.id, AssistantReview.planned.request, "x".repeat(n)).ok
                && TeamController.importReply(again.id, AssistantReview.planned.request, "x".repeat(n + 1)).why === "too-long"
                && TeamController.importReply(again.id, AssistantReview.planned.request, "  \n").why === "empty", "the size bound holds at the controller: N is kept, N+1 refused, blank refused");
            chat.chatToken = "second"; // a new chat
            root.check(root.snap.imports.length === 0 && root.snap.brief === null && TeamController.importReply(again.id, AssistantReview.planned.request, "late").ok === false
                && !root.all(drawer.item, "reviewImportBox")[0].visible, "a new chat drops the brief and its replies, and the form goes");
            // 5. Review off: no list, no way back to it
            Config.options.ai.review.enabled = false;
            root.check(TeamController.page === "chat" && root.all(drawer.item, "reviewListLoader")[0].item === null && !TeamController.showReviews()
                && root.shown(drawer.item, "reviewCard").length === 0 && Probe.chats === 1, "Review off: the list is gone, the chat is back, and the list cannot be opened");
        } },
        { wait: () => root.snap.cleanup === "ready", run: () => {
            Config.options.ai.review.enabled = true;
            TeamController.showReviews();
            detached.active = true;
            root.startRound();
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            const stop = root.shown(drawer.item, "reviewStop");
            const saved = root.snap.cards[0];
            root.check(stop.length === 2 && stop[0].activeFocusOnTab, "each review has a keyboard-accessible Stop");
            stop[0].clicked();
            root.check(!TeamController.decide(saved, "allow").ok && root.snap.cards.length === 1
                && root.shown(detached.item, "reviewStop").length === 1
                && root.texts(detached.item, "reviewAttempt")[0].includes("Stopping"), "Stop seals one participant immediately in both views");
            root.check(TeamController.decide(root.snap.cards[0], "deny").ok, "the other review can answer");
        } },
        { wait: () => root.snap.cleanup === "ready" && root.snap.room.length === 1, run: () => {
            root.check(root.texts(drawer.item, "reviewAttempt")[0].includes("Stopped") && root.snap.room[0].text === "Simulated reply from fake-b.",
                "the stop is verified and the sibling finishes");
        } },
        // The room's log in the list: where it is kept, stored once, and the user's own delete, in both views
        { wait: () => root.snap.room.every(p => p.stored !== "pending"), run: () => {
            root.mark.logId = root.snap.log.id;
            root.check(root.snap.room[0].stored === "stored" && root.shown(drawer.item, "reviewLogLine").length === 1
                && root.shown(detached.item, "reviewLogDelete").length === 1 && root.shown(drawer.item, "reviewPostStored").length === 0
                && root.shown(drawer.item, "reviewLogDelete")[0].activeFocusOnTab, "the stored post has a kept-for line and a keyboard-accessible Delete in both views");
            root.check(!TeamController.deleteRoom("f".repeat(32)).ok && !TeamController.deleteRoom("").ok && root.snap.room.length === 1, "a log this view does not show cannot be deleted");
            root.shown(detached.item, "reviewLogDelete")[0].clicked();
        } },
        { wait: () => root.snap.room.length === 0, run: () => {
            root.check(root.shown(drawer.item, "reviewPost").length === 0 && root.shown(detached.item, "reviewPost").length === 0
                && root.shown(drawer.item, "reviewLogDelete").length === 0 && root.snap.log.id === "", "Delete this log empties both views");
            roomsCmd.argv = ["bash", "-c", 'ls "$1" | grep -c "$2"; ls "$1" | grep -c jsonl; chmod 750 "$1"', "bash", Quickshell.env("XDG_STATE_HOME") + "/caelestia4/rooms", root.mark.logId];
            roomsCmd.running = true;
        } },
        // The command now refuses (its folder is readable by the group): the review runs all the same
        { wait: () => !roomsCmd.running, run: () => {
            root.check(roomsCmd.out.trim().split("\n")[0] === "0", "the log file is gone from the disk");
            root.mark.count = roomsCmd.out.trim().split("\n")[1];
            chat.chatToken = "unstored";
            root.startRound();
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            root.answerBoth("a review runs while the log cannot be written");
        } },
        { wait: () => root.snap.room.length === 2 && root.snap.cleanup === "ready", run: () => {
            root.check(root.snap.room.every(p => p.stored === "not-stored") && root.snap.log.state === "failed"
                && root.texts(drawer.item, "reviewPostStored").join() === "not stored,not stored" && root.shown(drawer.item, "reviewLogDelete").length === 0,
                "both posts are shown and marked not stored; there is no log to delete");
            root.mark.before = roomsCmd.out;
            roomsCmd.argv = ["bash", "-c", 'chmod 700 "$1"; ls "$1" | grep -c jsonl', "bash", Quickshell.env("XDG_STATE_HOME") + "/caelestia4/rooms"];
            roomsCmd.running = true;
        } },
        { wait: () => !roomsCmd.running, run: () => {
            root.check(roomsCmd.out.trim() === root.mark.count, "nothing was written while the folder was refused");
            // ---- the command answers late: a round finishes before its log exists
            chat.chatToken = "held";
            root.sh('touch "$1/room-hold"', root.run);
        } },
        { wait: () => !roomsCmd.running, run: () => root.startRound() },
        { wait: () => root.snap.cards.length === 2, run: () => {
            root.answerBoth("a round runs while its log is still being made");
        } },
        { wait: () => root.snap.room.length === 2 && root.snap.cleanup === "ready", run: () => {
            root.check(root.snap.room.every(p => p.stored === "pending") && root.snap.log.state === "opening" && root.shown(drawer.item, "reviewLogDelete").length === 0,
                "both replies came first: they wait for the log, and there is nothing to delete yet");
            root.sh('rm "$1/room-hold"', root.run);
        } },
        { wait: () => root.snap.room.every(p => p.stored !== "pending"), run: () => {
            root.mark.a = root.snap.log.id;
            root.check(root.snap.room.map(p => p.stored + ":" + p.sender).join() === "stored:fake-a,stored:fake-b" && root.snap.log.state === "open",
                "once the log exists both are stored, in the order they were made");
            root.sh('grep -c Simulated "$2/$3.jsonl"; touch "$1/room-hold"', root.run, root.rooms, root.mark.a);
        } },
        // ---- a delete that answers late, with a new round and its posts in between
        { wait: () => !roomsCmd.running, run: () => {
            root.check(roomsCmd.out.trim() === "2", "the file has exactly those two posts");
            root.mark.button = root.shown(drawer.item, "reviewLogDelete")[0];
            root.mark.button.clicked();
            root.startRound();
            root.check(root.snap.log.id === "" && root.snap.log.state === "opening" && root.snap.room.length === 2, "the delete is on its way; a new round gets a new log");
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            root.answerBoth("the new round runs");
        } },
        { wait: () => root.snap.room.length === 4 && root.snap.cleanup === "ready", run: () => root.sh('rm "$1/room-hold"', root.run) },
        { wait: () => root.snap.room.length === 2 && root.snap.room.every(p => p.stored !== "pending"), run: () => {
            root.check(root.snap.room.every(p => p.stored === "stored") && root.snap.log.id !== root.mark.a && root.snap.log.id !== "" && root.snap.undeleted.length === 0,
                "the delete took the old log's posts only; the new round's two posts are kept and stored in the new log");
            root.check(!TeamController.deleteRoom(root.mark.a).ok, "the deleted log cannot be named again");
            root.sh('ls "$2" | grep -c "$3"; cat "$2"/*.jsonl | grep -c Simulated; touch "$1/room-hold"', root.run, root.rooms, root.mark.a);
        } },
        // ---- a round whose log is made late, after the policy changed: its posts are not written
        { wait: () => !roomsCmd.running, run: () => {
            root.check(roomsCmd.out.trim().split("\n")[0] === "0", "the old log's file is gone");
            root.mark.posts = roomsCmd.out.trim().split("\n")[1];
            chat.chatToken = "revoked";
            root.startRound();
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            root.answerBoth("the round runs");
        } },
        { wait: () => root.snap.room.length === 2 && root.snap.cleanup === "ready", run: () => {
            root.check(root.snap.room.every(p => p.stored === "pending"), "two finished replies wait for their log");
            // a setting moved: another policy revision, Review still allowed
            root.mark.ai = Config.options.policies.ai;
            Config.options.policies.ai = root.mark.ai === 1 ? 2 : 1;
            root.sh('rm "$1/room-hold"', root.run);
        } },
        { wait: () => root.snap.room.every(p => p.stored !== "pending") && root.snap.log.state !== "opening" && !roomsCmd.running, run: () => {
            root.check(root.snap.room.length === 2 && root.snap.room.every(p => p.stored === "not-stored")
                && root.texts(drawer.item, "reviewPostStored").join() === "not stored,not stored", "after the policy changed the waiting posts are not written, and the list says so");
            Config.options.policies.ai = root.mark.ai;
            root.sh('cat "$2"/*.jsonl | grep -c Simulated', root.run, root.rooms);
        } },
        // ---- a delete whose answer never comes
        { wait: () => !roomsCmd.running && root.snap.cleanup === "ready", run: () => {
            root.check(roomsCmd.out.trim() === root.mark.posts, "no post reached the disk");
            root.mark.b = root.snap.log.id;
            root.sh('touch "$1/room-hang"', root.run);
        } },
        { wait: () => !roomsCmd.running, run: () => {
            root.mark.t = Date.now();
            root.shown(drawer.item, "reviewLogDelete")[0].clicked();
            TeamController.panic(); // the emergency stop does not wait for the log command
            root.check(Date.now() - root.mark.t < 500 && root.snap.undeleted.length === 0, "a jammed log command holds up neither the click nor the emergency stop");
        } },
        { wait: () => root.snap.undeleted.length === 1, run: () => {
            const list = root.all(drawer.item, "reviewListLoader")[0].item.children[0];
            root.check(root.snap.undeleted[0] === root.mark.b && Date.now() - root.mark.t < 12000 && list.notice.includes("may not have been deleted")
                && root.shown(drawer.item, "reviewLogDelete").length === 1 && root.shown(detached.item, "reviewLogDelete").length === 1,
                "no answer in time: the list says the log may still be there and keeps a Delete for it");
            root.sh('rm "$1/room-hang"', root.run);
        } },
        { wait: () => !roomsCmd.running, run: () => root.shown(detached.item, "reviewLogDelete")[0].clicked() },
        { wait: () => root.snap.undeleted.length === 0, run: () => {
            root.check(root.shown(drawer.item, "reviewLogDelete").length === 0, "asking again settles it");
            root.sh('ls "$2" | grep -c "$3"', root.run, root.rooms, root.mark.b);
        } },
        { wait: () => !roomsCmd.running && root.snap.cleanup === "ready", run: () => {
            root.check(roomsCmd.out.trim() === "0", "and the file is gone");
            chat.chatToken = "third";
            root.startRound();
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            const saved = root.snap.cards;
            TeamController.panic();
            root.checkViews("Stopping");
            root.check(saved.every(c => !TeamController.decide(c, "allow").ok), "panic refuses both saved cards");
        } },
        { wait: () => root.snap.cleanup === "ready", run: () => {
            root.checkViews("Stopped");
            root.startRound();
        } },
        { wait: () => root.snap.cards.length === 2, run: () => {
            marker.failCleanup = true;
            marker.running = true;
        } },
        { wait: () => !marker.running, run: () => TeamController.panic() },
        { wait: () => root.snap.cleanup === "unconfirmed" && !TeamController.round, run: () => {
            root.checkViews("Stop unconfirmed");
            for (const view of [drawer.item, detached.item])
                root.check(root.shown(view, "reviewCleanup").some(i => i.text.includes("panic key")), "the refusal explains how to retry");
            const prev = Config.options.policies.ai;
            Config.options.policies.ai = prev === 1 ? 2 : 1;
            Config.options.policies.ai = prev;
            const p = root.copyBrief();
            const starts = root.snap.starts;
            root.check(p.ok && TeamController.start(p.id, AssistantReview.planned.request).why === "cleanup-unconfirmed"
                && root.snap.starts === starts, "policy toggles cannot reopen admission or start workers");
            marker.failCleanup = false;
            marker.running = true;
        } },
        { wait: () => !marker.running, run: () => {
            root.checkViews("Stop unconfirmed");
            TeamController.panic();
        } },
        { wait: () => root.snap.cleanup === "ready", run: () => {
            root.checkViews("Stopped");
            // Exercise the undefined source seen at teardown while the
            // runner can still check for warnings and a stale connection.
            const before = TeamController.changes;
            TeamController.source = undefined;
            chat.chatToken = "detached";
            root.check(TeamController.changes === before, "an unavailable source disconnects the chat listener");
            TeamController.showReviews();
            drawer.active = true;
            detached.active = true;
            TeamController.nativeRoom.copyText = text => root.copies.push(text);
            root.shown(drawer.item, "nativeList")[0].clicked();
        } },
        { wait: () => TeamController.nativeRoom.phase === "rooms", run: () => {
            root.shown(drawer.item, "nativeOpen")[0].clicked();
        } },
        { wait: () => TeamController.nativeRoom.phase === "members", run: () => {
            const post = root.shown(drawer.item, "nativePost")[0];
            root.check(post.textFormat === Text.PlainText && post.text.includes("<b>fixture</b>"), "room content stays inert");
            root.shown(drawer.item, "nativeMember")[0].clicked();
        } },
        { wait: () => TeamController.nativeRoom.phase === "preview", run: () => {
            const id = TeamController.nativeRoom.ticket.id;
            root.shown(detached.item, "nativeClose")[0].clicked();
            TeamController.nativeRoom.release(id);
            root.check(!root.copies.length && TeamController.nativeRoom.phase === "", "cancel revokes both room views");
            TeamController.nativeRoom.list();
        } },
        { wait: () => TeamController.nativeRoom.phase === "rooms", run: () => {
            TeamController.nativeRoom.open(TeamController.nativeRoom.rooms[0]);
        } },
        { wait: () => TeamController.nativeRoom.phase === "members", run: () => {
            root.shown(detached.item, "nativeMember")[0].clicked();
        } },
        { wait: () => TeamController.nativeRoom.phase === "preview", run: () => {
            const id = TeamController.nativeRoom.ticket.id;
            root.expected = root.shown(drawer.item, "nativePreview")[0].text;
            root.shown(detached.item, "nativeCopy")[0].clicked();
            TeamController.nativeRoom.release(id);
        } },
        { wait: () => TeamController.nativeRoom.phase === "copied", run: () => {
            root.check(root.copies.length === 1 && root.copies[0] === root.expected && root.expected.includes("<b>fixture</b>"),
                "one manual copy of exactly the preview, across both views");
            TeamController.nativeRoom.list();
        } },
        { wait: () => TeamController.nativeRoom.phase === "rooms", run: () => {
            TeamController.nativeRoom.open(TeamController.nativeRoom.rooms[0]);
        } },
        { wait: () => TeamController.nativeRoom.phase === "members", run: () => {
            root.check(!root.shown(drawer.item, "nativeMember")[0].enabled && root.copies.length === 1,
                "reopening cannot redeliver an uncertain turn");
            TeamController.nativeRoom.copyText = () => { throw new Error("clipboard unavailable"); };
            root.shown(drawer.item, "nativeMember")[1].clicked();
        } },
        { wait: () => TeamController.nativeRoom.phase === "preview", run: () => {
            root.shown(drawer.item, "nativeCopy")[0].clicked();
        } },
        { wait: () => TeamController.nativeRoom.phase === "uncertain", run: () => {
            root.check(root.shown(drawer.item, "nativeCopy").length === 0 && root.copies.length === 1,
                "failed clipboard write reports uncertainty without replay");
            root.first = root.room.rooms.length ? root.room.rooms[0] : "";
            root.room.list();
        } },

        // ---- Writing to a room from the bar: the real command and a real room folder, nothing sent or copied ----
        { wait: () => root.room.phase === "rooms", run: () => {
            root.first = root.room.rooms[0];
            const label = root.shown(drawer.item, "nativeOpen")[0].text;
            root.check(root.room.rooms.length === 1 && label.includes(root.first.slice(0, 8)) && !label.includes(root.first) && /posts/.test(label),
                "a room is listed by a short name, when it was made and how many posts it has");
            root.shown(drawer.item, "roomCreate")[0].clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.notice === "created", run: () => {
            root.made = root.room.selected;
            root.check(root.made !== root.first && root.room.members.length === 0 && root.shown(drawer.item, "roomDraft").length === 0
                && root.shown(drawer.item, "roomPost").length === 0, "New room makes an empty room: no members, so nothing to write to yet");
            const alias = root.shown(drawer.item, "roomAlias")[0], join = root.shown(drawer.item, "roomJoin")[0];
            const refused = ["", "Ann", "user", "9a", "a b", "a".repeat(65), "ann\n"].filter(name => { alias.text = name; return join.enabled; });
            root.check(refused.length === 0 && !root.room.join("Ann") && !root.room.join("user"), "a member name the command would refuse is refused here first");
            alias.text = "ann";
            join.clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.members.length === 1, run: () => {
            const alias = root.shown(drawer.item, "roomAlias")[0], join = root.shown(drawer.item, "roomJoin")[0];
            root.check(root.room.notice === "joined" && alias.text === "", "the member was added");
            alias.text = "ann";
            root.check(!join.enabled, "the same name is not added twice");
            alias.text = "bob";
            join.clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.members.length === 2, run: () => {
            const a = root.shown(drawer.item, "roomDraft")[0], b = root.shown(detached.item, "roomDraft")[0];
            root.said = "Xin ch\u00e0o\n<b>bold</b> https://example.test \ud83d\udd0e";
            a.text = root.said;
            let post = root.shown(drawer.item, "roomPost")[0];
            root.check(b.text === root.said && !post.enabled && !root.room.post(root.room.compose), "with nobody picked there is nothing to save, on either screen");
            root.shown(drawer.item, "roomPick")[0].clicked();
            const stale = root.room.compose;
            root.check(root.room.picked === "ann" && root.shown(drawer.item, "roomPost")[0].enabled, "one member picked: the post can be saved");
            root.shown(detached.item, "roomPick")[1].clicked();
            a.text = root.said + "x";
            a.text = root.said;
            root.check(root.room.picked === "bob" && root.room.draft === root.said && root.room.post(stale) === false && root.room.phase === "members",
                "a Save kept from an earlier pick does nothing, also after the draft was changed and put back");
            // Enter is a line of the post, never a save
            root.shown(detached.item, "roomPick")[0].clicked();
            root.check(root.room.picked === "ann", "picking another member replaces the pick: one member only");
            const one = root.shown(drawer.item, "roomPost")[0], two = root.shown(detached.item, "roomPost")[0];
            one.clicked();
            two.clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.notice === "posted", run: () => {
            const posts = root.room.posts;
            root.check(posts.length === 1 && posts[0].sender === "user" && posts[0].text === root.said && posts[0].to.length === 1 && posts[0].to[0] === "ann",
                "two clicks on two screens saved the post once, byte for byte, for the picked member only");
            root.check(root.room.draft === "" && root.shown(detached.item, "roomDraft")[0].text === "" && root.room.picked === ""
                && root.room.members.every(m => m.state === "idle") && root.copies.length === 1 && !TeamController.round,
                "saving took no turn, copied nothing, started nothing, and the pick does not carry over");
            const shown = root.shown(drawer.item, "nativePost")[0];
            root.check(shown.textFormat === Text.PlainText && shown.text.includes("<b>bold</b>"), "the saved post is shown as plain text");
            const every = root.allTexts(drawer.item).join("\n");
            root.check(!/[0-9a-f]{32}/.test(every), "no room id, generation or attempt is in any text of the view");
            // A session replaced under the same name while the picker is open is not written to
            const ann = root.room.members.find(m => m.member === "ann");
            root.shown(drawer.item, "roomDraft")[0].text = "for the old ann";
            root.shown(drawer.item, "roomPick")[0].clicked();
            root.replaced = false;
            root.room.backend.run(["live", "replace", root.made, "ann", ann.generation], "", r => root.replaced = r.ok === true);
        } },
        { wait: () => root.replaced, run: () => {
            root.shown(drawer.item, "roomPost")[0].clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.notice === "refused", run: () => {
            root.check(root.room.posts.length === 1 && root.room.draft === "for the old ann" && root.room.picked === ""
                && root.shown(drawer.item, "roomNotice")[0].text.includes("Nothing was repeated"),
                "a post for a member that was replaced meanwhile is refused: draft kept, nobody picked, nothing saved");
            // What the command would refuse is refused before the call, and said
            const box = root.shown(drawer.item, "roomDraft")[0];
            root.shown(drawer.item, "roomPick")[1].clicked();
            const bad = ["   \n ", "a\u0000b", "half \ud83d", "\udd0e half", "\u1ec7".repeat(16385)].filter(text => {
                box.text = text;
                return root.shown(drawer.item, "roomPost")[0].enabled || root.room.post(root.room.compose) !== false;
            });
            root.check(bad.length === 0 && root.shown(drawer.item, "roomDraftProblem").length === 1 && root.room.phase === "members",
                "empty, NUL, half a character and one unit over the cap are refused here, in words");
            root.said = ("d\u00f2ng m\u1ed9t\n" + "\u1ec7".repeat(16384)).slice(0, 16384);
            box.text = root.said;
            root.check(root.shown(drawer.item, "roomDraftProblem").length === 0, "a text at the cap is taken");
            root.shown(drawer.item, "roomPost")[0].clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.notice === "posted", run: () => {
            const last = root.room.posts[root.room.posts.length - 1];
            root.check(root.room.posts.length === 2 && last.text === root.said && last.to[0] === "bob", "16,384 units of Vietnamese over two lines are saved exactly");
            // Closing the view while a save runs: the draft stays, and the view says the save may have happened
            root.shown(drawer.item, "roomDraft")[0].text = "keep me";
            root.shown(drawer.item, "roomPick")[0].clicked();
            root.shown(drawer.item, "roomPost")[0].clicked();
            root.room.reset();
        } },
        { wait: () => root.room.notice === "interrupted", run: () => {
            root.check(root.room.draft === "keep me" && root.room.phase === "", "a save cut off by closing the view keeps the draft and says it may have been done");
            root.room.list();
        } },
        { wait: () => root.room.phase === "rooms", run: () => {
            root.check(root.room.rooms.length === 2, "two rooms now");
            root.room.open(root.first);
        } },

        // Closing an open turn by hand
        { wait: () => root.room.phase === "members", run: () => {
            const open = root.shown(drawer.item, "roomSettle");
            root.check(open.length === 2 && root.shown(drawer.item, "roomReply").length === 0, "both members of the first room have an open turn, each with its own button");
            open[0].clicked();
            const a = root.room.settling;
            root.check(a?.member === "fixture" && !root.shown(drawer.item, "roomReplySave")[0].enabled && root.shown(drawer.item, "roomSkip").length === 0,
                "closing a turn asks first: no reply text, nothing to save; Skip needs a second click");
            root.shown(drawer.item, "roomSkipAsk")[0].clicked();
            root.check(root.shown(drawer.item, "roomSkip").length === 1 && root.shown(detached.item, "roomSkip").length === 1, "Skip is armed on both screens");
            root.heldSkip = a.attempt;
            root.shown(detached.item, "roomSettleClose")[0].clicked();
            root.shown(drawer.item, "roomSettle")[1].clicked();
            const b = root.room.settling;
            root.check(b?.member === "second" && b.skip === false && b.attempt !== root.heldSkip && root.room.resolve(root.heldSkip, "skip") === false
                && root.room.resolve(b.attempt, "skip") === false && root.room.phase === "members",
                "the Skip armed for one member's turn cannot close another's, and a new turn starts unarmed");
            // No closing by hand while a review or a local room turn runs
            const quiet = TeamController.round;
            TeamController.round = { members: [], parallel: false };
            const blocked = !root.shown(drawer.item, "roomReplySave")[0].enabled && !root.shown(drawer.item, "roomSkipAsk")[0].enabled
                && !root.shown(drawer.item, "roomDeleteAsk")[0].enabled && root.room.resolve(b.attempt, "reply") === false && root.room.join("zed") === false;
            TeamController.round = quiet;
            root.check(blocked, "while a worker runs, no turn is closed, no member added and no room deleted from here");
            root.shown(drawer.item, "roomReply")[0].text = "second says <i>hi</i>";
            root.shown(drawer.item, "roomReplySave")[0].clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.notice === "reply-saved", run: () => {
            const last = root.room.posts[root.room.posts.length - 1];
            root.check(last.sender === "second" && last.text === "second says <i>hi</i>" && last.to.length === 0
                && root.room.members.find(m => m.member === "second").state === "idle" && root.room.replyDraft === "" && root.copies.length === 1,
                "the pasted reply is saved as that member's post, for nobody, and its turn is closed");
            root.shown(drawer.item, "roomSettle")[0].clicked();
            root.shown(drawer.item, "roomSkipAsk")[0].clicked();
            root.shown(drawer.item, "roomSkip")[0].clicked();
        } },
        { wait: () => root.room.phase === "members" && root.room.notice === "skipped", run: () => {
            root.check(root.room.members.every(m => m.state === "idle") && root.shown(drawer.item, "roomSettle").length === 0
                && root.room.posts[root.room.posts.length - 1].sender === "second", "Skip closes the turn and saves no post");
            // Deleting: two clicks, and a confirmation held for a room that went away removes nothing else
            root.shown(drawer.item, "roomDeleteAsk")[0].clicked();
            root.check(root.shown(drawer.item, "roomDelete").length === 1 && root.shown(detached.item, "roomDelete").length === 1, "Delete asks first");
            root.shown(detached.item, "roomDeleteCancel")[0].clicked();
            root.check(root.shown(drawer.item, "roomDelete").length === 0 && root.room.deleteRoom(root.first) === false, "Keep the room disarms it");
            root.shown(drawer.item, "roomDeleteAsk")[0].clicked();
            root.replaced = false;
            root.room.backend.run(["live", "delete", root.first], "", r => root.replaced = r.ok === true && r.deleted === 1);
        } },
        { wait: () => root.replaced, run: () => {
            root.shown(drawer.item, "roomDelete")[0].clicked();
        } },
        { wait: () => root.room.phase === "rooms" && root.room.notice === "gone", run: () => {
            root.check(root.room.rooms.length === 1 && root.room.rooms[0] === root.made, "a confirmation held for a room deleted elsewhere deletes nothing: the other room is still there");
            root.room.open(root.made);
        } },
        { wait: () => root.room.phase === "members", run: () => {
            root.check(root.room.posts.length === 3 && root.room.posts[2].text === "keep me" && root.room.draft === "keep me",
                "the interrupted save had been done once; the draft was kept and nothing was saved twice");
            root.shown(drawer.item, "roomDeleteAsk")[0].clicked();
            root.shown(drawer.item, "roomDelete")[0].clicked();
        } },
        { wait: () => root.room.phase === "empty" && root.room.notice === "deleted", run: () => {
            root.check(root.shown(drawer.item, "roomCreate").length === 1 && root.copies.length === 1 && !TeamController.round,
                "the room and its posts are gone; in all of this nothing was copied and no worker started");
            // ---- The Team entry beside several tabs: a fresh drawer, as the tabs are made with the pages
            detached.active = false;
            drawer.active = false;
            TeamController.showChat();
            Config.options.sidebar.translator.enable = true;
            drawer.active = true;
        } },
        { wait: () => root.shown(drawer.item, "assistantTabs").some(t => t.width > 0 && t.height > 0) && root.shown(drawer.item, "teamEntry").some(e => e.width > 0) && settled(tabsLaidOut()), run: () => {
            root.check(tabsLaidOut(), "with several tabs the entry has its full width and the tabs keep the whole row");
            // A hand-off is put in the chat's input, so the chat comes to the front of the other tabs
            const tabs = drawer.item.swipeView;
            tabs.setCurrentIndex(1);
            const away = tabs.currentIndex;
            root.check(AssistantHandoff.stage("notification", "text", "") && away === 1 && tabs.currentIndex === 0,
                "a staged hand-off brings the chat to the front of the other tabs");
            AssistantHandoff.take();
            drawer.active = false;
            Config.options.policies.ai = 0;
            drawer.active = true;
            root.check(root.all(drawer.item, "teamEntry").length === 1 && root.shown(drawer.item, "teamEntry").length === 0 && !TeamController.showReviews(),
                "AI off: no entry, also with Review on");
            // Leave no chat attached: this fixture's chat object goes before the controller at shutdown, and a
            // binding on a deleted object warns during teardown
            TeamController.source = null;
            console.log("LIST DONE fails=" + root.fails);
            Qt.quit();
        } }
    ]

    Timer {
        id: ticker
        interval: 50; running: true; repeat: true
        property int waited: 0
        onTriggered: {
            if (root.step >= root.steps.length) return;
            if (!root.steps[root.step].wait()) {
                waited += 1;
                if (waited > 300) { root.check(false, "step " + root.step + " timed out"); console.log("LIST DONE fails=" + root.fails); Qt.quit(); }
                return;
            }
            waited = 0;
            const s = root.steps[root.step];
            root.step += 1;
            s.run();
        }
    }
}
