// caelestia4: Split review at the controller and in the request list, for real: TeamController.qml and ReviewList.qml
// with the real supervisor and two workers, against two loopback servers (run.py). The chat is a token and nothing
// else: a pair is asked before the first send. Prints PASS/FAIL lines, one "SPLITTEXT <base64> <base64>" line with
// the two previewed texts right before each send, and "SPLIT DONE fails=N".
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.caelestia.assistant
import qs.services
import qs.services.team

ShellRoot {
    id: root
    property int fails: 0
    property int step: 0
    property int ticks: 0
    readonly property var t: TeamController
    readonly property var evidence: ["LEFT-ONLY 🔎", "RIGHT-ONLY", "BOTH-SEE", "NOBODY"]
    function check(ok, what) { console.log((ok ? "PASS " : "FAIL ") + what); if (!ok) root.fails += 1; }
    function all(item, name) {
        let out = [];
        if (!item) return out;
        if (item.objectName === name) out.push(item);
        for (const child of item.children ?? []) out = out.concat(all(child, name));
        if (item.contentItem && (item.children ?? []).indexOf(item.contentItem) < 0) out = out.concat(all(item.contentItem, name));
        return out;
    }
    function lines(name) { return all(list, name).filter(i => i.visible).map(i => i.text); }

    QtObject { id: chat; property string chatToken: "split-chat" }
    function account(route) { return Object.assign({}, route, { key: "split-" + route.providerId, revision: 1 }); }
    function spec(swap) { return { checks: swap ? ["gaps", "errors"] : ["errors", "gaps"], subsets: [[0, 2], [1, 2]] }; }
    function text(n) { return "SPLIT-" + n + " Việt\n```\ncode\n```"; }
    function preview(n, split) { return t.previewPair(chat, 1, root.text(n), root.evidence, root.account, split); }
    function send(n, split) {
        const p = root.preview(n, split);
        if (!p.ok) return false;
        console.log("SPLITTEXT " + Qt.btoa(p.assignments[0].text) + " " + Qt.btoa(p.assignments[1].text));
        return t.startPair(p.id, chat, 1, root.text(n), root.evidence, split).ok;
    }

    Item { width: 420; height: 900; ReviewList { id: list; anchors.fill: parent } }
    Component.onCompleted: t.initialize()
    Timer {
        interval: 40; running: true; repeat: true
        onTriggered: {
            try { root.tick(); } catch (e) { console.log("FAIL step " + root.step + " threw: " + e); root.fails += 1; }
            if (root.fails || root.ticks > 1500 || t.cleanup === "unconfirmed") {
                console.log("STATE step " + root.step + " " + t.cleanup + " " + JSON.stringify(t.snapshot().attempts.map(a => [a.sender, a.check, a.ended, a.reply, a.error])));
                t.source = null;
                console.log("SPLIT DONE fails=" + Math.max(1, root.fails));
                Qt.quit();
            }
        }
    }
    function tick() {
        const s = t.snapshot(), [a, b] = s.attempts;
        root.ticks += 1;
        if (root.step === 0 && s.cleanup === "ready") {
            // A split that is not well formed is refused, and never becomes an Ask both
            const bad = [{ checks: ["errors", "errors"], subsets: [[], []] }, { checks: ["errors"], subsets: [[], []] },
                { checks: ["errors", "style"], subsets: [[], []] }, { checks: ["", "gaps"], subsets: [[], []] },
                { checks: ["errors", "gaps"], subsets: [[4], []] }, { checks: ["errors", "gaps"], subsets: [[2, 0], []] },
                { checks: ["errors", "gaps"], subsets: [[0, 0], []] }, { checks: ["errors", "gaps"], subsets: [[0]] },
                { checks: ["errors", "gaps"], subsets: [[-1], []] }, { checks: ["errors", "gaps"], subsets: [["0"], []] }, {}];
            root.check(bad.every(x => { const p = root.preview(1, x); return p.ok === false && p.assignments === undefined; }) && t.selectedPair === null,
                "a malformed split is refused whole: no preview, and no fall back to Ask both");
            // What was previewed is what can be confirmed: not the other way round, not another subset, not Ask both
            let p = root.preview(1, root.spec(false));
            root.check(p.ok && p.kind === "split" && !t.startPair(p.id, chat, 1, root.text(1), root.evidence, root.spec(true)).ok, "a preview cannot be confirmed with the checks swapped");
            p = root.preview(1, root.spec(false));
            root.check(!t.startPair(p.id, chat, 1, root.text(1), root.evidence, { checks: ["errors", "gaps"], subsets: [[0, 2], [1, 2, 3]] }).ok, "nor with another evidence subset");
            p = root.preview(1, root.spec(false));
            root.check(!t.startPair(p.id, chat, 1, root.text(1), root.evidence).ok, "nor as an Ask both");
            p = root.preview(1, root.spec(false));
            const q = root.preview(1, root.spec(true));
            root.check(!t.startPair(p.id, chat, 1, root.text(1), root.evidence, root.spec(false)).ok && s.attempts.length === 0, "nor after a newer preview (the swap)");
            t.cancelPair(q.id);
            root.check(root.send(1, root.spec(false)), "split 1: sent");
            root.check(root.lines("reviewCoverage").length === 2 && root.lines("reviewCoverage").every(l => l.includes("Unchecked") && l.includes("still running")),
                "while they run both checks read Unchecked");
            root.step = 1;
        } else if (root.step === 1 && !t.round) {
            const cov = root.lines("reviewCoverage");
            root.check(a.check === "errors" && b.check === "gaps" && a.passed && b.passed && cov.length === 2
                && cov[0].startsWith("errors") && cov[0].includes("Checked by mistral") && cov[1].startsWith("gaps") && cov[1].includes("Checked by gemini"),
                "both finished: each check is Checked by the reviewer it was given to");
            const replies = root.lines("reviewReply");
            root.check(replies.length === 2 && replies[0] === "LEFT-SAYS-FINE" && replies[1] === "RIGHT-SAYS-BROKEN" && s.room.length === 0 && s.cards.length === 0
                && root.lines("reviewCoverageNote").length === 1, "two replies that disagree are both shown whole, under a note that nothing weighs them");
            const every = root.all(list, "reviewCoverage").concat(root.all(list, "reviewCoverageNote"), root.all(list, "reviewCoverageTitle")).map(i => i.text.toLowerCase()).join(" ");
            root.check(!/\bagree|consensus|all clear|verified|passed|approved|\bcorrect/.test(every), "the coverage block states no verdict");
            root.check(root.send(2, root.spec(false)), "split 2: sent");
            root.step = 2;
        } else if (root.step === 2 && !t.round) {
            const cov = root.lines("reviewCoverage");
            root.check(a.passed && b.error === "unauthorized" && cov[0].includes("Checked by mistral") && cov[1].startsWith("gaps") && cov[1].includes("Unchecked (gemini: no complete reply)"),
                "a refused reviewer leaves its check Unchecked and the other's Checked");
            root.check(root.send(3, root.spec(false)), "split 3: sent");
            root.step = 3;
        } else if (root.step === 3 && a?.text === "HALF" && b?.ended) {
            root.check(root.lines("reviewCoverage")[0].includes("Unchecked (mistral: still running)") && root.lines("reviewCoverage")[1].includes("Checked by gemini"),
                "half a reply is not a check yet; the other side is already done");
            root.check(t.cancel(a.attempt).ok, "Stop the stalled side");
            root.step = 4;
        } else if (root.step === 4 && !t.round) {
            const cov = root.lines("reviewCoverage");
            root.check(a.reply === "partial" && a.ended === "stopped" && cov[0].startsWith("errors") && cov[0].includes("Unchecked (mistral: stopped)") && cov[1].includes("Checked by gemini")
                && root.lines("reviewReply").includes("HALF"), "a stopped reviewer's check stays Unchecked, with its half reply still shown");
            root.check(root.send(1, root.spec(true)), "split swapped: sent");
            root.step = 5;
        } else if (root.step === 5 && !t.round) {
            const cov = root.lines("reviewCoverage");
            root.check(a.check === "gaps" && b.check === "errors" && cov[0].startsWith("gaps") && cov[0].includes("mistral") && cov[1].startsWith("errors") && cov[1].includes("gemini"),
                "swapped: the checks follow the new assignment, not the earlier one");
            root.check(root.send(1, null), "an Ask both after it: sent");
            root.check(root.lines("reviewCoverage").length === 0 && root.lines("reviewCoverageTitle").length === 0, "and it shows no coverage from the split before it");
            root.step = 6;
        } else if (root.step === 6 && !t.round) {
            root.check(a.check === "" && b.check === "" && a.passed && b.passed && root.lines("reviewCoverage").length === 0, "an Ask both has no checks");
            // Rows read back after a restart carry no check: nothing is claimed for them
            t.recovered = [{ attempt: "a900", sender: "mistral", ended: "stopped", words: ["stopped"], reply: "none", delivery: "unknown", text: "" },
                { attempt: "a901", sender: "gemini", ended: "stopped", words: ["stopped"], reply: "none", delivery: "unknown", text: "" }];
            t.changes++;
            root.check(root.lines("reviewCoverage").length === 0, "rows recovered after a restart claim no coverage");
            t.recovered = [];
            t.source = null;
            console.log("SPLIT DONE fails=" + root.fails);
            Qt.quit();
        }
    }
}
