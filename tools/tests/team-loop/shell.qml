// caelestia4: real singleton and timers, disposable views and a chat with no
// send method. A second shell starts after the first exits with cards open.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services.team
import "services/team/plan.js" as Plan

ShellRoot {
    id: root

    readonly property var team: TeamController
    property int fails: 0
    property int step: 0
    property var drawer
    property var detached
    property var saved
    property var first
    property int deliveries: 0
    property real before: 0

    QtObject {
        id: chat
        property string chatToken: "first"
        function linkValid(link) { return link.chat === chatToken; }
    }

    Component {
        id: view
        Item {
            readonly property var model: TeamController.snapshot()
            function answer(card, value) { return TeamController.decide(card, value); }
        }
    }

    function check(ok, name) {
        console.log((ok ? "PASS " : "FAIL ") + name);
        if (!ok) fails++;
    }

    function request() {
        return { action: "second-opinion", destination: "clipboard", question: "Question",
            link: { source: "builtin", chat: chat.chatToken, questionId: "q", answerId: "a",
                turnId: "t", questionRev: 0, answerRev: 0, outcome: "complete" } };
    }

    property bool pendingPair: false
    property bool panicDone: false
    Process {
        id: emergency
        command: ["python3", "-I", Directories.scriptPath.replace(/^file:\/\//, "") + "/caelestia4/agent-panic.py"]
        onExited: code => {
            root.check(code === 0, "standalone panic without ACP config");
            root.panicDone = true;
        }
    }

    function pair() {
        if (team.cleanup !== "ready") {
            pendingPair = true;
            return;
        }
        pendingPair = false;
        const p = team.plan(chat, request());
        check(p.ok && team.start(p.id, request()).ok, "explicit start");
    }

    // A pair preview belongs to the composer, even before the chat has
    // an answer. Pass its token through a view as a QML var, just as a
    // retained button would. Nothing here can start either worker.
    function previewPair() {
        const plans = Plan.pairPlanner("test");
        const routes = team.profiles().map(p => ({
            providerId: p.providerId, model: p.providerId, endpoint: "https://" + p.providerId + ".invalid",
            account: p.providerId, accountRevision: 1, qualified: true, available: true
        }));
        const draft = { chat: chat.chatToken, epoch: "initial", policy: team.policy, revision: 1,
            question: "Câu hỏi 🔎", evidence: ["A", "B"], routes };
        const old = plans.preview(draft);
        root.saved = plans.preview(draft);
        check(old.ok && root.saved.ok && !plans.confirm(old.id, draft).ok, "old pair button refused");
        const result = plans.confirm(root.saved.id, draft);
        check(result.ok && result.assignments.length === 2
            && result.assignments.every(a => a.text === root.saved.assignments[0].text)
            && !plans.confirm(root.saved.id, draft).ok, "one confirmation, two identical previews");
        root.saved = undefined;
    }

    function finish() {
        driver.stop();
        console.log("TEAM DONE fails=" + fails);
        Qt.quit();
    }

    function run() {
        if (pendingPair) return pair();
        const s = team.snapshot();
        const cards = s.cards;
        const a = s.attempts[0], b = s.attempts[1];
        const settings = Config.options;
        switch (step) {
        case 0:
            check(!team.plan(chat, request()).ok && !team.start("", request()).ok
                && !team.decide({}, "allow").ok && !team.profiles().length, "Review off");
            settings.ai.review.enabled = true;
            team.delivery = sender => { root.deliveries++; return "sent"; };
            drawer = view.createObject(root);
            detached = view.createObject(root);
            check(team.profiles().length === 2 && !team.snapshot().starts && !drawer.model.cards.length
                && !drawer.model.attempts.length && !drawer.model.room.length && deliveries === 0, "empty shell and silent discovery");
            previewPair();
            team.initialize();
            if (Quickshell.env("TEAM_PHASE") === "reload") {
                step = 26;
                return;
            }
            first = team.plan(chat, request());
            const other = team.plan(chat, request());
            check(first.id !== other.id && !team.current(first.id, request())
                && team.current(other.id, request()), "distinct manual ids");
            const edited = request();
            edited.question += " changed";
            check(!team.start(other.id, edited).ok, "changed brief refused");
            settings.policies.ai = 2;
            settings.policies.ai = 1;
            check(!team.start(other.id, request()).ok, "old plan after policy round trip");
            pair();
            break;
        case 1:
            if (cards.length !== 2) return;
            check(cards.every(c => c.nativeId === 0) && cards[0].decision !== cards[1].decision, "two native zeros");
            const pending = team.plan(chat, request());
            check(team.start(pending.id, request()).why === "busy" && deliveries === 2,
                "no extra delivery when both slots are busy");
            saved = drawer.model;
            drawer.destroy();
            drawer = null;
            break;
        case 2:
            drawer = view.createObject(root);
            check(JSON.stringify(drawer.model.cards) === JSON.stringify(saved.cards)
                && JSON.stringify(drawer.model.attempts) === JSON.stringify(saved.attempts)
                && s.starts === 2, "drawer recreated with both attempts and cards");
            check(detached.answer(cards[1], "deny").ok && drawer.model.cards.length === 1
                && !drawer.answer(cards[1], "allow").ok && drawer.answer(cards[0], "allow").ok
                && !detached.model.cards.length, "B then A, one answer across both views");
            break;
        case 3:
            if (!a.ended || !b.ended) return;
            check(a.answer === "allow" && b.answer === "deny" && a.authorized && !b.authorized
                && a.text === "fake-a/allow" && b.text === "fake-b/deny", "answers isolated");
            check(s.room.length === 2 && s.room[0].sender === a.sender && s.room[1].sender === b.sender,
                "room in post order");
            pair();
            break;
        case 4:
            if (cards.length !== 2 || s.room.some(post => post.stored === "pending")) return;
            // The room's log: each post stored once, saying that a reply came and not what was answered
            check(s.room.length === 2 && s.room.every(post => post.stored === "stored" && post.text === "Simulated reply from " + post.sender + ".")
                && s.log.state === "open" && /^[0-9a-f]{32}$/.test(s.log.id) && s.history === null, "both posts are in the room's log, without the answers");
            check(team.decide(cards[0], "allow").ok && team.decide(cards[1], "deny").ok, "A then B");
            break;
        case 5:
            if (!a.ended || !b.ended) return;
            check(a.text === "fake-a/allow" && b.text === "fake-b/deny", "same results in opposite order");
            pair();
            break;
        case 6:
            if (cards.length !== 2) return;
            check(team.cancel(a.attempt).ok && !team.decide(cards[0], "allow").ok
                && team.decide(cards[1], "allow").ok, "cancel A while waiting");
            break;
        case 7:
            if (!b.ended) return;
            check(a.ended === "stopped" && !a.passed && b.passed && !cards.length, "B alone finished");
            pair();
            break;
        case 8:
            if (cards.length !== 2) return;
            team.decide(cards[1], "deny");
            team.decide(cards[0], "allow");
            team.cancel(a.attempt);
            const stopped = JSON.stringify(team.snapshot());
            team.reply(a.attempt, a.generation, "late");
            check(stopped === JSON.stringify(team.snapshot()), "late reply ignored after stop");
            break;
        case 9:
            if (!b.ended) return;
            check(a.ended === "stopped" && b.ended === "finished", "stop after reverse decisions");
            deliveries = 0;
            team.delivery = sender => { root.deliveries++; return sender === "fake-a" ? "unknown" : "sent"; };
            pair();
            break;
        case 10:
            if (cards.length !== 1) return;
            check(a.delivery === "unknown" && a.ended === "interrupted", "uncertain input");
            before = Date.now();
            break;
        case 11:
            if (Date.now() - before < 350) return;
            check(deliveries === 2 && a.delivery === "unknown", "no retry across timer ticks");
            team.delivery = sender => "sent";
            team.cancel(b.attempt);
            pair();
            break;
        case 12:
            if (cards.length !== 2) return;
            let refused = true;
            for (let i = 1; i <= 32; i++)
                if (team.ask(team.workers[0], i, Date.now()).why !== "too-many-open") refused = false;
            check(refused && JSON.stringify(team.snapshot().cards) === JSON.stringify(cards), "flood preserves cards");
            check(!team.decide(Object.assign({}, cards[0], { action: "different" }), "allow").ok, "changed action");
            team.decide(cards[0], "allow");
            team.reply(a.attempt, a.generation, "x".repeat(team.replyLimit + 1));
            team.workers[1].deadline = Date.now();
            break;
        case 13:
            if (!b.ended) return;
            check(a.reply === "partial" && !a.passed && a.text.length === team.replyLimit
                && b.ended === "interrupted" && !cards.length, "reply and deadline bounds");
            pair();
            break;
        case 14:
            if (cards.length !== 2) return;
            settings.policies.ai = 2;
            check(!team.decide(cards[0], "allow").ok && !team.snapshot().cards.length, "policy invalidates cards");
            pair();
            break;
        case 15:
            if (cards.length !== 2) return;
            settings.policies.ai = 0;
            check(!team.plan(chat, request()).ok && !team.start(first.id, request()).ok
                && !team.decide(cards[0], "allow").ok, "AI off");
            settings.policies.ai = 1;
            pair();
            break;
        case 16:
            if (cards.length !== 2) return;
            team.panic();
            check(team.snapshot().attempts.every(x => x.ended === "stopped")
                && !team.snapshot().cards.length && !team.decide(cards[0], "allow").ok, "panic expires both");
            pair();
            break;
        case 17:
            if (cards.length !== 2) return;
            team.decide(cards[0], "allow");
            team.decide(cards[1], "allow");
            break;
        case 18:
            if (!a.ended || !b.ended) return;
            if (s.room.length < team.roomLimit) {
                pair();
                step = 17;
                return;
            }
            saved = s.room[0].attempt;
            pair();
            break;
        case 19:
            if (cards.length !== 2) return;
            team.decide(cards[0], "allow");
            team.decide(cards[1], "allow");
            break;
        case 20:
            if (!a.ended || !b.ended) return;
            check(s.room.length === team.roomLimit && s.room[0].attempt !== saved
                && team.book.order.length <= 16, "bounded room and history");
            first = team.plan(chat, request());
            chat.chatToken = "second";
            check(!team.current(first.id, request()) && !team.snapshot().room.length
                && !team.snapshot().attempts.length, "chat clear revokes manual brief and room");
            pair();
            break;
        case 21:
            if (cards.length !== 2) return;
            team.decide(cards[0], "allow");
            break;
        case 22:
            if (!a.ended) return;
            settings.ai.review.enabled = false;
            check(s.room.length === 1 && !team.snapshot().room.length && !team.snapshot().cards.length
                && !team.decide(cards[0], "allow").ok, "Review off clears room and live card");
            settings.ai.review.enabled = true;
            pair();
            break;
        case 23:
            if (cards.length !== 2) return;
            team.frozen = true;
            saved = drawer.model;
            emergency.running = true;
            break;
        case 24:
            if (!panicDone) return;
            check(!team.decide(saved.cards[0], "allow").ok, "first click after independent panic refused before pulse");
            team.advance();
            team.frozen = false;
            check([drawer, detached].every(v => !v.model.cards.length && v.model.attempts.length === 2
                && v.model.attempts.every(row => row.ended === "stopped") && !v.model.room.length),
                "external panic seals both views without a post");
            pair();
            break;
        case 25:
            if (cards.length !== 2) return;
            team.emergencyChanged();
            check(team.snapshot().cards.length === 2, "old stamp cannot stop a new pair");
            return finish();
        case 26:
            if (s.cleanup !== "ready" || !s.history) return;
            // The newest stored room is shown read-only; nothing is rebuilt from it
            check(s.history.posts.length >= 1 && s.history.posts.every(post => /^Simulated reply from fake-[ab]\.$/.test(post.text))
                && s.log === null && !s.room.length && !s.cards.length && !s.starts && !deliveries
                && !team.decide({ decision: "d1", attempt: s.history.posts[0].attempt }, "allow").ok,
                "after a restart the stored posts are shown; no request, review or send comes back");
            settings.ai.review.enabled = false;
            check(team.snapshot().history === null, "Review off hides the stored posts");
            settings.ai.review.enabled = true;
            check(s.attempts.length === 2 && s.attempts.every(row => row.ended === "interrupted"
                && row.delivery === "unknown" && !row.text && !row.answer)
                && !s.cards.length && !s.room.length && !s.starts && !deliveries,
                "recovery restores interrupted rows only");
            return finish();
        }
        step++;
    }

    Timer {
        id: driver
        running: true
        repeat: true
        interval: 25
        onTriggered: root.run()
    }
}
