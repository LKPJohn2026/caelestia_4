// caelestia4: the AnimatedImage behaviour the desktop sticker (StickerWidget.qml) relies on, plus its file rule. run.sh
// puts the sticker's `animated` regex in place of @ANIMATED_RE@
import QtQuick
import Quickshell

ShellRoot {
    id: root

    property bool gate: false // the sticker's !framesWanted (desktop covered, locked or hidden)
    property int failures: 0
    property var frameAtGate: ({})
    property list<var> imgs: []

    function check(cond: bool, what: string): void {
        if (cond)
            console.log("ok: " + what);
        else {
            console.log("FAIL: " + what);
            root.failures++;
        }
    }

    // the file rule: GIF and WebP (any case) go to AnimatedImage, anything else stays on Image
    Component.onCompleted: {
        const re = @ANIMATED_RE@;
        const cases = {"a.gif": true, "b.WEBP": true, "c.webp": true, "d.png": false, "e.svg": false,
            "f.gif.png": false, "g.webp.jpg": false, "": false};
        for (const name in cases)
            root.check(re.test(name) === cases[name], `"${name}" animated: ${cases[name]}`);
    }

    FloatingWindow {
        visible: true
        implicitWidth: 200
        implicitHeight: 200

        Repeater {
            model: ["anim.gif", "anim.webp", "still.gif", "still.webp"]

            AnimatedImage {
                id: img
                required property string modelData
                readonly property bool still: modelData.startsWith("still")
                property int changes: 0
                property int gatedChanges: 0
                property int changesAtResume: 0

                width: 40
                height: 40
                source: Qt.resolvedUrl("fixtures/" + modelData)
                cache: false
                asynchronous: true
                sourceSize.width: 16
                sourceSize.height: 16
                paused: root.gate
                Component.onCompleted: root.imgs.push(img)
                onCurrentFrameChanged: {
                    changes++;
                    if (root.gate)
                        gatedChanges++;
                }

                Connections {
                    target: root
                    function onGateChanged(): void {
                        if (root.gate) {
                            const f = root.frameAtGate;
                            f[img.modelData] = img.currentFrame;
                            root.frameAtGate = f;
                        } else {
                            img.changesAtResume = img.changes;
                        }
                    }
                }
            }
        }
    }

    Timer {
        running: true
        interval: 700
        onTriggered: {
            root.gate = true;
            gatedTimer.start();
        }
    }
    Timer {
        id: gatedTimer
        interval: 700
        onTriggered: {
            for (const img of root.imgs)
                root.check(img.gatedChanges === 0 && img.currentFrame === root.frameAtGate[img.modelData],
                    `${img.modelData}: no frame while paused (${img.gatedChanges})`);
            root.gate = false;
            endTimer.start();
        }
    }
    Timer {
        id: endTimer
        interval: 700
        onTriggered: {
            for (const img of root.imgs) {
                root.check(img.status === Image.Ready, `${img.modelData}: loaded`);
                root.check(img.implicitWidth === 16 && img.implicitHeight === 16,
                    `${img.modelData}: decoded at sourceSize (${img.implicitWidth}x${img.implicitHeight})`);
                if (img.still) {
                    root.check(img.frameCount === 1 && !img.playing && img.changes <= 1,
                        `${img.modelData}: one frame, stops by itself (${img.frameCount} frames, ${img.changes} changes)`);
                } else {
                    root.check(img.frameCount === 3, `${img.modelData}: 3 frames (${img.frameCount})`);
                    root.check(img.changes - img.gatedChanges > 4, `${img.modelData}: plays (${img.changes} changes)`);
                    root.check(img.changes - img.changesAtResume > 2,
                        `${img.modelData}: plays again unpaused (${img.changes - img.changesAtResume} changes)`);
                }
            }
            if (root.failures === 0)
                console.log("SMOKE OK");
            Qt.quit();
        }
    }

}
