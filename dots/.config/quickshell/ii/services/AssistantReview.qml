pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import qs.services.team
import "team/plan.js" as Plan

/**
 * caelestia4: the Review preview of one finished answer, and the one thing it can do: copy the brief it shows.
 * With ai.review.enabled on, the sidebar offers Review on an answer that is linked to its question (services/ai/link.js,
 * through Ai.answerLink or AcpClient.answerLink). open() builds the brief (services/team/plan.js) from the two
 * messages as they are now and keeps what it showed. The user reads it, chooses between a second opinion (the question
 * alone) and a check of the answer (all of it, or the part selected in the preview), and only then clicks Copy review
 * brief. copy() checks again that the chat is still the one previewed, message for message and byte for byte, and
 * only then writes the text to the clipboard. Anything else closes the preview and copies nothing.
 * Nothing here sends a message, starts an agent or a program, reads the clipboard or watches it, and nothing claims
 * that a review happened: the user pastes the brief wherever they choose. One preview at a time.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.ai?.review?.enabled ?? false
    onEnabledChanged: {
        if (root.enabled) return;
        root.close("");
        root.closedWhy = ""; // and no line about an old preview stays in the chat
        root.closedAnswer = null;
    }

    // The preview on screen, or null: { service, source, answer, question, link, action, range, text, binding, why }.
    // service: Ai or AcpClient. answer, question: the two messages. why: "" when text is the brief, else why there
    // is none (Plan.brief's reason)
    property var preview: null
    // Why the last preview closed without the user closing it: "" or "changed", and the answer it was for (the
    // sidebar says so under that answer, until Review is opened again)
    property string closedWhy: ""
    property var closedAnswer: null
    // True from a successful copy until the preview changes or closes
    property bool copied: false
    // How many briefs were written to the clipboard since the shell started (the tests read it)
    property int copies: 0
    // The clipboard write. A property, so a test can put its own in its place and the real clipboard is left alone
    property var writeClipboard: function (text) {
        Quickshell.clipboardText = text;
    }

    // Whether Review is offered for this message: the option is on and the answer is linked to its question
    function canReview(service, message): bool {
        if (!root.enabled || !service || !message) return false;
        return service.answerLink(message).ok === true;
    }

    function messageOf(service, id) {
        const key = service.messageIDs.find(k => String(k) === id);
        return key === undefined ? null : service.messageByID[key];
    }

    // The request for Plan.brief, read from the two messages now (their text as shown)
    function requestFor(p, action, range): var {
        return {
            "action": action,
            "destination": "clipboard",
            "link": p.link,
            "question": p.question?.content ?? "",
            "answer": p.answer?.content ?? "",
            "range": action === "check-answer" ? range : null,
            "evidence": []
        };
    }

    function rebuild(p, action, range) {
        const built = Plan.brief(root.requestFor(p, action, range));
        root.copied = false;
        root.preview = {
            "service": p.service, "source": p.source, "answer": p.answer, "question": p.question, "link": p.link,
            "action": action, "range": action === "check-answer" ? range : null,
            "text": built.text, "binding": built.binding, "why": built.why
        };
    }

    // Opens the preview for an answer. The first view is the second opinion: it shares the least
    function open(service, message): bool {
        root.closedWhy = "";
        root.closedAnswer = null;
        if (!root.canReview(service, message)) return false;
        const linked = service.answerLink(message);
        const question = root.messageOf(service, linked.link.questionId);
        if (question === null) return false;
        root.rebuild({ "service": service, "source": linked.link.source, "answer": message, "question": question,
            "link": linked.link }, "second-opinion", null);
        return true;
    }

    // The other review: a new preview, with a new binding
    function setAction(action: string) {
        if (root.preview === null || Plan.ACTIONS.indexOf(action) < 0 || action === root.preview.action) return;
        root.rebuild(root.preview, action, null);
    }

    // The part of the answer selected in the preview (offsets in the answer's text), or all of it (start === end)
    function setRange(start: int, end: int) {
        const p = root.preview;
        if (p === null || p.action !== "check-answer") return;
        const range = start === end ? null : { "start": Math.min(start, end), "end": Math.max(start, end) };
        if (JSON.stringify(range) === JSON.stringify(p.range)) return;
        root.rebuild(p, p.action, range);
    }

    function close(why: string) {
        if (root.preview === null) return;
        root.closedAnswer = why === "" ? null : root.preview.answer;
        root.preview = null;
        root.copied = false;
        root.closedWhy = why;
    }

    // Whether the preview still shows what a brief built now would be: the same chat, the same two messages at the
    // same revisions, the same text
    function current(): bool {
        const p = root.preview;
        if (p === null || !root.enabled || p.binding === null) return false;
        if (!p.service.linkValid(p.link)) return false;
        return Plan.bindingMatches(p.binding, root.requestFor(p, p.action, p.range));
    }

    // Copy review brief: "copied", "changed" (the chat is no longer the one previewed: closed, nothing copied) or
    // "refused" (there is no brief to copy, or no preview)
    function copy(): string {
        const p = root.preview;
        if (p === null || p.binding === null) return "refused";
        if (!root.current()) {
            root.close("changed");
            return "changed";
        }
        const outgoing = p.text;
        if (!Plan.outgoingMatches(p.binding, outgoing)) {
            root.close("changed");
            return "changed";
        }
        root.writeClipboard(outgoing);
        root.copies += 1;
        root.copied = true;
        // The copied brief becomes the selected one of the request list (TeamController.plan gives it an id of its
        // own): a reply the user brings back can then be imported for exactly this brief. Nothing is started
        const request = root.requestFor(p, p.action, p.range);
        const planned = TeamController.plan(p.service, request);
        root.planned = planned.ok ? { "id": planned.id, "request": request } : null;
        return "copied";
    }

    // The brief copied last, as the request list knows it: { id, request }, or null
    property var planned: null

    // A reply the user pasted for the brief `id` (assistant/ReviewList.qml). Refused unless that brief is still the
    // one copied last and still current (TeamController.importReply checks the chat, the link and the policy)
    function importReply(id: string, text: string): var {
        if (root.planned === null || root.planned.id !== id) return { "ok": false, "why": "stale-brief" };
        return TeamController.importReply(id, root.planned.request, text);
    }

    // The chat moved on (a new message, a deletion, a cleared or loaded chat, another agent): the preview goes
    Connections {
        target: root.preview?.service ?? null
        function onMessageIDsChanged() {
            root.close(root.preview !== null && root.preview.service.linkValid(root.preview.link) ? "" : "changed");
        }
    }
    // The chat was cleared or another one loaded (its token is new), or the agent behind it is another one
    Connections {
        target: root.preview?.service ?? null
        ignoreUnknownSignals: true
        function onChatTokenChanged() { root.close(""); }
        function onAgentNameChanged() { root.close(""); }
    }
    // Either message was edited
    Connections {
        target: root.preview?.answer ?? null
        function onRevisionChanged() { root.close("changed"); }
        function onContentChanged() { if (!root.current()) root.close("changed"); }
    }
    Connections {
        target: root.preview?.question ?? null
        function onRevisionChanged() { root.close("changed"); }
        function onContentChanged() { if (!root.current()) root.close("changed"); }
    }
    // The built-in assistant or the agent was chosen instead
    readonly property string backend: Config.options?.ai?.backend ?? "builtin"
    onBackendChanged: root.close("")
}
