pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import "attempts.js" as Attempts
import "plan.js" as Plan
import "policy.js" as Policy
import "profiles.js" as Profiles

// caelestia4: views observe this shell singleton. Only an explicit start advances
// a preview to simulation or an isolated review. Neither uses Single for transport.
Singleton {
    id: root

    readonly property int ai: Config.options?.policies?.ai ?? 0
    readonly property bool review: Config.options?.ai?.review?.enabled === true
    // How long a room log with no new post is kept (Nexus > Panels > Assistant). team-room.py takes 1-30 and refuses
    // anything else, so a hand-edited value out of range is clamped here rather than turning expiry off
    readonly property int keepDays: {
        const d = Math.round(Number(Config.options?.ai?.review?.keepDays ?? 7));
        return isNaN(d) ? 7 : Math.max(1, Math.min(30, d));
    }
    readonly property var daysArgs: ["--days", String(keepDays)]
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

    // caelestia4: the room's log. The log belongs to a standalone command (team-room.py, through RoomStore); this
    // controller is one client. A chat gets one log for all its rounds, until the chat changes or the user
    // deletes it; each post that passed the live checks is appended to it, in order, once. Storing never holds
    // up a review, Stop or the emergency stop: every call is asynchronous and bounded, and a post that could not
    // be stored stays in the view marked as such.
    // `log` is the current one: { id, state, queue, busy }, state "opening" | "open" | "failed" | "closed".
    // `history` is the newest stored log found at startup, shown read-only: text from a file is untrusted, and
    // no attempt, request, answer or brief is ever rebuilt from it.
    // `undeleted` are logs whose delete did not confirm: the user can ask again.
    RoomStore { id: store }
    readonly property NativeRoom nativeRoom: NativeRoom { owner: root; backend: store; guard: transport }
    property var log: null
    property var history: null // { room, posts: [{ sender, attempt, kind, text }] }
    property var undeleted: []
    property int deleteFailed: 0
    property int historyLoad: 0 // a startup read that answers after this moved is dropped
    // The startup expiry waits for the config file: before it loads, keepDays is still the default 7, and a sweep then
    // would remove logs the user chose to keep longer (Keep room logs for up to 30 days)
    property bool historyWaits: false
    Connections {
        target: Config
        ignoreUnknownSignals: true
        function onReadyChanged() {
            if (Config.ready === false || !root.historyWaits) return;
            root.historyWaits = false;
            if (root.history === null && root.log === null) root.openHistory();
        }
    }

    function hex(n) {
        let id = "";
        for (let i = 0; i < n; i++) id += Math.floor(Math.random() * 16).toString(16);
        return id;
    }
    function roomId(value) { return typeof value === "string" && /^[0-9a-f]{32}$/.test(value); }

    function openLog() {
        const mine = { id: "", state: "opening", queue: [], busy: false };
        log = mine;
        // The header names the round by a random word made here, never by anything of the chat
        store.run(["create", "--chat", "round-" + hex(16)].concat(daysArgs), "", answer => {
            if (mine.state !== "opening") return; // closed or deleted meanwhile: its posts stay not stored
            mine.id = answer.ok && roomId(answer.room) ? answer.room : "";
            mine.state = mine.id ? "open" : "failed";
            if (!mine.id) for (const post of mine.queue) post.stored = "not-stored";
            changes++;
            pump(mine);
        });
    }

    // Whether a post made earlier may still be written now: the policy revision, the emergency epoch and the chat
    // it was made under must all still hold. A reply that finished normally keeps all three
    function mayStore(mine, post) {
        return log === mine && !Policy.refusal(policy, post.guard.revision) && post.guard.epoch === transport.readEpoch()
            && !!source && source === post.guard.source && source.linkValid(post.guard.link);
    }

    // One append at a time, so the file has the posts in the order they were made. Dispatch is the point of no
    // return: a post is checked again right before it, and an answer that never comes is "unconfirmed" (the line
    // may be in the file), never tried again.
    function pump(mine) {
        if (mine.busy || mine.state !== "open") return;
        const post = mine.queue.shift();
        if (!post) return;
        if (!mayStore(mine, post)) {
            post.stored = "not-stored";
            changes++;
            return pump(mine);
        }
        mine.busy = true;
        const body = JSON.stringify({ sender: post.sender, attempt: post.attempt,
            kind: post.reply === "partial" ? "partial" : "reply", text: post.text });
        store.run(["append", mine.id], body, answer => {
            mine.busy = false;
            const stored = answer.ok && Number.isInteger(answer.seq) && answer.seq > 0;
            post.stored = stored ? "stored" : (answer.ok || answer.why === "no-answer" || answer.why === "unconfirmed") ? "unconfirmed" : "not-stored";
            changes++;
            pump(mine);
        });
    }

    function keep(post, w) {
        post.log = null;
        if (!log || log.state === "failed" || log.state === "closed") {
            post.stored = "not-stored";
            return;
        }
        post.log = log;
        post.guard = { revision: w.revision, epoch: round ? round.epoch : "", source: source, link: w.link };
        post.stored = "pending";
        log.queue.push(post);
        pump(log);
    }

    function closeLog() {
        if (!log || log.state === "closed") return;
        log.state = "closed";
        for (const post of log.queue) post.stored = "not-stored";
        log.queue = [];
    }

    // The user's own click, for one named log: the current chat's, the one shown from the file, or one whose
    // delete did not confirm. The view names the log it showed when the button was made, so a stale view cannot
    // delete a newer one. Viewing never deletes
    function deleteRoom(id) {
        if (!roomId(id)) return Attempts.refuse("unknown");
        const mine = log && log.id === id ? log : null;
        if (!mine && !(history && history.room === id) && undeleted.indexOf(id) < 0) return Attempts.refuse("unknown");
        if (mine) closeLog(); // nothing more is written to a log being deleted
        historyLoad++; // a startup read still on its way must not show this log again
        store.run(["delete", id], "", answer => {
            if (!answer.ok) {
                // Refused, or no answer: the file may be there or not. Keep the name so the user can ask again
                if (undeleted.indexOf(id) < 0) undeleted = undeleted.concat([id]).slice(-8);
                deleteFailed++;
                changes++;
                return;
            }
            undeleted = undeleted.filter(item => item !== id);
            // Only what was in that log goes from the view; posts made since, stored elsewhere or not at all, stay
            room = room.filter(post => !(post.log && post.log.id === id && post.stored !== "not-stored"));
            if (mine) mine.id = "";
            if (history && history.room === id) history = null;
            changes++;
        });
        return { ok: true };
    }

    // At startup: old logs go (also with Review off: expiry creates nothing), and with Review on the newest log
    // is read for showing. Each answer is used only if nothing changed since the question: the policy, a delete,
    // a new chat
    function openHistory() {
        if (Config.ready === false) { // a test stub without `ready` goes on at once
            historyWaits = true;
            return;
        }
        const load = ++historyLoad;
        const current = () => load === historyLoad && !Policy.refusal(policy, policy.revision);
        store.run(["expire"].concat(daysArgs), "", swept => {
            if (!swept.ok || !current()) return;
            store.run(["list"], "", listed => {
                if (!listed.ok || !Array.isArray(listed.rooms) || !current()) return;
                const rooms = listed.rooms.filter(r => roomId(r?.room) && typeof r.last === "number" && r.posts > 0);
                if (!rooms.length) return;
                let newest = rooms[0];
                for (const r of rooms) if (r.last > newest.last) newest = r;
                store.run(["read", newest.room], "", got => {
                    if (!got.ok || got.room !== newest.room || !Array.isArray(got.posts) || !current()
                        || (log && log.id === newest.room)) return;
                    const posts = got.posts.slice(-roomLimit);
                    const word = value => typeof value === "string" && /^[A-Za-z0-9._-]{1,64}$/.test(value);
                    if (!posts.every(p => word(p?.sender) && word(p.attempt) && ["reply", "partial", "notice"].indexOf(p.kind) >= 0
                            && typeof p.text === "string" && p.text.length > 0 && p.text.length <= 16384)) return;
                    history = { room: newest.room, posts: posts.map(p => ({ sender: p.sender, attempt: p.attempt, kind: p.kind, text: p.text })) };
                    changes++;
                });
            });
        });
    }

    function initialize() {
        if (initialized) return;
        initialized = true;
        if (history === null && log === null) openHistory();
        transport.runHelper(["startup", instance], null, result => {
            if (result.rows?.length) known = true;
            recovered = (result.rows || []).filter(row => row.end !== "finished").map(row => ({
                attempt: row.attempt, sender: row.sender, generation: 1, ended: row.end,
                execution: row.end, delivery: "unknown", reply: "missing", open: 0,
                text: "", answer: "", seen: false, authorized: false, passed: false,
                words: [row.end, "reply-missing", "delivery-unknown"]
            }));
            const state = transport.registry();
            if (result.ok && known && !verified(state) && sweepPending(state)) confirmLater([]);
            else cleanup = result.ok && (!known || verified(state)) ? "ready" : "unconfirmed";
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
        for (const w of pair.members) {
            Attempts.endAttempt(book, w.attempt, "stopped", Date.now());
            if (w.ticket?.turn && !w.recording) nativeRoom.endTurn(w.ticket.turn, "uncertain");
        }
        pulse.stop();
        round = null;
        // The helper may have died, or a simultaneous emergency sweep may
        // have superseded it. A stale callback is never proof of cleanup.
        const state = transport.registry();
        if (confirmed(state, pair.members)) finishCleanup(pair.members, true);
        else if (sweepPending(state)) {
            // Nothing new can start until this says "ready"
            cleanup = "stopping";
            for (const w of pair.members) if (w.cleanup) w.cleanup = "stopping";
            confirmLater(pair.members);
            changes++;
        } else finishCleanup(pair.members, false);
    }

    function confirmed(state, members) {
        return verified(state) && members.every(w =>
            state.rows.some(row => row?.attempt === w.attempt && row.sender === w.sender));
    }

    // The emergency stop has begun (it changes the epoch first of all) and its sweep of the registry isn't over. Our own
    // stop can end before that, and the registry can't be verified yet then. That isn't a failed stop, and no stamp
    // would take it back when the sweep finds nothing left to stop
    function sweepPending(state) {
        return state?.instance === instance && (state.sweeping === true
            || state.blocked === false && state.epoch !== transport.readEpoch());
    }

    function confirmLater(members) {
        confirm.members = members;
        confirm.until = Date.now() + 8000; // agent-panic.py's own limit is 7 s, its BUDGET
        confirm.start();
    }

    function finishCleanup(members, clean) {
        confirm.stop();
        confirm.members = [];
        for (const w of members) w.cleanup = clean ? (w.cleanup ? "stopped" : "") : "unconfirmed";
        cleanup = clean ? "ready" : "unconfirmed";
        changes++;
    }

    Timer {
        id: confirm
        property var members: []
        property real until: 0
        interval: 100
        repeat: true
        onTriggered: {
            const state = transport.registry();
            if (root.confirmed(state, members)) root.finishCleanup(members, true);
            else if (!root.sweepPending(state) || Date.now() >= until) root.finishCleanup(members, false);
        }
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
        // A stop racing reservation cannot advance the registry past its sibling.
        if (round?.reserving && w) { w.deferred = reason; return; }
        if (w && !w.retiring) stopOwned([w], w.attempt, reason);
    }

    function seal(reason) {
        nativeRoom.reset();
        if (selectedPair) cancelPair(selectedPair.id);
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
                || state.blocked !== false || state.epoch !== round.epoch || !Array.isArray(state.runs)))) {
            seal("stopped");
            return false;
        }
        if (!round.ready) return false;
        for (const w of round.members) {
            if (w.retiring || state.runs.some(run => run?.attempt === w.attempt && run.phase === "live"
                    && run.sender === w.sender && run.generation === w.generation)) continue;
            // An independent supervisor can retire its failed child before
            // its exit signal arrives. Only trust a matching terminal row.
            if (round.parallel && state.rows?.some(r => r.attempt === w.attempt && r.sender === w.sender && r.end)) {
                w.retiring = true;
                w.error = "disconnected";
                Attempts.endAttempt(book, w.attempt, "interrupted", Date.now());
                changes++;
            } else {
                seal("stopped");
                return false;
            }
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
        if (brief?.route) return Attempts.refuse("bad-destination");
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
        nativeRoom?.reset();
        policy = next;
        historyLoad++; // a stored log read under the old policy is not shown under the new one
        if (Policy.refusal(policy, policy.revision)) page = "chat"; // no list to show with Review or the AI off
        if (!source && !round && !workers.some(w => w.ticket?.turn)) return;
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
        forgetChat();
    }

    function forgetChat() {
        recovered = [];
        source = null;
        brief = null;
        workers = [];
        closeLog();
        historyLoad++;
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
        if (request?.destination !== "clipboard") return Attempts.refuse("bad-destination");
        return prepare(service, request);
    }

    function prepare(service, request) {
        // Admission and the post-connect grant both check the original preview.
        if (round && (round.parallel || round.members[0]?.ticket)) return Attempts.refuse("busy");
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
        if (selectedPair) cancelPair(selectedPair.id);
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

    // One fixed single route. No fallback when its model is missing or changed.
    // Only the installed local manifest has passed a live synthetic review.
    readonly property bool localQualified: true
    readonly property bool httpQualified: false
    function httpProfile() { return localQualified ? Profiles.local() : Profiles.managed(); }

    function singleRefusal() {
        if (!review || (ai !== 1 && ai !== 2)) return "disabled";
        if (localQualified) return "";
        if (ai === 2) return "local-only";
        return httpQualified ? "" : "not-enabled";
    }

    function planHttp(service, request, readAccount) {
        const why = singleRefusal();
        if (why) return Attempts.refuse(why);
        const route = httpProfile();
        if (request?.destination !== route.model) return Attempts.refuse("bad-destination");
        let account;
        if (!localQualified) {
            try { account = readAccount(); } catch (_) { return Attempts.refuse("setup-needed"); }
            if (!Profiles.usable(route, account)) return Attempts.refuse("setup-needed");
        }
        const result = prepare(service, request);
        if (result.ok) {
            brief.route = httpProfile();
            if (!localQualified) {
                brief.accountRevision = account.revision;
                brief.readAccount = readAccount;
            }
            result.route = route;
        }
        return result;
    }

    // The preview owner took its managed preview back (the user closed the Send section, or chose another review or
    // another part of the answer): the consent that preview stood for is gone with it. A started review is not
    // touched: it ends by Stop, by its reply or by a revocation, never by a preview.
    function withdraw(id) {
        if (!brief || brief.id !== id || brief.started || !brief.route) return false;
        brief = null;
        changes++;
        return true;
    }

    function accountFor(ticket) {
        if (!ticket?.route || !review || ticket.revision !== policy.revision) return null;
        if (ticket.route.providerId === "ollama")
            return localQualified && !singleRefusal() ? {} : null;
        if (!ticket.readAccount || !httpQualified || ai !== 1) return null;
        let account;
        try { account = ticket.readAccount(); } catch (_) { return null; }
        return Profiles.usable(ticket.route, account) && account.revision === ticket.accountRevision ? account : null;
    }

    // These are release gates, never user settings. Each route needs its own
    // authorized live qualification before it is eligible for an actual pair.
    readonly property bool geminiQualified: false
    readonly property bool pairEnabled: httpQualified && geminiQualified && review && ai === 1
    readonly property var pairPlans: Plan.pairPlanner(nonce)
    property var selectedPair: null
    function pairRoutes() { return Profiles.paired(); }

    // split: null for Ask both, or Plan's split description (two checks, two evidence subsets) for Split review
    function pairDraft(service, revision, question, evidence, reader, split) {
        const routes = pairRoutes().map(route => {
            const account = reader(route);
            return Object.assign({}, route, { qualified: pairEnabled,
                accountRevision: account?.revision, available: !!Profiles.usable(route, account) });
        });
        const asked = { chat: service.chatToken, revision, question, evidence, policy, epoch: transport.readEpoch(), routes };
        if (split !== undefined && split !== null) asked.split = split;
        return asked;
    }

    function previewPair(service, revision, question, evidence, reader, split) {
        if (!pairEnabled || !service) return Attempts.refuse("not-enabled");
        if (round || Attempts.liveCount(book)) return Attempts.refuse("busy");
        if (selectedPair) cancelPair(selectedPair.id);
        if (/^\s*\//.test(question)) return Attempts.refuse("command");
        const request = pairDraft(service, revision, question, evidence, reader, split);
        if (!request.routes.every(r => r.available)) return Attempts.refuse("setup-needed");
        const shown = pairPlans.preview(request);
        if (shown.ok) {
            brief = null;
            selectedPair = { id: shown.id, service, reader };
            changes++;
        }
        return shown;
    }

    function cancelPair(id) {
        if (!selectedPair || selectedPair.id !== id) return false;
        pairPlans.cancel(id);
        selectedPair = null;
        return true;
    }

    function startPair(id, service, revision, question, evidence, split) {
        const selected = selectedPair;
        if (!pairEnabled || !selected || id !== selected.id || selected.service !== service)
            return Attempts.refuse("stale-brief");
        selectedPair = null;
        const request = pairDraft(service, revision, question, evidence, selected.reader, split);
        const plan = pairPlans.confirm(id, request);
        if (!plan.ok) return plan;
        if (round || Attempts.liveCount(book)) return Attempts.refuse("busy");
        if (cleanup !== "ready" || (known && !verified(transport.registry())))
            return Attempts.refuse("cleanup-pending");
        if (source && source !== service) clear();
        source = service;
        const now = Date.now(), run = nonce + "-" + (++serial);
        const members = [];
        for (const assignment of plan.assignments) {
            const route = assignment.route;
            const opened = Attempts.openAttempt(book, { run: run + "/" + route.providerId, profileRevision: 1,
                policyRevision: policy.revision, now });
            if (!opened.ok) {
                for (const w of members) Attempts.endAttempt(book, w.attempt, "interrupted", now);
                return opened;
            }
            const ticket = { route, accountRevision: route.accountRevision, readAccount: () => selected.reader(route),
                revision: policy.revision, binding: { text: assignment.text } };
            // check: which of Split review's checks this reviewer was given ("" in Ask both). Coverage is read
            // from it and from this attempt's own outcome, never from a sender's name or an earlier run
            members.push({ check: assignment.check || "", attempt: opened.attempt, generation: opened.generation, sender: route.providerId,
                revision: policy.revision, draftChat: request.chat, cleanup: "", deadline: now + 60000,
                phase: "http", answer: "", text: "", error: "", ticket });
        }
        brief = null;
        recovered = [];
        workers = members;
        starts += 2;
        const pair = { members, ready: false, epoch: request.epoch, pending: 1, reserving: true, parallel: true };
        round = pair;
        transport.runHelper(["reserve", instance, pair.epoch, members[0].attempt, members[1].attempt], null, result => {
            if (round !== pair) return;
            pair.reserving = false;
            known = true;
            for (const w of members) {
                if (w.deferred) retire(w, w.deferred);
                else if (!result.ok || !pairEnabled || !accountFor(w.ticket) || source?.chatToken !== request.chat) {
                    failAdmission(pair, result.ok ? "route-changed" : "launch-failed");
                    break;
                }
            }
            for (const w of members) {
                if (w.retiring) continue;
                pair.pending++;
                runStream(pair, w, () => pairEnabled && source?.chatToken === request.chat);
            }
            pair.pending--;
            settle(pair);
        });
        pulse.start();
        changes++;
        return { ok: true };
    }

    function failAdmission(pair, why) {
        for (const w of pair.members) {
            if (w.retiring) continue;
            if (Attempts.endAttempt(book, w.attempt, "interrupted", Date.now()).ok) w.error = why;
            retire(w, w.deferred || "interrupted");
        }
        changes++;
    }

    function admitStreams(pair) {
        if (pair.ready || pair.reserving || pair.members.some(w => !w.retiring && !w.release)) return;
        pair.ready = true;
        if (!checkRound()) return;
        const active = pair.members.filter(w => !w.retiring);
        const accounts = active.map(w => accountFor(w.ticket));
        if (accounts.some(a => !a) || active.some(w => !w.stillCurrent() || !live(w, Date.now(), pair))) {
            failAdmission(pair, "route-changed");
            return;
        }
        active.forEach((w, i) => {
            const payload = { text: w.ticket.binding.text };
            if (w.sender !== "ollama") payload.key = accounts[i].key;
            w.release(payload);
            w.release = null;
        });
    }

    function startHttp(id, request) {
        const why = singleRefusal();
        if (why) return Attempts.refuse(why);
        if (!brief?.route || brief.started || !current(id, request)) return Attempts.refuse("stale-brief");
        if (!accountFor(brief)) return Attempts.refuse("route-changed");
        return startStream(brief, request);
    }

    function sendRoom(id) {
        if (singleRefusal() || !localQualified || round || cleanup !== "ready" || Attempts.liveCount(book)) return false;
        const t = nativeRoom.takeLocal(id);
        if (!t) return false;
        // A previous Review preview can still own a chat listener. A room
        // turn must not inherit it or be cancelled when that chat changes.
        if (selectedPair) cancelPair(selectedPair.id);
        if (source) forgetChat();
        if (!nativeRoom.active(t)) return false;
        const result = startStream({ id: "room-" + t.id, route: Profiles.local(), turn: t,
            revision: policy.revision, epoch: t.epoch, binding: { text: t.text } }, null);
        if (!result.ok) nativeRoom.endTurn(t, "unavailable");
        return result.ok;
    }

    function startStream(ticket, request) {
        if (round || Attempts.liveCount(book)) return Attempts.refuse("busy");
        if (cleanup !== "ready") return Attempts.refuse("cleanup-pending");
        if (known && !verified(transport.registry())) {
            cleanup = "unconfirmed";
            brief = null;
            changes++;
            return Attempts.refuse("cleanup-unconfirmed");
        }
        const id = ticket.id;
        const now = Date.now();
        const opened = Attempts.openAttempt(book, { run: id + "/" + ticket.route.providerId, profileRevision: 1,
            policyRevision: policy.revision, now: now });
        if (!opened.ok) return opened;
        const w = { attempt: opened.attempt, generation: opened.generation, sender: ticket.route.providerId,
            revision: policy.revision, link: request ? Object.assign({}, request.link) : null, cleanup: "", deadline: now + 60000,
            phase: "http", answer: "", text: "", error: "", ticket: ticket };
        ticket.started = true;
        recovered = [];
        workers = [w];
        starts++;
        const pair = { members: workers, ready: false, epoch: ticket.epoch, pending: 1 };
        round = pair;
        runStream(pair, w, () => ticket.turn ? nativeRoom.active(ticket.turn) : current(id, request));
        pulse.start();
        changes++;
        return { ok: true, attempt: w.attempt };
    }

    function runStream(pair, w, stillCurrent) {
        w.stillCurrent = stillCurrent;
        const mode = pair.parallel ? "side" : w.sender === "ollama" ? "ollama" : "http";
        transport.runHelper([mode, instance, pair.epoch, w.attempt], release => {
            if (round !== pair || w.retiring) { release(null); return; }
            known = true;
            w.release = release;
            admitStreams(pair);
        }, result => {
            if (round !== pair) return;
            pair.pending--;
            w.release = null;
            if (!w.retiring) {
                if (!pair.ready) failAdmission(pair, "launch-failed");
                else {
                    w.error = "disconnected";
                    Attempts.endAttempt(book, w.attempt, "interrupted", Date.now());
                    retire(w, "interrupted");
                }
            } else if (!pair.ready) admitStreams(pair);
            settle(pair);
        }, frame => {
            if (round !== pair || !live(w, Date.now())) return;
            const at = Date.now();
            if (frame?.confirm === true) {
                if (!stillCurrent()) {
                    w.error = "route-changed";
                    Attempts.endAttempt(book, w.attempt, "interrupted", at);
                    retire(w, "interrupted");
                    return false;
                }
                if (w.ticket.turn) return grant => {
                    const finish = attempt => {
                        if (round !== pair || w.retiring || w.roomAttempt) return;
                        if (!attempt || !live(w, Date.now()) || !stillCurrent()) {
                            grant(false);
                            if (!w.retiring) failAdmission(pair, "route-changed");
                            return;
                        }
                        w.roomAttempt = attempt;
                        Attempts.note(book, w.attempt, "delivery", "unknown", Date.now());
                        grant(true);
                    };
                    nativeRoom.reserve(w.ticket.turn, attempt => {
                        if (round !== pair || w.retiring || w.roomAttempt) return;
                        if (!attempt) { finish(""); return; }
                        nativeRoom.confirmReservation(w.ticket.turn, attempt, finish);
                    });
                };
                // No signal between the last check and the write. An observer
                // could change policy synchronously in a changes handler.
                Attempts.note(book, w.attempt, "delivery", "unknown", at);
                return true;
            }
            if (frame?.received === true) {
                Attempts.note(book, w.attempt, "delivery", "sent", at);
                changes++;
                return;
            }
            if (typeof frame?.chunk === "string" && w.text.length + frame.chunk.length <= replyLimit) {
                w.text += frame.chunk;
                Attempts.note(book, w.attempt, "reply", "partial", at);
                Attempts.note(book, w.attempt, "delivery", "sent", at);
                changes++;
                return;
            }
            const complete = frame?.outcome === "complete" && w.text.trim() !== "";
            if (complete && w.roomAttempt) {
                w.recording = true;
                nativeRoom.record(w.ticket.turn, w.roomAttempt, w.text);
            }
            if (complete) {
                Attempts.note(book, w.attempt, "reply", "complete", at);
            } else {
                w.error = frame?.outcome || "invalid-reply";
                if (!w.text) Attempts.note(book, w.attempt, "reply", "missing", at);
            }
            const end = complete ? "finished" : "interrupted";
            Attempts.endAttempt(book, w.attempt, end, at);
            retire(w, end);
            changes++;
        });
    }

    function start(id, request) {
        if (brief?.route) return Attempts.refuse("bad-destination");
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
        // One log for the chat's rounds, until the chat changes or the user deletes it
        if (!log || log.state === "closed" || log.state === "failed") openLog();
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
        if (w.ticket && (!accountFor(w.ticket) || now >= w.deadline)) {
            w.error = now >= w.deadline ? "timeout" : "route-changed";
            Attempts.endAttempt(book, w.attempt, "interrupted", now);
            retire(w, "interrupted");
            changes++;
            return false;
        }
        const linked = w.ticket?.turn || (source && (w.draftChat ? source.chatToken === w.draftChat : source.linkValid(w.link)));
        if (!linked || state.generation !== w.generation || now >= w.deadline || Policy.refusal(policy, w.revision)) {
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
            if (round?.parallel && !round.ready) admitStreams(round);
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
        // What the room gets says that a reply came, not what the user answered: the answer stays with the attempt
        const post = { sender: w.sender, attempt: attempt, text: "Simulated reply from " + w.sender + ".", reply: quality, stored: "" };
        room.push(post);
        if (room.length > roomLimit) room.shift();
        keep(post, w);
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
            if (!live(w, now, pair) || w.phase === "waiting" || w.phase === "http") continue;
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
                { sender: w.sender, cleanup: w.cleanup, answer: w.answer, text: w.text, error: w.error || "", check: w.check || "" })),
            room: room.map(post => ({ sender: post.sender, attempt: post.attempt, text: post.text, reply: post.reply, stored: post.stored })),
            log: log ? { id: log.id, state: log.state } : null,
            undeleted: undeleted.slice(),
            // Stored text is shown only while Review may be used at all
            history: history && !Policy.refusal(policy, policy.revision)
                ? { room: history.room, posts: history.posts.map(post => Object.assign({}, post)) } : null,
            deleteFailed: deleteFailed,
            brief: brief ? { id: brief.id, started: brief.started } : null,
            imports: imports.map(item => Object.assign({}, item)) };
    }
}
