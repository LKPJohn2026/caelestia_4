pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import "attempts.js" as Attempts
import "plan.js" as Plan
import "policy.js" as Policy
import "profiles.js" as Profiles

// caelestia4: views observe this shell singleton. Only an explicit start advances
// a preview to two simulated reviews. Neither worker has a transport to Single.
Singleton {
    id: root

    readonly property int ai: Config.options?.policies?.ai ?? 0
    readonly property bool review: Config.options?.ai?.review?.enabled === true
    property var policy: null
    onAiChanged: refreshPolicy()
    onReviewChanged: refreshPolicy()
    Component.onCompleted: refreshPolicy()

    property var book: Attempts.newBook({ maxLive: 2, maxAttempts: 16, maxOpen: 1 })
    property var workers: []
    property var room: []
    readonly property int roomLimit: 16
    readonly property int replyLimit: 4096
    property int starts: 0
    property int changes: 0
    property var source: null
    property var brief: null
    property int serial: 0
    readonly property string nonce: Math.random().toString(36).slice(2)

    // Which page the Assistant shows, in the drawer and in its detached window alike: "chat" or "reviews" (the
    // request list, assistant/ReviewList.qml). It lives here, not in a view, so opening the Assistant on the list
    // can be decided before any chat page exists: the chat pages are what start the selected agent and take a
    // staged hand-off or a dictated text, and looking at a request must do none of that.
    property string page: "chat"

    function showReviews() {
        if (Policy.refusal(policy, policy?.revision)) return false;
        page = "reviews";
        return true;
    }

    function showChat() {
        page = "chat";
    }

    // Replies the user pasted in for the selected brief, after taking the copied brief to a tool of their own.
    // Each is { briefId, text, source: "user-supplied" }: the shell did not see where it came from and checks
    // nothing in it. Kept in memory only, with the brief: clear() and a new chat drop them.
    property var imports: []
    readonly property int importLimit: 8
    readonly property int importChars: 65536

    // An explicit import into the brief `id`. Refused when that brief is no longer the selected one, when its chat,
    // link or policy revision moved (current()), and over the bounds. It sends nothing and marks nothing reviewed.
    function importReply(id, request, text) {
        const why = Policy.refusal(policy, brief?.revision);
        if (why) return Attempts.refuse(why);
        if (!current(id, request)) return Attempts.refuse("stale-brief");
        if (typeof text !== "string" || text.trim() === "") return Attempts.refuse("empty");
        if (text.length > importChars) return Attempts.refuse("too-long");
        if (imports.length >= importLimit) return Attempts.refuse("too-many");
        imports.push({ briefId: id, text: text, source: "user-supplied" });
        changes++;
        return { ok: true, why: "" };
    }

    function refreshPolicy() {
        const next = Policy.update(policy, ai, review);
        if (next === policy) return;
        policy = next;
        if (Policy.refusal(policy, policy.revision)) page = "chat"; // no list to show with Review or the AI off
        if (!source) return;
        if (Policy.refusal(policy, policy.revision)) clear();
        else panic();
    }

    // Subscribe only to the service supplied with a preview. Discovery must
    // never instantiate either chat backend.
    Connections {
        target: root.source
        function onChatTokenChanged() { root.clear(); }
    }

    function clear() {
        pulse.stop();
        source = null;
        brief = null;
        workers = [];
        room = [];
        imports = [];
        // A stale view or callback may still hold an id from the previous chat.
        const fresh = Attempts.newBook(book.limits);
        fresh.nextAttempt = book.nextAttempt;
        fresh.nextDecision = book.nextDecision;
        book = fresh;
        changes++;
    }

    function profiles() {
        return Policy.refusal(policy, policy?.revision) ? [] : Profiles.list();
    }

    // One selected manual brief. The id identifies this preview, never a
    // message. The caller supplies the same request shape as AssistantReview.
    function plan(service, request) {
        const why = Policy.refusal(policy, policy?.revision);
        if (why) return Attempts.refuse(why);
        const built = Plan.brief(request);
        if (!built.ok) return built;
        if (built.binding.bytes > Plan.DEFAULT_MAX_BYTES || !service
                || service.chatToken !== built.binding.chat || !service.linkValid(request.link))
            return Attempts.refuse("invalid-brief");
        if (source && source !== service) {
            if (Attempts.liveCount(book)) return Attempts.refuse("busy");
            clear();
        }
        source = service;
        const id = nonce + "-" + (++serial);
        brief = { id: id, binding: built.binding, revision: policy.revision, started: false };
        changes++;
        return { ok: true, id: id, text: built.text, profiles: profiles() };
    }

    function current(id, request) {
        return !!brief && brief.id === id && !Policy.refusal(policy, brief.revision)
            && source?.chatToken === brief.binding.chat && Plan.bindingMatches(brief.binding, request)
            && source.linkValid(request.link);
    }

    function start(id, request) {
        const why = Policy.refusal(policy, brief?.revision);
        if (why) return Attempts.refuse(why);
        if (!current(id, request) || brief.started) return Attempts.refuse("stale-brief");
        if (Attempts.liveCount(book)) return Attempts.refuse("busy");
        brief.started = true;
        const now = Date.now();
        workers = [];
        for (const profile of profiles()) {
            const opened = Attempts.openAttempt(book, {
                run: id + "/" + profile.providerId, profileRevision: profile.revision,
                policyRevision: policy.revision, now: now
            });
            if (!opened.ok) {
                panic();
                return opened;
            }
            workers.push({ attempt: opened.attempt, generation: opened.generation,
                sender: profile.providerId, action: profile.permissions[0], revision: policy.revision,
                deadline: now + 60000, phase: "starting", answer: "", text: "" });
            starts++;
        }
        pulse.start();
        changes++;
        return { ok: true };
    }

    function live(w, now) {
        const state = Attempts.status(book, w.attempt);
        if (!state || state.ended) return false;
        if (state.generation !== w.generation || now >= w.deadline || Policy.refusal(policy, w.revision)) {
            Attempts.endAttempt(book, w.attempt, "interrupted", now);
            changes++;
            return false;
        }
        return true;
    }

    function ask(w, nativeId, now) {
        if (!live(w, now)) return Attempts.refuse("inactive");
        return Attempts.request(book, { attempt: w.attempt, generation: w.generation,
            nativeId: nativeId, nativeType: "permission", action: w.action,
            answers: ["allow", "deny"], policyRevision: policy.revision, expiresAt: w.deadline, now: now });
    }

    function decide(card, answer) {
        // Read the view's fields once before looking up the live worker.
        const click = Attempts.capture(card, ["attempt", "generation", "decision", "action", "policyRevision"]);
        const why = Policy.refusal(policy, click?.policyRevision);
        if (why) return Attempts.refuse(why);
        const w = workers.find(item => item.attempt === click.attempt);
        const now = Date.now();
        if (!w || !live(w, now) || click.generation !== w.generation || click.actionText !== JSON.stringify(w.action)
                || click.decision !== w.decision) return Attempts.refuse("stale-card");
        const result = Attempts.decide(book, { decision: click.decision, answer: answer,
            action: w.action, policyRevision: policy.revision, now: now });
        if (result.ok) {
            w.answer = result.response.answer;
            w.phase = "responding";
            Attempts.note(book, w.attempt, "seen", true, now);
            if (w.answer === "allow") Attempts.note(book, w.attempt, "authorized", true, now);
        }
        changes++;
        return result;
    }

    function cancel(attempt) {
        if (!review || !ai) return Attempts.refuse("disabled");
        const result = Attempts.endAttempt(book, attempt, "stopped", Date.now());
        if (result.ok) changes++;
        return result;
    }

    function panic() {
        if (!source) return;
        pulse.stop();
        brief = null;
        for (const w of workers) Attempts.endAttempt(book, w.attempt, "stopped", Date.now());
        changes++;
    }

    function reply(attempt, generation, text) {
        const w = workers.find(item => item.attempt === attempt);
        const now = Date.now();
        if (!w || generation !== w.generation || w.phase !== "responding" || !live(w, now)) return;
        w.text = text.slice(0, replyLimit);
        const quality = text.length > replyLimit ? "partial" : "complete";
        Attempts.note(book, attempt, "reply", quality, now);
        Attempts.endAttempt(book, attempt, "finished", now);
        room.push({ sender: w.sender, attempt: attempt, text: w.text, reply: quality });
        if (room.length > roomLimit) room.shift();
    }

    // The fixture can simulate an uncertain handoff. There is no retry path.
    property var delivery: function (sender) { return "sent"; }

    function advance() {
        const now = Date.now();
        let changed = false;
        for (const w of workers) {
            if (!live(w, now) || w.phase === "waiting") continue;
            changed = true;
            if (w.phase === "starting") {
                const sent = delivery(w.sender) === "sent";
                Attempts.note(book, w.attempt, "delivery", sent ? "sent" : "unknown", now);
                const card = sent ? ask(w, 0, now) : null;
                if (!card?.ok) {
                    Attempts.endAttempt(book, w.attempt, "interrupted", now);
                    continue;
                }
                w.decision = card.decision;
                w.phase = "waiting";
            } else if (w.phase === "responding") {
                reply(w.attempt, w.generation, w.sender + "/" + w.answer);
            }
        }
        if (!Attempts.liveCount(book)) pulse.stop();
        if (changed) changes++;
    }

    Timer {
        id: pulse
        interval: 100
        repeat: true
        onTriggered: root.advance()
    }

    function snapshot() {
        // A binding on this counter sees in-place changes to the book. Never
        // give a drawer a mutable reference to a worker or a room entry.
        return { version: changes, starts: starts, cards: Attempts.openDecisions(book),
            attempts: workers.map(w => Object.assign(Attempts.status(book, w.attempt),
                { sender: w.sender, answer: w.answer, text: w.text })),
            room: room.map(post => Object.assign({}, post)),
            brief: brief ? { id: brief.id, started: brief.started } : null,
            imports: imports.map(item => Object.assign({}, item)) };
    }
}
