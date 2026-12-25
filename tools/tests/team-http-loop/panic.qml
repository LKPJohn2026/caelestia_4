import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services.team

// One review that stalls, then the emergency stop. Prints each state of the cleanup from there on. HTTP_RETRY: once it is
// "unconfirmed", the panic key again, which asks the controller too. It ends a second after the last state. No stamp is
// read here, so nothing but the controller itself can take "unconfirmed" back.
ShellRoot {
    id: root
    readonly property var team: TeamController
    property int step: 0
    property bool panicDone: false
    property string last: "ready"
    property real since: 0
    property bool retry: Quickshell.env("HTTP_RETRY") === "1"
    Process {
        id: emergency
        command: ["python3", "-I", Directories.scriptPath.replace(/^file:\/\//, "") + "/caelestia4/agent-panic.py"]
        onExited: root.panicDone = true
    }
    QtObject {
        id: chat
        property string chatToken: "only-this-chat"
        function linkValid(link) { return link.chat === chatToken; }
    }
    function account() { return Object.assign(team.httpProfile(), { key: "synthetic-test-key", revision: 1 }); }
    function request() {
        return { action: "second-opinion", destination: team.httpProfile().model, question: "Q-731",
            answer: "ANS-327", evidence: ["EVID-558"], link: { source: "builtin", chat: chat.chatToken,
                questionId: "q", answerId: "a", turnId: "t", questionRev: 0, answerRev: 0, outcome: "complete" } };
    }
    Component.onCompleted: {
        team.initialize();
        Config.options.ai.review.enabled = true;
    }
    Timer {
        interval: 40
        running: true
        repeat: true
        onTriggered: {
            const s = root.team.snapshot();
            if (root.step === 0 && s.cleanup === "ready") {
                const p = root.team.planHttp(chat, root.request(), () => root.account());
                if (!p.ok || !root.team.startHttp(p.id, root.request()).ok) {
                    console.log("FAIL the review did not start");
                    Qt.quit();
                }
                root.step++;
            } else if (root.step === 1 && s.attempts[0]?.text === "HALF") {
                emergency.running = true;
                root.step++;
            } else if (root.step === 2) {
                if (s.cleanup !== root.last) {
                    console.log("CLEANUP " + s.cleanup);
                    root.last = s.cleanup;
                    root.since = Date.now();
                }
                if (root.panicDone && root.retry && s.cleanup === "unconfirmed") {
                    root.retry = root.panicDone = false;
                    root.team.panic();
                    emergency.running = true;
                } else if (root.panicDone && s.cleanup !== "checking" && s.cleanup !== "stopping" && Date.now() - root.since > 1000) Qt.quit();
            }
        }
    }
}
