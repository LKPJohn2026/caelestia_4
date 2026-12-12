import QtQuick
import qs.services as E4S // caelestia4: RedrawWatch

/**
 * caelestia4: an opacity pulse on `target` that loops while `active`, with a time limit. A looping animation redraws
 * its whole window every frame, so a state that never settles (a Bluetooth device stuck connecting, a tool that never
 * reports its end) would keep the always-visible bar drawing at full rate. The pulse runs only while `active` and the
 * target is visible; `limit` ms after `active` turned true it stops and the target stays at `dimmed` until `active`
 * turns false or reset() is called (a new state starts the count again). Stopped, the target is back at opacity 1.
 * fadeOut and fadeIn are the two halves (set their from, to, duration and easing); `name` is what RedrawWatch lists
 * while it runs.
 */
QtObject {
    id: root

    required property Item target
    property bool active
    property string name: "a pulsing icon"
    property real dimmed: 0.5
    property alias limit: limitTimer.interval
    property alias alwaysRunToEnd: pulse.alwaysRunToEnd
    property alias fadeOut: fadeOutAnim
    property alias fadeIn: fadeInAnim
    property bool expired
    // true from the animation's start to its real end (with alwaysRunToEnd, after `running` has turned false)
    readonly property bool running: root.cycling
    property bool cycling

    function reset(): void {
        root.expired = false;
        if (root.active)
            limitTimer.restart();
    }

    // the opacity at rest: dimmed once the limit is reached while still active, else full
    function settle(): void {
        if (!root.cycling && root.target)
            root.target.opacity = root.active && root.expired ? root.dimmed : 1;
    }

    function setCycling(on: bool): void {
        if (on === root.cycling)
            return;
        root.cycling = on;
        E4S.RedrawWatch.animating(root.name, on);
    }

    onActiveChanged: {
        root.expired = false;
        root.settle();
    }
    onExpiredChanged: root.settle()
    Component.onDestruction: root.setCycling(false)

    property Timer timer: Timer {
        id: limitTimer

        interval: 30000
        running: root.active && !root.expired
        onTriggered: root.expired = true
    }

    property SequentialAnimation animation: SequentialAnimation {
        id: pulse

        running: root.active && !root.expired && (root.target?.visible ?? false)
        loops: Animation.Infinite
        onStarted: root.setCycling(true)
        onStopped: {
            root.setCycling(false);
            root.settle();
        }

        NumberAnimation {
            id: fadeOutAnim

            target: root.target
            property: "opacity"
            to: 0
            duration: 500
        }
        NumberAnimation {
            id: fadeInAnim

            target: root.target
            property: "opacity"
            to: 1
            duration: 500
        }
    }
}
