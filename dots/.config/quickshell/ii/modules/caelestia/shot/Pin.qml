pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.modules.common.functions as E4F // caelestia4: keep
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.components.effects
import qs.modules.caelestia.regionSelector
import "pins.js" as Logic

// caelestia4: one pinned picture on one screen. Drag moves it, the wheel zooms, a double click shows it in its own size
// again, a middle click closes it. While the pointer is on it, it has a bar of buttons, which name themselves in a line
// under them. Its window never takes the keyboard, so there are no keys and no modifiers here.
Item {
    id: root

    required property var pin // Pins.PinState
    required property var area // its screen: {x, y, w, h}
    required property string screenName
    property real ratio: 1 // pixels for one unit here

    readonly property real corner: Tokens.rounding.extraSmall
    readonly property bool shown: Logic.onScreen(pin, area)
    readonly property bool moving: mover.active
    readonly property bool onButtons: bar.item?.hovered ?? false
    readonly property bool hovered: pictureHover.hovered || onButtons
    readonly property bool barShown: (near || carrying) && !pin.through && !moving
    property bool near: false
    property bool underButtons: false // the pointer is on another pin's buttons, which can be over this one
    property bool carrying: false // the file is being dragged into an app: that ends when the button it began on is gone
    property bool held: false // moved, and Pins doesn't know yet that it is over
    property int barDelay: 150 // the pointer may be between the picture and its buttons for a moment
    readonly property rect barArea: Qt.rect(x + bar.x, y + bar.y, bar.width, bar.height)

    signal drawRequested

    // On whole pixels, or a text in the picture would be blurred
    function snap(v: real): real {
        return Math.round(v * ratio) / ratio;
    }

    // Whether a press here is for this one: the handlers of every pin under the pointer get it
    function takes(at: point): bool {
        return !Logic.covered(Pins.pins, pin.pinId, pin.x + at.x, pin.y + at.y);
    }

    function letGo(): void {
        held = false;
        Qt.callLater(Pins.endMove); // it can close this very window
    }

    function ownSize(at: point): void {
        Pins.zoomBy(pin.pinId, 1 / pin.zoom, pin.x + at.x, pin.y + at.y);
    }

    x: snap(pin.x - area.x)
    y: snap(pin.y - area.y)
    width: pin.w * pin.zoom
    height: pin.h * pin.zoom
    visible: shown || moving

    onHoveredChanged: {
        if (hovered) {
            hideBar.stop();
            near = true;
        } else {
            hideBar.restart();
        }
    }

    // Closed, hidden or without its screen while it is moved: the handler says nothing any more
    Component.onDestruction: {
        if (held)
            letGo();
    }

    Timer {
        id: hideBar

        interval: root.barDelay
        onTriggered: root.near = false
    }

    Item {
        id: picture

        anchors.fill: parent
        opacity: root.pin.fade

        Elevation {
            anchors.fill: parent
            radius: clip.radius
            level: 2
        }

        ClipRect {
            id: clip

            anchors.fill: parent
            radius: root.corner

            Image {
                objectName: "pinPicture"
                anchors.fill: parent
                source: root.visible ? E4F.FileUtils.fileUrl(Pins.pathOf(root.pin)) : ""
                asynchronous: true
                cache: false // up to 20 whole screens
                smooth: true
                mipmap: true // needed below 1 only, but a change reads the file again, with nothing to see meanwhile
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: !root.pin.through
        radius: root.corner
        color: "transparent"
        border.width: 1
        border.color: Colours.palette.m3outlineVariant
    }

    // Broken line: clicks go through
    Shape {
        anchors.fill: parent
        visible: root.pin.through
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: 2
            strokeColor: Colours.palette.m3primary
            strokeStyle: ShapePath.DashLine
            dashPattern: [4, 3]
            fillColor: "transparent"

            PathRectangle {
                x: 1
                y: 1
                width: Math.max(0, root.width - 2)
                height: Math.max(0, root.height - 2)
                radius: root.corner
            }
        }
    }

    HoverHandler {
        id: pictureHover

        enabled: !root.pin.through // else the one under it wouldn't show its buttons
    }

    // Not from the buttons: they are over the picture, and a handler under them gets their presses too
    DragHandler {
        id: mover

        property real fromX
        property real fromY

        enabled: active || !(root.pin.through || root.onButtons || root.underButtons)
        target: null
        onActiveChanged: {
            if (active) {
                fromX = root.pin.x;
                fromY = root.pin.y;
                root.held = true;
                Pins.dragScreen = root.screenName;
            } else if (root.held) {
                root.letGo();
            }
        }
        onActiveTranslationChanged: {
            if (active)
                Pins.moveTo(root.pin.pinId, fromX + centroid.scenePosition.x - centroid.scenePressPosition.x, fromY + centroid.scenePosition.y - centroid.scenePressPosition.y);
        }
    }

    TapHandler {
        property bool mine // decided at the press: until the button is up, the pin on top may be gone

        enabled: mover.enabled
        acceptedButtons: Qt.LeftButton
        onPressedChanged: {
            if (!pressed)
                return;
            mine = root.takes(point.position);
            if (mine)
                Pins.raise(root.pin.pinId);
        }
        onDoubleTapped: eventPoint => {
            if (mine)
                root.ownSize(eventPoint.position);
        }
    }

    TapHandler {
        property bool mine

        enabled: mover.enabled
        acceptedButtons: Qt.MiddleButton
        onPressedChanged: {
            if (pressed)
                mine = root.takes(point.position);
        }
        onTapped: {
            if (mine)
                Pins.close(root.pin.pinId);
        }
    }

    WheelHandler {
        enabled: !root.pin.through
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        target: null
        onWheel: event => Pins.zoomBy(root.pin.pinId, Math.pow(1.1, event.angleDelta.y / 120), root.pin.x + event.x, root.pin.y + event.y)
    }

    Loader {
        id: bar

        readonly property var place: Logic.barPlace({
            x: root.x,
            y: root.y,
            w: root.width,
            h: root.height
        }, width, height, root.area)

        active: root.barShown
        x: place.x - root.x
        y: place.y - root.y

        sourceComponent: Item {
            id: barItem

            readonly property alias hovered: barHover.hovered
            readonly property int gap: Tokens.spacing.small

            implicitWidth: strip.implicitWidth + gap * 2
            implicitHeight: strip.implicitHeight + gap * 2

            HoverHandler {
                id: barHover
            }

            StyledRect {
                id: strip

                anchors.centerIn: parent
                implicitWidth: rows.implicitWidth + Tokens.padding.small * 2
                implicitHeight: rows.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.large
                color: Colours.palette.m3surfaceContainer

                Elevation {
                    anchors.fill: parent
                    radius: parent.radius
                    z: -1
                    level: 2
                }

                ColumnLayout {
                    id: rows

                    anchors.centerIn: parent
                    spacing: 0

                    RowLayout {
                        id: chips

                        // The name of the one under the pointer
                        readonly property string hint: {
                            for (const chip of children)
                                if (chip.hovered)
                                    return chip.name;
                            return "";
                        }

                        Layout.alignment: Qt.AlignHCenter
                        spacing: Tokens.spacing.extraSmall

                        ToolChip {
                            id: handle

                            readonly property string name: Tr.tr("Drag into an app")

                            objectName: "pinDrag"
                            icon: "drag_indicator"

                            Drag.dragType: Drag.Automatic
                            Drag.supportedActions: Qt.CopyAction
                            Drag.mimeData: ({
                                    "text/uri-list": E4F.FileUtils.fileUrl(Pins.pathOf(root.pin)) + "\r\n"
                                })
                            Drag.imageSource: E4F.FileUtils.fileUrl(Pins.pathOf(root.pin))
                            Drag.imageSourceSize: {
                                const shrink = Math.min(1, 160 / Math.max(root.pin.pxW, root.pin.pxH));
                                return Qt.size(Math.max(1, Math.round(root.pin.pxW * shrink)), Math.max(1, Math.round(root.pin.pxH * shrink)));
                            }
                            Drag.active: carrier.active
                            Drag.onDragStarted: {
                                root.pin.dragged = true;
                                root.carrying = true;
                            }
                            Drag.onDragFinished: root.carrying = false

                            DragHandler {
                                id: carrier

                                target: null
                            }
                        }

                        ToolChip {
                            readonly property string name: Tr.tr("Copy the picture")

                            objectName: "pinCopy"
                            icon: copied.running ? "check" : "content_copy"
                            onClicked: {
                                Pins.copy(root.pin.pinId);
                                copied.restart();
                            }

                            Timer {
                                id: copied

                                interval: 1500
                            }
                        }

                        ToolChip {
                            readonly property string name: Tr.tr("Draw on it")

                            objectName: "pinDraw"
                            icon: "draw"
                            onClicked: root.drawRequested()
                        }

                        ToolChip {
                            readonly property string name: Tr.trCtx("Fade", "a pinned picture, to see through it")

                            objectName: "pinFade"
                            icon: "opacity"
                            text: Tr.tr("%1 %").arg(Math.round(root.pin.fade * 100))
                            onClicked: Pins.setFade(root.pin.pinId, Logic.nextFade(root.pin.fade))

                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                target: null
                                onWheel: event => Pins.setFade(root.pin.pinId, Logic.fadeBy(root.pin.fade, event.angleDelta.y / 120 * 0.05))
                            }
                        }

                        ToolChip {
                            readonly property string name: Tr.tr("Let clicks through")

                            objectName: "pinThrough"
                            icon: "web_traffic"
                            onClicked: Pins.setThrough(root.pin.pinId)
                        }

                        ToolChip {
                            readonly property string name: Tr.tr("Close the picture")

                            objectName: "pinClose"
                            icon: "close"
                            onClicked: Pins.close(root.pin.pinId)
                        }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: Tokens.padding.extraSmall
                        Layout.maximumWidth: chips.implicitWidth
                        // Always a line, so nothing moves under the pointer: with no button to name, the picture's size
                        text: chips.hint || `${root.pin.pxW} × ${root.pin.pxH} · ${Tr.tr("%1 %").arg(Math.round(root.pin.zoom * 100))}`
                        elide: Text.ElideRight
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }
                }
            }
        }
    }
}
