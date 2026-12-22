// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/verticalBar/VerticalBar.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, one per Caelestia screen, hidden per screen (not on lock), no IPC/shortcuts of its own, no glass, fills End4PcState's reserved edges, holds the dynamic island's expanded panel (IslandPanel), an auto-hiding bar kept shown while Caelestia's popout for one of its buttons is up
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.end4pc.bar
import qs.modules.caelestia.adapters as CA

// caelestia4: end-4-pC's vertical bar, on the left screen edge (or the right one with end4pc.bar.bottom, the fork's
// reading of the key), for a preset whose bar is vertical. Loaded only while End4PcState.verticalBarActive, by the
// panel family's loader; nothing in here decides between this bar, the horizontal one and Caelestia's (plan D1).
// The same changes from the fork as the horizontal Bar.qml:
// - settings from the preset's block (Config.options.end4pc.bar, plan D2) and sizes from End4PcAppearance (critique
//   A5), never from the owner's `bar` block;
// - one bar per screen Caelestia's drawers are on (CA.Screens.screens), not the fork's bar.screenList;
// - the per-screen loader does not unload on lock (critique E3), and Super+J hides it on one screen
//   (End4PcState.barHiddenScreens). The fork's IpcHandler "bar" and its barToggle/barOpen/barClose shortcuts are gone:
//   KeybindBridge owns those names and switches on End4PcState.barActive, so nothing is registered twice;
// - no glass layers;
// - the bar's windows join the drawers' focus grab (BarControl.windows), and its edge is written to
//   End4PcState.barReserved* so the Caelestia drawers and desktop widgets sit past it (critique E2).
Scope {
    id: bar

    readonly property var conf: Config.options.end4pc.bar
    readonly property bool showBarBackground: bar.conf.showBackground
    // The screen edge it sits on
    readonly property string edge: bar.conf.bottom ? "right" : "left"

    // What the bar and its frame take on each edge (BarControl reads the vertical layout). Written only while this bar
    // is loaded; End4PcState reads them as 0 whenever the end-4 bar is off, whatever is left here.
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

                property bool superShow: false
                property bool mustShow: hoverRegion.containsMouse || superShow
                    || (bar.conf.autoHide.enable && End4PcState.isFrameHovered(barRoot.screen?.name ?? "", bar.edge))
                    || PopoutControl.openOn(barRoot.screen)
                // caelestia4: how far the shown bar reaches from this window's screen edge, as painted (popoutEdge) and
                // with its input area (popoutReach: the mask below), for Caelestia's popouts (PopoutControl.edgeStart,
                // as the horizontal Bar.qml); an auto-hiding bar is held shown while its popout is up (mustShow above)
                readonly property real popoutEdge: barRoot.edgeGap + barContent.width - (bar.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0)
                readonly property real popoutReach: barRoot.edgeGap + barContent.width + bar.conf.autoHide.hoverRegionWidth
                // Hidden by auto-hide: the content slides out past the screen edge
                readonly property bool tucked: bar.conf.autoHide.enable && !barRoot.mustShow
                // M3 (3) keeps a gap between the screen edge and the bar, inside this window
                readonly property real edgeGap: bar.conf.cornerStyle === 3 ? End4PcAppearance.hyprlandGapsOut : 0

                exclusionMode: ExclusionMode.Ignore
                // As BarControl.barZone (which the drawers read): the width, plus the gap Float and M3 leave
                property int normalExclusiveZone: (bar.conf.autoHide.enable && (!mustShow || !bar.conf.autoHide.pushWindows))
                    ? 0
                    : End4PcAppearance.baseVerticalBarWidth
                        + (bar.conf.cornerStyle === 1 ? End4PcAppearance.hyprlandGapsOut : 0)
                        + (bar.conf.cornerStyle === 3 ? End4PcAppearance.hyprlandGapsOut : 0)

                exclusiveZone: (barContent.centerOnly && bar.conf.centerOnlyReserveFrame)
                    ? bar.conf.frameThickness
                    : normalExclusiveZone
                // The namespace the Hyprland rule (slide) and StyledPopup's layer lookup name
                WlrLayershell.namespace: "quickshell:verticalBar"
                implicitWidth: End4PcAppearance.verticalBarWidth + Appearance.rounding.screenRounding
                mask: Region {
                    item: hoverMaskRegion
                }
                color: "transparent"

                anchors {
                    left: bar.edge === "left"
                    right: bar.edge === "right"
                    top: true
                    bottom: true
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
                    anchors.fill: parent

                    // A press on the bar ends a Caelestia popout that no hover closes
                    BarPressWatch {
                        screen: barRoot.screen
                    }

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            leftMargin: -bar.conf.autoHide.hoverRegionWidth
                            rightMargin: -bar.conf.autoHide.hoverRegionWidth
                        }
                    }

                    // center-only with Hug: the concave corners above and below the middle pill, against the screen
                    // edge. (The fork also had AnchorChanges outside any state here, which did nothing; left out.)
                    RoundCorner {
                        id: topPillCorner
                        visible: barContent.centerOnly && bar.showBarBackground && bar.conf.cornerStyle === 0
                        anchors.left: bar.edge === "left" ? barContent.left : undefined
                        anchors.right: bar.edge === "right" ? barContent.right : undefined
                        y: barContent.centerPillY - implicitSize
                        implicitSize: Appearance.rounding.screenRounding
                        color: bar.conf.followFrameColor ? Appearance.getColorFromName(bar.conf.frameColor) : End4PcAppearance.colUiBackground
                        corner: bar.edge === "left" ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight
                    }
                    RoundCorner {
                        id: bottomPillCorner
                        visible: barContent.centerOnly && bar.showBarBackground && bar.conf.cornerStyle === 0
                        anchors.left: bar.edge === "left" ? barContent.left : undefined
                        anchors.right: bar.edge === "right" ? barContent.right : undefined
                        y: barContent.centerPillY + barContent.centerPillHeight
                        implicitSize: Appearance.rounding.screenRounding
                        color: bar.conf.followFrameColor ? Appearance.getColorFromName(bar.conf.frameColor) : End4PcAppearance.colUiBackground
                        corner: bar.edge === "left" ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.TopRight
                    }

                    VerticalBarContent {
                        id: barContent

                        implicitWidth: End4PcAppearance.verticalBarWidth
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: bar.edge === "left" ? parent.left : undefined
                            right: bar.edge === "right" ? parent.right : undefined
                            // caelestia4: the fork slid a right-hand bar out by barHeight, not by its own width
                            leftMargin: barRoot.tucked ? -End4PcAppearance.verticalBarWidth : barRoot.edgeGap
                            rightMargin: barRoot.tucked ? -End4PcAppearance.verticalBarWidth : barRoot.edgeGap
                        }
                        Behavior on anchors.leftMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on anchors.rightMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                    }

                    // Round decorators: the concave screen corners beside a Hug bar, and the tabs of M3 Hug / Split Hug
                    Loader {
                        id: roundDecorators
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: bar.edge === "left" ? barContent.right : undefined
                            right: bar.edge === "right" ? barContent.left : undefined
                        }
                        width: Appearance.rounding.screenRounding
                        active: (bar.showBarBackground && bar.conf.cornerStyle === 0 && !barContent.centerOnly)
                            || (bar.conf.cornerStyle === 4 || bar.conf.cornerStyle === 6)

                        sourceComponent: Item {
                            implicitHeight: Appearance.rounding.screenRounding

                            readonly property color decoratorColor: (bar.conf.cornerStyle === 4 || bar.conf.cornerStyle === 6 || bar.showBarBackground)
                                ? (bar.conf.followFrameColor && bar.conf.frameColor
                                    ? Appearance.getColorFromName(bar.conf.frameColor)
                                    : End4PcAppearance.colUiBackground)
                                : "transparent"

                            RoundCorner {
                                id: topCorner
                                visible: bar.conf.cornerStyle === 0 || barContent.effectiveLeftLayout.length > 0
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: parent.decoratorColor
                                corner: bar.edge === "left" ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.TopRight
                            }
                            RoundCorner {
                                id: bottomCorner
                                visible: bar.conf.cornerStyle === 0 || barContent.effectiveRightLayout.length > 0
                                anchors {
                                    bottom: parent.bottom
                                    left: parent.left
                                    right: parent.right
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: parent.decoratorColor
                                corner: bar.edge === "left" ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight
                            }
                        }
                    }
                }
            }
        }
    }
}
