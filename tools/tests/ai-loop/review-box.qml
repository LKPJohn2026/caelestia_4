// caelestia4: the Review preview box (aiChat/AiReviewBox.qml) built for real, offscreen, with the real Ai.qml,
// AssistantReview.qml, link.js and plan.js, and stub colours and controls (stubs-box/). Its texts are read back from
// the items, its buttons are clicked through their signal, and the clipboard write is a stand-in.
// Prints PASS/FAIL lines and "REVIEW BOX DONE fails=N". Run by run.sh.
import QtQuick
import Quickshell
import qs.services
import qs.services.ai
import qs.services.team
import qs.modules.common
import qs.modules.caelestia.assistant.aiChat

ShellRoot {
    id: root
    property int fails: 0
    property var clip: []
    function check(ok, what) { console.log((ok ? "PASS " : "FAIL ") + what); if (!ok) root.fails += 1; }
    function texts(item) {
        let out = [];
        if (!item.visible) return out;
        if (typeof item.text === "string" && item.text.length > 0) out.push(item.text);
        for (const child of item.children) out = out.concat(texts(child));
        return out;
    }
    function named(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children) {
            const hit = named(child, name);
            if (hit) return hit;
        }
        return null;
    }
    property AiMessageData question: AiMessageData {
        role: "user"; part: "question"; turnId: "t1"; done: true
        content: "QUESTION-731 why?"; rawContent: "QUESTION-731 why?"
    }
    property AiMessageData answer: AiMessageData {
        role: "assistant"; part: "answer"; turnId: "t1"; outcome: "complete"; done: true
        content: "ANSWER-327 because. And more."; rawContent: "ANSWER-327 because. And more."
    }
    Item {
        width: 400
        height: 900
        Loader {
            id: holder
            width: 400
            active: AssistantReview.preview !== null
            sourceComponent: AiReviewBox { width: 400 }
        }
    }
    Timer {
        interval: 200; running: true
        onTriggered: {
            AssistantReview.writeClipboard = text => { root.clip.push(text); };
            Ai.messageByID = ({ "q": root.question, "a": root.answer });
            Ai.messageIDs = ["q", "a"];
            Config.options.ai.review.enabled = true;
            root.check(AssistantReview.open(Ai, root.answer) && holder.item !== null, "it opens for a linked answer");
            const box = holder.item;
            let t = root.texts(box);
            console.log("TEXTS1 " + JSON.stringify(t));
            root.check(t.includes("Review: preview") && t.some(x => x.startsWith("Goes to: the clipboard. Nothing is sent")), "it names the destination and says nothing is sent");
            root.check(t.includes("Second opinion") && t.includes("Check this answer") && t.includes("Copy review brief") && t.includes("Close"), "both reviews, Copy and Close are there");
            root.check(t.some(x => x.startsWith("Second opinion shares your question only")) && t.some(x => x.includes("QUESTION-731"))
                && !t.some(x => x.includes("ANSWER-327")), "second opinion: the question is shown, the answer nowhere");
            root.check(root.named(box, "reviewBrief").text === AssistantReview.preview.text && root.named(box, "reviewBrief").readOnly, "the brief is shown whole, and cannot be edited");
            root.check(!t.includes("Copied") && root.clip.length === 0, "nothing is copied by opening it");
            // Send to a reviewer, as shipped: the route gate is closed, so the section says so and offers no Send
            let reads = 0;
            AssistantReview.readAccount = () => { reads += 1; return null; };
            Config.options.policies.ai = 1;
            root.check(TeamController.httpQualified === false && root.named(box, "reviewSendOpen").visible && !root.named(box, "reviewSendSection").visible,
                "the route gate is closed in this shell, and the Send section starts closed");
            root.named(box, "reviewSendOpen").clicked();
            t = root.texts(box);
            root.check(AssistantReview.managed?.why === "not-enabled" && root.named(box, "reviewSendSection").visible
                && t.some(x => x.startsWith("Sending to a reviewer is not enabled in this version yet. Nothing is sent."))
                && t.some(x => x.includes("api.mistral.ai") && x.includes("It leaves this PC")) && root.named(box, "reviewSend") === null,
                "opened, it says where a brief would go and that sending is not enabled, with no Send button");
            const req = AssistantReview.managed.request;
            root.check(AssistantReview.send("any") === "refused" && AssistantReview.send("") === "refused" && TeamController.planHttp(Ai, req, () => { reads += 1; return null; }).why === "not-enabled"
                && TeamController.startHttp("any", req).why === "not-enabled" && reads === 0 && AssistantReview.sends === 0
                && TeamController.snapshot().attempts.length === 0, "nothing can send while the gate is closed, and the saved key is never read");
            root.named(box, "reviewSendCancel").clicked();
            root.check(AssistantReview.managed === null && !root.named(box, "reviewSendSection").visible && root.clip.length === 0, "Do not send closes the section");
            root.named(box, "reviewCheckAnswer").clicked();
            t = root.texts(box);
            console.log("TEXTS2 " + JSON.stringify(t));
            root.check(AssistantReview.preview.action === "check-answer" && t.includes("Check this answer shares your question and the whole answer.")
                && root.named(box, "reviewAnswer").visible && root.named(box, "reviewAnswer").text === root.answer.content
                && root.named(box, "reviewBrief").text.includes("ANSWER-327 because. And more."), "check this answer: says what is shared, and shows it");
            root.named(box, "reviewAnswer").select(0, 10);
            t = root.texts(box);
            root.check(AssistantReview.preview.range?.end === 10 && t.some(x => x.includes("the selected part of the answer (10 characters)"))
                && root.named(box, "reviewBrief").text.includes("ANSWER-327\n") && !root.named(box, "reviewBrief").text.includes("because"), "a selection in the answer narrows the brief to it");
            root.named(box, "reviewCopy").clicked();
            t = root.texts(box);
            root.check(root.clip.length === 1 && root.clip[0] === AssistantReview.preview.text && t.includes("Copied") && !t.includes("Copy review brief"),
                "Copy review brief copies the shown text and then says Copied");
            root.named(box, "reviewSecondOpinion").clicked();
            t = root.texts(box);
            root.check(t.includes("Copy review brief") && !t.includes("Copied") && !root.named(box, "reviewBrief").text.includes("ANSWER-327") && root.clip.length === 1,
                "back to the second opinion: a new preview, not copied");
            // A brief that cannot be built shows why, and Copy is off
            root.answer.revision += 1;
            root.check(AssistantReview.preview === null && holder.item === null, "an edit closes the box");
            root.answer.content = "\ud83d lone";
            AssistantReview.open(Ai, root.answer);
            AssistantReview.setAction("check-answer");
            t = root.texts(holder.item);
            root.check(t.includes("This text cannot be copied as it is, so no brief is offered.") && root.named(holder.item, "reviewCopy").disabled
                && AssistantReview.copy() === "refused" && root.clip.length === 1, "a brief that cannot be built is refused in words, and Copy is off");
            root.named(holder.item, "reviewClose").clicked();
            root.check(AssistantReview.preview === null && AssistantReview.closedWhy === "", "Close closes it");
            // A selection made backwards, across accents and emoji: exactly that part, whole
            const uni = "\ud83d\udd0e LEFT | Vi\u1ec7t Nam \ud83d\udc69\u200d\ud83d\udcbb | RIGHT", part = "Vi\u1ec7t Nam \ud83d\udc69\u200d\ud83d\udcbb";
            root.answer.content = uni;
            AssistantReview.open(Ai, root.answer);
            AssistantReview.setAction("check-answer");
            root.named(holder.item, "reviewAnswer").select(uni.indexOf(part) + part.length, uni.indexOf(part));
            let brief = AssistantReview.preview.text;
            const shown = root.named(holder.item, "reviewBrief").text; // read before Copy
            t = root.texts(holder.item);
            root.check(brief.includes(part + "\n") && !brief.includes("LEFT") && !brief.includes("RIGHT") && !brief.includes("|")
                && AssistantReview.copy() === "copied" && root.clip.length === 2 && root.clip[1] === brief, "a backwards selection across accents and emoji is copied whole and alone");
            root.check(shown === root.clip[1] && shown.includes(part), "what the box showed is, character for character, what was copied");
            root.check(t.some(x => x.startsWith("This brief holds 1 characters that do not show")), "the zero-width character in it is counted beside the brief, not replaced in it");
            // Indented code and a tab: shown and copied as they are
            root.answer.revision += 1;
            const code = "def f():\n    return 1\n\tdone";
            root.answer.content = code;
            AssistantReview.open(Ai, root.answer);
            root.named(holder.item, "reviewCheckAnswer").clicked();
            const shownCode = root.named(holder.item, "reviewBrief").text;
            root.check(shownCode.includes(code) && shownCode === AssistantReview.preview.text && AssistantReview.copy() === "copied" && root.clip[2] === shownCode
                && !root.texts(holder.item).some(x => x.includes("do not show")), "indented code and a tab are shown and copied unchanged, with no note");
            // Check, select a part, Second opinion, Check again: the old selection is gone with its preview
            root.named(holder.item, "reviewAnswer").select(0, 3);
            root.named(holder.item, "reviewSecondOpinion").clicked();
            root.named(holder.item, "reviewCheckAnswer").clicked();
            root.check(AssistantReview.preview.range === null && root.named(holder.item, "reviewAnswer").selectedText === ""
                && root.named(holder.item, "reviewBrief").text.includes(code), "going to the second opinion and back drops the selection: the whole answer again");
            root.clip.pop();
            brief = AssistantReview.preview.text;
            // The text about to leave is checked against the preview itself: one that differs is not copied
            AssistantReview.setAction("second-opinion");
            AssistantReview.preview.text = AssistantReview.preview.text.replace("\n", "");
            root.check(AssistantReview.copy() === "changed" && root.clip.length === 2 && AssistantReview.preview === null && holder.item === null
                && AssistantReview.closedWhy === "changed", "text that differs from the previewed brief is not copied, and the preview closes");
            // A cleared chat: the preview goes, and its old Copy does nothing
            AssistantReview.open(Ai, root.answer);
            root.check(AssistantReview.preview !== null, "it opens again");
            Ai.clearMessages();
            root.check(AssistantReview.preview === null && AssistantReview.copy() === "refused" && root.clip.length === 2, "clearing the chat closes it, and nothing more is copied");
            console.log("REVIEW BOX DONE fails=" + root.fails);
            Qt.quit();
        }
    }
}
