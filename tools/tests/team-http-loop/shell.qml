import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services.team

ShellRoot {
    id: root
    readonly property var team: TeamController
    property int step: Quickshell.env("HTTP_RELOAD") === "1" ? 20 : 0
    property real stopAt: 0
    property bool panicDone: false
    Process {
        id: emergency
        command: ["python3", "-I", Directories.scriptPath.replace(/^file:\/\//, "") + "/caelestia4/agent-panic.py"]
        onExited: code => {
            root.check(code === 0, "emergency sweep");
            root.panicDone = true;
        }
    }
    property int fails: 0
    property int revision: 1
    property string previous: ""
    property string endpoint: team.httpProfile().endpoint
    QtObject {
        id: chat
        property string chatToken: "only-this-chat"
        function linkValid(link) { return link.chat === chatToken; }
    }
    function check(ok, name) {
        console.log((ok ? "PASS " : "FAIL ") + name);
        if (!ok) fails++;
    }
    function account() {
        return Object.assign(team.httpProfile(), { key: "synthetic-test-key", revision: revision, endpoint: endpoint });
    }
    function request() {
        return { action: "second-opinion", destination: team.httpProfile().model, question: "Q-731",
            answer: "ANS-327", evidence: ["EVID-558"], link: { source: "builtin", chat: chat.chatToken,
                questionId: "q", answerId: "a", turnId: "t", questionRev: 0, answerRev: 0, outcome: "complete" } };
    }
    function preview() { return team.planHttp(chat, request(), () => root.account()); }
    function send() {
        const p = preview();
        console.log("PREVIEW " + Qt.btoa(p.text));
        const sent = team.startHttp(p.id, request());
        check(p.ok && sent.ok && sent.attempt !== previous && !team.startHttp(p.id, request()).ok, "one fresh attempt");
        previous = sent.attempt;
    }
    Component.onCompleted: {
        team.initialize();
        check(!preview().ok, "Review off");
        Config.options.ai.review.enabled = true;
    }
    Timer {
        interval: 40
        running: true
        repeat: true
        onTriggered: {
            const s = team.snapshot(), w = s.attempts[0];
            if (root.step === 0 && s.cleanup === "ready") {
                Config.options.policies.ai = 0;
                root.check(!root.preview().ok, "AI off");
                Config.options.policies.ai = 2;
                root.check(!root.preview().ok, "local-only refuses the remote route");
                Config.options.policies.ai = 1;
                const p = root.preview();
                root.revision++;
                root.check(p.ok && !team.startHttp(p.id, root.request()).ok, "changed account");
                root.endpoint = "http://127.0.0.1";
                root.check(!root.preview().ok, "edited destination");
                root.endpoint = team.httpProfile().endpoint;
                root.send();
                root.revision++;
                root.step++;
            } else if (root.step === 1 && !team.round) {
                root.check(w?.ended === "interrupted" && w.delivery === "not-sent", "revoked before admission");
                team.onGrant = () => { root.revision++; };
                root.send();
                root.step = 21;
            } else if (root.step === 21 && !team.round) {
                team.onGrant = null;
                root.check(w.ended === "interrupted" && w.delivery === "not-sent", "account revoked after connect");
                root.send();
                root.check(root.preview().why === "busy" && team.plan(chat, Object.assign(root.request(), { destination: "clipboard" })).why === "busy", "another preview cannot replace an admitted HTTP brief");
                root.step = 2;
            } else if (root.step === 2 && w?.text === "HALF") {
                root.stopAt = Date.now();
                root.check(team.cancel(w.attempt).ok, "Stop while stalled");
                root.step++;
            } else if (root.step === 3 && !team.round) {
                root.check(Date.now() - root.stopAt < 3500, "disconnected before the stall ended");
                root.check(w.ended === "stopped" && w.reply === "partial" && w.text === "HALF", "partial retained");
                root.send();
                root.step++;
            } else if (root.step === 4 && !team.round) {
                root.check(w.passed && w.text === "FINISH" && !s.room.length && !s.cards.length, "fresh explicit retry");
                root.send();
                root.step++;
            } else if (root.step === 5 && w?.text === "HALF") {
                Config.options.policies.ai = 2;
                root.step++;
            } else if (root.step === 6 && !team.round) {
                root.check(w.ended === "stopped" && w.text === "HALF", "policy stops the active review");
                Config.options.policies.ai = 1;
                root.send();
                root.step++;
            } else if (root.step === 7 && w?.text === "HALF") {
                team.workers[0].deadline = Date.now();
                root.step++;
            } else if (root.step === 8 && !team.round) {
                root.check(w.ended === "interrupted" && w.text === "HALF" && w.error === "timeout", "deadline");
                root.send();
                root.step++;
            } else if (root.step === 9 && !team.round) {
                root.check(w.delivery === "unknown" && w.reply === "missing" && w.error === "disconnected", "lost response " + w.delivery + " " + w.reply);
                root.send();
                root.step++;
            } else if (root.step === 10 && !team.round) {
                root.check(w.delivery === "sent" && w.error === "rate-limit" && !w.passed, "provider refusal");
                root.send();
                root.step++;
            } else if (root.step === 11 && w?.text === "HALF") {
                emergency.running = true;
                root.step++;
            } else if (root.step === 12 && root.panicDone && !team.round && s.cleanup !== "stopping") {
                root.check(w.ended !== "finished" && w.reply === "partial", "panic interrupts HTTP");
                root.send();
                root.step++;
            } else if (root.step === 13 && w?.text === "HALF") {
                console.log("HTTP DONE fails=" + root.fails);
                Qt.quit();
            } else if (root.step === 20 && s.cleanup === "ready") {
                if (w?.sender === "mistral" && w.delivery === "unknown" && !w.text && !s.cards.length)
                    console.log("HTTP RECOVERED");
                Qt.quit();
            }
            if (root.fails || s.cleanup === "unconfirmed") {
                console.log("FAIL step", root.step, s.cleanup, w?.ended, w?.error);
                Qt.quit();
            }
        }
    }
}
