// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/DockTooltip.qml; caelestia4 changes: DockStyle from qs.modules.end4pc.dock, reads end4pc.dock, previews only when end4pc.dock.showPreviews, text shown as plain text
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.dock
import QtQuick
import Quickshell

// Name tooltip for a dock button (its parent). It opens on the side of the dock
// that faces away from the screen edge: above a bottom dock, right of a left
// dock, and left of a right dock. Input passes through it, so it never steals hover.
// caelestia4: the text is an app's name from its desktop entry or a window's app id, both outside data, so it is drawn
// as plain text (never as markup).
Item {
    id: root
    property string text: ""
    property bool show: false
    // App buttons: hide while the right-click menu is open, and when hovering
    // opens the window preview instead (its header names the app).
    property var app: null
    property var contextMenu: null

    // The preview replaces the tooltip only when previews are on (they are off unless the preset turns them on); with
    // them off, an app with windows still gets its name here.
    readonly property bool previewOpens: root.app !== null && Config.options.end4pc.dock.showPreviews
        && DockStyle.previewsFor(root.app)

    readonly property bool wanted: Config.options.end4pc.dock.showTooltips
        && root.show && root.text.length > 0
        && !(root.contextMenu?.isOpen ?? false)
        && !root.previewOpens

    // Shows as soon as an icon is hovered (no delay), with a short fade in and
    // out. The popup stays loaded until the fade-out ends.
    property real fade: root.wanted ? 1 : 0
    Behavior on fade {
        id: fadeBehavior
        NumberAnimation {
            duration: fadeBehavior.targetValue > 0 ? 100 : 150
            easing.type: Easing.OutCubic
        }
    }

    Loader {
        active: root.fade > 0 && root.QsWindow.window !== null
        sourceComponent: PopupWindow {
            id: popup
            visible: true
            color: "transparent"
            mask: Region {
                item: null
            }

            // Taken once when the tooltip opens, like the preview popup's
            // cachedCenter, so magnification does not reposition it every frame.
            property point center: Qt.point(0, 0)
            Component.onCompleted: {
                const t = root.parent;
                center = t.mapToItem(null, t.width / 2, t.height / 2);
            }

            // Same distance from the dock as the window preview card in DragApps.qml.
            anchor {
                window: root.QsWindow.window
                adjustment: PopupAdjustment.Slide
                rect.x: DockStyle.vertical ? DockStyle.popupSideEdge(root.QsWindow.window?.width ?? 0) : popup.center.x
                rect.y: DockStyle.vertical ? popup.center.y : DockStyle.popupBottomEdge
                rect.width: 1
                rect.height: 1
                edges: DockStyle.popupAwayEdge
                gravity: DockStyle.popupAwayEdge
            }

            implicitWidth: content.implicitWidth
            implicitHeight: content.implicitHeight

            Rectangle {
                id: content
                anchors.centerIn: parent
                implicitWidth: label.implicitWidth + 24
                implicitHeight: label.implicitHeight + 12
                radius: Appearance.rounding.small
                color: DockStyle.popupColor
                border.width: 1
                border.color: DockStyle.popupBorderColor

                opacity: root.fade

                StyledText {
                    id: label
                    anchors.centerIn: parent
                    text: root.text
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    font.hintingPreference: Font.PreferNoHinting
                    color: DockStyle.popupTextColor
                }
            }
        }
    }
}
