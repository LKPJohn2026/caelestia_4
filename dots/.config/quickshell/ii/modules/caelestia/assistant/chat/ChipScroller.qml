// caelestia4: a row of chips that scrolls sideways (wheel or drag) when it is wider than its room, faded out at each
// side that has more. Chips keep their own width: nothing in the row is squeezed or drawn over its neighbours
import QtQuick
import Qt5Compat.GraphicalEffects
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers

Item {
    id: root

    default property alias content: row.data
    property real spacing: Tokens.spacing.extraSmall
    readonly property bool scrolls: flick.contentWidth > flick.width + 1
    readonly property bool moreLeft: scrolls && flick.contentX > 1
    readonly property bool moreRight: scrolls && flick.contentX + flick.width < flick.contentWidth - 1

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    clip: true

    // The wheel scrolls it sideways; a row that fits passes the wheel on
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            if (!root.scrolls) {
                wheel.accepted = false;
                return;
            }
            const delta = wheel.angleDelta.x !== 0 ? wheel.angleDelta.x : wheel.angleDelta.y;
            flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, flick.contentX - delta / 2));
        }
    }

    StyledFlickable {
        id: flick

        anchors.fill: parent
        contentWidth: row.implicitWidth
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: root.scrolls

        Row {
            id: row

            y: (flick.height - height) / 2
            spacing: root.spacing
        }
    }

    // The fade: a mask over the row, transparent at the edge on each side that has more (so it suits any surface)
    readonly property real fadeStop: Math.min(0.3, Tokens.padding.large * 2 / Math.max(1, root.width))
    layer.enabled: root.scrolls
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.width
            height: root.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0
                    color: root.moreLeft ? "transparent" : "black"
                }
                GradientStop {
                    position: root.fadeStop
                    color: "black"
                }
                GradientStop {
                    position: 1 - root.fadeStop
                    color: "black"
                }
                GradientStop {
                    position: 1
                    color: root.moreRight ? "transparent" : "black"
                }
            }
        }
    }
}
