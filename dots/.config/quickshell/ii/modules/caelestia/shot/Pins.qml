pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.caelestia.adapters
import "pins.js" as Logic

// caelestia4: pictures pinned on the screen, on top of the windows: made by the region selector's "Pin on the screen" or
// from the clipboard, drawn by PinLayer. This holds the list, the files and the keys. The pictures and the list are in the
// session's runtime folder, so they are still there after the shell restarts, and gone after logging out.
Singleton {
    id: root

    component PinState: QtObject {
        property int pinId
        property string file // its name in dir
        property int pxW
        property int pxH
        property real w
        property real h
        property real x
        property real y
        property real zoom: 1
        property real fade: 1
        property bool through // clicks go to what is under it
        property bool dragged // dropped into an app, which may still read the file later
    }

    readonly property string dir: E4C.Directories.shots
    readonly property string script: `${E4C.Directories.scriptPath}/images/shot.sh`

    property var pins: [] // PinState objects, the last one on top
    property bool hidden: false
    property string dragScreen // the screen a pin is being moved from: its window has the pointer until the button is up
    property int saveDelay: 500
    property int lastId: 0
    property int underway: 0 // pictures being made
    property bool restored: false
    property var unused: [] // names of files that no pin has any more
    property var leaving: [] // those of them that the list being written doesn't name either
    property string written // the list in the file, or on its way there
    property bool writing: false
    property bool replacing: false // a newer list takes the place of one being written
    property var waiting: [] // [args, done], what run was asked for before the clean-up at the start was over; then null

    readonly property var areas: Screens.real.map(s => ({
                name: s.name,
                x: s.x,
                y: s.y,
                w: s.width,
                h: s.height
            }))

    // The pin's "Draw on it", on this screen: the region selector has the editor (ShotEditor)
    signal drawRequested(pin: var, screen: var)

    function find(id: int): var {
        return root.pins.find(p => p.pinId === id) ?? null;
    }

    function pathOf(pin: var): string {
        return `${root.dir}/${pin.file}`;
    }

    // An app that a pin is dropped into shows this name
    function newFile(): string {
        root.lastId++;
        return `screenshot-${Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH.mm.ss")}-${root.lastId}.png`;
    }

    // Runs shot.sh, or another script by its path; done(exit code, what it printed). Not before the clean-up at the start is
    // over: it knows the files of that moment, and would remove a newer one
    function run(args: var, done: var): void {
        if (root.waiting)
            root.waiting.push([args, done]);
        else
            root.start(args, done);
    }

    function start(args: var, done: var): void {
        job.createObject(root, {
            command: args[0].startsWith("/") ? args : [root.script, ...args],
            done: done
        }).running = true;
    }

    function hasRoom(): bool {
        if (root.pins.length + root.underway < Logic.MAX)
            return true;
        Toaster.toast(Tr.tr("Too many pinned pictures"), Tr.tr("Close one first"), "push_pin");
        return false;
    }

    // Puts a picture that is in dir on the screen, over the others. place: {x, y, w, h} and maybe zoom
    function put(file: string, pxW: int, pxH: int, place: var): void {
        root.lastId++;
        const pin = pinState.createObject(root, {
            pinId: root.lastId,
            file: file,
            pxW: pxW,
            pxH: pxH,
            w: place.w,
            h: place.h,
            x: place.x,
            y: place.y,
            zoom: place.zoom ?? 1
        });
        // Otherwise the new one couldn't be seen
        if (root.hidden)
            root.show();
        root.pins = Logic.add(root.pins, pin);
        root.save();
    }

    // Makes a picture with shot.sh and puts it on the screen. placeOf(width, height in pixels) says where; done(whether it
    // is there)
    function make(file: string, args: var, placeOf: var, done: var): void {
        root.underway++;
        root.run(args, (code, said) => {
            root.underway--;
            const size = code === 0 ? /^(\d+)x(\d+)$/.exec(said.trim()) : null;
            if (size)
                root.put(file, Number(size[1]), Number(size[2]), placeOf(Number(size[1]), Number(size[2])));
            else if (code === 3)
                Toaster.toast(Tr.tr("There is no picture on the clipboard"), "", "content_paste_off");
            done?.(size !== null);
        });
    }

    // geometry: the part of the picture source, in its pixels. place: the same part in the layout of all screens. source
    // is removed
    function fromScreenshot(source: string, geometry: rect, place: rect): void {
        if (!root.hasRoom()) {
            Quickshell.execDetached(["rm", "-f", "--", source]);
            return;
        }
        const file = root.newFile();
        root.make(file, ["crop", source, `${geometry.width}x${geometry.height}+${geometry.x}+${geometry.y}`, `${root.dir}/${file}`], () => ({
                    x: place.x,
                    y: place.y,
                    w: place.width,
                    h: place.height
                }));
    }

    // A screenshot that was drawn on (ShotEditor). source is removed; done(whether it is on the screen)
    function fromDrawing(source: string, place: var, done: var): void {
        const file = root.newFile();
        root.make(file, ["png", source, `${root.dir}/${file}`], () => place, done);
    }

    // The same for a pin that is there: it gets the new picture, in the place it has
    function redraw(id: int, source: string, done: var): void {
        const file = root.newFile();
        root.run(["png", source, `${root.dir}/${file}`], code => {
            const pin = code === 0 ? root.find(id) : null;
            if (pin) {
                if (!pin.dragged)
                    root.unused.push(pin.file);
                pin.dragged = false;
                pin.file = file;
                root.write(); // at once: the next start removes a picture that isn't in the list
            } else {
                Quickshell.execDetached(["rm", "-f", "--", `${root.dir}/${file}`]); // the pin was closed meanwhile
            }
            done(pin !== null);
        });
    }

    function fromClipboard(): void {
        if (!root.hasRoom())
            return;
        const monitor = Hyprland.focusedMonitor;
        const area = root.areas.find(a => a.name === monitor?.name) ?? root.areas[0];
        if (!area)
            return;
        const scale = monitor?.scale || 1;
        const file = root.newFile();
        root.make(file, ["clip", `${root.dir}/${file}`], (width, height) => {
            const size = {
                w: width / scale,
                h: height / scale
            };
            return Object.assign(size, Logic.centred(size, area));
        });
    }

    function copy(id: int): void {
        const pin = root.find(id);
        if (pin)
            root.run(["copy", root.pathOf(pin)], () => {});
    }

    function close(id: int): void {
        const pin = root.find(id);
        if (!pin)
            return;
        root.pins = Logic.remove(root.pins, id);
        if (root.pins.length === 0)
            root.hidden = false;
        if (pin.dragged) // the next start removes such a file
            root.save();
        else
            root.discard(pin.file);
        pin.destroy();
    }

    function closeAll(): void {
        for (const pin of [...root.pins])
            root.close(pin.pinId);
    }

    function setThrough(id: int): void {
        const pin = root.find(id);
        if (!pin)
            return;
        pin.through = true;
        root.save();
        Toaster.toast(Tr.tr("Let clicks through"), Tr.tr("Clicks go through this picture. Hide and show the pins to get it back"), "push_pin");
    }

    // The way back from "Let clicks through" too: such a pin can't be clicked any more
    function show(): void {
        root.hidden = false;
        for (const pin of root.pins)
            pin.through = false;
        root.save();
    }

    function toggleHidden(): void {
        if (root.pins.length === 0)
            return;
        if (root.hidden) {
            root.show();
            return;
        }
        root.hidden = true;
        root.save();
        Toaster.toast(Tr.tr("Pinned pictures"), Tr.trN("%n pinned picture hidden", "%n pinned pictures hidden", root.pins.length), "push_pin");
    }

    function raise(id: int): void {
        const order = Logic.raise(root.pins, id);
        if (order === root.pins)
            return;
        root.pins = order;
        root.save();
    }

    function moveTo(id: int, x: real, y: real): void {
        const pin = root.find(id);
        if (!pin)
            return;
        pin.x = x;
        pin.y = y;
    }

    function endMove(): void {
        root.dragScreen = "";
        root.keepInReach();
        root.save();
    }

    function zoomBy(id: int, factor: real, gx: real, gy: real): void {
        const pin = root.find(id);
        if (!pin)
            return;
        const to = Logic.zoomAt(pin, factor, gx, gy);
        pin.zoom = to.zoom;
        root.moveTo(id, to.x, to.y);
        root.save();
    }

    function setFade(id: int, fade: real): void {
        const pin = root.find(id);
        if (!pin)
            return;
        pin.fade = fade;
        root.save();
    }

    // A monitor that goes away takes no pin with it
    function keepInReach(): void {
        if (root.areas.length === 0)
            return;
        for (const pin of root.pins) {
            const to = Logic.clampTo(pin, root.areas);
            pin.x = to.x;
            pin.y = to.y;
        }
    }

    // Not during the clean-up at the start, which would take the file being written for a left-over; it saves at its end
    function save(): void {
        if (!root.waiting)
            saveTimer.restart();
    }

    // The list first, then the file: if the shell ended in between, the next start would have a pin without a picture
    function discard(file: string): void {
        root.unused.push(file);
        Qt.callLater(root.write);
    }

    function write(): void {
        if (root.waiting || root.dragScreen !== "") // else at its end
            return;
        saveTimer.stop();
        root.leaving = [...root.leaving, ...root.unused];
        root.unused = [];
        const text = Logic.dump(root.pins, root.hidden);
        if (text !== root.written) {
            root.written = text;
            // A write still under way ends in here, or is dropped, and says that it is saved either way
            root.replacing = true;
            stateFile.setText(text);
            root.replacing = false;
            root.writing = true;
        } else if (!root.writing) { // the file isn't written again, so it wouldn't say that it is
            root.removeLeaving();
        }
    }

    function removeLeaving(): void {
        if (root.replacing) // only the newest list counts
            return;
        root.writing = false;
        if (root.leaving.length > 0)
            Quickshell.execDetached(["rm", "-f", "--", ...root.leaving.map(file => `${root.dir}/${file}`)]);
        root.leaving = [];
    }

    function restore(text: string): void {
        if (root.restored)
            return;
        root.restored = true;
        root.written = text;
        const state = Logic.parse(text);
        const old = state.pins.map(p => {
            root.lastId++;
            return pinState.createObject(root, Object.assign({
                pinId: root.lastId
            }, p));
        });
        root.pins = old;
        root.hidden = state.hidden;
        root.keepInReach();
        // What a crash or a drop into an app left behind
        root.start(["clean", root.dir, stateFile.name, ...root.pins.map(p => p.file)], (code, said) => {
            const waiting = root.waiting;
            root.waiting = null;
            const there = said.split("\n");
            for (const pin of code === 0 ? root.pins.filter(p => !there.includes(p.file)) : [])
                root.close(pin.pinId); // it has no picture
            for (const [args, done] of waiting)
                root.start(args, done);
            if (old.length > 0) // also when they were closed meanwhile
                root.save();
        });
    }

    onAreasChanged: {
        root.keepInReach();
        if (root.pins.length > 0)
            root.save();
    }

    Component {
        id: pinState

        PinState {}
    }

    Component {
        id: job

        Process {
            id: proc

            property var done
            property bool answered

            function answer(code: int): void {
                if (proc.answered)
                    return;
                proc.answered = true;
                proc.done(code, output.text);
                proc.destroy();
            }

            stdout: StdioCollector {
                id: output
            }
            onExited: code => proc.answer(code)
            // Also when it couldn't be started, which has no exit
            onRunningChanged: {
                if (!proc.running)
                    proc.answer(-1);
            }
        }
    }

    Timer {
        id: saveTimer

        interval: root.saveDelay
        onTriggered: root.write()
    }

    FileView {
        id: stateFile

        readonly property string name: "pins.json"

        path: `${root.dir}/${name}`
        printErrors: false // no file yet: no pins
        onLoaded: root.restore(text())
        onLoadFailed: root.restore("")
        onSaved: root.removeLeaving()
        onSaveFailed: root.removeLeaving() // a full disk must not keep them
    }

    IpcHandler {
        target: "pins"

        function toggle(): void {
            root.toggleHidden();
        }
        function clipboard(): void {
            root.fromClipboard();
        }
        function closeAll(): void {
            root.closeAll();
        }
    }

    GlobalShortcut {
        name: "pinsToggle"
        description: "Hides or shows the pinned pictures"
        onPressed: root.toggleHidden()
    }
    GlobalShortcut {
        name: "pinClipboard"
        description: "Pins the picture on the clipboard to the screen"
        onPressed: root.fromClipboard()
    }
}
