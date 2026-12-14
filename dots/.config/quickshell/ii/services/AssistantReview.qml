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
 * Copying sends nothing, starts no agent or program, and never reads or watches the clipboard: the user pastes
 * the brief wherever they choose. One preview at a time.
 * Sending to a reviewer is a second, separate thing, in two clicks of its own. openSend() asks the review controller
 * (services/team/TeamController.qml) for a managed preview of the same request: where it would go, on which account,
 * and the exact text. send(id) then starts one review with exactly that text, once; the controller checks again that
 * the chat, the policy, the route and the account are the ones previewed. The reply is shown in the request list,
 * never in the chat. While the route gate is closed (TeamController.httpQualified) openSend() only reports that
 * sending is not enabled, and the saved key is not read at all.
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
        root.managed = null; // what would be sent is now another text: the user opens Send again and reads it
        root.sent = false;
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
        root.managed = null;
        root.sent = false;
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

    // --- Sending the previewed brief to one reviewer (the managed route) ---

    // The managed preview of the brief on screen, or null while the user has not asked for it:
    // { ok, why, id, request, text, route }. route: TeamController.httpProfile() (where it goes: provider, model,
    // endpoint, account slot). text: exactly what send() hands over. why: the controller's refusal when !ok
    property var managed: null
    // A managed preview that leaves the screen takes its consent with it, in the controller too
    property string managedId: ""
    onManagedChanged: {
        const id = root.managed?.ok ? root.managed.id : "";
        if (root.managedId !== "" && root.managedId !== id) TeamController.withdraw(root.managedId);
        root.managedId = id;
    }
    // The attempt send() started last and the answer it was for (the box says so until the preview changes), and
    // how many were started since the shell began (the tests read it)
    property string sentAttempt: ""
    // True from a successful Send until the preview changes or closes
    property bool sent: false
    property var sentFor: null
    property int sends: 0

    // Which saved key this is. It moves on every change of the stored keys, also on a removal or when the same key
    // is put back, so a consent given before the change is no consent after it
    property int accountRevision: 1
    Connections {
        target: KeyringStorage
        function onKeyringDataChanged() { root.accountRevision += 1; }
        function onLoadedChanged() { root.accountRevision += 1; }
    }
    // The account for the route, read from memory when the controller asks (at the preview, at Send, and again
    // right before the request is written). A property, so a test can put a made-up account in its place. The key
    // goes from here to the controller's worker only; nothing in this file shows, logs or keeps it
    property var readAccount: function () {
        if (!KeyringStorage.loaded) return null;
        const route = TeamController.httpProfile();
        const key = KeyringStorage.keyringData?.apiKeys?.[route.account];
        if (typeof key !== "string" || key === "") return null;
        return Object.assign(route, { "key": key, "revision": root.accountRevision });
    }

    // One revision per slot. An edit to one account must not stop the other
    // stream. Keep this observer dormant when either route is unqualified.
    readonly property QtObject pairAccounts: QtObject {
        readonly property bool active: TeamController.pairEnabled && KeyringStorage.loaded
        readonly property string first: active ? KeyringStorage.keyringData?.apiKeys?.mistral ?? "" : ""
        readonly property string second: active ? KeyringStorage.keyringData?.apiKeys?.gemini ?? "" : ""
        property int firstRevision: 1
        property int secondRevision: 1
        onFirstChanged: firstRevision++
        onSecondChanged: secondRevision++
    }

    function pairAccount(route) {
        if (!root.pairAccounts.active) return null;
        const first = route.providerId === "mistral";
        if (!first && route.providerId !== "gemini") return null;
        return Object.assign({}, route, {
            key: first ? root.pairAccounts.first : root.pairAccounts.second,
            revision: first ? root.pairAccounts.firstRevision : root.pairAccounts.secondRevision
        });
    }

    // The same request as the preview's, addressed to the reviewer instead of the clipboard
    function sendRequestFor(p): var {
        return Object.assign(root.requestFor(p, p.action, p.range), { "destination": TeamController.httpProfile().model });
    }

    // Opens the managed preview for the brief on screen. Nothing is sent
    function openSend(): bool {
        const p = root.preview;
        if (p === null || p.binding === null) return false;
        if (!root.current()) {
            root.close("changed");
            return false;
        }
        const request = root.sendRequestFor(p);
        const planned = TeamController.planHttp(p.service, request, () => root.readAccount());
        root.managed = {
            "ok": planned.ok === true, "why": planned.ok ? "" : (planned.why ?? "refused"),
            "id": planned.ok ? planned.id : "", "request": request, "text": planned.ok ? planned.text : "",
            "route": TeamController.httpProfile()
        };
        // The copied brief is no longer the selected one of the request list: one brief at a time
        if (planned.ok) root.planned = null;
        return planned.ok === true;
    }

    function closeSend() {
        root.managed = null;
    }

    // Send, for the managed preview `id` and no other: "sent" (a review was started with it; whether the request
    // arrived is the request list's to say), "changed" (the chat is no longer the one previewed: closed, nothing
    // sent) or "refused" (no such managed preview on screen, or the controller refused: managed.why says why, and
    // nothing was sent). The id is the one the Send button was made for: a button from an earlier preview, clicked
    // late, names an id that is no longer on screen and sends nothing, whatever is on screen now
    function send(id: string): string {
        const p = root.preview, m = root.managed;
        if (p === null || m === null || !m.ok || id === "" || m.id !== id) return "refused";
        // What is sent is the brief the box shows, character for character, or nothing
        if (!root.current() || m.text !== p.text
                || !Plan.bindingMatches(p.binding, Object.assign({}, m.request, { "destination": "clipboard" }))) {
            root.close("changed");
            return "changed";
        }
        const started = TeamController.startHttp(m.id, m.request);
        if (!started.ok) {
            root.managed = Object.assign({}, m, { "ok": false, "why": started.why ?? "refused" });
            return "refused";
        }
        root.sends += 1;
        root.sentAttempt = started.attempt;
        root.sentFor = { "service": p.service, "answer": p.answer };
        root.managed = null;
        root.sent = true;
        return "sent";
    }

    // Ask again, from the request list: the preview of the same answer, opened anew in the chat. Nothing is sent;
    // the user reads the new preview and sends it themselves
    function again(): bool {
        const last = root.sentFor;
        if (last === null || !root.open(last.service, last.answer)) return false;
        TeamController.showChat();
        return true;
    }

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
