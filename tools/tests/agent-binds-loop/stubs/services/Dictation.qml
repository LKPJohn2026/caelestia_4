pragma Singleton
import Quickshell

// Dictation (part E) as the binds call it: each call is logged, nothing records
Singleton {
    property bool enabled: false
    property var calls: []
    function toggle() {
        calls = calls.concat(["toggle"]);
    }
    function start() {
        calls = calls.concat(["start"]);
        return true;
    }
    function stop() {
        calls = calls.concat(["stop"]);
    }
    function cancel() {
        calls = calls.concat(["cancel"]);
    }
}
