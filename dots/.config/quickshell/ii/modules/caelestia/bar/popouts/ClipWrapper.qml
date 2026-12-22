pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.caelestia.components
import qs.modules.caelestia.bar.popouts // Need to import this module so the Wrapper type is the same as others

Item {
    id: root

    required property ShellScreen screen
    required property real borderThickness
    // caelestia4: the drawer area's other three insets (Panels), for a popout a preset's end-4 bar opens from the top,
    // bottom or right edge: that bar says where things are on the screen, and this item is placed inside Panels
    property real insetLeft: 0
    property real insetRight: 0
    property real insetBottom: 0

    readonly property alias content: content
    // caelestia4: upstream's `x > 0` stands for "detached, or still on its way back to the bar". Opened from the end-4
    // bar (barGeom) x is above 0 on every edge but the left, so the popout would never close: there the state is asked
    // (and `snaps`, never negative, is read only to have the value written again: snapShut)
    property real offsetScale: (barGeom ? snaps < 0 || content.isDetached : x > 0) || content.hasCurrent ? 0 : 1

    // caelestia4: the geometry below comes in two kinds. Not barGeom: upstream's, out of the Caelestia bar on the left,
    // to the letter. barGeom (Wrapper.barDriven: from an opening by the end-4 bar until that popout has closed): out of
    // the edge that bar is on. Either way this item is the visible part of the popout: the drawers' input region and,
    // in barGeom, the background are exactly its rectangle (drawers/Regions.qml, ContentWindow.qml).
    readonly property bool barGeom: content.barDriven
    readonly property string growEdge: barGeom ? content.edge : "left"
    readonly property bool growsVertically: growEdge === "top" || growEdge === "bottom"

    // barGeom: the place along the bar: centred on the button, kept on the drawer area and edgeMargin off its ends
    function keepAlong(off: real, room: real, size: real): real {
        return Math.max(content.edgeMargin, Math.min(off, room - size - content.edgeMargin));
    }

    // barGeom: how tall it may get: to edgeMargin off the screen's other side. A long tray menu (or a small or scaled
    // screen) can need more; the visible part then stops there and the wheel moves the content under it, so its last
    // entries stay in reach. Not a detached panel, and never with the Caelestia bar (upstream has no limit)
    readonly property real room: !barGeom || content.isDetached ? Infinity : growEdge === "top" ? parent.height + borderThickness - content.edgeStart - content.edgeMargin : growEdge === "bottom" ? parent.height + insetBottom - content.edgeStart - content.edgeMargin : parent.height - 2 * content.edgeMargin
    readonly property real shownHeight: Math.min(content.implicitHeight, room)
    readonly property real overflow: content.implicitHeight - shownHeight
    property real scroll: 0
    // The content is centred on the visible part, so this puts its top (less what was scrolled) back at the top
    readonly property real shift: overflow > 0 ? overflow / 2 - Math.min(scroll, overflow) : 0

    // barGeom: where the popout sits along its bar. Animated only while open (it moves from button to button in step
    // with its size, which has the same curve); closed, it jumps to where the next one opens
    property real along: growsVertically ? keepAlong(content.currentCenterX - insetLeft - content.nonAnimWidth / 2, parent.width, content.nonAnimWidth) : keepAlong(content.currentCenter - borderThickness - Math.min(content.nonAnimHeight, room) / 2, parent.height, Math.min(content.nonAnimHeight, room))
    // barGeom: 0 at the bar, 1 detached in the middle of the screen. The far edges (right, bottom) follow the animated
    // size frame by frame, so no Behavior may sit on x or y there (it would run behind the size): the detach move is
    // animated here instead, and x and y are computed from it
    property real detachProg: content.isDetached ? 1 : 0
    readonly property real barX: growEdge === "left" ? content.edgeStart - insetLeft : growEdge === "right" ? parent.width + insetRight - content.edgeStart - width : along
    readonly property real barY: growEdge === "top" ? content.edgeStart - borderThickness : growEdge === "bottom" ? parent.height + insetBottom - content.edgeStart - height : along

    // For a close that must not be seen shrinking (the end-4 island opening on that screen): shut at once. Also one
    // that is already shrinking: hasCurrent is false then and nothing below would change, so `snaps` has offsetScale
    // written again with its Behavior off, which ends the running animation
    property bool snapping: false
    property int snaps: 0

    function snapShut(): void {
        snapping = true;
        content.hasCurrent = false;
        snaps += 1;
        snapping = false;
    }

    // The Caelestia bar is coming back: from here on its own hover opens popouts, straight on the Wrapper, and none of
    // them may find the end-4 geometry still set. A popout still shrinking on the end-4 bar's edge ends now (that bar
    // went switchGap ms ago, so next to nothing of it is left); a detached panel stays where it is, and closes later
    // as the Caelestia bar's panels do
    function leaveBarGeom(): void {
        if (!content.barDriven)
            return;
        if (!content.isDetached)
            snapShut();
        content.endBarDrive();
    }

    // The popout the end-4 bar opened is gone from the screen: back to upstream's geometry, so whatever opens next
    // without that bar (the "any" panel from a shortcut) is where it always was. Later, not from inside the change of
    // offsetScale that ends the close: the switch re-evaluates offsetScale itself (upstream's reads x)
    function settleBarDrive(): void {
        if (content.barDriven && offsetScale === 1 && !content.hasCurrent && !content.isDetached)
            content.endBarDrive();
    }

    onOffsetScaleChanged: Qt.callLater(root.settleBarDrive)

    Connections {
        function onHasCurrentChanged(): void {
            Qt.callLater(root.settleBarDrive);
        }

        function onCurrentNameChanged(): void {
            root.scroll = 0;
        }

        target: content
    }

    WheelHandler {
        enabled: root.overflow > 0
        target: null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => root.scroll = Math.max(0, Math.min(root.overflow, Math.min(root.scroll, root.overflow) - root.wheelStep(event.angleDelta.y, event.pixelDelta.y)))
    }
    // How far one wheel event scrolls, in px: 60 a notch for a mouse wheel, a touchpad's own pixels. Told apart by the
    // size of the step, as the shell's lists do (common/widgets/StyledFlickable.qml), and not by the event's device:
    // on Wayland Qt says "touchpad" for a mouse wheel too, with 15 px a notch, and a long menu then took four times
    // the turning
    function wheelStep(angle: real, pixels: real): real {
        return Math.abs(angle) >= 120 || pixels === 0 ? angle / 2 : pixels;
    }

    visible: width > 0 && height > 0
    clip: true

    implicitWidth: growsVertically ? content.implicitWidth : content.implicitWidth * (1 - offsetScale)
    implicitHeight: growsVertically ? shownHeight * (1 - offsetScale) : shownHeight

    x: {
        if (barGeom)
            return barX + ((parent.width - width) / 2 - barX) * detachProg;
        return content.isDetached ? (parent.width - content.nonAnimWidth) / 2 : 0;
    }
    y: {
        if (barGeom)
            return barY + ((parent.height - height) / 2 - barY) * detachProg;

        if (content.isDetached)
            return (parent.height - content.nonAnimHeight) / 2;

        const off = content.currentCenter - borderThickness - content.nonAnimHeight / 2;
        const diff = parent.height - Math.floor(off + content.nonAnimHeight);
        if (diff < 0)
            return off + diff;
        return Math.max(off, 0);
    }

    Behavior on offsetScale {
        enabled: !root.snapping

        Anim {}
    }

    Behavior on x {
        enabled: !content.barAnimsOff

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Behavior on y {
        enabled: root.offsetScale < 1 && !content.barAnimsOff

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Behavior on along {
        enabled: root.barGeom && root.offsetScale < 1

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Behavior on detachProg {
        enabled: root.barGeom

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Wrapper {
        id: content

        screen: root.screen
        offsetScale: root.offsetScale

        // caelestia4: it slides in from behind the edge it grows out of. One pair of anchors for every edge (upstream's:
        // the left side and the vertical centre); only the two distances differ, and with the left edge they are
        // upstream's margin and no offset. This item is as large as the visible part, so measured from its left and its
        // centre the other edges come out as below
        // (centring snaps to whole pixels, which is nothing while both are as tall, as upstream's always are, but would
        // shake the content against a part that is still growing down or up)
        anchors.alignWhenCentered: !root.growsVertically
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.growEdge === "top" ? (-root.shownHeight / 2 - 5) * root.offsetScale + root.shift : root.growEdge === "bottom" ? (root.shownHeight / 2 + 5) * root.offsetScale + root.shift : root.shift
        anchors.left: parent.left
        anchors.leftMargin: root.growEdge === "left" ? (-implicitWidth - 5) * root.offsetScale : root.growEdge === "right" ? 5 * root.offsetScale : 0
    }
}
