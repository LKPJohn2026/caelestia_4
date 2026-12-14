// caelestia4: Send in the Review box, for real: AiReviewBox.qml, AssistantReview.qml, ReviewList.qml and
// TeamController.qml, with a chat that has one question and one answer and no way to send. The buttons are clicked
// through their signal and the texts are read back from the items. Prints PASS/FAIL lines, one "PREVIEW <base64>"
// line with the brief the box shows right before each Send, and "SEND DONE fails=N". Run by run.py.
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.caelestia.assistant
import qs.modules.caelestia.assistant.aiChat
import qs.services
import qs.services.team

ShellRoot {
    id: root
    property int fails: 0
    property int step: 0
    property int ticks: 0
    property var mark: ({})
    readonly property string key1: "synthetic-key-one"
    readonly property string key2: "synthetic-key-two"
    readonly property string toolish: '<a href="x">click</a> {"tool_calls":[{"name":"run"}]} [Allow]'
    function check(ok, what) { console.log((ok ? "PASS " : "FAIL ") + what); if (!ok) root.fails += 1; }

    function all(item, name) {
        let out = [];
        if (!item) return out;
        if (item.objectName === name) out.push(item);
        for (const child of item.children ?? []) out = out.concat(all(child, name));
        if (item.item && (item.children ?? []).indexOf(item.item) < 0) out = out.concat(all(item.item, name));
        if (item.contentItem && (item.children ?? []).indexOf(item.contentItem) < 0) out = out.concat(all(item.contentItem, name));
        return out;
    }
    function shown(item, name) { return all(item, name).filter(i => i.visible); }
    function one(item, name) { return shown(item, name)[0] ?? null; }
    function everyText(item) {
        let out = [];
        if (!item || !item.visible) return out;
        if (typeof item.text === "string" && item.text.length > 0) out.push(item.text);
        for (const child of item.children ?? []) out = out.concat(everyText(child));
        return out;
    }

    property QtObject question: QtObject {
        property string content: "Q-731 Việt?"
        property int revision: 0
    }
    property QtObject answer: QtObject {
        property string content: "ANS-327 đầu. Phần 🔎 giữa. TAIL-915 cuối."
        property int revision: 0
    }
    QtObject {
        id: chat
        property string chatToken: "chat-one"
        property var messageIDs: ["q", "a"]
        property var messageByID: ({ "q": root.question, "a": root.answer })
        function answerLink(message) {
            if (message !== root.answer) return { "ok": false };
            return { "ok": true, "link": { "source": "builtin", "chat": chatToken, "questionId": "q", "answerId": "a",
                "turnId": "t", "questionRev": root.question.revision, "answerRev": root.answer.revision, "outcome": "complete" } };
        }
        function linkValid(link) {
            return link.chat === chatToken && link.questionRev === root.question.revision && link.answerRev === root.answer.revision;
        }
    }
    function saveKey(key) { KeyringStorage.keyringData = key === "" ? ({}) : ({ "apiKeys": { "mistral": key } }); }

    Item {
        width: 420; height: 1600
        Loader {
            id: holder
            width: 420
            active: AssistantReview.preview !== null
            sourceComponent: AiReviewBox { width: 420 }
        }
        ReviewList { id: list; y: 800; width: 420; height: 800 }
    }
    readonly property var box: holder.item
    readonly property var snap: TeamController.changes >= 0 ? TeamController.snapshot() : null
    readonly property var row: snap?.attempts?.[0] ?? null

    // The Send section, opened by its button; the brief the box shows goes to the log; then the Send button
    function openSend() {
        const b = root.one(root.box, "reviewSendOpen");
        if (b) b.clicked();
        return AssistantReview.managed;
    }
    function clickSend(quiet) { // quiet: no PREVIEW line, for a review that is ended before its request is written
        const before = AssistantReview.sends;
        const shownBrief = root.one(root.box, "reviewBrief").text; // read before the click
        root.one(root.box, "reviewSend").clicked();
        if (AssistantReview.sends !== before + 1) return false;
        if (!quiet) console.log("PREVIEW " + Qt.btoa(shownBrief));
        return true;
    }
    function refusal() { return root.one(root.box, "reviewSendRefusal")?.text ?? ""; }

    Component.onCompleted: {
        root.saveKey(root.key1);
        TeamController.initialize();
    }
    Timer {
        interval: 40; running: true; repeat: true
        onTriggered: {
            try {
                root.tick();
            } catch (e) {
                console.log("FAIL step " + root.step + " threw: " + e);
                root.fails += 1;
                root.ticks = 100000;
            }
            const s = root.snap, w = root.row;
            if (root.fails || root.ticks > 1500 || s.cleanup === "unconfirmed") {
                console.log("STATE step " + root.step + " cleanup " + s.cleanup + " round " + (TeamController.round !== null)
                    + " row " + JSON.stringify(w ? { ended: w.ended, error: w.error, reply: w.reply, delivery: w.delivery, passed: w.passed, len: w.text.length } : null)
                    + " managed " + (AssistantReview.managed?.why ?? "-"));
                console.log("SEND DONE fails=" + Math.max(1, root.fails));
                Qt.quit();
            }
        }
    }
    function localTick() {
        const w = root.row;
        if (step === 0 && snap.cleanup === "ready") {
            Config.options.policies.ai = 2;
            AssistantReview.readAccount = () => { root.check(false, "unexpected key lookup"); return null; };
            check(!TeamController.pairEnabled && AssistantReview.open(chat, answer), "local only, no parallel review");
            const m = openSend();
            const facts = one(box, "reviewSendFacts").text;
            check(m.ok && facts.includes("127.0.0.1:11434") && facts.includes("qwen3.5:2b")
                && facts.includes("No account") && !facts.includes("leaves this PC"), "local disclosure");
            one(box, "reviewSendCancel").clicked();
            check(AssistantReview.send(m.id) === "refused" && !TeamController.round, "cancel before send");
            const req = Object.assign({}, m.request, { question: "界".repeat(2001) });
            check(TeamController.planHttp(chat, req).why === "too-long", "local limit in UTF-8 bytes");
            check(openSend().ok && clickSend(), "send to local worker");
            step++;
        } else if (step === 1 && !TeamController.round && w?.ended) {
            check(w.passed && w.sender === "ollama" && one(list, "reviewReply")?.text === "FINISH", "local attribution");
            one(box, "reviewCheckAnswer").clicked();
            check(openSend().ok && clickSend(), "separate critique");
            step++;
        } else if (step === 2 && w?.text === "HALF") {
            mark.stopAt = Date.now();
            one(list, "reviewStop").clicked();
            step++;
        } else if (step === 3 && !TeamController.round) {
            check(Date.now() - mark.stopAt < 4000 && w.ended === "stopped" && w.reply === "partial"
                && one(list, "reviewReplyUnknown")?.text.includes("Ollama"), "stalled local review stopped");
            Config.options.policies.ai = 0;
            check(!TeamController.planHttp(chat, {}).ok && !TeamController.pairEnabled, "AI off");
            console.log("SEND DONE fails=" + root.fails);
            Qt.quit();
        }
    }
    RoomStore { id: roomStore }
    function roomTick(room) {
        const client = TeamController.nativeRoom;
        const scenario = Quickshell.env("ROOM_SCENARIO");
        const w = root.row;
        if (step === 0 && snap.cleanup === "ready") {
            Config.options.policies.ai = 2;
            TeamController.showReviews();
            client.copyText = () => root.check(false, "unexpected clipboard write");
            AssistantReview.readAccount = () => { root.check(false, "unexpected key lookup"); return null; };
            client.list();
            step++;
        } else if ([1, 5, 9].includes(step) && client.phase === "rooms") {
            client.open(room);
            step++;
        } else if ([2, 6].includes(step) && client.phase === "members") {
            const m = client.members.find(person => person.member === "ollama");
            client.preview(m.member, m.generation);
            step++;
        } else if (step === 3 && client.phase === "preview" && scenario === "deleted") {
            step = 40;
            roomStore.run(["live", "delete", room], "", result => {
                check(result.ok, "deleted room while preview open");
                one(list, "nativeSend").clicked();
                step = 41;
            });
        } else if (step === 41 && !TeamController.round && client.phase === "uncertain") {
            check(!w?.passed && !w?.text, "no dispatch after room deletion");
            console.log("SEND DONE fails=" + root.fails);
            Qt.quit();
        } else if (step === 3 && client.phase === "preview" && ["late", "removed"].includes(scenario)) {
            one(list, "nativeSend").clicked();
            step = 42;
        } else if (step === 42 && client.late && scenario === "removed") {
            step = 40;
            roomStore.run(["live", "delete", room], "", result => {
                check(result.ok, "removed room after reservation before worker grant");
                client.late();
                step = 41;
            });
        } else if (step === 42 && client.late) {
            one(list, "reviewStop").clicked();
            step++;
        } else if (step === 43 && !TeamController.round) {
            client.late();
            client.late();
            check(w?.ended === "stopped", "late duplicate reservation after Stop cannot send");
            step++;
            roomStore.run(["live", "status", room], "", result => {
                check(result.members[0].state === "unknown", "late reservation remains unknown");
                console.log("SEND DONE fails=" + root.fails);
                Qt.quit();
            });
        } else if (step === 3 && !mark.changed && client.phase === "preview") {
            mark.changed = true;
            step = 30;
            roomStore.run(["live", "post", room], JSON.stringify({ to: ["ollama"], text: "CHANGED" }), result => {
                check(result.ok, "new message after preview");
                one(list, "nativeSend").clicked();
                step = 31;
            });
        } else if (step === 31 && !TeamController.round && client.phase === "uncertain") {
            check(!w?.passed && !w?.text, "stale preview blocked before dispatch");
            client.list();
            step = 1;
        } else if ([3, 7].includes(step) && client.phase === "preview") {
            const button = one(list, "nativeSend");
            check(!!button && one(list, "nativeRoute").text.includes("127.0.0.1:11434"), "explicit local room destination");
            if (!button) return;
            const id = client.ticket.id;
            console.log("PREVIEW " + Qt.btoa(one(list, "nativePreview").text));
            if (step === 7) TeamController.source = chat;
            button.clicked();
            TeamController.sendRoom(id);
            if (step === 7) {
                chat.chatToken = "other-chat";
                check(TeamController.source === null && TeamController.round !== null, "unrelated chat changes cannot cancel room work");
            }
            step++;
        } else if (step === 4 && !TeamController.round && client.phase === "saved") {
            check(w?.passed && w.text === "FINISH" && TeamController.source === null, "room reply outside chat");
            Config.options.policies.ai = 0;
            check(!TeamController.snapshot().attempts.length && !TeamController.workers.length,
                "AI off clears completed room worker and its preview");
            Config.options.policies.ai = 2;
            TeamController.showReviews();
            step++;
            roomStore.run(["live", "post", room], JSON.stringify({ to: ["ollama"], text: "ROOM-LATER" }), result => {
                check(result.ok, "another addressed post");
                client.list();
            });
        } else if (step === 8 && w?.text === "HALF") {
            one(list, "reviewStop").clicked();
            step++;
        } else if (step === 9 && !TeamController.round && client.phase === "uncertain") {
            check(w.ended === "stopped" && w.reply === "partial", "room Stop keeps only partial result");
            client.list();
        } else if (step === 10 && client.phase === "members") {
            check(client.members[0].state === "unknown" && client.members[1].state === "idle"
                && client.posts.filter(p => p.sender === "ollama").length === 1
                && !client.posts.some(p => p.text === "HALF"), "only complete room reply persisted, pending turn blocked");
            console.log("SEND DONE fails=" + root.fails);
            Qt.quit();
        }
    }
    function tick() {
        if (Quickshell.env("ROOM_TEST")) {
            root.ticks++;
            roomTick(Quickshell.env("ROOM_TEST"));
            return;
        }
        if (Quickshell.env("LOCAL_TEST") === "1") {
            root.ticks++;
            localTick();
            return;
        }
        {
            const s = root.snap, w = root.row;
            root.ticks += 1;
            if (root.step === 0 && s.cleanup === "ready") {
                // A restart keeps status only, without the old answer needed
                // to ask again. Two rows must stay attributed and inert.
                TeamController.recovered = ["mistral", "gemini"].map((sender, i) => ({
                    sender, attempt: "a" + (i + 1), generation: 1, ended: "interrupted", delivery: "unknown",
                    reply: "missing", text: "", words: ["interrupted", "reply-missing", "delivery-unknown"]
                }));
                TeamController.changes++;
                root.check(root.one(list, "reviewAskAgain") === null && root.one(list, "reviewReplyError") === null
                    && root.shown(list, "reviewReplyUnknown").length === 2 && root.one(list, "stopBoth") === null,
                    "recovered pair has no retry or invented error");
                TeamController.recovered = [];
                TeamController.changes++;
                root.check(AssistantReview.open(chat, root.answer) && root.box !== null, "Review opens on the answer");
                root.check(root.one(root.box, "reviewSendOpen") !== null && root.one(root.box, "reviewSendSection") === null
                    && root.one(root.box, "reviewSend") === null, "the Send section is closed until it is asked for");
                let m = root.openSend();
                const facts = root.one(root.box, "reviewSendFacts")?.text ?? "";
                root.check(m?.ok === true && facts.includes("api.mistral.ai") && facts.includes("mistral-medium-3-5")
                    && facts.includes("It leaves this PC") && facts.includes("Cost: not known here") && facts.includes("saved in this shell for mistral"),
                    "opening it says where the brief goes, on which account, and that the cost is not known");
                root.check(!root.everyText(root.box).some(t => t.includes(root.key1)) && JSON.stringify(m).indexOf(root.key1) < 0,
                    "the key is in no text of the box and not in the preview it holds");
                root.check(root.one(root.box, "reviewSend") !== null && AssistantReview.sends === 0 && s.attempts.length === 0,
                    "a Send button is offered, and nothing was sent by opening the section");
                const firstButton = root.one(root.box, "reviewSend"), firstId = m.id; // the second opinion's Send, kept
                root.one(root.box, "reviewSendCancel").clicked();
                root.check(AssistantReview.managed === null && root.one(root.box, "reviewSendSection") === null && AssistantReview.send(firstId) === "refused",
                    "Do not send closes the section, and Send without it is refused");
                // Check this answer: a part chosen backwards, ending right after an emoji
                root.one(root.box, "reviewCheckAnswer").clicked();
                const text = root.answer.content, from = text.indexOf("Phần"), to = text.indexOf("🔎") + 2;
                root.one(root.box, "reviewAnswer").select(to - 1, from); // cuts the emoji in two: no brief
                root.check(AssistantReview.preview.text === "" && root.one(root.box, "reviewSendOpen") === null && !AssistantReview.openSend(),
                    "a selection that cuts a character in two gives no brief and nothing to send");
                root.one(root.box, "reviewAnswer").select(to, from);
                m = root.openSend();
                root.check(m?.ok === true && m.text === root.one(root.box, "reviewBrief").text, "the part selected whole can be sent: the managed text is the brief shown");
                const old = { id: m.id, request: m.request };
                // The Send of the earlier preview, clicked late (a second view, a slow hand): it must not send this one
                try { firstButton.clicked(); } catch (e) {}
                root.check(AssistantReview.send(firstId) === "refused" && AssistantReview.sends === 0 && AssistantReview.managed?.ok === true
                    && root.one(root.box, "reviewSend") !== null && TeamController.round === null,
                    "a Send button kept from an earlier preview sends nothing, and the preview on screen stays as it is");
                root.check(root.clickSend() && AssistantReview.sent && (root.one(root.box, "reviewSent")?.text ?? "").startsWith("A review was started with this brief. Whether it arrived") && AssistantReview.managed === null,
                    "Send starts one review and says only that it was started, not that anything arrived");
                root.check(AssistantReview.send(old.id) === "refused" && !TeamController.startHttp(old.id, old.request).ok && AssistantReview.sends === 1,
                    "the same consent cannot send twice");
                root.step = 1;
            } else if (root.step === 1 && !TeamController.round && w?.ended) {
                root.check(w.passed && w.text === "FINISH" && root.one(list, "reviewReply")?.text === "FINISH"
                    && (root.one(list, "reviewReplyLabel")?.text ?? "").startsWith("mistral replied") && root.one(list, "reviewReplyError") === null
                    && root.one(list, "reviewReplyUnknown") === null, "the reply is shown in the request list under its sender, as not checked");
                root.check(s.room.length === 0 && s.cards.length === 0 && chat.messageIDs.length === 2 && root.answer.revision === 0,
                    "it is no post of the room, asks nothing, and the chat is as it was");
                root.one(root.box, "reviewSecondOpinion").clicked();
                root.check(AssistantReview.managed === null && !AssistantReview.sent, "another review is another preview: the Send section is closed again");
                root.check(root.openSend()?.ok === true && root.clickSend(), "second opinion: sent");
                root.step = 2;
            } else if (root.step === 2 && !TeamController.round && w?.ended) {
                root.check(w.passed && w.text === "FINISH", "second opinion: replied");
                // The key is replaced after the preview
                root.check(root.openSend()?.ok === true, "a new preview for the account cases");
                root.saveKey(root.key2);
                root.check(!root.clickSend() && AssistantReview.managed?.why === "route-changed" && root.refusal().startsWith("The saved key changed")
                    && root.one(root.box, "reviewSend") === null, "a key replaced after the preview: Send is refused in words, and its button goes");
                root.one(root.box, "reviewSendCancel").clicked();
                // Removed
                root.saveKey("");
                root.check(root.openSend()?.why === "setup-needed" && root.refusal().startsWith("No usable key") && root.one(root.box, "reviewSend") === null,
                    "no saved key: said in words, no Send button");
                root.one(root.box, "reviewSendCancel").clicked();
                // Put back: a consent given before the removal is not one after it
                root.saveKey(root.key2);
                root.check(root.openSend()?.ok === true, "the key is back: a preview again");
                root.saveKey("");
                root.saveKey(root.key2);
                root.check(!root.clickSend() && AssistantReview.managed?.why === "route-changed", "removed and put back after the preview: the old consent is refused");
                root.one(root.box, "reviewSendCancel").clicked();
                // A newer preview
                let m = root.openSend();
                const old = { id: m.id, request: m.request };
                root.one(root.box, "reviewCheckAnswer").clicked();
                root.check(AssistantReview.managed === null && !TeamController.startHttp(old.id, old.request).ok, "the Send of an older preview does nothing after a newer one");
                root.one(root.box, "reviewSecondOpinion").clicked();
                // The policy
                root.check(root.openSend()?.ok === true, "a preview for the policy case");
                Config.options.policies.ai = 2;
                root.check(!root.clickSend() && root.refusal() !== "", "local only after the preview: Send is refused");
                root.one(root.box, "reviewSendCancel").clicked();
                root.check(root.openSend()?.why === "local-only" && root.refusal().startsWith("The assistant is set to local only"), "local only: said in words");
                Config.options.policies.ai = 1;
                root.one(root.box, "reviewSendCancel").clicked();
                // The chat
                m = root.openSend();
                root.answer.revision += 1;
                root.check(AssistantReview.preview === null && root.box === null && AssistantReview.send(m.id) === "refused"
                    && !TeamController.startHttp(m.id, m.request).ok, "an edited answer closes the preview, and its Send does nothing");
                root.check(AssistantReview.sends === 2 && s.attempts.length === 1, "none of these sent anything");
                // A reply that stalls
                root.check(AssistantReview.open(chat, root.answer) && root.openSend()?.ok === true && root.clickSend(), "a new preview: sent");
                root.step = 3;
            } else if (root.step === 3 && w?.text === "HALF") {
                root.check(!w.ended && (root.one(list, "reviewReplyLabel")?.text ?? "").startsWith("mistral is replying") && root.one(list, "reviewAskAgain") === null,
                    "a reply on its way is labelled so");
                // A new preview while it runs disturbs nothing
                root.one(root.box, "reviewCheckAnswer").clicked();
                root.check(root.openSend()?.why === "busy" && root.refusal().startsWith("A review is running") && root.one(root.box, "reviewSend") === null,
                    "while a review runs another cannot be sent: said in words");
                root.check(TeamController.round !== null && !root.row.ended, "and the running one goes on");
                root.mark.stopAt = Date.now();
                root.one(list, "reviewStop").clicked();
                root.step = 4;
            } else if (root.step === 4 && !TeamController.round) {
                root.check(Date.now() - root.mark.stopAt < 4000 && w.ended === "stopped" && w.reply === "partial", "Stop ends the stalled review");
                root.check(root.one(list, "reviewReply")?.text === "HALF" && (root.one(list, "reviewReplyLabel")?.text ?? "").startsWith("mistral (cut short)")
                    && (root.one(list, "reviewReplyUnknown")?.text ?? "").startsWith("Stopping here does not tell the provider to stop"),
                    "the part that came stays, cut short, with what is not known about the provider");
                TeamController.showReviews();
                AssistantReview.close("");
                const before = AssistantReview.sends;
                root.one(list, "reviewAskAgain").clicked();
                root.check(TeamController.page === "chat" && AssistantReview.preview !== null && AssistantReview.managed === null
                    && AssistantReview.sends === before && TeamController.round === null, "Ask again opens a new preview in the chat and sends nothing");
                root.check(root.openSend()?.ok === true && root.clickSend(), "the new preview: sent");
                root.step = 5;
            } else if (root.step === 5 && !TeamController.round && w?.ended) {
                root.check(!w.passed && w.error === "unauthorized" && root.one(list, "reviewReplyError")?.text === "The provider refused the saved key."
                    && root.one(list, "reviewReply") === null && root.one(list, "reviewReplyUnknown") === null, "a key the provider refuses: one fixed sentence, no reply");
                root.check(root.openSend()?.ok === true && root.clickSend(), "again: sent");
                root.step = 6;
            } else if (root.step === 6 && !TeamController.round && w?.ended) {
                const reply = root.one(list, "reviewReply");
                root.check(w.passed && reply?.text === root.toolish && reply.textFormat === Text.PlainText && s.cards.length === 0
                    && root.one(list, "reviewCard") === null, "a reply that looks like a link, a tool call and a button is plain text, and no request");
                // The key changes right after Send, before the request is written: nothing leaves
                root.check(root.openSend()?.ok === true && root.clickSend(true), "sent, and the key is replaced at once");
                root.saveKey(root.key1);
                root.step = 61;
            } else if (root.step === 61 && !TeamController.round && w?.ended) {
                root.check(w.ended === "interrupted" && w.delivery === "not-sent" && w.error === "route-changed"
                    && (root.one(list, "reviewReplyError")?.text ?? "").endsWith("before the request was written. Nothing was sent.")
                    && root.one(list, "reviewReplyUnknown") === null && root.one(list, "reviewReply") === null,
                    "a key replaced before the request was written: the list says nothing was sent");
                // The key changes while the reply comes in: the request did leave
                root.check(root.openSend()?.ok === true && root.clickSend(), "sent again");
                root.step = 62;
            } else if (root.step === 62 && w?.text === "HALF") {
                root.saveKey(root.key2);
                root.step = 63;
            } else if (root.step === 63 && !TeamController.round && w?.ended) {
                root.check(w.ended === "interrupted" && w.delivery !== "not-sent" && w.error === "route-changed" && w.reply === "partial",
                    "a key replaced while the reply came in ends the review here");
                const said = root.one(list, "reviewReplyError")?.text ?? "";
                root.check(said.endsWith("changed while the review ran, so it was ended here.") && !said.includes("Nothing was sent")
                    && (root.one(list, "reviewReplyUnknown")?.text ?? "").startsWith("Stopping here does not tell the provider to stop")
                    && root.one(list, "reviewReply")?.text === "HALF", "and the list does not say nothing was sent: the part that came stays, with what is not known");
                root.check(root.openSend()?.ok === true && root.clickSend(), "once more: sent");
                root.step = 7;
            } else if (root.step === 7 && w?.text === "HALF") {
                Config.options.ai.review.enabled = false;
                root.check(AssistantReview.preview === null && AssistantReview.managed === null, "Review off: the preview goes");
                root.step = 8;
            } else if (root.step === 8 && !TeamController.round) {
                root.check(!AssistantReview.open(chat, root.answer) && !AssistantReview.openSend() && AssistantReview.send("any") === "refused"
                    && AssistantReview.sends === 8, "Review off: nothing is offered and nothing can be sent");
                TeamController.source = null; // the chat object goes before the controller does
                console.log("SEND DONE fails=" + root.fails);
                Qt.quit();
            }
        }
    }
}
