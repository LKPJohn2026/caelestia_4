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
// of the pinned pictures, removed on every way out (one that a crash leaves goes when the shell starts, see Pins). A
// pinned picture can be drawn on too: where it is, over the live screen, and its file stays its own.
Scope {
    id: root

    // {screen, picture: a file that this takes over, crop: the selected part in its pixels, place: {x, y} of that part on
    // the screen, scale: pixels for one unit there}, or null. For a pin also pinId: picture is its file then, which stays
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
        if (wanted.pinId) {
            root.picture = wanted.picture;
            return true;
        }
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
        if (root.picture !== "" && !root.request?.pinId)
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

            // No FocusScope: that would give the keys back to the text field, which is gone by then
            Item {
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
                property int selected // the id of a drawing, with the Move tool
                property var grab: null // where it was pressed: {x, y}
                property var shift: null // how far it is moved since: {dx, dy}
                property var typing: null // the text being typed: {op: the drawing it was or null, at, wrap, color, width}
                readonly property var remembered: E4C.Persistent.states.shot
                readonly property var pictureArea: ({
                        w: stage.width,
                        h: stage.height
                    })

                // Fixed: they have to stand out on any picture, whatever the theme
                readonly property var inks: ["#e53935", "#fdd835", "#43a047", "#1e88e5", "#ffffff", "#000000"]
                readonly property var widths: [2, 4, 8]
                readonly property real unit: root.request?.scale ?? 1
                readonly property var draft: path.length > 0 ? Shot.make(tool, path, straight, pictureArea, {
                    id: 0,
                    color: String(ink),
                    width: widths[thickness] * unit,
                    unit: unit,
                    seed: seed
                }) : null
                readonly property var shownOps: {
                    if (typing?.op)
                        return drawing.ops.filter(o => o.id !== typing.op.id);
                    if (shift)
                        return drawing.ops.map(o => o.id === selected ? Shot.moved(o, shift.dx, shift.dy, pictureArea) : o);
                    return drawing.ops;
                }
                readonly property var picked: shownOps.find(o => o.id === selected) ?? null

                // how: the new list of drawings from the one there is (shot.js)
                function act(how: var): void {
                    if (content.busy)
                        return;
                    content.endTyping();
                    content.drawing = how(content.drawing);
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
                        content.act(d => Shot.commit(d, Object.assign({}, op, {
                            id: ++content.lastId
                        })));
                }

                function finishMove(): void {
                    const shift = content.shift;
                    const op = Shot.find(content.drawing.ops, content.selected);
                    content.grab = null;
                    content.shift = null;
                    if (shift && op)
                        content.act(d => Shot.replace(d, Shot.moved(op, shift.dx, shift.dy, content.pictureArea)));
                }

                // A new text at a point, or one that is there again
                function type(op: var, at: var): void {
                    const width = op?.width ?? content.widths[content.thickness] * content.unit;
                    content.grab = null;
                    content.selected = 0;
                    if (!op) // the pointer is in the middle of the first line
                        at = {
                            x: at.x,
                            y: Math.max(0, at.y - Shot.textPixels({
                                width: width,
                                unit: content.unit
                            }) * 0.6)
                        };
                    content.typing = {
                        op: op,
                        at: op?.at ?? at,
                        wrap: op?.wrap ?? Math.max(stage.width - at.x, 40 * content.unit),
                        color: op?.color ?? String(content.ink),
                        width: width,
                        unit: op?.unit ?? content.unit
                    };
                    words.text = op?.text ?? "";
                    words.cursorPosition = words.length;
                    words.forceActiveFocus();
                }

                // Keeps what was typed. A text without a letter is none
                function endTyping(): void {
                    const typing = content.typing;
                    if (!typing)
                        return;
                    Qt.inputMethod.commit(); // a syllable the input method still holds
                    const op = Object.assign({}, typing, {
                        id: typing.op?.id ?? ++content.lastId,
                        type: "text",
                        text: words.text,
                        size: {
                            w: words.contentWidth,
                            h: words.contentHeight
                        }
                    });
                    delete op.op;
                    content.typing = null;
                    content.forceActiveFocus();
                    const empty = op.text.trim() === "";
                    if (typing.op && empty)
                        content.act(d => Shot.remove(d, op.id));
                    else if (typing.op && ["text", "color", "width"].some(k => op[k] !== typing.op[k]))
                        content.act(d => Shot.replace(d, op));
                    else if (!typing.op && !empty)
                        content.act(d => Shot.commit(d, op));
                }

                function removeSelected(): void {
                    const id = content.selected;
                    content.selected = 0;
                    if (id && !content.busy)
                        content.act(d => Shot.remove(d, id));
                }

                function pickInk(ink: string): void {
                    content.ink = ink;
                    content.remembered.ink = ink;
                    if (content.typing)
                        content.typing = Object.assign({}, content.typing, {
                            color: ink
                        });
                }

                function pickThickness(index: int): void {
                    content.thickness = index;
                    content.remembered.thickness = index;
                    if (content.typing)
                        content.typing = Object.assign({}, content.typing, {
                            width: content.widths[index] * content.unit
                        });
                }

                function leave(): void {
                    if (content.busy)
                        return;
                    content.endTyping();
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
                    content.endTyping();
                    content.finishDraft();
                    content.finishMove();
                    content.selected = 0;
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
                    if (!root.request.pinId && !Pins.hasRoom()) {
                        content.problem = `${Tr.tr("Too many pinned pictures")}. ${Tr.tr("Close one first")}`;
                        return;
                    }
                    const request = root.request;
                    content.deliver((file, done) => {
                        const pinned = ok => done(ok ? "" : Tr.tr("Couldn't pin the picture"));
                        if (request.pinId) {
                            Pins.redraw(request.pinId, file, pinned);
                            return;
                        }
                        Pins.fromDrawing(file, {
                            x: request.screen.x + request.place.x,
                            y: request.screen.y + request.place.y,
                            w: stage.width / request.scale,
                            h: stage.height / request.scale
                        }, pinned);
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
                        if (content.path.length > 0) {
                            content.path = [];
                        } else if (content.grab || content.selected) {
                            content.grab = null;
                            content.shift = null;
                            content.selected = 0;
                        } else {
                            content.leave();
                        }
                    } else if (ctrl && event.key === Qt.Key_Z) {
                        content.act(shift ? Shot.redo : Shot.undo);
                    } else if (ctrl && event.key === Qt.Key_Y) {
                        content.act(Shot.redo);
                    } else if (ctrl && event.key === Qt.Key_C || !ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                        content.copy();
                    } else if (ctrl && event.key === Qt.Key_S) {
                        content.save();
                    } else if (ctrl && event.key === Qt.Key_P) {
                        content.pin();
                    } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
                        content.removeSelected();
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
                    if (content.path.length > 0 || content.grab)
                        return;
                    content.endTyping();
                    content.selected = 0;
                    content.tool = tool;
                    if (tool !== "hide" && tool !== "move") // not what one wants to begin with next time
                        content.remembered.tool = tool;
                    content.settle();
                }

                Component.onCompleted: {
                    const {
                        tool,
                        ink,
                        thickness
                    } = content.remembered;
                    if (toolbar.tools.some(t => t.id === tool) && tool !== "hide" && tool !== "move")
                        content.tool = tool;
                    if (content.inks.includes(ink))
                        content.ink = ink;
                    if (content.widths[thickness] !== undefined)
                        content.thickness = thickness;
                }

                // The whole screen as it was. Around a pin it is the live one
                Image {
                    anchors.fill: parent
                    source: root.request?.pinId ? "" : stage.source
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
                    ops: content.shownOps
                    draft: content.draft
                    held: content.shift ? content.selected : 0
                    family: Tokens.font.body.medium.family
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

                // Over the picture, in its pixels, but not part of what is saved
                Item {
                    x: stage.x
                    y: stage.y
                    width: stage.width
                    height: stage.height
                    scale: stage.scale
                    transformOrigin: Item.TopLeft

                    Rectangle {
                        readonly property var area: content.picked ? Shot.bounds(content.picked) : null

                        visible: area !== null
                        x: (area?.x ?? 0) - 4 * content.unit
                        y: (area?.y ?? 0) - 4 * content.unit
                        width: (area?.w ?? 0) + 8 * content.unit
                        height: (area?.h ?? 0) + 8 * content.unit
                        radius: 4 * content.unit
                        color: "transparent"
                        border.width: content.unit
                        border.color: Colours.palette.m3primary
                    }

                    // The same look as the Text it becomes (ShotOp)
                    TextEdit {
                        id: words

                        objectName: "shot-words"
                        visible: content.typing !== null
                        x: content.typing?.at.x ?? 0
                        y: content.typing?.at.y ?? 0
                        width: content.typing?.wrap ?? 0
                        color: content.typing?.color ?? "black"
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        font.family: Tokens.font.body.medium.family
                        font.pixelSize: content.typing ? Shot.textPixels(content.typing) : 12
                        // What isn't said here goes on to the keys above, or is typed
                        Keys.onPressed: event => {
                            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                            event.accepted = true;
                            if (event.key === Qt.Key_Escape || ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter))
                                content.endTyping();
                            else if (ctrl && event.key === Qt.Key_S)
                                content.save();
                            else if (ctrl && event.key === Qt.Key_P)
                                content.pin();
                            else if (ctrl && event.key === Qt.Key_C && words.selectedText === "")
                                content.copy();
                            else
                                event.accepted = false;
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -4 * content.unit
                            z: -1
                            radius: 4 * content.unit
                            color: "transparent"
                            border.width: content.unit
                            border.color: Colours.palette.m3primary
                        }
                    }
                }

                MouseArea {
                    objectName: "shot-area"
                    x: stage.x
                    y: stage.y
                    width: stage.width * stage.scale
                    height: stage.height * stage.scale
                    enabled: !content.busy
                    cursorShape: content.tool === "move" ? Qt.ArrowCursor : content.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor

                    // In the picture's pixels; the pointer may leave it, a line doesn't
                    function at(mouse: var): var {
                        return {
                            x: Shot.clamp(mouse.x / stage.scale, 0, stage.width),
                            y: Shot.clamp(mouse.y / stage.scale, 0, stage.height)
                        };
                    }

                    onPressed: mouse => {
                        content.settle();
                        if (content.typing && words.contains(mapToItem(words, mouse.x, mouse.y))) {
                            mouse.accepted = false; // for the text field, which is under this
                            return;
                        }
                        if (content.typing) {
                            content.endTyping(); // and nothing else: that was the click elsewhere
                            return;
                        }
                        if (content.tool === "text") {
                            content.type(null, at(mouse));
                            return;
                        }
                        if (content.tool === "move") {
                            content.selected = Shot.hit(content.drawing.ops, at(mouse))?.id ?? 0;
                            content.grab = content.selected ? at(mouse) : null;
                            return;
                        }
                        content.seed = Math.floor(Math.random() * 4294967296);
                        content.straight = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                        content.path = [at(mouse)];
                    }
                    onPositionChanged: mouse => {
                        if (content.grab) {
                            const to = at(mouse);
                            const dx = to.x - content.grab.x;
                            const dy = to.y - content.grab.y;
                            if (content.shift || Math.hypot(dx, dy) >= 3 * content.unit) // else only a click
                                content.shift = {
                                    dx: dx,
                                    dy: dy
                                };
                            return;
                        }
                        // Empty: Esc was pressed meanwhile
                        if (content.path.length === 0)
                            return;
                        content.straight = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                        content.path = [...content.path, at(mouse)];
                    }
                    onReleased: {
                        if (content.grab)
                            content.finishMove();
                        else
                            content.finishDraft();
                    }
                    onDoubleClicked: mouse => {
                        const op = content.tool === "move" ? Shot.hit(content.drawing.ops, at(mouse)) : null;
                        if (op?.type === "text")
                            content.type(op, op.at);
                    }
                    onCanceled: {
                        content.path = [];
                        content.grab = null;
                        content.shift = null;
                    }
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
                    visible: content.path.length === 0 && !content.shift // else it could be in the way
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
                    onInkPicked: ink => content.pickInk(ink)
                    onThicknessPicked: index => content.pickThickness(index)
                    onUndo: content.act(Shot.undo)
                    onRedo: content.act(Shot.redo)
                    onPin: content.pin()
                    onSave: content.save()
                    onCopy: content.copy()
                    onClose: content.leave()
                }
            }
        }
    }
}
