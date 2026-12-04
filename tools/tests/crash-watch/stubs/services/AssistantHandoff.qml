pragma Singleton
import Quickshell

// Records what CrashWatch stages (part G's AssistantHandoff.stage(reason, text, warnKey))
Singleton {
    property var staged: []
    function stage(reason, text, warnKey) {
        staged = [...staged, { "reason": reason, "text": text, "warnKey": warnKey }];
    }
}
