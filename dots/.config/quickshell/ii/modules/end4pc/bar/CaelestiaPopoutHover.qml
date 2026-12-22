// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BarGroup.qml (the hover of its item); caelestia4 changes: new helper: the hover hook that opens Caelestia's bar popout for a bar item
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.end4pc

// caelestia4: put on a bar item's group (BarGroup) or on the island's side widgets: while the pointer is over it, the
// Caelestia popout mapped to what is under the pointer is open (PopoutControl has the map and the rules). A
// HoverHandler and nothing else: it takes no press, so every click, wheel and the items' own hover go on as before
// (a test pins that this file has no way to take one). It also works on a preset whose tooltips open on click, where
// the items turn their own hover off.
HoverHandler {
    id: root

    // The layout id of the item and the item itself (the group's loaded widget)
    property string widgetName: ""
    property Item widget: null
    // What a popout for the whole item is centred on (the group's painted box); the item when not given
    property Item anchorItem: null

    // This hook's name, the holder Caelestia's driver knows: only its holder can let go of a popout, so leaving this
    // item late never closes the popout another item opened meanwhile
    property string owner: ""
    readonly property bool live: PopoutControl.active && PopoutControl.maps(root.widgetName)
    // What the pointer is over now, and whether asking for it worked
    property string wantName: ""
    property Item wantAnchor: null
    property bool holding: false
    property var heldScreen: null
    // What it last opened a popout for. Not always what the pointer is over: another part's popout can be refused while
    // this one stays (the Wi-Fi password step)
    property string heldName: ""
    property Item heldAnchor: null
    // The popout on this screen is this hook's
    readonly property bool owns: root.owner !== "" && PopoutControl.ownerOn(root.heldScreen) === root.owner
    // Asked at least once since the pointer came
    property bool settled: false
    // For the item's own end-4 tooltip (its caelestiaPopoutHold): held back from the moment the pointer arrives, and
    // let through only once the popout was asked for and is not this hook's (refused: the island is open, a password is
    // being typed, a drawer is open) or not for the part under the pointer (another icon of the same item). So the
    // tooltip is hidden only while the Caelestia popout really is this button's, and never flashes before it (asking
    // comes with the pointer's arrival, in the same event). Off (the owner's switch, the Caelestia bar): never held
    readonly property bool tipHold: root.live && (!root.settled || (root.owns && root.wantName === root.heldName && root.wantAnchor === root.heldAnchor))
    // What this hook opened can still be there (a tray icon can go, or lose its menu, under a resting pointer)
    readonly property bool stands: PopoutControl.stands(root.wantName, root.wantAnchor)

    enabled: root.live

    // The pointer as the handler last reported it: over this item, and where on it (the parent's coordinates). Kept
    // apart from the handler's own `hovered` and `point`, which only a real pointer moves, so tools/tests/end4-popouts
    // can put a pointer here without one
    property bool over: false
    property point at: Qt.point(0, 0)

    function follow(): void {
        if (!root.live || !root.over) {
            root.left();
            return;
        }
        const hit = PopoutControl.resolve(root.widgetName, root.widget, root.parent, root.at.x, root.at.y, root.anchorItem);
        if (!hit) {
            // A part with no popout (the notification bell, a tray icon without a menu): what this hook opened
            // starts to close
            const had = root.holding;
            root.holding = false;
            root.wantName = "";
            root.wantAnchor = null;
            root.settled = true;
            if (had)
                PopoutControl.leave(root.owner, root.heldScreen);
            return;
        }
        // Still on the part it opened a popout for: nothing to ask (this runs on every move of the pointer). Also when
        // that popout is gone again: something closed it on purpose (Escape, a click that opened the sidebar or the
        // utilities drawer), and it must not come back over that at the next move. Leaving the part ends this
        if (root.holding && hit.name === root.wantName && hit.anchor === root.wantAnchor)
            return;
        root.wantName = hit.name;
        root.wantAnchor = hit.anchor;
        root.heldScreen = hit.anchor.QsWindow?.window?.screen ?? null;
        const shown = PopoutControl.show(root.owner, hit.name, hit.anchor);
        // Refused for this part while the popout of another part of this item is still up: that one is let go
        if (!shown && root.owns)
            PopoutControl.leave(root.owner, root.heldScreen);
        if (shown) {
            root.heldName = hit.name;
            root.heldAnchor = hit.anchor;
        }
        root.holding = shown;
        root.settled = true;
    }

    // The part went away under the pointer, with no pointer event: let go, and let `retry` look at what is there now
    // (the row closes up after this, so not at once)
    onStandsChanged: {
        if (root.stands || !root.holding)
            return;
        root.holding = false;
        PopoutControl.leave(root.owner, root.heldScreen);
    }

    function left(): void {
        if (root.holding || root.owns)
            PopoutControl.leave(root.owner, root.heldScreen);
        root.holding = false;
        root.settled = false;
        root.wantName = "";
        root.wantAnchor = null;
    }

    onHoveredChanged: {
        root.over = root.hovered;
        root.at = root.point.position;
        root.follow();
    }
    onPointChanged: {
        if (!root.hovered)
            return;
        root.at = root.point.position;
        root.follow();
    }
    onLiveChanged: root.follow()

    Component.onCompleted: {
        root.owner = PopoutControl.newOwner();
        root.findHoldTarget();
    }
    // The item was rebuilt (a preset applied, the tray filled) or went with its bar or monitor: its popout goes too
    Component.onDestruction: PopoutControl.drop(root.owner, root.heldScreen)

    // A refused opening is asked again while the pointer rests on the item: the reason may pass with no pointer move
    // (the island's panel has shrunk back, the drawers window of a new monitor is there now). Only after a refusal, or
    // when the part it was open for is gone: a popout that something closed stays closed (follow)
    readonly property Timer retry: Timer {
        interval: 150
        repeat: true
        running: root.live && root.over && root.wantName !== "" && !root.holding
        onTriggered: root.follow()
    }

    // The item's caelestiaPopoutHold, if it has one. Looked up when the item changes, not in a binding: asking an
    // object whether it has a property reads that property, and the Binding below writes it
    property Item holdTarget: null
    function findHoldTarget(): void {
        root.holdTarget = root.widget && "caelestiaPopoutHold" in root.widget ? root.widget : null;
    }
    onWidgetChanged: root.findHoldTarget()
    readonly property Binding holdBinding: Binding {
        target: root.holdTarget
        property: "caelestiaPopoutHold"
        value: root.tipHold
    }
}
