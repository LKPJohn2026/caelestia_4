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
        run(["list"], result => {
            if (!Array.isArray(result.rooms) || !result.rooms.every(r => owner.roomId(r?.room))) return false;
            rooms = result.rooms.map(r => r.room);
            phase = rooms.length ? "rooms" : "empty";
            return true;
        });
    }

    function open(room) {
        if (!enabledHere || phase !== "rooms" || !rooms.includes(room)) return;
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
}
