pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

// caelestia4: upstream df1bf2a5's fake screen rounding: a black inverted corner in each corner of the screen, `radius`
// pixels wide (border.screenRounding; ContentWindow.qml loads it only while that is above 0)
Item {
    id: root

    required property real radius

    Corner {
        anchors.top: parent.top
        anchors.left: parent.left
    }

    Corner {
        anchors.top: parent.top
        anchors.right: parent.right
        rotation: 90
    }

    Corner {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        rotation: 180
    }

    Corner {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        rotation: 270
    }

    component Corner: Shape {
        implicitWidth: root.radius
        implicitHeight: root.radius
        preferredRendererType: Shape.CurveRenderer
        asynchronous: true

        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillColor: "black"

            PathLine {
                x: root.radius
                y: 0
            }
            PathArc {
                x: 0
                y: root.radius
                radiusX: root.radius
                radiusY: root.radius
                direction: PathArc.Counterclockwise
            }
        }
    }
}
