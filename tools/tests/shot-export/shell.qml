import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Caelestia
import qs.modules.caelestia.shot
import qs.services
import "modules/caelestia/shot/shot.js" as Shot

// Steps: [what, when, act]. act runs once when() is true; run.sh ends a step that never comes
ShellRoot {
    id: root

    readonly property string dir: Quickshell.env("TEST_DIR")
    readonly property string home: Quickshell.env("HOME")
    readonly property var crop: ({x: 20, y: 10, w: 100, h: 80}) // check.py has the same
    readonly property var fixed: ["#0a141e", "#c8b4a0", "#5a5ac8", "#faf00a"].map(c => Qt.color(c))
    property int fails: 0
    property int step: 0
    property int waiting: 0 // exports on their way
    property int shown: 0
    property int refused: 0
    property var kept: ({})

    TestEvent { id: events }

    ShotEditor {
        id: editor
        onShown: root.shown++
        onFailed: root.refused++
    }

    Process {
        id: probe
        property string out
        stdout: StdioCollector { onStreamFinished: probe.out = text }
        function look(script: string, ...args): void { out = ""; command = ["sh", "-c", script, "sh", ...args]; running = true; }
    }

    FloatingWindow {
        implicitWidth: 400
        implicitHeight: 300

        ShotStage {
            id: stage
            source: `file://${root.dir}/one.ppm`
            crop: root.crop
        }
    }

    function check(what: string, ok: bool): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails++;
    }

    function exportTo(name: string): void {
        root.waiting++;
        stage.save(`${root.dir}/out/${name}.ppm`, ok => {
            root.waiting--;
            if (!ok)
                root.check(`${name} is written`, false);
        });
    }

    function made(id: int, type: string, more: var, ...path): var {
        return Shot.make(type, path.map(p => ({x: p[0], y: p[1]})), false, {w: root.crop.w, h: root.crop.h}, Object.assign({id: id, color: "#e53935", width: 4, seed: 5}, more));
    }

    // In fractions: it has to cover every pixel it touches
    function cover(id: int, more: var): var {
        return root.made(id, "hide", more, [30.4, 20.6], [70.6, 50.7]);
    }

    function all(item: Item, test: var): var {
        const found = test(item) ? [item] : [];
        for (const child of item.children)
            found.push(...root.all(child, test));
        return found;
    }

    function part(name: string): var {
        const win = ShotWindows.list[0];
        return win ? root.all(win.contentItem, i => i.objectName === name)[0] ?? null : null;
    }

    readonly property var content: ShotWindows.list.length ? root.part("shot-content") : null

    function key(key: int, modifiers: int): void {
        events.keyClick(key, modifiers ?? Qt.NoModifier, 0);
    }

    function click(name: string): void {
        const item = root.part(name);
        events.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
    }

    function drag(...path): void {
        const area = root.part("shot-area");
        events.mousePress(area, path[0][0], path[0][1], Qt.LeftButton, Qt.NoModifier, 0);
        for (const p of path.slice(1))
            events.mouseMove(area, p[0], p[1], 0, Qt.LeftButton, Qt.NoModifier);
        const end = path[path.length - 1];
        events.mouseRelease(area, end[0], end[1], Qt.LeftButton, Qt.NoModifier, 0);
    }

    // A frozen screen at 1.25 pixels for one unit, and the editor on a part of it
    function openEditor(): void {
        root.shown = 0;
        probe.look("cp \"$1/one.ppm\" \"$1/run/frozen\"", root.dir);
        root.kept.opening = true;
    }

    readonly property var request: ({
            screen: Quickshell.screens[0],
            picture: root.dir + "/run/frozen",
            crop: root.crop,
            place: {x: root.crop.x / 1.25, y: root.crop.y / 1.25},
            scale: 1.25
        })

    readonly property var steps: [
        ["the picture is loaded", () => stage.status === Image.Ready, () => root.exportTo("plain-1")],
        ["exported", () => root.waiting === 0, () => { stage.scale = 1 / 1.5; root.exportTo("plain-1.5"); }],
        ["exported at another scale", () => root.waiting === 0, () => { stage.scale = 1 / 1.25; root.exportTo("plain-1.25"); }],
        ["and another", () => root.waiting === 0, () => { stage.scale = 0.5; root.exportTo("plain-2"); }],
        ["and another", () => root.waiting === 0, () => {
            stage.scale = 1;
            stage.ops = [root.cover(1, {colours: root.fixed})];
            root.exportTo("hide-one-1");
        }],
        ["hide", () => root.waiting === 0, () => { stage.scale = 1 / 1.5; root.exportTo("hide-one-1.5"); }],
        ["hide, scaled", () => root.waiting === 0, () => stage.source = `file://${root.dir}/two.ppm`],
        ["the other picture is loaded", () => stage.status === Image.Ready && stage.source.toString().endsWith("two.ppm"), () => root.exportTo("hide-two-1.5")],
        ["hide on it, scaled", () => root.waiting === 0, () => { stage.scale = 1; root.exportTo("hide-two-1"); }],
        ["hide on it", () => root.waiting === 0, () => { stage.source = `file://${root.dir}/one.ppm`; stage.ops = []; }],
        ["the first picture again", () => stage.status === Image.Ready && stage.source.toString().endsWith("one.ppm"), () => {
            stage.ops = [root.cover(2, {colours: []})]; // as long as there are none
            root.exportTo("hide-early");
        }],
        ["hide without colours", () => root.waiting === 0, () => stage.ops = [root.cover(3, {})]],
        ["the colours come", () => root.all(stage, i => i.colours?.length > 0).length > 0, () => root.exportTo("hide-late")],
        ["hide with them", () => root.waiting === 0, () => {
            stage.ops = [root.made(4, "box", {}, [40, 10], [90, 45]), root.made(5, "arrow", {}, [70, 60], [98, 60]),
                root.made(6, "mark", {}, [30, 70], [70, 70]), root.made(7, "pen", {}, [5, 2], [5, 5], [5, 15])];
            root.exportTo("drawn");
        }],
        ["the other tools", () => root.waiting === 0, () => root.openEditor()],

        ["a frozen screen", () => !probe.running, () => root.check("the editor opens", editor.open(root.request) && !ShotWindows.list.length)],
        ["its window", () => root.shown === 1 && !!root.content, () => {
            const area = root.part("shot-area");
            root.check("the selection is where it was", area.x === 16 && area.y === 8 && area.width === 80 && area.height === 64);
            root.check("one at a time", !editor.open(root.request));
            root.content.forceActiveFocus();
            // 80 x 64 units are 100 x 80 pixels
            root.drag([8, 8], [40, 20], [60, 40]);
            const op = root.content.drawing.ops[0];
            root.check("a drag draws an arrow, in the picture's pixels", op?.type === "arrow" && op.a.x === 10 && op.a.y === 10 && op.b.x === 75 && op.b.y === 50 && op.width === 5);
            root.drag([8, 8], [9, 8]);
            root.check("a slip doesn't", root.content.drawing.ops.length === 1);
            root.key(Qt.Key_Z, Qt.ControlModifier);
            root.check("Ctrl+Z", root.content.drawing.ops.length === 0);
            root.key(Qt.Key_Z, Qt.ControlModifier | Qt.ShiftModifier);
            root.check("Ctrl+Shift+Z", root.content.drawing.ops.length === 1);
            root.click("shot-undo");
            root.click("shot-redo");
            root.check("their buttons", root.content.drawing.ops.length === 1);
            root.key(Qt.Key_X);
            root.check("a key picks a tool", root.content.tool === "hide");
            root.click("shot-box");
            root.check("a button too", root.content.tool === "box");
            root.drag([70, 60], [30, 30], [-50, 500]);
            root.check("a box ends at the picture's edge", JSON.stringify(root.content.drawing.ops[1]?.rect) === JSON.stringify({x: 0, y: 75, w: 88, h: 5}));
            root.key(Qt.Key_Escape);
            root.check("Esc asks first", root.content.leaving && root.part("shot-hint").text === "Press Esc again to throw the drawing away");
            root.content.press({key: Qt.Key_Escape, modifiers: Qt.NoModifier, isAutoRepeat: true, accepted: false}); // (QtTest has no such event)
            root.check("held down it doesn't answer itself", editor.active && root.content.leaving);
            root.key(Qt.Key_P);
            root.check("something else is an answer", root.content.tool === "pen" && !root.content.leaving);
            root.key(Qt.Key_Escape);
            probe.look("touch \"$HOME/fail\"; ls \"$1\"; [ -e \"$2\" ] && echo there", Pins.dir, root.request.picture);
        }],
        ["the script will fail", () => probe.out !== "", () => {
            root.check("the frozen picture is in the editor's own file", /^edit-[0-9-]+\.png\s*(pins\.json\s*)?$/.test(probe.out));
            root.key(Qt.Key_C, Qt.ControlModifier);
            root.check("busy", root.content.busy);
        }],
        ["it fails", () => root.content && !root.content.busy, () => {
            root.check("the drawing is still there, and it is said", root.content.drawing.ops.length === 2 && root.part("shot-hint").text === "Couldn't copy the screenshot");
            probe.look("rm \"$HOME/fail\"; echo ok");
        }],
        ["now it can", () => probe.out !== "", () => root.key(Qt.Key_Return)],
        ["copied: closed", () => !editor.active, () => {
            root.check("no window", ShotWindows.list.length === 0);
            root.check("said", Toaster.toasts.some(t => t.title === "Screenshot copied"));
            probe.look("cp \"$HOME/copied\" \"$1/out/copied.ppm\"; while ls \"$2\" | grep -q '^edit\\|^out'; do sleep .02; done; echo gone", root.dir, Pins.dir);
        }],
        ["no picture is left", () => probe.out !== "", () => root.openEditor()],
        ["again", () => !probe.running, () => editor.open(root.request)],
        ["another one", () => root.shown === 1 && !!root.content, () => {
            root.content.forceActiveFocus();
            root.check("starts empty", root.content.drawing.ops.length === 0);
            root.drag([8, 8], [60, 40]);
            root.click("shot-save");
        }],
        ["saved: closed", () => !editor.active, () => {
            probe.look("cp \"$HOME\"/Pictures/Screenshots/screenshot-*.png \"$1/out/saved.ppm\" && echo ok", root.dir);
        }],
        ["in the folder of the others", () => probe.out !== "", () => root.openEditor()],
        ["a third", () => !probe.running, () => editor.open(root.request)],
        ["to pin", () => root.shown === 1 && !!root.content, () => {
            root.content.forceActiveFocus();
            root.drag([8, 8], [60, 40]);
            root.key(Qt.Key_P, Qt.ControlModifier);
        }],
        ["pinned: closed", () => !editor.active && Pins.pins.length === 1, () => {
            const pin = Pins.pins[0];
            root.check("in the same place, as large as it was", pin.x === 16 && pin.y === 8 && pin.w === 80 && pin.h === 64 && pin.pxW === 100 && pin.pxH === 80);
            probe.look("cp \"$2\" \"$1/out/pinned.ppm\" && echo ok", root.dir, Pins.pathOf(pin));
        }],
        ["the flat picture", () => probe.out !== "", () => root.openEditor()],
        ["a last one", () => !probe.running, () => editor.open(root.request)],
        ["to leave", () => root.shown === 1 && !!root.content, () => {
            root.content.forceActiveFocus();
            root.key(Qt.Key_Escape);
            root.check("nothing drawn: Esc closes at once", !editor.active);
            editor.open(root.request); // its picture is gone
        }],
        ["a picture that is gone", () => root.refused === 1, () => {
            root.check("opens nothing", !editor.active && !ShotWindows.list.length);
            console.log("SHOT DONE " + root.fails);
            Qt.quit();
        }]
    ]

    Timer {
        running: true
        repeat: true
        interval: 10
        // A made-up key or click lets other events in, this timer's too: never a step inside a step
        property bool inStep: false
        onTriggered: {
            if (inStep)
                return;
            inStep = true;
            try {
                turn();
            } finally {
                inStep = false;
            }
        }
        function turn(): void {
            const [what, when, act] = root.steps[root.step] ?? ["", () => false, null];
            if (!when())
                return;
            console.log("PASS " + what);
            root.step++;
            try {
                act();
            } catch (e) {
                console.log("FAIL " + e + "\n" + e.stack);
                Qt.exit(1);
            }
        }
    }
}
