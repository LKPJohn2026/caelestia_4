import QtQuick

// caelestia4: hold to confirm, for a button that logs out, restarts or powers off (caelestia.session.holdToConfirm).
// Only the logic, with no picture of its own: the host binds `holding` to its press, draws `progress` (0 to 1) as a
// ring, and does its action on confirmed().
Item {
    id: root

    property bool needed // this button has to be held; false: nothing here ever happens
    property bool holding // pressed right now
    property int holdMs: 800
    readonly property real progress: fill.value

    // One press confirms or is cancelled once: the rest of it, until it is let go, does nothing
    property bool spent: false

    signal confirmed
    signal tooShort // let go before the ring was full

    // Ends a press that no longer means the action (the focus moved on, the menu closed), without tooShort()
    function cancel(): void {
        fill.stop();
        fill.value = 0;
        root.spent = root.holding;
    }

    onHoldingChanged: {
        if (holding) {
            if (needed && !spent)
                fill.restart();
            return;
        }
        spent = false;
        if (fill.running) {
            fill.stop();
            fill.value = 0;
            tooShort();
        }
    }
    onVisibleChanged: {
        if (!visible)
            cancel();
    }

    // A plain animation with a fixed time, not the shell's Anim: its speed is a setting, and a fast one would leave
    // nothing to hold
    NumberAnimation {
        id: fill

        property real value: 0

        target: fill
        property: "value"
        from: 0
        to: 1
        duration: root.holdMs
        onFinished: {
            value = 0;
            root.spent = true;
            root.confirmed();
        }
    }
}
