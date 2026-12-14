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
    Component.onCompleted: TeamController.initialize()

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
    property string expected: ""
    readonly property var steps: [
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
        { wait: () => true, run: () => {
            // (the keyboard moves a moment after the page does)
            root.check(!root.mark.focusWorks || root.mark.back.inputField.activeFocus, "back in the chat the input has the keyboard again");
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
            // Leave no chat attached: this fixture's chat object goes before the controller at shutdown, and a
            // binding on a deleted object warns during teardown
            TeamController.source = null;
            console.log("LIST DONE fails=" + root.fails);
            Qt.quit();
        } }
    ]

    Timer {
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
