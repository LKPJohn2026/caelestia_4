pragma Singleton

import QtQuick
import Quickshell

// Test-only: what Hyprland does with the keyboard around a focus grab, as a WAYLAND_DEBUG trace of 0.57 shows it. One grab
// at a time: a new one ends the one before it. The keyboard comes to the shell with a grab, and goes back to the window
// below (signal `goes`) when the grab ends, and also when any layer surface of the shell goes, whether a grab is up or
// not. All of it after the event that caused it, as it comes over the wire.
Singleton {
    id: root

    property var grab: null
    property list<string> due: []
    signal comes
    signal goes

    function started(grab: var): void {
        const last = root.grab;
        root.grab = grab;
        if (last) {
            root.say("goes");
            last.cleared();
        }
        root.say("comes");
    }
    function ended(grab: var): void {
        if (root.grab !== grab)
            return;
        root.grab = null;
        root.say("goes");
    }
    function layerGone(): void {
        root.say("goes");
    }
    function say(what: string): void {
        root.due.push(what);
        wire.restart();
    }
    Timer {
        id: wire
        interval: 1
        onTriggered: {
            while (root.due.length > 0) {
                if (root.due.shift() === "comes")
                    root.comes();
                else
                    root.goes();
            }
        }
    }
}
