pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.nexus
import qs.modules.caelestia.windowinfo

Item {
    id: root

    required property ShellScreen screen
    required property real offsetScale

    readonly property alias content: content
    readonly property alias winfo: winfo
    readonly property alias nexus: nexus

    readonly property real nonAnimWidth: children.find(c => c.shouldBeActive)?.implicitWidth ?? content.implicitWidth
    readonly property real nonAnimHeight: children.find(c => c.shouldBeActive)?.implicitHeight ?? content.implicitHeight
    readonly property Item current: (content.item as Content)?.current ?? null
    readonly property bool isDetached: detachedMode.length > 0
    // caelestia4: the Wi-Fi password is being asked for, and the window takes the keyboard for it. Hyprland gives a layer
    // the keyboard when it turns exclusive, not when it turns on-demand (which is all this window was then: the field
    // had to be clicked first, and a password typed right away went nowhere). So it is exclusive for a moment, then
    // on-demand, as the desktop widgets' window does it (background/Background.qml): a click on a window still takes
    // the keyboard back
    readonly property bool passwordStep: hasCurrent && currentName === "wirelesspassword"
    property bool takingKeyboard: false

    onPasswordStepChanged: {
        takingKeyboard = passwordStep;
        if (passwordStep)
            keyboardTimer.restart();
    }

    property alias currentName: popoutState.currentName
    property alias hasCurrent: popoutState.hasCurrent
    property real currentCenter

    property string detachedMode
    property string queuedMode

    // caelestia4: the popout as a preset's end-4 bar opens it (drawers/BarPopoutDriver.qml). The Caelestia bar is on the
    // left and gives only `currentCenter`; the end-4 bar may be on any edge, so its driver also says which edge the
    // popout grows from, where along that edge and how far in from it. All of it counts only while `barDriven`, which is
    // true from such an opening until the popout has closed again: without it nothing here differs from upstream.
    //  - edge: "top", "bottom", "left" or "right". Kept until the close has finished, so a popout never jumps to
    //    another edge while it shrinks.
    //  - edgeStart: from that screen edge to where the popout starts, in px: past the end-4 bar as it is really shown.
    //  - currentCenterX: the hovered button's centre along a top or bottom bar (a left or right one uses currentCenter).
    //  - edgeMargin: how far it keeps from the two ends of that edge. Upstream's goes right up to the frame; with the
    //    frame gone that is the bare screen edge, where a rounded card looks cut off.
    //  - barAnimsOff: set before barDriven and cleared after it, so the position Behaviors are already off when the
    //    geometry switches (a binding and a Behavior's `enabled` on one property have no order between them).
    property bool barDriven: false
    property bool barAnimsOff: false
    property string edge: "left"
    property real edgeStart: 0
    property real currentCenterX
    property real edgeMargin: 0
    readonly property bool growsVertically: barDriven && (edge === "top" || edge === "bottom")

    function driveFromBar(edge: string, start: real, centre: real, margin: real): void {
        barAnimsOff = true;
        root.edge = edge;
        edgeStart = start;
        edgeMargin = margin;
        if (edge === "top" || edge === "bottom")
            currentCenterX = centre;
        else
            currentCenter = centre;
        barDriven = true;
    }

    function endBarDrive(): void {
        barDriven = false;
        barAnimsOff = false;
    }

    // Dummy object so Tokens attached prop resolves to global config
    // Anim configs are not per-monitor
    readonly property QtObject dummy: QtObject {}
    property int animLength: dummy.Tokens.anim.durations.expressiveDefaultSpatial
    property var animCurve: dummy.Tokens.anim.expressiveDefaultSpatial // The easingCurve type is Qt 6.11+ so we gotta use var for now

    function setAnims(detach: bool): void {
        const type = `expressive${detach ? "Slow" : "Default"}Spatial`;
        animLength = dummy.Tokens.anim.durations[type];
        animCurve = dummy.Tokens.anim[type];
    }

    function detach(mode: string): void {
        setAnims(true);
        if (mode === "winfo") {
            detachedMode = mode;
        } else {
            queuedMode = mode;
            detachedMode = "any";
        }
        setAnims(false);
        focus = true;
    }

    function close(): void {
        hasCurrent = false;
        detachedMode = "";
    }

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    focus: hasCurrent
    Keys.onEscapePressed: {
        // Forward escape to password popout if active, otherwise close
        if (currentName === "wirelesspassword" && content.item) {
            const passwordPopout = (content.item as Content)?.children.find(c => c.name === "wirelesspassword");
            if (passwordPopout && passwordPopout.item) {
                passwordPopout.item.closeDialog();
                return;
            }
        }
        close();
    }

    Keys.onPressed: event => {
        // Don't intercept keys when password popout is active - let it handle them
        if (currentName === "wirelesspassword") {
            event.accepted = false;
        }
    }

    PopoutState {
        id: popoutState

        onDetachRequested: mode => root.detach(mode)
    }

    HyprlandFocusGrab {
        active: root.isDetached
        windows: [QsWindow.window]
        onCleared: root.close()
    }

    Binding {
        when: root.isDetached || root.passwordStep

        target: QsWindow.window
        property: "WlrLayershell.keyboardFocus"
        value: root.takingKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    }

    Timer {
        id: keyboardTimer

        interval: 150
        onTriggered: root.takingKeyboard = false
    }

    Comp {
        id: content

        shouldBeActive: root.hasCurrent && !root.detachedMode
        anchors.fill: parent

        sourceComponent: Content {
            popouts: popoutState
        }
    }

    Comp {
        id: winfo

        shouldBeActive: root.detachedMode === "winfo"
        anchors.centerIn: parent

        sourceComponent: WindowInfo {
            screen: root.screen
            client: Hypr.activeToplevel
        }
    }

    Comp {
        id: nexus

        shouldBeActive: root.detachedMode === "any"
        anchors.centerIn: parent

        sourceComponent: ClipRect {
            radius: Tokens.rounding.extraLarge
            implicitWidth: nexusInner.implicitWidth
            implicitHeight: nexusInner.implicitHeight

            Nexus {
                id: nexusInner

                anchors.fill: parent
                nState.screen: root.screen
                nState.animatingContainer: nexus.opacity < 1
                nState.currentPageIdx: Math.max(0, PageRegistry.indexOf(root.queuedMode)) // caelestia4: by page id (+ updates), not position
                onClose: root.close()
            }
        }
    }

    // caelestia4: upstream grows sideways, so the width always animates and the height only once open. A popout that
    // grows down or up out of a top or bottom bar swaps the two
    Behavior on implicitWidth {
        enabled: !root.growsVertically || root.offsetScale < 1

        Anim {
            duration: root.animLength
            easing: root.animCurve
        }
    }

    Behavior on implicitHeight {
        enabled: root.growsVertically || root.offsetScale < 1

        Anim {
            duration: root.animLength
            easing: root.animCurve
        }
    }

    component Comp: Loader {
        id: comp

        property bool shouldBeActive

        active: false
        opacity: 0

        // Makes the loader load on the same frame shouldBeActive becomes true, which ensures size is set
        states: State {
            name: "active"
            when: comp.shouldBeActive

            PropertyChanges {
                comp.opacity: 1
                comp.active: true
            }
        }

        transitions: [
            Transition {
                from: ""
                to: "active"

                SequentialAnimation {
                    PropertyAction {
                        property: "active"
                    }
                    Anim {
                        type: Anim.DefaultEffects
                        property: "opacity"
                    }
                }
            },
            Transition {
                from: "active"
                to: ""

                SequentialAnimation {
                    Anim {
                        type: Anim.DefaultEffects
                        property: "opacity"
                    }
                    PropertyAction {
                        property: "active"
                    }
                }
            }
        ]
    }
}
