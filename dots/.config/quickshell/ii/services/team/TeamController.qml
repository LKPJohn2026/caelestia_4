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

    // Cleanup belongs to the shell, even after clear() removes a chat's book.
    // A new pair waits for the supervisor AND each pending stop to settle.
    property bool initialized: false
    property bool known: false
    property string cleanup: "checking"
    property var recovered: []
    property var round: null
    // This id distinguishes shell instances. The helper verifies worker
    // ownership independently by UID, cgroup and process start time.
    readonly property string instance: {
        let id = "";
        for (let i = 0; i < 32; i++) id += Math.floor(Math.random() * 16).toString(16);
        return id;
    }

    ReviewTransport { id: transport }

    function initialize() {
        if (initialized) return;
        initialized = true;
        transport.runHelper(["startup", instance], null, result => {
            if (result.rows?.length) known = true;
            recovered = (result.rows || []).filter(row => row.end !== "finished").map(row => ({
                attempt: row.attempt, sender: row.sender, generation: 1, ended: row.end,
                execution: row.end, delivery: "unknown", reply: "missing", open: 0,
                text: "", answer: "", seen: false, authorized: false, passed: false,
                words: [row.end, "reply-missing", "delivery-unknown"]
            }));
            cleanup = result.ok && (!known || verified(transport.registry())) ? "ready" : "unconfirmed";
            changes++;
        });
    }

    Component.onDestruction: {
        if (round) transport.shutdown(instance);
    }

    function verified(state) {
        // A verified panic sweep can rebuild a lost registry without an
        // owner. Only a completely empty registry may be claimed on launch.
        const recoveredEmpty = state?.instance === "" && state.high === 0 && state.rows?.length === 0;
        return (state?.instance === instance || recoveredEmpty) && state.blocked === false
            && Array.isArray(state.rows) && Array.isArray(state.runs) && state.runs.length === 0 && state.epoch === transport.readEpoch();
    }

    function settle(pair) {
        if (round !== pair || pair.pending) return;
        const state = transport.registry();
        // The helper may have died, or a simultaneous emergency sweep may
        // have superseded it. A stale callback is never proof of cleanup.
        const clean = verified(state) && pair.members.every(w =>
            state.rows.some(row => row?.attempt === w.attempt && row.sender === w.sender));
        for (const w of pair.members) {
            Attempts.endAttempt(book, w.attempt, "stopped", Date.now());
            w.cleanup = clean ? (w.cleanup ? "stopped" : "") : "unconfirmed";
        }
        pulse.stop();
        round = null;
        cleanup = clean ? "ready" : "unconfirmed";
        changes++;
    }

    function stopOwned(members, target, reason) {
        const pair = round;
        if (!pair || !members.length) return;
        for (const w of members) {
            w.retiring = true;
            if (reason === "stopped") {
                w.cleanup = "stopping";
                if (w.phase === "responding") w.answer = "";
            }
        }
        cleanup = "stopping";
        pair.pending++;
        transport.runHelper(["stop", instance, target, reason], null, result => {
            if (round !== pair) return;
            pair.pending--;
            if (!result.ok) cleanup = "unconfirmed";
            for (const w of members) {
                if (!result.ok) w.cleanup = "unconfirmed";
                else if (w.cleanup) w.cleanup = "stopped";
            }
            changes++;
            settle(pair);
        });
    }

    function retire(w, reason) {
        if (w && !w.retiring) stopOwned([w], w.attempt, reason);
    }

    function seal(reason) {
        pulse.stop();
        brief = null;
        const ended = workers.filter(w => Attempts.endAttempt(book, w.attempt, reason, Date.now()).ok);
        // Before registration, revoke even a late launch by attempt number.
        // Once registered the pair can be swept together without a grace wait.
        if (round?.ready) stopOwned(ended, "all", reason);
        else for (const w of ended) retire(w, reason);
        changes++;
    }

    function panic() {
        seal("stopped");
        if (!round && cleanup === "unconfirmed") {
            initialized = false;
            cleanup = "checking";
            initialize();
        }
    }

    // Stamps (including the first one) are only hints. Read the current
    // registry so a late stamp cannot revoke a later pair or clear a block.
    function emergencyChanged(stamp) {
        if (brief && brief.epoch !== transport.readEpoch()) {
            brief = null;
            changes++;
        }
        if (round) {
            checkRound();
        } else if (cleanup === "unconfirmed" && stamp?.team === "stopped"
                && stamp.teamEpoch === transport.readEpoch() && verified(transport.registry())) {
            cleanup = "ready";
            for (const w of workers) if (w.cleanup) w.cleanup = "stopped";
            changes++;
        }
    }

    function checkRound() {
        if (!round) return false;
        const state = transport.registry();
        if (transport.readEpoch() !== round.epoch || (round.ready && (state?.instance !== instance
                || state.blocked !== false || state.epoch !== round.epoch
                || !Array.isArray(state.runs) || round.members.some(w => !w.retiring && !state.runs.some(run =>
                    run?.attempt === w.attempt && run.phase === "live" && run.sender === w.sender && run.generation === w.generation))))) {
            seal("stopped");
            return false;
        }
        return round.ready;
    }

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
        else seal("stopped");
    }

    // Subscribe only to the service supplied with a preview. Discovery must
    // never instantiate either chat backend.
    Connections {
        target: root.source ? root.source : null
        function onChatTokenChanged() { root.clear(); }
    }

    function clear() {
        seal("interrupted");
        recovered = [];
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
        brief = { id: id, binding: built.binding, epoch: transport.readEpoch(), revision: policy.revision, started: false };
        changes++;
        return { ok: true, id: id, text: built.text, profiles: profiles() };
    }

    function current(id, request) {
        return !!brief && brief.id === id && brief.epoch === transport.readEpoch() && !Policy.refusal(policy, brief.revision)
            && source?.chatToken === brief.binding.chat && Plan.bindingMatches(brief.binding, request)
            && source.linkValid(request.link);
    }

    function start(id, request) {
        const why = Policy.refusal(policy, brief?.revision);
        if (why) return Attempts.refuse(why);
        if (!current(id, request) || brief.started) return Attempts.refuse("stale-brief");
        if (Attempts.liveCount(book)) return Attempts.refuse("busy");
        if (cleanup !== "ready") return Attempts.refuse(cleanup === "unconfirmed" ? "cleanup-unconfirmed" : "cleanup-pending");
        // A missing or damaged registry can only mean idle before first use.
        if (known && !verified(transport.registry())) {
            cleanup = "unconfirmed";
            brief = null;
            changes++;
            return Attempts.refuse("cleanup-unconfirmed");
        }
        brief.started = true;
        recovered = [];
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
                link: Object.assign({}, request.link), cleanup: "", deadline: now + 60000, phase: "starting", answer: "", text: "" });
            starts++;
        }
        const pair = { members: workers, ready: false, epoch: brief.epoch, pending: 1 };
        round = pair;
        transport.runHelper(["launch", instance, pair.epoch, workers[0].attempt, workers[1].attempt], () => {
            if (round !== pair) return;
            known = true;
            pair.ready = true;
            checkRound();
        }, result => {
            if (round !== pair) return;
            pair.pending--;
            if (Attempts.liveCount(book)) seal("stopped");
            settle(pair);
        });
        pulse.start();
        changes++;
        return { ok: true };
    }

    function live(w, now, checkedPair = null) {
        const state = Attempts.status(book, w.attempt);
        if (!state || state.ended) return false;
        if (checkedPair ? round !== checkedPair : !checkRound()) return false;
        if (!source || !source.linkValid(w.link) || state.generation !== w.generation || now >= w.deadline || Policy.refusal(policy, w.revision)) {
            Attempts.endAttempt(book, w.attempt, "interrupted", now);
            retire(w, "interrupted");
            changes++;
            return false;
        }
        return true;
    }

    function ask(w, nativeId, now, checkedPair = null) {
        if (!live(w, now, checkedPair)) return Attempts.refuse("inactive");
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
        if (result.ok) {
            retire(workers.find(w => w.attempt === attempt), "stopped");
            changes++;
        }
        return result;
    }

    function reply(attempt, generation, text, checkedPair = null) {
        const w = workers.find(item => item.attempt === attempt);
        const now = Date.now();
        if (!w || generation !== w.generation || w.phase !== "responding" || !live(w, now, checkedPair)) return;
        const bounded = text.slice(0, replyLimit);
        const quality = text.length > replyLimit ? "partial" : "complete";
        if (!live(w, Date.now(), checkedPair)) return;
        w.text = bounded;
        Attempts.note(book, attempt, "reply", quality, now);
        Attempts.endAttempt(book, attempt, "finished", now);
        room.push({ sender: w.sender, attempt: attempt, text: w.text, reply: quality });
        if (room.length > roomLimit) room.shift();
        retire(w, "finished");
    }

    // The fixture can simulate an uncertain handoff. There is no retry path.
    property var delivery: function (sender) { return "sent"; }

    function advance() {
        // Share one registry and epoch check within this synchronous pulse.
        // Clicks and callbacks outside it still read both files afresh.
        if (!checkRound()) return;
        const pair = round;
        const now = Date.now();
        let changed = false;
        for (const w of workers) {
            if (!live(w, now, pair) || w.phase === "waiting") continue;
            changed = true;
            if (w.phase === "starting") {
                const sent = delivery(w.sender) === "sent";
                if (!live(w, Date.now(), pair)) continue;
                Attempts.note(book, w.attempt, "delivery", sent ? "sent" : "unknown", now);
                const card = sent ? ask(w, 0, now, pair) : null;
                if (!card?.ok) {
                    Attempts.endAttempt(book, w.attempt, "interrupted", now);
                    retire(w, "interrupted");
                    continue;
                }
                w.decision = card.decision;
                w.phase = "waiting";
            } else if (w.phase === "responding") {
                reply(w.attempt, w.generation, w.sender + "/" + w.answer, pair);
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
        return { version: changes, cleanup: cleanup, starts: starts, cards: Attempts.openDecisions(book),
            attempts: recovered.length ? recovered.map(row => Object.assign({}, row, {
                cleanup: cleanup === "unconfirmed" ? cleanup : row.ended === "stopped" ? "stopped" : ""
            })) : workers.map(w => Object.assign(Attempts.status(book, w.attempt),
                { sender: w.sender, cleanup: w.cleanup, answer: w.answer, text: w.text })),
            room: room.map(post => Object.assign({}, post)),
            brief: brief ? { id: brief.id, started: brief.started } : null,
            imports: imports.map(item => Object.assign({}, item)) };
    }
}
