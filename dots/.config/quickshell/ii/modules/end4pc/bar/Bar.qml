// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bar.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, one per Caelestia screen, hidden per screen (not on lock), no IPC/shortcuts of its own, no glass, fills End4PcState's reserved edges, holds the dynamic island's expanded panel (IslandPanel), an auto-hiding bar kept shown while that panel is open or closing or while Caelestia's popout for one of its buttons is up
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA

// caelestia4: end-4-pC's horizontal top or bottom bar, as the applied preset arranges it. It is loaded only while
// End4PcState.horizontalBarActive (the end-4 bar is up and the preset's bar is not vertical), by the panel family's
// loader; nothing in here decides between this bar and Caelestia's or the vertical one (plan D1). Changes from the fork:
// - settings from the preset's block (Config.options.end4pc.bar, plan D2) and sizes from End4PcAppearance (critique
//   A5), never from the owner's `bar` block;
// - one bar per screen Caelestia's drawers are on (CA.Screens.screens), not the fork's bar.screenList;
// - the per-screen loader does not unload on lock (critique E3: that would drop the exclusive zone and reflow every
//   window under the lock and again on unlock), and there is no startup hold for the fork's own lock screen;
// - Super+J hides it on one screen (End4PcState.barHiddenScreens, critique E4). The fork's IpcHandler "bar" and its
//   barToggle/barOpen/barClose shortcuts are gone: KeybindBridge owns those names and switches on
//   End4PcState.barActive, so nothing is registered twice;
// - no glass layers; no cut-outs for end-4's screen-corner click zones (this shell has none);
// - the bar's windows join the drawers' focus grab (BarControl.windows), and its edge is written to
//   End4PcState.barReserved* so the Caelestia drawers and desktop widgets sit past it (critique E2).
Scope {
    id: bar

    readonly property var conf: Config.options.end4pc.bar
    readonly property bool showBarBackground: bar.conf.showBackground

    // What the bar and its frame take on each edge. Written only while this bar is loaded; End4PcState reads them
    // as 0 whenever the end-4 bar is off, whatever is left here.
    Binding {
        target: End4PcState
        property: "barReservedTop"
        value: BarControl.reservedFor("top")
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: End4PcState
        property: "barReservedBottom"
        value: BarControl.reservedFor("bottom")
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: End4PcState
        property: "barReservedLeft"
        value: BarControl.reservedFor("left")
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: End4PcState
        property: "barReservedRight"
        value: BarControl.reservedFor("right")
        restoreMode: Binding.RestoreBindingOrValue
    }

    // The dynamic island's expanded panel, one window per screen while it is open there (Super+M, a click on the
    // island, the media item). Here so it exists only while this bar is loaded.
    IslandPanel {}

    Variants {
        // For each screen with Caelestia drawers (the drawers a bar button opens live there)
        model: CA.Screens.screens

        LazyLoader {
            id: barLoader
            required property ShellScreen modelData
            // Not on the lock state (critique E3); hidden per screen by Super+J
            active: !!barLoader.modelData && !End4PcState.isBarHidden(barLoader.modelData.name)

            component: PanelWindow { // Bar window
                id: barRoot
                screen: barLoader.modelData

                Timer {
                    id: showBarTimer
                    interval: bar.conf.autoHide.showWhenPressingSuper.delay
                    repeat: false
                    onTriggered: barRoot.superShow = true
                }
                Connections {
                    target: GlobalStates
                    enabled: bar.conf.autoHide.enable && bar.conf.autoHide.showWhenPressingSuper.enable
                    function onSuperDownChanged() {
                        if (GlobalStates.superDown) {
                            showBarTimer.restart();
                        } else {
                            showBarTimer.stop();
                            barRoot.superShow = false;
                        }
                    }
                }

                // (the fork's showCorners and its reveal timer are left out: nothing in the fork read them)
                property bool superShow: false
                // caelestia4: and while the island's panel is open or shrinking on this screen: it grows out of the pill
                // and shrinks back into it, and the pointer on the panel's window is off the bar's hover region
                property bool mustShow: hoverRegion.containsMouse || superShow
                    || (bar.conf.autoHide.enable && End4PcState.isFrameHovered(barRoot.screen?.name ?? "", bar.conf.bottom ? "bottom" : "top"))
                    || End4PcState.islandExpandedOn(barRoot.screen?.name ?? "") || End4PcState.islandClosingOn(barRoot.screen?.name ?? "")
                    || PopoutControl.openOn(barRoot.screen)
                // caelestia4: how far the shown bar reaches from this window's screen edge: as painted (popoutEdge: a
                // floating bar sits a gap inside its content) and with its input area (popoutReach: the mask below).
                // Caelestia's popout for a hovered button starts past both (PopoutControl.edgeStart), so it never lies
                // over the bar or takes a click meant for it. The bar as it is when revealed: an auto-hiding bar is
                // held shown while its popout is up (mustShow above, the pointer being on the popout then)
                readonly property real popoutEdge: barContent.height - (bar.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0)
                readonly property real popoutReach: barContent.height + bar.conf.autoHide.hoverRegionWidth
                // Plain loops: HyprlandData's lists are JS arrays, but no find() on anything that may be a Qt sequence
                readonly property var thisMonitorData: {
                    const mons = HyprlandData.monitors;
                    const name = barRoot.screen?.name ?? "";
                    for (let i = 0; i < (mons?.length ?? 0); i++) {
                        if (mons[i].name === name)
                            return mons[i];
                    }
                    return null;
                }
                property bool monitorHasFullscreen: HyprlandData.workspaceById[thisMonitorData?.activeWorkspace?.id]?.hasfullscreen ?? false
                property bool monitorHasSpecialOpen: (thisMonitorData?.specialWorkspace?.name ?? "") !== ""

                exclusionMode: ExclusionMode.Ignore
                property int normalExclusiveZone: (bar.conf.autoHide.enable && (!mustShow || !bar.conf.autoHide.pushWindows))
                    ? 0
                    : End4PcAppearance.baseBarHeight
                        + (bar.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0)
                        + (bar.conf.cornerStyle === 2 ? -6 : 0)

                exclusiveZone: (barContent.centerOnly && bar.conf.centerOnlyReserveFrame)
                    ? bar.conf.frameThickness
                    : (bar.conf.cornerStyle === 4 || bar.conf.cornerStyle === 5 || bar.conf.cornerStyle === 6) ? normalExclusiveZone + 4 : normalExclusiveZone
                WlrLayershell.namespace: "quickshell:bar"
                // Overlay layer only while a special workspace sits on top of a fullscreen window on this monitor,
                // else Top layer so fullscreen apps cover the bar as normal (Hyprland buries Top under fullscreen+special).
                WlrLayershell.layer: (monitorHasFullscreen && monitorHasSpecialOpen) ? WlrLayer.Overlay : WlrLayer.Top
                implicitHeight: End4PcAppearance.barHeight + Appearance.rounding.screenRounding
                mask: Region {
                    item: hoverMaskRegion
                }
                color: "transparent"

                anchors {
                    top: !bar.conf.bottom
                    bottom: bar.conf.bottom
                    left: true
                    right: true
                }

                margins {
                    top: bar.conf.cornerStyle === 3 ? 5 : 0
                    right: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.right) * -1
                    // caelestia4: the fork's `(workaround && bottom) * -1 || cornerStyle === 3 ? 5 : 0` parsed as
                    // `(... || ...) ? 5 : 0`, so a bottom bar with the dead-pixel workaround floated 5 px up (a gap
                    // BarControl.reservedFor does not count); the workaround's -1 is what it meant
                    bottom: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.bottom) ? -1 : (bar.conf.cornerStyle === 3 ? 5 : 0)
                }

                // The fork's focus grab (its popups close on a click outside), and the drawers' grab (BarControl)
                Component.onCompleted: {
                    GlobalFocusGrab.addPersistent(barRoot);
                    BarControl.register(barRoot);
                }
                Component.onDestruction: {
                    GlobalFocusGrab.removePersistent(barRoot);
                    BarControl.unregister(barRoot);
                }

                MouseArea {
                    id: hoverRegion

                    hoverEnabled: true
                    anchors {
                        fill: parent
                        rightMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.right) * 1
                        bottomMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.bottom) * 1
                    }

                    // A press on the bar ends a Caelestia popout that no hover closes
                    BarPressWatch {
                        screen: barRoot.screen
                    }

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            topMargin: -bar.conf.autoHide.hoverRegionWidth
                            bottomMargin: -bar.conf.autoHide.hoverRegionWidth
                        }
                    }

                    BarContent {
                        id: barContent

                        implicitHeight: End4PcAppearance.barHeight
                        anchors {
                            right: parent.right
                            left: parent.left
                            top: parent.top
                            bottom: undefined
                            topMargin: (bar.conf.autoHide.enable && !barRoot.mustShow) ? -End4PcAppearance.barHeight : 0
                            bottomMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.bottom) * -1
                            rightMargin: (Config.options.interactions.deadPixelWorkaround.enable && barRoot.anchors.right) * -1
                        }
                        Behavior on anchors.topMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on anchors.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }

                        states: State {
                            name: "bottom"
                            when: bar.conf.bottom
                            AnchorChanges {
                                target: barContent
                                anchors {
                                    right: parent.right
                                    left: parent.left
                                    top: undefined
                                    bottom: parent.bottom
                                }
                            }
                            PropertyChanges {
                                target: barContent
                                anchors.topMargin: 0
                                anchors.bottomMargin: (bar.conf.autoHide.enable && !barRoot.mustShow) ? -End4PcAppearance.barHeight : 0
                            }
                        }
                    }

                    // Round decorators: the concave screen corners under a Hug bar, and the tabs of M3 Hug / Split Hug
                    Loader {
                        id: roundDecorators
                        // Part of the bar's background: gone with it under the island's card (BarContent.qml)
                        opacity: barContent.backgroundOpacity
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: barContent.bottom
                            bottom: undefined
                        }
                        height: Appearance.rounding.screenRounding
                        active: (bar.showBarBackground && bar.conf.cornerStyle === 0 && !barContent.centerOnly)
                            || (bar.conf.cornerStyle === 4 || bar.conf.cornerStyle === 6)

                        states: State {
                            name: "bottom"
                            when: bar.conf.bottom
                            AnchorChanges {
                                target: roundDecorators
                                anchors {
                                    right: parent.right
                                    left: parent.left
                                    top: undefined
                                    bottom: barContent.top
                                }
                            }
                        }

                        sourceComponent: Item {
                            implicitHeight: Appearance.rounding.screenRounding

                            readonly property color decoratorColor: (bar.conf.cornerStyle === 4 || bar.conf.cornerStyle === 6 || bar.showBarBackground)
                                ? (bar.conf.followFrameColor && bar.conf.frameColor
                                    ? Appearance.getColorFromName(bar.conf.frameColor)
                                    : End4PcAppearance.colUiBackground)
                                : "transparent"

                            RoundCorner {
                                id: leftCorner
                                visible: bar.conf.cornerStyle === 0 || barContent.effectiveLeftLayout.length > 0
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: parent.left
                                }

                                implicitSize: Appearance.rounding.screenRounding
                                color: parent.decoratorColor

                                corner: RoundCorner.CornerEnum.TopLeft
                                states: State {
                                    name: "bottom"
                                    when: bar.conf.bottom
                                    PropertyChanges {
                                        leftCorner.corner: RoundCorner.CornerEnum.BottomLeft
                                    }
                                }
                            }
                            RoundCorner {
                                id: rightCorner
                                visible: bar.conf.cornerStyle === 0 || barContent.effectiveRightLayout.length > 0
                                anchors {
                                    right: parent.right
                                    top: !bar.conf.bottom ? parent.top : undefined
                                    bottom: bar.conf.bottom ? parent.bottom : undefined
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: parent.decoratorColor

                                corner: RoundCorner.CornerEnum.TopRight
                                states: State {
                                    name: "bottom"
                                    when: bar.conf.bottom
                                    PropertyChanges {
                                        rightCorner.corner: RoundCorner.CornerEnum.BottomRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
