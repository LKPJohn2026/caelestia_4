import QtQuick
import Quickshell
import qs.modules.common
import qs.services.team

ShellRoot {
    id: root
    readonly property var t: TeamController
    property int step: 0
    property int revision: 1
    property int fails: 0
    QtObject { id: chat; property string chatToken: "pair-chat" }
    function check(ok, name) {
        console.log((ok ? "PASS " : "FAIL ") + name);
        if (!ok) root.fails++;
    }
    function account(route) {
        return Object.assign({}, route, { key: "test-" + route.providerId,
            revision: route.providerId === "gemini" ? root.revision : 1 });
    }
    function preview(n) { return t.previewPair(chat, 1, "PAIR-" + n, ["ONLY-EVIDENCE 🔎"], root.account); }
    function submit(id, n) { return t.startPair(id, chat, 1, "PAIR-" + n, ["ONLY-EVIDENCE 🔎"]); }
    function send(n) {
        const p = preview(n);
        check(p.ok && submit(p.id, n).ok && !submit(p.id, n).ok && !preview(n).ok, "one admission " + n);
        if (p.ok) console.log("PAIRTEXT " + Qt.btoa(p.assignments[0].text));
    }
    Component.onCompleted: {
        t.initialize();
        Config.options.ai.review.enabled = true;
    }
    Timer {
        running: true
        repeat: true
        interval: 40
        onTriggered: {
            const t = root.t, s = t.snapshot(), [a,b] = s.attempts;
            if (root.step === 0 && s.cleanup === "ready") {
                const p = root.preview(0);
                root.revision++;
                root.check(p.ok && !root.submit(p.id, 0).ok, "changed second account prevents both sends");
                root.send(1);
                root.step++;
            } else if (root.step === 1 && !t.round) {
                root.check(a.passed && b.passed && a.text === "left" && b.text === "right" && !s.room.length, "both attributed");
                root.send(2);
                root.check(t.cancel(t.workers[0].attempt).ok, "Stop before reservation");
                root.step++;
            } else if (root.step === 2 && !t.round) {
                root.check(a.ended === "stopped" && a.delivery === "not-sent" && b.passed, "early Stop only stops one");
                root.send(3);
                root.step++;
            } else if (root.step === 3 && a?.text === "HALF") {
                root.check(t.cancel(a.attempt).ok, "Stop stalled side");
                root.step++;
            } else if (root.step === 4 && !t.round) {
                root.check(a.reply === "partial" && a.ended === "stopped" && b.passed, "independent Stop");
                root.send(4);
                root.step++;
            } else if (root.step === 5 && !t.round) {
                root.check(a.passed && b.error === "unauthorized" && !b.passed, "one refusal preserves sibling");
                root.send(5);
                root.step++;
            } else if (root.step === 6 && b?.text === "HALF") {
                root.revision++;
                root.step++;
            } else if (root.step === 7 && !t.round) {
                root.check(a.passed && b.error === "route-changed" && b.reply === "partial", "second account revoked independently");
                root.send(6);
                root.step++;
            } else if (root.step === 8 && a?.text === "HALF") {
                t.workers[0].deadline = Date.now();
                root.step++;
            } else if (root.step === 9 && !t.round) {
                root.check(a.error === "timeout" && b.passed, "timeout independent");
                root.send(7);
                root.step++;
            } else if (root.step === 10 && a?.text === "HALF" && b?.text === "HALF") {
                Config.options.policies.ai = 2;
                root.step++;
            } else if (root.step === 11 && !t.round) {
                root.check(!root.preview(8).ok && a.ended === "stopped" && b.ended === "stopped", "local-only stops both");
                t.clear();
                console.log("PAIR DONE", root.fails);
                Qt.quit();
            }
            if (root.fails || s.cleanup === "unconfirmed") {
                console.log("FAIL", root.step, JSON.stringify(s.attempts), s.cleanup);
                Qt.quit();
            }
        }
    }
}
