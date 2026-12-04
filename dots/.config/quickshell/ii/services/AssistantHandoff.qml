pragma Singleton

import QtQuick
import Quickshell

/**
 * caelestia4: a hand-off to the assistant: text from outside (a notification, a crash log, the clipboard), made by
 * services/ai/handoff.js, waiting for the sidebar to put it in its input. One at a time: a new one replaces the one
 * waiting. Nothing here sends anything: the sidebar (AiChat.qml) takes it with take(), pre-fills the input and taints
 * the session or turn of the send that follows with the reason. openRequested() asks for the sidebar to open
 * (KeybindBridge.qml opens it).
 * Only three places stage: the notification's "Ask the agent" button, CrashWatch and /clipboard.
 */
Singleton {
    id: root

    // The reasons a hand-off can have: the taint reasons of services/ai/turn.js and acp.js for text from outside
    readonly property var reasons: ["notification", "crash-log", "clipboard"]
    // { reason, text, warnKey, at } or null
    property var staged: null

    signal openRequested

    // false (nothing kept, nothing opened) for a reason not in reasons or a text that is not a non-empty string.
    // warnKey: the English line of handoff.js's warning ("" for none), shown translated by the sidebar
    function stage(reason, text, warnKey): bool {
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

    // The staged hand-off, once: it is cleared here. null when there is none
    function take(): var {
        const s = root.staged;
        root.staged = null;
        return s;
    }
}
