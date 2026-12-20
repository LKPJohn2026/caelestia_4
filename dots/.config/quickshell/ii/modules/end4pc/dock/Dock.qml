// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/dock/Dock.qml; caelestia4 changes: reads end4pc.dock, one per Caelestia screen, made after the end-4 bar settles, not hidden on lock, no glass layers, fills End4PcState's reserved dock edges
pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

// caelestia4: end-4-pC's dock, as the applied preset arranges it (end4pc.dock, plan D2). It is loaded only while
// End4PcState.dockActive (the end-4 bar is up, the preset turns the dock on, and the dock is ported), by the panel
// family's loader; nothing in here decides whether a dock shows (plan D1: one bar strictly, never a dock beside the
// Caelestia bar). Changes from the fork:
// - one dock per screen Caelestia's drawers are on (CA.Screens.screens), like the end-4 bar;
// - the windows are made a moment after the end-4 bar's (and its frame's, with end4pc.bar.showFrame): Hyprland stacks
//   exclusive zones in mapping order, so the dock must map after the bar to sit outside it (the fork did the same on
//   its barOpen). When Super+J hides or shows the bar on one screen, or a screen is plugged in, only that screen's dock
//   is made again, after the same wait; the docks on the other screens stay, so their windows do not reflow;
// - not hidden on lock (critique E3, as the bar: unmapping would drop the pinned dock's exclusive zone and reflow
//   every window under the lock screen, and again on unlock);
// - no glass layers (WindowGlass is a stub here) and no GlassLayers zones; instead the pinned dock's edge goes to
//   End4PcState.dockReserved*, so Caelestia's drawers and desktop widgets sit past it (critique E2);
// - pins come from end4pc.dock.pinnedApps and change only through DockPins (kept per preset); apps start only
//   through AppLauncher with an installed desktop entry (TaskbarApps, critique D1).
Scope {
    id: root

    readonly property var dock: Config.options.end4pc.dock
    property bool pinned: root.dock.pinnedOnStartup ?? false
    property bool ready: false

    // The bar this dock must map after: one of the two end-4 bars loaded, and its frame made first when the preset
    // draws one (End4PcState.frameReady, the same order the bar's own loaders keep). Read through horizontalBarActive /
    // verticalBarActive, not barActive: when a preset turns the bar on its side barActive stays true, but both go false
    // for End4PcState's orientation gap and the new bar maps after it. Hyprland stacks exclusive zones in mapping order,
    // so the dock must be made again after that new bar, or a dock on the new bar's edge stays outside it.
    readonly property bool barSettled: (End4PcState.horizontalBarActive || End4PcState.verticalBarActive)
        && (!Config.options.end4pc.bar.showFrame || End4PcState.frameReady)
    // Screen name -> whether its bar is hidden (Super+J), for every screen the docks go on
    readonly property var screenBars: {
        const out = {};
        const screens = CA.Screens.screens;
        const n = screens?.length ?? 0;
        for (let i = 0; i < n; i++) {
            const name = screens[i]?.name ?? "";
            out[name] = End4PcState.barHiddenScreens[name] === true;
        }
        return out;
    }
    // The screens a dock is made on (name -> true): every screen once barSettleTimer fires. A screen whose bar is
    // hidden or shown, or that is plugged in, leaves this set at once and comes back when the timer fires, so only its
    // dock is made again, after its bar's new window. The Variants model reads this set, not the bars themselves, so
    // it never makes a dock early on its own. Each change restarts the wait, so pressing Super+J twice inside it still
    // makes that dock after the bar's last new window.
    property var madeFor: ({})
    property var lastScreenBars: ({})

    Component.onCompleted: root.resettle()
    onBarSettledChanged: root.resettle()
    onScreenBarsChanged: {
        // Screens whose bar changed or that are new: their dock waits (again) for the timer
        let wait = false;
        const next = {};
        for (const name in root.screenBars) {
            if (root.lastScreenBars[name] !== root.screenBars[name])
                wait = true;
            else if (root.madeFor[name] === true)
                next[name] = true;
        }
        // (a screen unplugged simply drops out of next)
        root.lastScreenBars = root.screenBars;
        root.madeFor = next;
        if (wait && root.ready)
            barSettleTimer.restart();
    }

    // Every dock again (the bar or its frame came or went, the dock changed edge)
    function resettle(): void {
        root.ready = false;
        root.madeFor = ({});
        root.lastScreenBars = root.screenBars;
        if (root.barSettled)
            barSettleTimer.restart();
        else
            barSettleTimer.stop();
    }

    Timer {
        id: barSettleTimer
        interval: 300
        onTriggered: {
            DockStyle.position = DockStyle.edgeOf(root.dock.position);
            const all = {};
            for (const name in root.screenBars)
                all[name] = true;
            root.madeFor = all;
            root.lastScreenBars = root.screenBars;
            root.ready = root.barSettled;
        }
    }

    Connections {
        target: root.dock
        function onPositionChanged() {
            root.resettle();
        }
    }

    // No window has focus (an empty workspace, or every window closed): the unpinned dock is shown then, as in the
    // fork, and stays shown, so it counts as taken. One value for all screens: focus is not per screen.
    readonly property bool idleShown: !ToplevelManager.activeToplevel?.activated
    // What the dock takes on its edge: always while pinned, and while an unpinned dock stays shown for lack of a
    // focused window. That is when the launcher and utilities are opened most, and a bottom dock would sit over them
    // (critique E2). A dock revealed only by hover, its context menu or a drag takes nothing: that lasts a moment, and
    // moving the drawers and desktop widgets each time the pointer touches the edge would be worse than the overlap
    // (an auto-hiding end-4 bar takes nothing either). One value for all screens, as the bar's edges (End4PcState):
    // a fullscreen window on one monitor does not free the room on the others.
    readonly property int reserved: (root.ready && (root.pinned || root.idleShown)) ? Math.round(DockStyle.zone) : 0
    Binding {
        target: End4PcState
        property: "dockReservedBottom"
        value: DockStyle.position === "bottom" ? root.reserved : 0
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: End4PcState
        property: "dockReservedLeft"
        value: DockStyle.position === "left" ? root.reserved : 0
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: End4PcState
        property: "dockReservedRight"
        value: DockStyle.position === "right" ? root.reserved : 0
        restoreMode: Binding.RestoreBindingOrValue
    }

    Variants {
        // A plain loop: CA.Screens.screens is a Qt sequence. The layout key makes every window again when the dock's
        // edge, style or height changes (its anchors and exclusive zone are set once per window, as in the fork); an
        // unchanged entry keeps its window.
        model: {
            if (!root.ready)
                return [];
            const out = [];
            const screens = CA.Screens.screens;
            const n = screens?.length ?? 0;
            for (let i = 0; i < n; i++) {
                const name = screens[i]?.name ?? "";
                if (root.madeFor[name] !== true)
                    continue;
                out.push({
                    screen: screens[i],
                    position: DockStyle.position,
                    layout: `${DockStyle.position}|${root.dock.style}|${root.dock.height}`
                });
            }
            return out;
        }

        PanelWindow {
            id: dockRoot
            required property var modelData
            screen: modelData.screen

            readonly property bool macos: DockStyle.magnifying
            readonly property bool hug: root.dock.style === "hug"
            readonly property string position: modelData.position
            // The fork flared a glass hug dock into the screen corners; glass is not ported, so never
            readonly property real hugFlare: 0
            readonly property bool vertical: position !== "bottom"
            readonly property real gap: Appearance.sizes.hyprlandGapsOut
            readonly property real shadowMargin: Appearance.sizes.elevationMargin
            readonly property color backgroundColor: DockStyle.backgroundColor
            readonly property real borderWidth: (root.dock.showBackground && root.dock.showBorder && !hug) ? root.dock.borderWidth : 0

            property var monitor: WM.monitorFor(modelData.screen)
            property bool fullscreenOnThisMonitor: WM.fullscreenOnMonitor(monitor?.name ?? "")

            property bool reveal: {
                if (dockContextMenu.isOpen)
                    return true;
                if (fullscreenOnThisMonitor)
                    return root.dock.hoverToReveal && dockMouseArea.containsMouse;
                return root.pinned
                    || (root.dock.hoverToReveal && (dockMouseArea.containsMouse || End4PcState.isFrameHovered(dockRoot.screen?.name ?? "", dockRoot.position)))
                    || activeApps.requestDockShow
                    || dragSlots.requestDockShow
                    || root.idleShown;
            }

            exclusiveZone: (root.pinned && !fullscreenOnThisMonitor)
                ? DockStyle.zone
                : 0

            anchors {
                top: dockRoot.vertical
                bottom: true
                left: dockRoot.position !== "right"
                right: dockRoot.position !== "left"
            }
            margins {
                bottom: dockRoot.hug && dockRoot.position === "bottom" ? -dockRoot.gap : 0
                left: dockRoot.hug && dockRoot.position === "left" ? -dockRoot.gap : 0
                right: dockRoot.hug && dockRoot.position === "right" ? -dockRoot.gap : 0
            }
            implicitWidth: dockRoot.vertical ? DockStyle.thickness : dockBackground.implicitWidth
            implicitHeight: dockRoot.vertical ? dockBackground.implicitHeight : DockStyle.thickness + DockStyle.headroom
            WlrLayershell.namespace: "quickshell:dock"
            color: "transparent"

            mask: Region {
                item: dockMouseArea
                Region { item: riseArea }
            }

            readonly property bool magnifyHover: DockStyle.magnifying && (dockMouseArea.containsMouse || riseArea.containsMouse)
            property real magnifyAmp: dockRoot.magnifyHover ? 1 : 0

            Behavior on magnifyAmp {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }

            onMagnifyAmpChanged: {
                if (DockMagnify.window === dockRoot) DockMagnify.amplitude = dockRoot.magnifyAmp;
            }
            // A window going away must not stay the magnified one (DockMagnify would keep mapping into it)
            Component.onDestruction: {
                if (DockMagnify.window === dockRoot) {
                    DockMagnify.window = null;
                    DockMagnify.amplitude = 0;
                }
            }

            function updatePointer(item, mouseX) {
                if (!DockStyle.magnifying) return;
                DockMagnify.window = dockRoot;
                DockMagnify.amplitude = dockRoot.magnifyAmp;
                DockMagnify.pointer = item.mapToItem(null, mouseX, 0).x;
            }

            // The strip above a magnifying dock the grown icons reach into: hovering it keeps the magnification
            MouseArea {
                id: riseArea
                enabled: DockStyle.magnifying
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                x: dockMouseArea.x
                width: dockMouseArea.width
                height: DockStyle.headroom * dockRoot.magnifyAmp
                anchors.bottom: dockMouseArea.top
                onPositionChanged: mouse => dockRoot.updatePointer(riseArea, mouse.x)
                onEntered: dockRoot.updatePointer(riseArea, mouseX)
            }

            MouseArea {
                id: dockMouseArea
                hoverEnabled: true
                onPositionChanged: mouse => dockRoot.updatePointer(dockMouseArea, mouse.x)
                onEntered: dockRoot.updatePointer(dockMouseArea, mouseX)
                width: dockRoot.vertical ? parent.width : implicitWidth
                height: dockRoot.vertical ? implicitHeight : (dockRoot.macos ? DockStyle.thickness : parent.height)
                implicitWidth: dockHoverRegion.implicitWidth + dockRoot.shadowMargin * 2
                implicitHeight: dockHoverRegion.implicitHeight + dockRoot.shadowMargin * 2

                // Hidden, the dock slides off its edge, leaving hoverRegionHeight px on screen to reveal it by hover
                readonly property real hiddenOffset: root.dock.hoverToReveal
                    ? (DockStyle.thickness - root.dock.hoverRegionHeight - (dockRoot.hug ? dockRoot.gap : 0))
                    : (DockStyle.thickness + 1)
                property real offset: dockRoot.reveal ? 0 : hiddenOffset

                Behavior on offset {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                anchors {
                    top: dockRoot.vertical || dockRoot.macos ? undefined : parent.top
                    topMargin: dockMouseArea.offset
                    bottom: dockRoot.macos ? parent.bottom : undefined
                    bottomMargin: dockRoot.macos ? -dockMouseArea.offset : 0
                    horizontalCenter: dockRoot.vertical ? undefined : parent.horizontalCenter
                    verticalCenter: dockRoot.vertical ? parent.verticalCenter : undefined
                    left: dockRoot.position === "left" ? parent.left : undefined
                    leftMargin: -dockMouseArea.offset
                    right: dockRoot.position === "right" ? parent.right : undefined
                    rightMargin: -dockMouseArea.offset
                }

                Item {
                    id: dockHoverRegion
                    anchors.fill: parent
                    implicitWidth: dockBackground.implicitWidth
                    implicitHeight: dockBackground.implicitHeight

                    Item {
                        id: dockBackground
                        anchors {
                            top: dockRoot.vertical ? undefined : parent.top
                            bottom: dockRoot.vertical ? undefined : parent.bottom
                            left: dockRoot.vertical ? parent.left : undefined
                            right: dockRoot.vertical ? parent.right : undefined
                            horizontalCenter: dockRoot.vertical ? undefined : parent.horizontalCenter
                            verticalCenter: dockRoot.vertical ? parent.verticalCenter : undefined
                        }
                        implicitWidth: dockRow.implicitWidth + DockStyle.backgroundPadding * 2
                        implicitHeight: dockRow.implicitHeight + DockStyle.backgroundPadding * 2

                        StyledRectangularShadow {
                            target: dockVisualBackground
                            visible: false
                        }

                        Rectangle {
                            id: dockVisualBackground
                            WindowGlass {
                                anchors.fill: parent
                                anchors.leftMargin: dockRoot.vertical ? 0 : -dockRoot.hugFlare
                                anchors.rightMargin: dockRoot.vertical ? 0 : -dockRoot.hugFlare
                                anchors.topMargin: dockRoot.vertical ? -dockRoot.hugFlare : 0
                                anchors.bottomMargin: dockRoot.vertical ? -dockRoot.hugFlare : 0
                                flareLeft: dockRoot.hugFlare
                                flareRight: dockRoot.hugFlare
                                edge: dockRoot.position === "left" ? 2 : dockRoot.position === "right" ? 3 : 1
                                glassEnabled: (parent?.color.a ?? 0) > 0
                                cardRadius: parent?.radius ?? 0
                                tint: parent?.color ?? "transparent"
                            }
                            anchors.fill: parent
                            anchors.topMargin: dockRoot.position === "bottom" ? dockRoot.shadowMargin : 0
                            anchors.bottomMargin: dockRoot.position === "bottom" ? dockRoot.gap : 0
                            anchors.leftMargin: dockRoot.macos ? -DockMagnify.totalExtra / 2 : (dockRoot.position === "left" ? dockRoot.gap : dockRoot.position === "right" ? dockRoot.shadowMargin : 0)
                            anchors.rightMargin: dockRoot.macos ? -DockMagnify.totalExtra / 2 : (dockRoot.position === "right" ? dockRoot.gap : dockRoot.position === "left" ? dockRoot.shadowMargin : 0)
                            color: root.dock.showBackground ? dockRoot.backgroundColor : "transparent"
                            border.width: dockRoot.borderWidth
                            border.color: Appearance.getColorFromName(root.dock.borderColor)
                            radius: root.dock.radius
                            topLeftRadius: dockRoot.hug && dockRoot.position === "left" ? 0 : radius
                            bottomLeftRadius: dockRoot.hug && (dockRoot.position === "left" || dockRoot.position === "bottom") ? 0 : radius
                            topRightRadius: dockRoot.hug && dockRoot.position === "right" ? 0 : radius
                            bottomRightRadius: dockRoot.hug && (dockRoot.position === "right" || dockRoot.position === "bottom") ? 0 : radius
                        }

                        // A hug dock joins its screen edge with concave corners on both ends
                        RoundCorner {
                            visible: dockRoot.hug && root.dock.showBackground
                            anchors.right: dockRoot.vertical ? (dockRoot.position === "right" ? dockVisualBackground.right : undefined) : dockVisualBackground.left
                            anchors.bottom: dockRoot.vertical ? dockVisualBackground.top : dockVisualBackground.bottom
                            anchors.left: dockRoot.position === "left" ? dockVisualBackground.left : undefined
                            implicitSize: Appearance.rounding.screenRounding
                            color: dockRoot.backgroundColor
                            corner: dockRoot.position === "left" ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight
                        }

                        RoundCorner {
                            visible: dockRoot.hug && root.dock.showBackground
                            anchors.left: dockRoot.vertical ? (dockRoot.position === "left" ? dockVisualBackground.left : undefined) : dockVisualBackground.right
                            anchors.bottom: dockRoot.vertical ? undefined : dockVisualBackground.bottom
                            anchors.top: dockRoot.vertical ? dockVisualBackground.bottom : undefined
                            anchors.right: dockRoot.position === "right" ? dockVisualBackground.right : undefined
                            implicitSize: Appearance.rounding.screenRounding
                            color: dockRoot.backgroundColor
                            corner: dockRoot.position === "left" ? RoundCorner.CornerEnum.TopLeft
                                : dockRoot.position === "right" ? RoundCorner.CornerEnum.TopRight
                                : RoundCorner.CornerEnum.BottomLeft
                        }

                        DockContextMenu {
                            id: dockContextMenu
                            screen: dockRoot.screen
                        }

                        GridLayout {
                            id: dockRow
                            anchors.top: dockRoot.vertical ? undefined : parent.top
                            anchors.bottom: dockRoot.vertical ? undefined : parent.bottom
                            anchors.left: dockRoot.vertical ? parent.left : undefined
                            anchors.right: dockRoot.vertical ? parent.right : undefined
                            anchors.horizontalCenter: dockRoot.vertical ? undefined : parent.horizontalCenter
                            anchors.verticalCenter: dockRoot.vertical ? parent.verticalCenter : undefined
                            columns: dockRoot.vertical ? 1 : -1
                            rowSpacing: DockStyle.spacing
                            columnSpacing: DockStyle.spacing
                            // Pins that show: TaskbarApps leaves out a pin with no installed desktop entry and no open
                            // window, so a dock of such pins only must not draw an empty pinned row and its separators
                            readonly property bool hasPinnedApps: {
                                const apps = TaskbarApps.apps;
                                for (let i = 0; i < apps.length; i++) {
                                    if (apps[i].pinned)
                                        return true;
                                }
                                return false;
                            }

                            DockPinButton {
                                pinned: root.pinned
                                onToggled: root.pinned = !root.pinned
                            }

                            DockSeparator {
                                visible: root.dock.showPinButton
                                    && (dockRow.hasPinnedApps
                                        || !activeApps.media.visible)
                            }

                            DragApps {
                                id: dragSlots
                                visible: dockRow.hasPinnedApps
                                Layout.topMargin: DockStyle.mTop(DockStyle.pinnedInnerMargin, 0)
                                Layout.leftMargin: DockStyle.mLeft(DockStyle.pinnedInnerMargin, 0)
                                contextMenu: dockContextMenu
                                pinnedApps: root.dock.pinnedApps
                            }

                            DockSeparator {
                                visible: dockRow.hasPinnedApps
                                    && (activeApps.activeUnpinned.length > 0
                                        || activeApps.media.visible)
                            }

                            DockActiveApps {
                                id: activeApps
                                contextMenu: dockContextMenu
                                appListRoot: dragSlots
                            }

                            DockSeparator {
                                visible: root.dock.showAppsButton
                            }

                            DockAppsButton {
                                onClicked: GlobalStates.overviewOpen = !GlobalStates.overviewOpen
                            }
                        }
                    }
                }
            }
        }
    }
}
