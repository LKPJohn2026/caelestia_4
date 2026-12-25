// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DynamicIsland.qml; caelestia4 changes: the pill's view Loader as two that cross-fade when the view changes (the fork swapped views at once)
import QtQuick
import qs.modules.common
import qs.modules.end4pc

// caelestia4: shows one of the island's views and fades to the next: the old one out in 100 ms, then the new one in over
// 200 ms, inside the pill's own 350 ms resize. Opacity only (no blur, no layer).
// - It moves on `viewId` alone, a string: a new volume level, title or notification in the same view changes no id, so
//   nothing fades again.
// - The old view is disabled at once, and the new one takes input only once it can be seen (`blind`): Qt gives clicks to
//   an item at opacity 0 as well, so a click meant for the fading volume would run the session strip's Shutdown. A click
//   in that moment does nothing at all; it does not fall through to the pill either, which would open the panel.
// - The old view is unloaded when it has faded, so two views (and a media view's visualizer) are there for 100 ms at
//   most, and never while the island is not `live`.
Item {
    id: root
    property string viewId: ""
    // id => Component. A function, so the component always matches the id it is asked for
    required property var componentFor
    property bool live: true

    property Loader current: slotA
    readonly property Loader other: root.current === slotA ? slotB : slotA
    readonly property bool fading: fadeOut.running || fadeIn.running
    // The view on its way in is not readable yet (its 100 ms wait, and the first part of its fade)
    readonly property bool blind: root.fading && root.current.opacity < 0.5
    property bool ready: false

    Component.onCompleted: {
        root.ready = true;
        root.show(root.viewId);
        root.settle();
    }
    onViewIdChanged: {
        if (root.ready)
            root.show(root.viewId);
    }
    onLiveChanged: {
        if (!root.live)
            root.settle();
    }

    function show(id: string): void {
        fadeOut.stop();
        fadeIn.stop();
        const incoming = root.other;
        const outgoing = root.current;
        // Back to the view still fading out: it is kept and comes back from the opacity it has
        if (incoming.shownId !== id || !incoming.sourceComponent) {
            incoming.opacity = 0;
            incoming.shownId = id;
            incoming.sourceComponent = root.componentFor(id);
        }
        root.current = incoming;
        fadeOutStep.target = outgoing;
        fadeInStep.target = incoming;
        fadeOut.start();
        fadeIn.start();
        if (!root.live)
            root.settle();
    }
    // The end state at once: the current view whole, the other one gone
    function settle(): void {
        fadeOut.stop();
        fadeIn.stop();
        root.drop(root.other);
        root.current.opacity = 1;
    }
    function drop(slot: Loader): void {
        slot.sourceComponent = null;
        slot.shownId = "";
        slot.opacity = 0;
    }

    Loader {
        id: slotA
        property string shownId: ""
        anchors.fill: parent
        enabled: root.current === slotA && !root.blind
        z: root.current === slotA ? 1 : 0
        opacity: 0
    }
    Loader {
        id: slotB
        property string shownId: ""
        anchors.fill: parent
        enabled: root.current === slotB && !root.blind
        z: root.current === slotB ? 1 : 0
        opacity: 0
    }
    MouseArea {
        objectName: "blindGuard"
        anchors.fill: parent
        z: 2
        enabled: root.blind
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.PointingHandCursor // the pill's own, so it does not flicker
    }

    SequentialAnimation {
        id: fadeOut
        NumberAnimation {
            id: fadeOutStep
            property: "opacity"
            to: 0
            duration: End4PcAppearance.ms(100)
        }
        ScriptAction {
            script: root.drop(root.other)
        }
    }
    SequentialAnimation {
        id: fadeIn
        PauseAnimation {
            duration: End4PcAppearance.ms(100)
        }
        NumberAnimation {
            id: fadeInStep
            property: "opacity"
            to: 1
            duration: End4PcAppearance.ms(Appearance.animationCurves.expressiveEffectsDuration)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveEffects
        }
    }
}
