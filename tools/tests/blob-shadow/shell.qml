// Render test for the blob shader's SDF drop shadow (BlobGroup.shadowColor / shadowSize). run.sh starts it in a
// private headless display; it renders the scenes named in BLOB_SHADOW_SCENES one after another, grabs each at
// scale 1 into $BLOB_SHADOW_OUT/<scene>.png, logs the layout (canvas coordinates) and quits. check.py compares them.
//   A    shadowColor black, shadowSize 16, no layer (the new drawers path)
//   B    no shadow, inside a layer + MultiEffect { shadowEnabled; blurMax: 15 } (the old drawers path, the reference)
//   B85  B with opacity 0.85 (reference for D)
//   C    A with the shadow at alpha 0.35 (half-way through the fullscreen fade)
//   D    A inside a plain layer with opacity 0.85 (translucent surface)
//   E    shadow disabled (default shadowColor)
//   F    A, then the shadow alpha changed to 0.35 after the first frames (the colour-only update path); equals C
// The canvas is a fixed test size, not a monitor value. With main's plugin (no shadow API) only B and E make sense.
import QtQuick
import QtQuick.Effects
import Quickshell
import Caelestia.Blobs

ShellRoot {
    id: shell

    readonly property string outDir: Quickshell.env("BLOB_SHADOW_OUT") || "."
    readonly property var scenes: (Quickshell.env("BLOB_SHADOW_SCENES") || "A,B,B85,C,D,E,F").split(",").filter(s => s.length > 0)
    property int sceneIndex: 0
    readonly property string scene: sceneIndex < scenes.length ? scenes[sceneIndex] : ""
    readonly property var configs: ({
            "A": { shadow: 1, layer: false, effect: false, opacity: 1 },
            "B": { shadow: 0, layer: true, effect: true, opacity: 1 },
            "B85": { shadow: 0, layer: true, effect: true, opacity: 0.85 },
            "C": { shadow: 0.35, layer: false, effect: false, opacity: 1 },
            "D": { shadow: 1, layer: true, effect: false, opacity: 0.85 },
            "E": { shadow: 0, layer: false, effect: false, opacity: 1 },
            "F": { shadow: 1, layer: false, effect: false, opacity: 1, later: 0.35 }
        })

    FloatingWindow {
        implicitWidth: 600
        implicitHeight: 400
        color: "transparent"
        visible: true

        Item {
            id: grabRoot

            anchors.fill: parent

            Loader {
                id: loader

                anchors.fill: parent
                sourceComponent: sceneComp
            }
        }

        Timer {
            id: grabTimer

            interval: 700
            running: true
            onTriggered: {
                const name = shell.scene;
                if (shell.sceneIndex === 0)
                    console.log("LAYOUT " + loader.item.layout());
                grabRoot.grabToImage(r => {
                    const path = shell.outDir + "/" + name + ".png";
                    console.log((r.saveToFile(path) ? "GRABBED " : "GRABFAIL ") + path);
                    loader.active = false;
                    shell.sceneIndex++;
                    if (shell.scene === "") {
                        console.log("DONE");
                        Qt.quit();
                        return;
                    }
                    loader.active = true;
                    grabTimer.restart();
                }, Qt.size(grabRoot.width, grabRoot.height));
            }
        }
    }

    Component {
        id: effectComp

        MultiEffect {
            shadowEnabled: true
            blurMax: 15
            shadowColor: "black"
        }
    }

    Component {
        id: sceneComp

        Item {
            id: sceneRoot

            readonly property var cfg: shell.configs[shell.scene]

            anchors.fill: parent

            // The shapes in canvas coordinates, for check.py
            function layout(): string {
                // Per-corner radii in the shader's order (tr, br, bl, tl); a negative corner radius means `radius`
                const box = (name, it) => {
                    const p = it.mapToItem(grabRoot, 0, 0);
                    const c = v => v >= 0 ? v : it.radius;
                    return { name: name, x: p.x, y: p.y, w: it.width, h: it.height, r: [c(it.topRightRadius), c(it.bottomRightRadius), c(it.bottomLeftRadius), c(it.topLeftRadius)] };
                };
                return JSON.stringify({
                    w: grabRoot.width,
                    h: grabRoot.height,
                    frame: { inset: frame.borderLeft + frame.anchors.margins, radius: frame.radius },
                    rects: [box("free", free), box("pair1", pair1), box("pair2", pair2), box("touch", touch), box("exA", exA), box("exB", exB)]
                });
            }

            Component.onCompleted: {
                if (!cfg) {
                    console.log("BADSCENE " + shell.scene);
                    Qt.quit();
                    return;
                }
                if (cfg.shadow > 0) {
                    if (blobGroup.shadowColor === undefined) {
                        console.log("NOSHADOWAPI " + shell.scene);
                    } else {
                        blobGroup.shadowColor = Qt.alpha("black", cfg.shadow);
                        blobGroup.shadowSize = 16;
                    }
                }
                if (cfg.later !== undefined)
                    laterTimer.start();
            }

            Timer {
                id: laterTimer

                interval: 300
                onTriggered: blobGroup.shadowColor = Qt.alpha("black", sceneRoot.cfg.later)
            }

            Item {
                anchors.fill: parent
                opacity: sceneRoot.cfg ? sceneRoot.cfg.opacity : 1
                layer.enabled: sceneRoot.cfg ? sceneRoot.cfg.layer : false
                layer.effect: sceneRoot.cfg && sceneRoot.cfg.effect ? effectComp : null

                BlobGroup {
                    id: blobGroup

                    color: "#3070c0"
                    smoothing: 20
                }

                BlobInvertedRect {
                    id: frame

                    anchors.fill: parent
                    anchors.margins: -50
                    group: blobGroup
                    radius: 25
                    borderLeft: 10 - anchors.margins
                    borderRight: 10 - anchors.margins
                    borderTop: 10 - anchors.margins
                    borderBottom: 10 - anchors.margins
                }

                // Free rect, at least 40 px from everything
                BlobRect {
                    id: free

                    group: blobGroup
                    deformScale: 0
                    radius: 10
                    x: 60
                    y: 60
                    width: 120
                    height: 90
                }

                // An ordinary pair, 30 px apart
                BlobRect {
                    id: pair1

                    group: blobGroup
                    deformScale: 0
                    radius: 25
                    x: 240
                    y: 60
                    width: 80
                    height: 90
                }

                BlobRect {
                    id: pair2

                    group: blobGroup
                    deformScale: 0
                    radius: 25
                    x: 350
                    y: 60
                    width: 80
                    height: 90
                }

                // A panel that sits in the bottom border
                BlobRect {
                    id: touch

                    group: blobGroup
                    deformScale: 0
                    radius: 25
                    x: 200
                    y: 300
                    width: 130
                    height: 95
                }

                // Two adjacent panels that exclude each other (the drawers' sidebar/utilities pattern)
                BlobRect {
                    id: exA

                    group: blobGroup
                    deformScale: 0
                    radius: 25
                    bottomLeftRadius: 0
                    exclude: [exB]
                    x: 480
                    y: 60
                    width: 115
                    height: 140
                }

                BlobRect {
                    id: exB

                    group: blobGroup
                    deformScale: 0
                    radius: 25
                    topLeftRadius: 0
                    exclude: [exA]
                    x: 480
                    y: 200
                    width: 115
                    height: 130
                }
            }
        }
    }
}
