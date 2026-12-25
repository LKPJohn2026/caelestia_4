// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DynamicIsland.qml (what its width moves by); caelestia4 changes: new helper: a number on a spring, which keeps its speed when it turns, in place of an animation on a curve
// caelestia4: a number that moves to where it is sent and keeps its speed when it is sent elsewhere half way, for the
// dynamic island (IslandMorph.qml's shape, DynamicIsland.qml's width). An animation on a curve starts anew at every
// turn, with the curve's own speed. Qt's SpringAnimation steps every 16 ms, which stutters on a faster screen
import QtQuick
import "spring.js" as Spring

QtObject {
    id: root

    property real value: 0
    property real velocity: 0 // per second
    property real target: 0
    property real response: 0.3
    property real zeta: 1
    property real min: -Infinity
    property real max: Infinity
    // How near the target counts as there: about what can't be seen any more
    property real epsilon: 0.002
    // Tests: no clock of its own, they call advance()
    property bool manual: false
    property bool moving: false // nothing runs at rest

    signal settled()

    // Off to `target`, from where it is and with the speed it has. No response: there at once (animations are off)
    function go(target: real, response: real, zeta: real): void {
        root.target = target;
        root.response = response;
        root.zeta = zeta;
        if (response <= 0 || Spring.settled(root.value, root.velocity, target, root.epsilon))
            root.arrive();
        else
            root.moving = true;
    }
    function advance(dt: real): void {
        if (!root.moving)
            return;
        // A late frame (the card's first one takes a while to draw) must not jump over the motion
        const next = Spring.step(root.value, root.velocity, root.target, root.response, root.zeta, Math.min(dt, 0.05));
        const inside = Math.max(root.min, Math.min(root.max, next.x));
        root.velocity = inside === next.x ? next.v : 0;
        if (Spring.settled(inside, root.velocity, root.target, root.epsilon))
            root.arrive();
        else
            root.value = inside;
    }
    function arrive(): void {
        root.moving = false;
        root.velocity = 0;
        root.value = root.target; // exactly, for what is drawn at rest
        root.settled();
    }

    readonly property FrameAnimation clock: FrameAnimation {
        running: root.moving && !root.manual
        onTriggered: root.advance(frameTime)
    }
}
