pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import "shot.js" as Shot

// caelestia4: one drawing on a screenshot (shot.js says what it is), in the picture's pixels. No layer and no effect in
// here: what is drawn is what is saved.
Item {
    id: root

    property var op: null
    property url source // the picture, for the colours of "hide"
    property point offset // where the part of it that is drawn on begins
    property bool draft // still being drawn or moved
    property int number // of a step
    property string family // of a text

    readonly property var parts: ({
            arrow: arrow,
            mark: mark,
            pen: pen,
            box: box,
            hide: hide,
            step: step,
            text: words
        })

    anchors.fill: parent

    Loader {
        anchors.fill: parent
        sourceComponent: root.op ? root.parts[root.op.type] : null
    }

    component Line: ShapePath {
        strokeColor: root.op.color
        strokeWidth: root.op.width
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
    }

    Component {
        id: arrow

        Shape {
            id: arrowShape

            readonly property var head: Shot.arrowHead(root.op.a, root.op.b, root.op.width)

            preferredRendererType: Shape.CurveRenderer

            Line {
                startX: root.op.a.x
                startY: root.op.a.y

                PathLine {
                    x: arrowShape.head.neck.x
                    y: arrowShape.head.neck.y
                }
            }

            ShapePath {
                strokeWidth: -1
                fillColor: root.op.color

                PathPolyline {
                    path: [arrowShape.head.tip, arrowShape.head.left, arrowShape.head.right, arrowShape.head.tip].map(p => Qt.point(p.x, p.y))
                }
            }
        }
    }

    Component {
        id: mark

        Shape {
            opacity: 0.4
            preferredRendererType: Shape.CurveRenderer

            Line {
                strokeWidth: root.op.width * 5
                capStyle: ShapePath.FlatCap
                startX: root.op.a.x
                startY: root.op.a.y

                PathLine {
                    x: root.op.b.x
                    y: root.op.b.y
                }
            }
        }
    }

    Component {
        id: pen

        Shape {
            preferredRendererType: Shape.CurveRenderer

            Line {
                PathPolyline {
                    path: root.op.points.map(p => Qt.point(p.x, p.y))
                }
            }
        }
    }

    Component {
        id: box

        Item {
            Rectangle {
                x: root.op.rect.x
                y: root.op.rect.y
                width: root.op.rect.w
                height: root.op.rect.h
                radius: root.op.width
                color: "transparent"
                border.color: root.op.color
                border.width: root.op.width
            }
        }
    }

    Component {
        id: step

        Item {
            Rectangle {
                readonly property real around: Shot.stepRadius(root.op)
                readonly property color front: Shot.readableOn(root.op.color)

                x: root.op.at.x - around
                y: root.op.at.y - around
                width: around * 2
                height: around * 2
                radius: around
                color: root.op.color
                border.width: root.op.unit
                border.color: front

                Text {
                    anchors.centerIn: parent
                    text: root.number
                    color: parent.front
                    font.family: root.family
                    font.bold: true
                    font.pixelSize: Math.max(1, Math.round(parent.around * (root.number > 9 ? 0.95 : 1.2)))
                }
            }
        }
    }

    Component {
        id: words

        Item {
            Text {
                x: root.op.at.x
                y: root.op.at.y
                width: root.op.wrap
                text: root.op.text
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.op.color
                font.family: root.family
                font.pixelSize: Shot.textPixels(root.op)
            }
        }
    }

    // Covers for good. The blocks only look like a mosaic: a real one, or a blur, is made from the text under it and can be
    // worked back to it. Here the picture gives no more than four colours of the whole rectangle, and which block gets
    // which is random. Everything is opaque and on whole pixels, also before the colours are there
    Component {
        id: hide

        Item {
            id: cover

            readonly property rect area: Qt.rect(root.op.rect.x, root.op.rect.y, root.op.rect.w, root.op.rect.h)
            readonly property var colours: root.op.colours ?? [...quantizer.colors]

            Rectangle {
                x: cover.area.x
                y: cover.area.y
                width: cover.area.width
                height: cover.area.height
                antialiasing: false
                color: "#808080"

                Repeater {
                    model: cover.colours.length > 0 ? Shot.blocks(root.op.rect, cover.colours.length, root.op.seed) : []

                    Rectangle {
                        required property var modelData

                        x: modelData.x
                        y: modelData.y
                        width: modelData.w
                        height: modelData.h
                        antialiasing: false
                        color: {
                            const c = cover.colours[modelData.c];
                            return Qt.rgba(c.r, c.g, c.b, 1);
                        }
                    }
                }
            }

            ColorQuantizer {
                id: quantizer

                source: root.draft || root.op.colours ? "" : root.source
                imageRect: Qt.rect(root.offset.x + cover.area.x, root.offset.y + cover.area.y, cover.area.width, cover.area.height)
                depth: 2
                rescaleSize: 64
            }
        }
    }
}
