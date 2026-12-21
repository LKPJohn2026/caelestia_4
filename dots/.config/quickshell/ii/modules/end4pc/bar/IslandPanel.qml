// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/mediaControls/MediaControls.qml; caelestia4 changes: the window of the island's expanded panel (IslandPanelContent), one per Caelestia screen, made only while End4PcState.islandExpandedOn(that screen), top centre under a top bar (bottom centre over a bottom bar, top centre beside a vertical bar), placed by the end-4 bar's reserved edges, no IPC or shortcuts of its own (KeybindBridge owns mediaControls*), closed by a click outside through end-4's GlobalFocusGrab
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA

// caelestia4: the window the dynamic island expands into (End4PcState.islandExpandedScreens: Super+M, the mediaControls
// IPC, a click on the pill, the bar's media item). Made by both end-4 bars (bar/Bar.qml and verticalBar/VerticalBar.qml
// each hold one of these scopes), so it exists only while an end-4 bar is loaded, and a window per screen only while
// that screen's panel is open.
// - Where: the fork's media card sat under the bar, centred on the island (MediaControls.qml with the island in the
//   middle: growFrom "top", margins from the monitor's reserved edges). Here: anchored to the bar's edge, horizontally
//   centred (no left or right anchor), moved in by End4PcState.reservedTop / reservedBottom (what the end-4 bar and its
//   frame take, the same values the Caelestia drawers move in by) plus Hyprland's outer gap. A vertical bar has no
//   island (the fork draws none there): its panel is this same window at the top centre of the screen.
// - Closing: a click outside, as the fork's media card (end-4's GlobalFocusGrab: the bar windows are in the grab as
//   persistent ones, so a click on the pill reaches the pill and closes the panel through its toggle), Super+M again,
//   a session action, Super+J on that screen, the lock, and the end-4 bar going (End4PcState clears the state). The
//   window takes no keyboard focus, like the bar it hangs from; that is what keeps the bar windows in the grab.
// - Layer: Top, like the bar, so a fullscreen window covers both (End4PcState opens nothing over one).
Scope {
    id: root

    readonly property var conf: Config.options.end4pc.bar
    // Over a bottom bar the panel grows up from it; under a top bar, and beside a vertical bar, down from the top
    readonly property bool atBottom: !root.conf.vertical && root.conf.bottom

    Variants {
        model: CA.Screens.screens

        LazyLoader {
            id: panelLoader
            required property ShellScreen modelData
            active: !!panelLoader.modelData && End4PcState.islandExpandedOn(panelLoader.modelData.name)

            component: PanelWindow {
                id: panelWindow
                screen: panelLoader.modelData

                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "quickshell:islandPanel"
                WlrLayershell.layer: WlrLayer.Top
                color: "transparent"

                implicitWidth: content.implicitWidth
                implicitHeight: content.implicitHeight

                anchors {
                    top: !root.atBottom
                    bottom: root.atBottom
                }
                // The content's cards carry their own shadow margin (elevationMargin), as the fork's Player did: the
                // margin here is only what the end-4 bar takes plus the gap, less that shadow margin
                margins {
                    top: root.atBottom ? 0 : Math.max(0, End4PcState.reservedTop + Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin)
                    bottom: root.atBottom ? Math.max(0, End4PcState.reservedBottom + Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin) : 0
                }

                // Input only where the panel is drawn so far (the part still to grow in passes clicks on)
                mask: Region {
                    item: content.shownArea
                }

                Component.onCompleted: GlobalFocusGrab.addDismissable(panelWindow)
                Component.onDestruction: GlobalFocusGrab.removeDismissable(panelWindow)
                Connections {
                    target: GlobalFocusGrab
                    function onDismissed() {
                        End4PcState.setIslandExpanded(panelLoader.modelData?.name ?? "", false);
                    }
                }

                IslandPanelContent {
                    id: content
                    anchors.fill: parent
                    screenName: panelLoader.modelData?.name ?? ""
                    screen: panelLoader.modelData
                    live: !GlobalStates.screenLocked
                    growFrom: root.atBottom ? "bottom" : "top"
                }
            }
        }
    }
}
