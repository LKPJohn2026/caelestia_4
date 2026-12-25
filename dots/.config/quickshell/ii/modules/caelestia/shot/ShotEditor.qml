pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.functions as E4F // caelestia4: keep
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import "shot.js" as Shot

// caelestia4: drawing on a screenshot where it was taken. A window over the whole screen shows the frozen picture again,
// with the selected part (ShotStage) to draw on and the tools beside it (ShotToolbar). Its picture is a file in the folder
// of the pinned pictures, removed on every way out (one that a crash leaves goes when the shell starts, see Pins).
Scope {
    id: root

    // {screen, picture: a file that this takes over, crop: the selected part in its pixels, place: {x, y} of that part on
    // the screen, scale: pixels for one unit there}, or null
    property var request: null
    property string picture // the file, once it is ours
    property int count: 0
    readonly property bool active: request !== null

    signal shown // the picture is on the screen: what was there before can go
    signal failed

    // False when one is open already: there is one at a time
    function open(wanted: var): bool {
        if (root.active)
            return false;
        root.request = wanted;
        const file = `${Pins.dir}/edit-${Date.now()}-${++root.count}.png`;
        // Away from where the next screenshot of this screen goes
        Pins.run(["take", wanted.picture, file], code => {
            if (code === 0) {
                root.picture = file;
                return;
            }
            root.request = null;
            root.failed();
        });
        return true;
    }

    function close(): void {
        if (root.picture !== "")
            Quickshell.execDetached(["rm", "-f", "--", root.picture]);
        root.picture = "";
        root.request = null;
    }

    Connections {
        target: Screens

        function onRealChanged(): void {
            if (root.active && !Screens.real.includes(root.request.screen))
                root.close();
        }
    }

    Loader {
        active: root.picture !== ""
        sourceComponent: PanelWindow {
            id: win

            // caelestia4: the screen's name, kept while Qt has the window on its nameless placeholder screen (ScreenName)
            readonly property ScreenName configScreenName: ScreenName {
                window: win
            }
            contentItem.Config.screen: configScreenName.name
            contentItem.Tokens.screen: configScreenName.name

            property bool presented

            screen: root.request.screen
            visible: false // until the picture is there: the screen never flashes back to what is under it
            color: "transparent"
            WlrLayershell.namespace: "quickshell:regionSelector"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            anchors {
                left: true
                right: true
                top: true
                bottom: true
            }

            Connections {
                target: content.Window.window

                function onFrameSwapped(): void {
                    if (win.presented)
                        return;
                    win.presented = true;
                    root.shown();
                }
            }

            FocusScope {
                id: content

                property var drawing: Shot.empty()
                property string tool: "arrow"
                property color ink: inks[0]
                property int thickness: 1
                property var path: [] // of the pointer, while drawing
                property bool straight
                property bool busy
                property bool leaving // Esc was pressed once
                property string problem
                property int lastId: 0
                property int seed: 0

                // Fixed: they have to stand out on any picture, whatever the theme
                readonly property var inks: ["#e53935", "#fdd835", "#43a047", "#1e88e5", "#ffffff", "#000000"]
                readonly property var widths: [2, 4, 8]
                readonly property var draft: path.length > 1 ? Shot.make(tool, path, straight, {
                    w: stage.width,
                    h: stage.height
                }, {
                    id: 0,
                    color: String(ink),
                    width: widths[thickness] * root.request.scale,
                    seed: seed
                }) : null

                function act(drawing: var): void {
                    if (content.busy)
                        return;
                    content.drawing = drawing;
                    content.settle();
                }

                // Anything done after a question or a failure answers it
                function settle(): void {
                    content.leaving = false;
                    content.problem = "";
                }

                function finishDraft(): void {
                    const op = content.draft;
                    content.path = [];
                    if (op)
                        content.act(Shot.commit(content.drawing, Object.assign({}, op, {
                            id: ++content.lastId
                        })));
                }

                function leave(): void {
                    if (content.busy)
                        return;
                    if (content.drawing.ops.length > 0 && !content.leaving) {
                        content.problem = "";
                        content.leaving = true;
                        return;
                    }
                    root.close();
                }

                // Draws the picture into a file and gives it to a script. The editor stays, with the drawing, unless that
                // went well. then(file, done): done("") or done(what went wrong)
                function deliver(then: var): void {
                    if (content.busy)
                        return;
                    content.finishDraft();
                    content.settle();
                    content.busy = true;
                    const file = `${Pins.dir}/out-${Date.now()}-${++root.count}.ppm`;
                    const done = problem => {
                        content.busy = false;
                        content.problem = problem;
                        if (problem === "")
                            root.close();
                    };
                    stage.save(file, ok => {
                        if (ok)
                            then(file, done);
                        else
                            done(Tr.tr("The picture couldn't be drawn"));
                    });
                }

                function copy(): void {
                    content.deliver((file, done) => {
                        Pins.run([`${E4C.Directories.scriptPath}/images/screenshot.sh`, "--drawn", "copy", file], code => {
                            if (code === 0)
                                Toaster.toast(Tr.tr("Screenshot copied"), "", "content_copy");
                            done(code === 0 ? "" : Tr.tr("Couldn't copy the screenshot"));
                        });
                    });
                }

                // It says itself where it is
                function save(): void {
                    content.deliver((file, done) => {
                        Pins.run([`${E4C.Directories.scriptPath}/images/screenshot.sh`, "--drawn", "save", file], code => {
                            done(code === 0 ? "" : Tr.tr("Couldn't save the screenshot"));
                        });
                    });
                }

                function pin(): void {
                    if (!Pins.hasRoom()) {
                        content.problem = `${Tr.tr("Too many pinned pictures")}. ${Tr.tr("Close one first")}`;
                        return;
                    }
                    const request = root.request;
                    content.deliver((file, done) => {
                        Pins.fromDrawing(file, {
                            x: request.screen.x + request.place.x,
                            y: request.screen.y + request.place.y,
                            w: stage.width / request.scale,
                            h: stage.height / request.scale
                        }, ok => done(ok ? "" : Tr.tr("Couldn't pin the picture")));
                    });
                }

                objectName: "shot-content"
                anchors.fill: parent
                focus: true

                function press(event: var): void {
                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                    event.accepted = true;
                    if (event.key === Qt.Key_Shift) {
                        content.straight = true;
                    } else if (event.key === Qt.Key_Escape) {
                        if (event.isAutoRepeat) // held a moment too long: no answer to the question it asks
                            return;
                        if (content.path.length > 0)
                            content.path = [];
                        else
                            content.leave();
                    } else if (ctrl && event.key === Qt.Key_Z) {
                        content.act(shift ? Shot.redo(content.drawing) : Shot.undo(content.drawing));
                    } else if (ctrl && event.key === Qt.Key_Y) {
                        content.act(Shot.redo(content.drawing));
                    } else if (ctrl && event.key === Qt.Key_C || !ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                        content.copy();
                    } else if (ctrl && event.key === Qt.Key_S) {
                        content.save();
                    } else if (ctrl && event.key === Qt.Key_P) {
                        content.pin();
                    } else {
                        const tool = ctrl ? null : toolbar.tools.find(t => event.key === t.key.charCodeAt(0));
                        if (tool)
                            content.pick(tool.id);
                        else
                            event.accepted = false;
                    }
                }

                Keys.onPressed: event => content.press(event)
                Keys.onReleased: event => {
                    if (event.key === Qt.Key_Shift)
                        content.straight = false;
                }

                function pick(tool: string): void {
                    if (content.path.length > 0)
                        return;
                    content.tool = tool;
                    content.settle();
                }

                // The whole screen as it was
                Image {
                    anchors.fill: parent
                    source: stage.source
                    asynchronous: true
                }

                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(0, 0, 0, 0.5)
                }

                ShotStage {
                    id: stage

                    objectName: "shot-stage"
                    x: root.request?.place.x ?? 0
                    y: root.request?.place.y ?? 0
                    scale: 1 / (root.request?.scale ?? 1)
                    source: E4F.FileUtils.fileUrl(root.picture)
                    crop: root.request?.crop ?? ({
                            x: 0,
                            y: 0,
                            w: 0,
                            h: 0
                        })
                    ops: content.drawing.ops
                    draft: content.draft
                    onStatusChanged: {
                        if (status === Image.Ready) {
                            // Rounding may have put the last row or column outside
                            crop = Shot.within(root.request.crop, pictureSize.width, pictureSize.height);
                            win.visible = true;
                        } else if (status === Image.Error) {
                            root.close();
                            root.failed();
                        }
                    }
                }

                Rectangle {
                    x: stage.x - border.width
                    y: stage.y - border.width
                    width: stage.width * stage.scale + border.width * 2
                    height: stage.height * stage.scale + border.width * 2
                    color: "transparent"
                    border.width: 2
                    border.color: Colours.palette.m3primary
                }

                MouseArea {
                    objectName: "shot-area"
                    x: stage.x
                    y: stage.y
                    width: stage.width * stage.scale
                    height: stage.height * stage.scale
                    enabled: !content.busy
                    cursorShape: Qt.CrossCursor

                    // In the picture's pixels; the pointer may leave it, a line doesn't
                    function at(mouse: var): var {
                        return {
                            x: Shot.clamp(mouse.x / stage.scale, 0, stage.width),
                            y: Shot.clamp(mouse.y / stage.scale, 0, stage.height)
                        };
                    }

                    onPressed: mouse => {
                        content.settle();
                        content.seed = Math.floor(Math.random() * 4294967296);
                        content.straight = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                        content.path = [at(mouse)];
                    }
                    onPositionChanged: mouse => {
                        // Empty: Esc was pressed meanwhile
                        if (content.path.length === 0)
                            return;
                        content.straight = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                        content.path = [...content.path, at(mouse)];
                    }
                    onReleased: content.finishDraft()
                    onCanceled: content.path = []
                }

                ShotToolbar {
                    id: toolbar

                    readonly property var place: Shot.toolbarPlace({
                        x: stage.x,
                        y: stage.y,
                        w: stage.width * stage.scale,
                        h: stage.height * stage.scale
                    }, width, height, Tokens.spacing.large, {
                        w: content.width,
                        h: content.height
                    })

                    x: place.x
                    y: place.y
                    visible: content.path.length === 0 // else it could be in the way
                    available: content.width
                    tool: content.tool
                    ink: content.ink
                    inks: content.inks
                    thickness: content.thickness
                    widths: content.widths
                    canUndo: content.drawing.undo.length > 0
                    canRedo: content.drawing.redo.length > 0
                    busy: content.busy
                    failed: content.problem !== ""
                    message: content.problem || (content.leaving ? Tr.tr("Press Esc again to throw the drawing away") : "")
                    onToolPicked: tool => content.pick(tool)
                    onInkPicked: ink => content.ink = ink
                    onThicknessPicked: index => content.thickness = index
                    onUndo: content.act(Shot.undo(content.drawing))
                    onRedo: content.act(Shot.redo(content.drawing))
                    onPin: content.pin()
                    onSave: content.save()
                    onCopy: content.copy()
                    onClose: content.leave()
                }
            }
        }
    }
}
