pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "shot.js" as Shot

// caelestia4: the part of a screenshot that is drawn on, with its drawings: exactly what is saved. One unit here is one
// pixel of the picture; whoever shows it scales it to the monitor. So the saved picture is as sharp as the screenshot,
// and nothing in it depends on the monitor.
Item {
    id: root

    required property url source
    required property var crop // the part of the picture: {x, y, w, h}, whole pixels
    property var ops: []
    property var draft: null
    property int held // the id of one that is being moved
    property string family // the font of texts and numbers
    readonly property alias status: picture.status
    readonly property size pictureSize: Qt.size(picture.implicitWidth, picture.implicitHeight)

    // done(true) once the picture is in file, a .ppm: that has no compression to wait for. The size is always said: without
    // it a grab would follow the monitor's scale
    function save(file: string, done: var): void {
        const started = root.grabToImage(result => done(result.saveToFile(file)), Qt.size(root.width, root.height));
        if (!started)
            done(false);
    }

    width: crop.w
    height: crop.h
    transformOrigin: Item.TopLeft
    clip: true

    Image {
        id: picture

        x: -root.crop.x
        y: -root.crop.y
        source: root.source
        asynchronous: true
    }

    Repeater {
        // The ids, so that a new drawing doesn't make the others again
        model: ScriptModel {
            values: root.ops.map(o => o.id)
        }

        ShotOp {
            id: one

            required property var modelData

            // Not a binding: one that is undone is no longer in the list, for a moment before this goes too
            function look(): void {
                one.op = Shot.find(root.ops, one.modelData) ?? one.op;
            }

            source: root.source
            offset: Qt.point(root.crop.x, root.crop.y)
            draft: modelData === root.held
            number: Shot.stepNumber(root.ops, modelData)
            family: root.family
            Component.onCompleted: look()

            Connections {
                target: root

                function onOpsChanged(): void {
                    one.look();
                }
            }
        }
    }

    ShotOp {
        op: root.draft
        draft: true
        number: Shot.stepNumber(root.ops, 0)
        family: root.family
    }
}
