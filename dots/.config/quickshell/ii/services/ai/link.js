.pragma library
// caelestia4: which message is the final answer to which question. A message's role cannot say it: the built-in
// assistant's tool output has the user role, and an agent's thoughts, plans and tool cards have the assistant role.
// So each message carries what it is (part), the turn it belongs to (turnId), how its reply ended (outcome) and how
// often the user edited it (revision); Ai.qml and AcpClient.qml set them where they create messages. Pure functions,
// no QML and no I/O, so tools/tests/assistant-link/test.js can load this file in node.

// What a message is. "" is a message from before these fields existed (an old saved chat): never linked
const PARTS = ["question", "answer", "tool", "thought", "plan", "note"];

// How a reply ended. "complete": the provider said the turn is over and nothing was cut. "partial": a step that went
// on to a tool call, or a reply whose end is unknown. "stopped": the user or a limit ended it. "error": the request
// failed. "": never seen to end (a session loaded again replays its messages without their endings)
const OUTCOMES = ["complete", "partial", "stopped", "error"];

const SOURCES = ["builtin", "acp"];

// What a provider says when a reply ended by itself, whole. Every other reason it gives (length, max_tokens,
// content_filter, SAFETY, incomplete, a tool call, one this file does not know) means the text may be cut or is not
// the last word, and so does saying nothing
const CLEAN_ENDS = ["stop", "STOP", "end_turn", "completed"];

// Whether a reply ended whole. reasons: every end reason the provider gave for it, in order. One that is not clean
// sticks, whatever comes after it (a "[DONE]" follows a cut reply too); none at all is not clean
function cleanEnd(reasons) {
    if (!Array.isArray(reasons) || reasons.length === 0) return false;
    for (let i = 0; i < reasons.length; i++) if (CLEAN_ENDS.indexOf(reasons[i]) < 0) return false;
    return true;
}

function isObject(v) {
    return typeof v === "object" && v !== null && !Array.isArray(v);
}

function text(v) {
    return typeof v === "string" ? v : "";
}

function rev(v) {
    return typeof v === "number" && Number.isInteger(v) && v >= 0 ? v : -1;
}

// One entry of the list the functions below read: plain data, taken from the live messages in chat order.
// id: the message's key in its chat (never empty in a usable entry)
function entry(id, message) {
    const m = isObject(message) ? message : {};
    return {
        "id": text(id),
        "role": text(m.role),
        "part": PARTS.indexOf(m.part) >= 0 ? m.part : "",
        "turnId": text(m.turnId),
        "outcome": OUTCOMES.indexOf(m.outcome) >= 0 ? m.outcome : "",
        "revision": rev(m.revision),
        "done": m.done === true
    };
}

function refuse(why) {
    return { "ok": false, "why": why, "link": null };
}

// The link for the answer answerId, or why there is none. list: entries in chat order. source: "builtin" or "acp".
// chat: the live chat's token, a string made anew whenever the chat is cleared or replaced. It says nothing about the
// chat, so a link (and a preview bound to it) can be kept or written out without carrying any message along. why is
// one of: bad-input, duplicate-id, no-answer, not-answer, role-mismatch, not-done, no-turn, not-complete, turn-open,
// not-final, no-question, ambiguous-question, question-after-answer.
// Nothing is guessed: with two questions in a turn, or an id seen twice (a replay), there is no link at all
function answerLink(list, answerId, source, chat) {
    if (!Array.isArray(list) || typeof answerId !== "string" || answerId === "" || SOURCES.indexOf(source) < 0
        || typeof chat !== "string" || chat === "")
        return refuse("bad-input");
    const seen = Object.create(null); // no inherited names: "__proto__" is an id like any other
    for (let i = 0; i < list.length; i++) {
        const e = list[i];
        if (!isObject(e) || typeof e.id !== "string" || e.id === "") return refuse("bad-input");
        if (seen[e.id] === true) return refuse("duplicate-id");
        seen[e.id] = true;
    }
    let at = -1;
    for (let i = 0; i < list.length; i++) if (list[i].id === answerId) at = i;
    if (at < 0) return refuse("no-answer");
    const answer = list[at];
    if (answer.part !== "answer") return refuse("not-answer");
    // What it is must fit who said it: an answer is the assistant's, a question the user's
    if (answer.role !== "assistant") return refuse("role-mismatch");
    if (answer.done !== true) return refuse("not-done");
    if (text(answer.turnId) === "") return refuse("no-turn");
    if (answer.outcome !== "complete") return refuse("not-complete");
    if (rev(answer.revision) < 0) return refuse("bad-input");
    let question = -1;
    let questions = 0;
    for (let i = 0; i < list.length; i++) {
        const e = list[i];
        if (e.turnId !== answer.turnId) continue;
        // Something of the turn is still open (a tool that has not ended, a reply still coming): it is not over
        if (e.done !== true) return refuse("turn-open");
        // An earlier reply of the turn is a step on the way (it asked for a tool); only the last one is the answer
        if (e.part === "answer" && i > at) return refuse("not-final");
        if (e.part === "question") {
            if (e.role !== "user") return refuse("role-mismatch");
            questions++;
            question = i;
        }
    }
    if (questions === 0) return refuse("no-question");
    if (questions > 1) return refuse("ambiguous-question");
    if (question > at) return refuse("question-after-answer");
    if (rev(list[question].revision) < 0) return refuse("bad-input");
    return {
        "ok": true,
        "why": "",
        "link": {
            "source": source,
            "chat": chat,
            "turnId": answer.turnId,
            "questionId": list[question].id,
            "answerId": answer.id,
            "questionRev": list[question].revision,
            "answerRev": answer.revision,
            "outcome": answer.outcome
        }
    };
}

// Whether a link made earlier still holds for the chat as it is now. False after the chat was cleared or another was
// loaded (a different chat identity, even with the same ids and text), after either message was deleted or edited
// (its revision moved), and after the answer was made again (its id is gone, and the question is in a new turn)
function linkValid(link, list, source, chat) {
    if (!isObject(link) || link.chat !== chat || link.source !== source) return false;
    const now = answerLink(list, text(link.answerId), source, chat);
    if (!now.ok) return false;
    const l = now.link;
    return l.turnId === link.turnId && l.questionId === link.questionId && l.questionRev === link.questionRev
        && l.answerRev === link.answerRev && l.outcome === link.outcome;
}
