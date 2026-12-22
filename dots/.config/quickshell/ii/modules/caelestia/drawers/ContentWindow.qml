pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Blobs
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.adapters
import qs.modules.caelestia.bar
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.end4pc as E4PC // caelestia4: keep (the one switch between the Caelestia and the end-4 bar)
import qs.modules.end4pc.bar as E4PCBar // caelestia4: keep (the end-4 bar's window joins the focus grab)

StyledWindow {
    id: root

    readonly property alias bar: bar
    readonly property alias interactionWrapper: interactions

    readonly property ScreenState screenState: ShellState.forScreen(screen)

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property HyprlandWorkspace specialWs: Hypr.specialWorkspaceFor(monitor)
    readonly property bool hasFullscreenOnNormalWs: Hypr.hasFullscreenWindowOnWs(monitor?.activeWorkspace)
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(monitor)

    property real fsTransitionProg: hasFullscreen ? 1 : 0
    // caelestia4 (plan D1, PR4): 1 while a preset's end-4 bar is on screen. The frame goes with the Caelestia bar, at
    // once and without the fullscreen path's animation (no Behavior here), so the two bars and frames never show
    // together. border.thickness itself is the owner's setting and is never written: only what is drawn goes to 0.
    readonly property real frameHiddenProg: E4PC.End4PcState.caelestiaHidden ? 1 : 0
    // SDFs joins are not exact, so offset by 2px to ensure nothing shows (caelestia4: also while the frame is hidden)
    readonly property real sdfBorderOffset: 2 * Math.max(fsTransitionProg, frameHiddenProg)
    readonly property real borderThickness: contentItem.Config.border.thickness * (1 - fsTransitionProg) * (1 - frameHiddenProg)
    readonly property real borderRounding: contentItem.Config.border.rounding * (1 - fsTransitionProg) * (1 - frameHiddenProg)
    // caelestia4: upstream df1bf2a5's screen rounding, gone with the frame under a fullscreen window. Upstream also
    // drops it (and the frame's rounding) in game mode when that sets decoration:rounding 0 (bcbb5d51, not ported)
    readonly property real screenRounding: contentItem.Config.border.screenRounding * (1 - fsTransitionProg) * (1 - frameHiddenProg)
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg) * (1 - frameHiddenProg)
    readonly property real borderLayoutThickness: hasFullscreen ? 0 : contentItem.Config.border.thickness * (1 - frameHiddenProg)

    // caelestia4 (critique E2): this window ignores exclusive zones, so with the frame hidden the drawers would sit
    // under the end-4 bar and dock. They move in by what those take on each edge (0 while the end-4 bar is off).
    // inset*: where the drawer area starts, from each screen edge: the frame (or the Caelestia bar) plus that.
    readonly property real reservedTop: E4PC.End4PcState.reservedTop
    readonly property real reservedBottom: E4PC.End4PcState.reservedBottom
    readonly property real reservedLeft: E4PC.End4PcState.reservedLeft
    readonly property real reservedRight: E4PC.End4PcState.reservedRight
    readonly property real insetTop: borderThickness + reservedTop
    readonly property real insetBottom: borderThickness + reservedBottom
    readonly property real insetLeft: bar.implicitWidth + reservedLeft
    readonly property real insetRight: borderThickness + reservedRight

    property color surfaceColour: Colours.tPalette.m3surface

    readonly property int dragMaskPadding: {
        if (focusGrab.active || panels.popouts.isDetached)
            return 0;

        if (specialWs || monitor?.activeWorkspace?.toplevels.values.length > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (contentItem.Config[panel].enabled)
                thresholds.push(contentItem.Config[panel].dragThreshold);
        return Math.max(...thresholds);
    }

    onHasFullscreenChanged: {
        screenState.launcher = false;
        screenState.session = false;
        screenState.dashboard = false;
        screenState.assistant = false; // caelestia4
        panels.popouts.close();
    }

    name: "drawers"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (fsTransitionProg > 0 && contentItem.Config.general.showOverFullscreen) || (specialWs && hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: screenState.launcher || screenState.session || screenState.assistant || screenState.dashboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None // caelestia4: + assistant, dashboard (Todo input)

    mask: hasFullscreen ? emptyRegion : regions

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on fsTransitionProg {
        Anim {}
    }

    Behavior on surfaceColour {
        CAnim {}
    }

    Region {
        id: emptyRegion

        x: panels.notifications.x + root.insetLeft
        y: panels.notifications.y + root.insetTop
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: root.width - width - root.reservedRight
            y: panels.osdWrapper.y + root.insetTop
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + root.borderThickness
            height: panels.osd.height
        }
    }

    Regions {
        id: regions

        bar: bar
        panels: panels
        win: root
    }

    HyprlandFocusGrab {
        id: focusGrab

        active: {
            const s = root.screenState;
            const conf = root.contentItem.Config;
            if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled) || (s.sidebar && conf.sidebar.enabled))
                return true;
            if (s.assistant) // caelestia4
                return true;
            // caelestia4: presets on leave no hover to close it (Interactions.qml): a click outside does. Not over a
            // fullscreen app: the panel isn't reachable there, and the grab would take the app's next click
            if ((!conf.dashboard.showOnHover || (E4C.Config.options.background.presetsEnabled && !root.hasFullscreen)) && s.dashboard && conf.dashboard.enabled)
                return true;
            if (panels.popouts.currentName.startsWith("traymenu") && (panels.popouts.current as StackView)?.depth > 1)
                return true;
            // caelestia4: the Wi-Fi password step of a popout the end-4 bar opened. No hover closes it (it is being
            // typed into), so a click outside must; on the end-4 bar, which this grab lets through, BarPressWatch sees
            // it instead. Never true with the Caelestia bar up
            if (interactions.barPopout.typing)
                return true;
            return false;
        }
        // caelestia4: the preset's end-4 bar window on this screen is part of the grab (none while it is not up), so a
        // click on one of its buttons reaches the button instead of clearing the grab first (ShellState's note above
        // toggleInShortcutMode)
        windows: [root].concat(E4PCBar.BarControl.windowsFor(root.screen))
        onCleared: {
            root.screenState.launcher = false;
            root.screenState.session = false;
            root.screenState.sidebar = false;
            root.screenState.dashboard = false;
            root.screenState.assistant = false; // caelestia4
            panels.popouts.hasCurrent = false;
            bar.closeTray();
        }
    }

    StyledRect {
        anchors.fill: parent
        opacity: (root.screenState.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: Colours.palette.m3scrim

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.surfaceColour.a
        // caelestia4: the blob shader draws the shadow (BlobGroup.shadowColor); a layer only flattens the overlapping
        // blob nodes before the group opacity when the surface is translucent (no layer at all when it is opaque)
        layer.enabled: root.surfaceColour.a < 1

        BlobGroup {
            id: blobGroup

            color: root.surfaceColour
            smoothing: root.contentItem.Config.border.smoothing
            shadowColor: Qt.alpha(Colours.palette.m3shadow, Math.max(0, Math.min(1, root.shadowOpacity)))
            shadowSize: 16 // the reach of the old MultiEffect { blurMax: 15 }
        }

        BlobInvertedRect {
            // caelestia4: nothing to draw with no frame and no bar (fullscreen, or the end-4 bar up), so skip it
            visible: root.borderThickness > 0 || bar.implicitWidth > 0
            anchors.fill: parent
            anchors.margins: -50 // Make border thicker to smooth out bulge from closed drawers
            group: blobGroup
            radius: root.borderRounding
            borderLeft: bar.implicitWidth - anchors.margins - root.sdfBorderOffset
            borderRight: root.borderThickness - anchors.margins - root.sdfBorderOffset
            borderTop: root.borderThickness - anchors.margins - root.sdfBorderOffset
            borderBottom: root.borderThickness - anchors.margins - root.sdfBorderOffset
        }

        PanelBg {
            id: dashBg

            panel: panels.dashboard
            deformAmount: 0.1
        }

        PanelBg {
            id: launcherBg

            panel: panels.launcher
            deformAmount: 0.1
        }

        PanelBg {
            id: sessionBg

            panel: panels.sessionWrapper
            deformAmount: 0.2
            x: panels.sessionWrapper.x + panels.session.x + root.insetLeft
            implicitWidth: panels.session.width
        }

        PanelBg {
            id: sidebarBg

            panel: panels.sidebar
            deformAmount: 0.03
            implicitHeight: panel.height * (1 / rawDeformMatrix.m22) + 2
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [utilsBg]
            bottomLeftRadius: Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
        }

        PanelBg {
            // caelestia4: Assistant drawer surface (grows out of the bar side of the frame)
            id: assistantBg

            panel: panels.assistant
            deformAmount: 0.03
        }

        PanelBg {
            id: osdBg

            panel: panels.osdWrapper
            deformAmount: 0.25
            x: panels.osdWrapper.x + panels.osd.x + root.insetLeft
            implicitWidth: panels.osd.width
        }

        PanelBg {
            id: notifsBg

            panel: panels.notifications
        }

        PanelBg {
            id: utilsBg

            panel: panels.utilities
            deformAmount: panels.sidebar.visible ? 0.1 : 0.15
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [sidebarBg]
            topLeftRadius: Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
        }

        PanelBg {
            id: popoutBg

            // Extra width to prevent vertical movement deformation partially detaching panel from bar
            property real extraWidth: panels.popouts.isDetached ? 0 : 0.2
            // caelestia4: opened by the end-4 bar there is no frame blob to grow out of or to hide behind (it is gone
            // with the Caelestia bar), so the background is the popout's visible part alone: a rounded shape of its
            // own that grows out of the bar's edge, with no extra width reaching back toward that edge. And nothing at all
            // once that part is empty while the end-4 bar is up: upstream leaves the closed background parked left of the
            // drawer area until the content has unloaded, behind the frame that is not there now
            readonly property bool barGeom: panels.popoutsWrapper.barGeom

            // caelestia4: a closed drawer's background waits 5 px past the edge of the drawer area, which is where the end-4
            // bar begins. Near enough to melt with a popout that hangs off that bar: its edge ran down into the bar in
            // front of whichever drawer happened to wait there (half of a popout on a bottom bar), and not elsewhere.
            // So the closed ones are left out. An open one melts with it as always
            exclude: barGeom ? [[dashBg, panels.dashboard], [launcherBg, panels.launcher], [sessionBg, panels.session], [sidebarBg, panels.sidebar], [assistantBg, panels.assistant], [osdBg, panels.osd], [utilsBg, panels.utilities]].filter(d => d[1].offsetScale === 1).map(d => d[0]) : []

            panel: panels.popoutsWrapper
            deformAmount: panels.popouts.isDetached ? 0.05 : panels.popouts.hasCurrent ? 0.15 : 0.1
            x: barGeom ? panels.popoutsWrapper.x + root.insetLeft : panels.popoutsWrapper.x + panels.popouts.x + root.insetLeft - panels.popouts.width * extraWidth
            implicitWidth: barGeom ? panels.popoutsWrapper.width : interactions.end4BarActive && !panels.popoutsWrapper.visible ? 0 : panels.popouts.width * (1 + extraWidth)

            Behavior on extraWidth {
                Anim {}
            }
        }
    }

    Interactions {
        id: interactions

        screen: root.screen
        popouts: panels.popouts
        screenState: root.screenState
        panels: panels
        bar: bar
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen

        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            bar: bar
            insetTop: root.insetTop
            insetBottom: root.insetBottom
            insetLeft: root.insetLeft
            insetRight: root.insetRight

            utilities.horizontalStretch: (sidebarBg.rawDeformMatrix.m11 - 1) / 2 + 1
            utilities.deformMatrix: utilsBg.rawDeformMatrix

            dashboard.transform: Matrix4x4 {
                matrix: dashBg.deformMatrix
            }
            launcher.transform: Matrix4x4 {
                matrix: launcherBg.deformMatrix
            }
            session.transform: Matrix4x4 {
                matrix: sessionBg.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: sidebarBg.deformMatrix
            }
            osd.transform: Matrix4x4 {
                matrix: osdBg.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: notifsBg.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: utilsBg.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: popoutBg.deformMatrix
            }
        }

        BarWrapper {
            id: bar

            anchors.top: parent.top
            anchors.bottom: parent.bottom

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts

            fullscreen: root.hasFullscreen
        }
    }

    // caelestia4: outside the input mask (regions), so the corners never take a click
    Loader {
        anchors.fill: parent
        asynchronous: true
        active: root.screenRounding > 0

        sourceComponent: ScreenCorners {
            radius: root.screenRounding
        }
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "rootWindow"
        component: root
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "interactionWrapper"
        component: interactions
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "bar"
        component: bar
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "panels"
        component: panels
    }

    component PanelBg: BlobRect {
        required property Item panel
        property real deformAmount: 0.15

        group: blobGroup
        x: panel.x + root.insetLeft
        y: panel.y + root.insetTop
        implicitWidth: panel.width
        implicitHeight: panel.height
        radius: Tokens.rounding.extraLarge
        deformScale: (deformAmount * Config.appearance.deformScale) / 10000
    }
}
