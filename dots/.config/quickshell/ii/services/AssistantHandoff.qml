pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common

/**
 * caelestia4: a hand-off to the assistant: text from outside (a notification, a crash log, the clipboard, selected
 * text), made by services/ai/handoff.js, waiting for the sidebar to put it in its input. One at a time: a new one replaces the one
 * waiting. Nothing here sends anything: the sidebar (AiChat.qml) takes it with take(), pre-fills the input (merge():
 * the same text is put in once) and taints
 * the session or turn of the send that follows with the reason. openRequested() asks for the sidebar to open
 * (KeybindBridge.qml opens it).
 * Only four places stage: the notification's "Ask the agent" button, CrashWatch, /clipboard and SelectionAsk (the key
 * for selected text).
 * While policies.ai is 0 (no AI, so no assistant to take it) nothing is staged, and one waiting is dropped.
 */
Singleton {
    id: root

    // The reasons a hand-off can have: the taint reasons of services/ai/turn.js and acp.js for text from outside
    readonly property var reasons: ["notification", "crash-log", "clipboard", "selection"]
    // { reason, text, warnKey, at } or null
    property var staged: null
    readonly property bool aiAllowed: (Config.options?.policies?.ai ?? 1) !== 0

    onAiAllowedChanged: {
        if (!root.aiAllowed)
            root.staged = null;
    }

    signal openRequested

    // false (nothing kept, nothing opened) while policies.ai is 0, for a reason not in reasons or a text that is not a
    // non-empty string. warnKey: the English line of handoff.js's warning ("" for none), shown translated by the sidebar
    function stage(reason, text, warnKey): bool {
        if (!root.aiAllowed)
            return false;
        if (typeof reason !== "string" || root.reasons.indexOf(reason) < 0)
            return false;
        if (typeof text !== "string" || text.trim().length === 0)
            return false;
        root.staged = {
            "reason": reason,
            "text": text,
            "warnKey": typeof warnKey === "string" ? warnKey : "",
            "at": Date.now()
        };
        root.openRequested();
        return true;
    }

    // The input with a taken hand-off's text in it: after what is there (a blank line between), else in its place.
    // Once only: an input that already holds that text (the same notification asked about twice) is returned as it
    // is, so a second click only opens the sidebar
    function merge(input, text): string {
        const before = (typeof input === "string" ? input : "").replace(/\s+$/, "");
        const body = (typeof text === "string" ? text : "").replace(/^\n+/, "");
        if (body.trim().length === 0 || before.includes(body.replace(/\s+$/, "")))
            return typeof input === "string" ? input : "";
        return before.length > 0 ? before + "\n\n" + body : text;
    }

    // The staged hand-off, once: it is cleared here. null when there is none
    function take(): var {
        const s = root.staged;
        root.staged = null;
        return s;
    }
}
