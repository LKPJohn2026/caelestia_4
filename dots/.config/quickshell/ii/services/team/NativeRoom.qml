import QtQuick
import Quickshell
import "plan.js" as Plan

// Manual handoff only. Listing, reading and previewing never take a turn.
// The standalone command is the only authority for reservations and cursors.
Scope {
    id: root
    required property var owner
    required property var backend
    required property var guard
    readonly property bool enabledHere: owner.review && owner.page === "reviews" && (owner.ai === 1 || owner.ai === 2)
    onEnabledHereChanged: if (!enabledHere) reset()
    property int serial: 0
    property string phase: ""
    property var rooms: []
    property var members: []
    property var posts: []
    property string selected: ""
    property var ticket: null
    property var copyText: function (text) { Quickshell.clipboardText = text; }

    function reset() {
        serial++;
        ticket = null;
        rooms = [];
        members = [];
        posts = [];
        selected = "";
        phase = "";
    }

    function run(args, next) {
        const current = ++serial;
        const revision = owner.policy.revision;
        const epoch = guard.readEpoch();
        phase = "busy";
        backend.run(["live"].concat(args), "", result => {
            if (current !== serial || !enabledHere) return;
            if (!result.ok || revision !== owner.policy.revision || epoch !== guard.readEpoch() || !next(result)) {
                reset();
                phase = args[0] === "release" ? "uncertain" : "unavailable";
            }
        });
    }

    function list() {
        if (!enabledHere || phase === "busy") return;
        reset();
        run(["list"], listed);
    }

    function listed(result) {
        if (!Array.isArray(result.rooms) || !result.rooms.every(r => owner.roomId(r?.room))) return false;
        const facts = {};
        for (const r of result.rooms)
            facts[r.room] = r.damaged === true ? null : { created: Number(r.created) || 0, posts: Number(r.posts) || 0 };
        info = facts;
        rooms = result.rooms.map(r => r.room);
        phase = rooms.length ? "rooms" : "empty";
        return true;
    }

    function open(room) {
        if (!enabledHere || phase !== "rooms" || !rooms.includes(room)) return;
        load(room);
    }

    // Reads one room: who is in it and its last posts. Takes no turn
    function load(room) {
        selected = room;
        rooms = [];
        run(["status", room], result => {
            if (result.room !== room || !Array.isArray(result.members)
                    || !result.members.every(m => typeof m?.member === "string" && owner.roomId(m.generation)
                        && (m.state === "idle" || m.state === "unknown"))) return false;
            const people = result.members;
            run(["read", room], log => {
                if (log.room !== room || !Array.isArray(log.posts)
                        || !log.posts.every(p => typeof p?.sender === "string" && typeof p.text === "string")) return false;
                posts = log.posts.slice(-10);
                members = people;
                phase = "members";
                return true;
            });
            return true;
        });
    }

    function preview(member, generation) {
        if (!enabledHere || phase !== "members" || !members.some(m => m.member === member
                && m.generation === generation && m.state === "idle")) return;
        const room = selected;
        const epoch = guard.readEpoch();
        run(["preview", room, member, generation], result => {
            if (result.room !== room || result.member !== member || result.generation !== generation
                    || typeof result.text !== "string" || !result.text || !/^[0-9a-f]{64}$/.test(result.preview)) return false;
            ticket = Object.freeze({ id: String(serial), room, member, generation, epoch,
                preview: result.preview, text: result.text });
            phase = "preview";
            return true;
        });
    }

    readonly property bool localMember: owner.localQualified && ticket?.member === "ollama"
    readonly property bool fits: localMember && Plan.utf8Bytes(ticket.text) <= 6000

    // A preview is never a send. Only the specific Send button can exchange
    // this immutable ticket for a worker. The worker gets no room identifiers.
    function takeLocal(id) {
        if (!enabledHere || phase !== "preview" || !fits || ticket.id !== id || ticket.epoch !== guard.readEpoch()) return null;
        const t = ticket;
        ticket = null;
        phase = "sending";
        return t;
    }

    function active(t) {
        return enabledHere && phase === "sending" && t.id === String(serial) && t.epoch === guard.readEpoch();
    }

    function reserve(t, done) {
        if (!active(t)) { done(""); return; }
        backend.run(["live", "release", t.room, t.member, t.generation, t.preview], "", result => {
            done(active(t) && matches(t, result) ? result.attempt : "");
        });
    }

    // Another client may have resolved or deleted the turn while the
    // release acknowledgement was in transit. Recheck before the grant.
    function confirmReservation(t, attempt, done) {
        backend.run(["live", "status", t.room], "", result => {
            const held = result.ok && result.room === t.room && Array.isArray(result.members)
                && result.members.some(m => m.member === t.member && m.generation === t.generation
                    && m.attempt === attempt && m.state === "unknown");
            done(held && active(t) ? attempt : "");
        });
    }

    function matches(t, result) {
        return result.ok && result.room === t.room && result.member === t.member && result.generation === t.generation
            && result.preview === t.preview && result.text === t.text && owner.roomId(result.attempt)
            && result.state === "unknown";
    }

    function endTurn(t, state) {
        if (t.id !== String(serial)) return;
        reset();
        phase = state;
    }

    function record(t, attempt, text) {
        backend.run(["live", "reply", t.room, t.member, t.generation, attempt], JSON.stringify({ text }), result => {
            endTurn(t, result.ok ? "saved" : "uncertain");
        });
    }

    function release(id) {
        const t = ticket;
        if (!enabledHere || phase !== "preview" || !t || id !== t.id) return;
        if (t.epoch !== guard.readEpoch()) { reset(); return; }
        // Consume the button on both screens before any asynchronous work.
        ticket = null;
        run(["release", t.room, t.member, t.generation, t.preview], result => {
            if (!matches(t, result)) return false;
            // A clipboard write can fail after the release became durable.
            // Do not read the clipboard back or invite a repeat delivery.
            try {
                if (copyText(t.text) === false) return false;
            } catch (_) { return false; }
            reset();
            phase = "copied";
            return true;
        });
    }

    // ---- Writing to a room from the bar ----
    // Everything below changes the room's log on this PC and nothing else: no turn is previewed, reserved, copied
    // or sent by it. A post is for exactly one member the user picked; that member is offered it only when the
    // user later asks for its preview above. The command stays the one authority: each action is one call, never
    // repeated by itself, and the room is read again afterwards.
    property var info: ({})        // room id -> { created, posts }, or null for a damaged one
    property string draft: ""      // the post being written; it survives every refusal and every refresh
    property string picked: ""     // the alias the post is for; emptied whenever the members are read again
    property int compose: 0        // changes with every change of draft or pick: a Post button is good for one value
    property string notice: ""     // what the last action here came to; a word, shown in the view's language
    property string armed: ""      // the room whose deletion was asked for and not yet confirmed
    property var settling: null    // { member, generation, attempt, skip }: the open turn being closed by hand
    property string replyDraft: ""
    property string replyFor: ""
    readonly property int maxText: 16384 // UTF-16 units, the command's own cap (team-room.py MAX_TEXT)
    onMembersChanged: { pick(""); settling = null; }
    onSelectedChanged: armed = ""
    onPhaseChanged: if (["preview", "sending", "copied", "saved"].includes(phase)) notice = ""

    function setDraft(text) {
        if (text === draft) return;
        draft = text;
        compose++;
    }

    function pick(alias) {
        if (alias === picked) return;
        picked = alias;
        compose++;
    }

    function aliasOk(alias) { return /^[a-z][a-z0-9_-]{0,63}$/.test(alias) && alias !== "user"; }

    // "" when the command would take the text as it is; else why not. Nothing is trimmed or repaired here
    function textProblem(text) {
        if (text.trim() === "") return "empty";
        if (text.length > maxText) return "too-long";
        for (let i = 0; i < text.length; i++) {
            const c = text.charCodeAt(i);
            if (c === 0) return "bad-text";
            if (c >= 0xD800 && c <= 0xDBFF) {
                const d = text.charCodeAt(i + 1);
                if (!(d >= 0xDC00 && d <= 0xDFFF)) return "bad-text";
                i++;
            } else if (c >= 0xDC00 && c <= 0xDFFF) return "bad-text";
        }
        return "";
    }

    function lost(result) { return result.why === "no-answer" || result.why === "unconfirmed"; }

    // One call of the command for one click. done(result, same): same is false when the policy or the panic epoch
    // changed while it ran; the call has happened all the same, so the outcome is still told, then the view closes
    function act(args, input, done) {
        const current = ++serial;
        const revision = owner.policy.revision;
        const epoch = guard.readEpoch();
        notice = "";
        phase = "busy";
        backend.run(["live"].concat(args), input, result => {
            // The view was closed or went elsewhere while the call ran. It has happened all the same: say that
            // much, so a kept draft is not saved a second time unseen
            if (current !== serial || !enabledHere) { notice = "interrupted"; return; }
            done(result, revision === owner.policy.revision && epoch === guard.readEpoch());
        });
    }

    function again(room, same) {
        if (same) load(room);
        else reset();
    }

    function create() {
        if (!enabledHere || !["rooms", "empty"].includes(phase) || owner.round) return false;
        reset();
        act(["create"], "", (result, same) => {
            const made = result.ok && owner.roomId(result.room);
            if (made && same) load(result.room);
            else { reset(); phase = "unavailable"; }
            notice = made ? "created" : lost(result) ? "create-unknown" : "refused";
        });
        return true;
    }

    function join(alias) {
        if (!enabledHere || phase !== "members" || owner.round || !aliasOk(alias) || members.some(m => m.member === alias)) return false;
        const room = selected;
        act(["join", room, alias], "", (result, same) => {
            again(room, same);
            notice = result.ok && owner.roomId(result.generation) ? "joined" : lost(result) ? "join-unknown" : "refused";
        });
        return true;
    }

    // rev: the compose value the button was made for. A button kept from another draft or another pick does nothing.
    // The member's generation goes along, so a session that was replaced under the same name meanwhile is not
    // written to: the command checks it under its own lock.
    function post(rev) {
        const m = members.find(x => x.member === picked);
        if (!enabledHere || phase !== "members" || rev !== compose || !m || textProblem(draft) !== "") return false;
        const room = selected, text = draft, pins = {};
        pins[m.member] = m.generation;
        act(["post", room], JSON.stringify({ to: [m.member], text: text, generations: pins }), (result, same) => {
            const saved = result.ok && Number.isInteger(result.seq) && result.seq > 0;
            // The draft goes only when the post is known to be saved, and only if it was not edited meanwhile
            if (saved && draft === text) setDraft("");
            again(room, same);
            notice = saved ? "posted" : lost(result) ? "post-unknown" : "refused";
        });
        return true;
    }

    function armDelete() {
        if (enabledHere && phase === "members" && !owner.round) armed = selected;
    }

    // room: the room the confirming button was made for. Room ids are random and never reused, so a confirmation
    // held while that room was deleted elsewhere removes nothing else
    function deleteRoom(room) {
        if (!enabledHere || phase !== "members" || owner.round || armed === "" || armed !== room || room !== selected) return false;
        armed = "";
        ticket = null;
        act(["delete", room], "", (result, same) => {
            const how = result.ok && result.deleted === 1 ? "deleted" : result.ok ? "gone" : "delete-unknown";
            reset();
            if (same) list();
            notice = how;
        });
        return true;
    }

    // Closing an open turn by hand: a member was handed a turn (copied, or a local send that did not finish) and
    // the room does not know what came of it. Only the user can say: record its reply, or skip the turn.
    function settle(member, attempt) {
        const m = members.find(x => x.member === member && x.state === "unknown" && x.attempt === attempt);
        if (!enabledHere || phase !== "members" || owner.round || !m || !owner.roomId(attempt)) return false;
        if (replyFor !== attempt) { replyDraft = ""; replyFor = attempt; }
        settling = { member: member, generation: m.generation, attempt: attempt, skip: false };
        return true;
    }

    function armSkip(attempt) {
        if (settling && settling.attempt === attempt) settling = Object.assign({}, settling, { skip: true });
    }

    // how: "reply" or "skip". attempt: the turn the button was made for; a button of another turn does nothing
    function resolve(attempt, how) {
        const s = settling;
        if (!enabledHere || phase !== "members" || owner.round || !s || s.attempt !== attempt || (how !== "reply" && how !== "skip")
                || !members.some(m => m.member === s.member && m.generation === s.generation && m.attempt === attempt && m.state === "unknown"))
            return false;
        if (how === "skip" ? !s.skip : textProblem(replyDraft) !== "") return false;
        const room = selected, text = replyDraft;
        settling = null;
        act([how, room, s.member, s.generation, attempt], how === "reply" ? JSON.stringify({ text: text }) : "", (result, same) => {
            if (result.ok && how === "reply" && replyDraft === text) replyDraft = "";
            again(room, same);
            notice = result.ok ? (how === "reply" ? "reply-saved" : "skipped") : lost(result) ? "settle-unknown" : "refused";
        });
        return true;
    }
}
