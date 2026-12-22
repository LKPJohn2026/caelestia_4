pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.caelestia.bar.popouts as BarPopouts

// caelestia4: Caelestia's bar popouts, opened by hovering the buttons of a preset's end-4 bar. That bar is another
// window (modules/end4pc/bar), so the Caelestia bar's own way (Interactions asks the bar under the pointer) cannot
// work: the end-4 side says "this button is hovered, open that popout there" and "it is no longer hovered" through
// ShellState.showBarPopout / hideBarPopout, and this object, one per screen (Interactions holds it), keeps the rules:
//  - Who holds the popout: `owner`, a name each hover hook makes up for itself. Only the holder can let go of it, so
//    the late "left" of the button the pointer came from never closes the popout of the button it went to; and each
//    opening stops the timer an earlier leaving started.
//  - Letting go is not closing: between the bar's window and the popout the pointer crosses a strip that belongs to
//    neither, and the bar's "left" comes before the drawers' "entered". So a soft hide only starts `handOff` ms, and
//    the popout closes then unless the pointer is on the popout or back on its button.
//  - Held: the Wi-Fi password step, and an open tray submenu. No timer closes either. The password step is not replaced
//    by another button's hover either, from the moment it shows; a submenu is, as on the Caelestia bar. What does end
//    them is asked for by name ("now" / "snap": the sidebar and the other drawers, fullscreen, the lock, the island, a
//    preset change), Escape, or a click outside. ContentWindow's focus grab sees that click everywhere but on the end-4
//    bar, which is part of the grab so that its buttons keep working: a press there arrives as "press".
//  - A popout whose thing is gone (the tray icon it is the menu of left, or lost its menu) closes: Content has nothing
//    to show for it any more, and its holder would keep an auto-hiding bar out over nothing.
//  - Nothing of the Caelestia bar's popouts changes: everything here needs `active` (End4PcState.caelestiaHidden, as
//    Interactions has it), and `owner` is only ever set here.
// What decides that a button is hovered, which popout it maps to, where the bar ends, and the end-4 side's own reasons
// to close (its island, the lock, the bar going or moving) is modules/end4pc/bar/PopoutControl.qml: this side reads
// nothing of the end-4 bar but the one gate.
QtObject {
    id: root

    required property BarPopouts.Wrapper popouts
    // The popout's visible rectangle (Panels.popoutsWrapper)
    required property BarPopouts.ClipWrapper clip
    property bool active: false
    property bool fullscreen: false
    // A drawer that takes this screen's clicks is open (the sidebar, launcher, session menu, assistant)
    property bool blocked: false
    // The pointer is in the drawers window and on the popout (never a remembered position alone)
    property bool pointerInside: false

    property string owner: ""
    // The holder's button is still under the pointer (a soft hide clears it, even one that closes nothing)
    property bool ownerHovered: false
    readonly property bool typing: owner !== "" && popouts.hasCurrent && popouts.currentName === "wirelesspassword"
    readonly property bool held: typing || (owner !== "" && popouts.currentName.startsWith("traymenu") && ((popouts.current as StackView)?.depth ?? 0) > 1)
    property int handOff: 200
    // More time for a popout that starts further off (past a dock on the bar's edge): the holder's request says how much
    property int handOffExtra: 0
    // (says nothing of who opened it: onGoneChanged asks that)
    readonly property bool gone: !BarPopouts.PopoutNames.has(popouts.currentName)

    // request: { owner, name, edge, start, center, margin, slack } (Wrapper.driveFromBar has edge to margin; slack is
    // handOffExtra). False: not opened, and nothing changed; the caller may ask again
    function show(request: var): bool {
        if (!root.active || root.fullscreen || root.blocked)
            return false;
        if (!request || !request.owner || !BarPopouts.PopoutNames.has(request.name))
            return false;
        if (root.popouts.isDetached || root.typing)
            return false;
        // A popout still on screen that this bar did not open, or one it opened on another edge (a preset just moved
        // the bar): it finishes where it began
        if (root.clip.offsetScale < 1 && (!root.popouts.barDriven || root.popouts.edge !== request.edge))
            return false;
        root.popouts.driveFromBar(request.edge, request.start, request.center, request.margin ?? 0);
        root.popouts.currentName = request.name;
        root.popouts.hasCurrent = true;
        root.owner = request.owner;
        root.ownerHovered = true;
        root.handOffExtra = request.slack ?? 0;
        root.closeTimer.stop();
        return true;
    }

    // who: the holder letting go, or "" for whoever holds it. how: "soft" (the pointer left the button: close after the
    // hand-off unless it turns up on the popout), "press" (the bar was pressed: close a held one, which no hover and no
    // timer would; the press itself goes on to what it was for), "now" (close, also a held one) or "snap" (the same,
    // without the closing animation, and for one that is already closing too: it has no holder any more, but the island
    // or the lock must not come up beside what is left of it)
    function hide(who: string, how: string): void {
        if (how === "snap" && who === "" && root.popouts.barDriven && !root.popouts.isDetached) {
            root.clip.snapShut();
            return;
        }
        if (root.owner === "" || (who !== "" && who !== root.owner))
            return;
        if (how === "press" && !root.held)
            return;
        if (how === "soft") {
            root.ownerHovered = false;
            root.leaveSoon();
            return;
        }
        root.closeTimer.stop();
        if (how === "snap")
            root.clip.snapShut();
        else
            root.popouts.hasCurrent = false;
    }

    function leaveSoon(): void {
        if (root.owner !== "" && !root.ownerHovered && !root.pointerInside && !root.held)
            root.closeTimer.restart();
    }

    function release(): void {
        root.owner = "";
        root.ownerHovered = false;
        root.closeTimer.stop();
    }

    onPointerInsideChanged: {
        if (root.pointerInside)
            root.closeTimer.stop();
        else
            root.leaveSoon();
    }
    // Escape went back from the password step to the network list, or the submenu closed: an ordinary popout again
    onHeldChanged: root.leaveSoon()
    // The Caelestia bar is back this very moment, and opens its popouts itself: nothing of this geometry may be left
    onActiveChanged: {
        if (!root.active) {
            root.hide("", "now");
            root.clip.leaveBarGeom();
        }
    }
    onGoneChanged: {
        if (root.gone)
            root.hide("", "now");
    }
    onFullscreenChanged: {
        if (root.fullscreen)
            root.hide("", "now");
    }
    onBlockedChanged: {
        if (root.blocked)
            root.hide("", "now");
    }

    readonly property Timer closeTimer: Timer {
        interval: root.handOff + root.handOffExtra
        onTriggered: {
            if (root.owner !== "" && !root.ownerHovered && !root.pointerInside && !root.held)
                root.popouts.hasCurrent = false;
        }
    }

    // However the popout went (here, Escape, the focus grab, fullscreen, the bar switch) or was handed on (detached into
    // the "any" panel or window info, which are not the bar's), nobody holds it any more
    readonly property Connections popoutWatch: Connections {
        function onHasCurrentChanged(): void {
            if (!root.popouts.hasCurrent)
                root.release();
        }

        function onIsDetachedChanged(): void {
            if (root.popouts.isDetached)
                root.release();
        }

        target: root.popouts
    }
}
