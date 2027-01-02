import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Caelestia
import qs.modules.caelestia.shot
import qs.services

// Steps: [what, when, act]. act runs once when() is true; run.sh ends a step that never comes
ShellRoot {
    id: root

    readonly property string frozen: Quickshell.env("TEST_FROZEN")
    readonly property string home: Quickshell.env("HOME")
    property int fails: 0
    property int step: 0
    property var saved: [] // the pins in the file
    property var kept: ({})

    TestEvent { id: events }

    PinLayer {}

    property var asked: null
    Connections {
        target: Pins
        function onDrawRequested(pin: var, screen: var): void { root.asked = {pin: pin, screen: screen.name}; }
    }

    Process {
        id: probe
        property string out
        stdout: StdioCollector { onStreamFinished: probe.out = text }
        function look(...args): void { out = ""; command = args; running = true; }
    }

    Component.onCompleted: {
        Pins.fromClipboard();
        root.check("nothing is made before the clean-up at the start, which would remove it", !Pins.restored && Pins.waiting.length === 1);
    }

    function check(what: string, ok: bool): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails++;
    }

    function window(name: string): var {
        return PinWindows.list.find(w => w.screen.name === name) ?? null;
    }

    function all(item: Item, test: var): var {
        const found = test(item) ? [item] : [];
        for (const child of item.children)
            found.push(...root.all(child, test));
        return found;
    }

    // The drawn pin of a picture in a window, and one of its buttons
    function drawn(name: string, pin: var): var {
        const win = root.window(name);
        return win ? root.all(win.contentItem, i => i.pin === pin)[0] ?? null : null;
    }

    function chip(item: Item, name: string): var {
        return root.all(item, i => i.objectName === name)[0] ?? null;
    }

    function middle(item: Item): point {
        return Qt.point(item.width / 2, item.height / 2);
    }

    function click(item: Item, button: int): void {
        const at = root.middle(item);
        events.mouseClick(item, at.x, at.y, button, Qt.NoModifier, 0);
    }

    function hover(item: Item, x: real, y: real): void {
        events.mouseMove(item, x, y, 0, Qt.NoButton, Qt.NoModifier);
    }

    function masks(win: var): int {
        return [...win.mask.regions].filter(r => r.width > 0 && r.height > 0).length;
    }

    readonly property var steps: [
        ["the list of an earlier start is there again", () => Pins.restored && !Pins.waiting && Pins.underway === 0 && !!root.window("one"), () => {
            Pins.saveDelay = 0;
            const [old, far] = Pins.pins;
            root.check("the valid ones only, with a picture", Pins.pins.length === 2 && old.file === "old.png" && old.fade === 0.5 && far.file === "far.png");
            root.check("one that was on a screen that is gone is on the nearest", far.x === 800 + 1000 - 48 && far.through);
            root.check("a window for each screen with a pin", PinWindows.list.length === 2);
            root.check("clicks are taken where the pin is, not where they go through", root.masks(root.window("one")) === 1 && root.masks(root.window("two")) === 0);
            probe.look("sh", "-c", "while [ -e \"$1/left-behind.png\" ]; do sleep .02; done; ls \"$1\" | grep -v '^pins.json'", "sh", Pins.dir); // (the list is being saved)
        }],
        ["a file that nothing knows is removed", () => probe.out !== "", () => {
            root.check("and only that", probe.out.trim().split("\n").join() === "far.png,old.png");
            Pins.closeAll();
            root.check("without pins there is no window", PinWindows.list.length === 0);
            Pins.fromScreenshot(root.frozen, Qt.rect(100, 50, 300, 200), Qt.rect(100, 50, 300, 200));
        }],
        ["a selected region is pinned", () => Pins.pins.length === 1 && !!root.window("one"), () => {
            const pin = Pins.pins[0];
            const item = root.drawn("one", pin);
            root.check("where it was, in its size", item.x === 100 && item.y === 50 && item.width === 300 && item.height === 200);
            root.check("its name can be shown", /^screenshot-\d{4}-\d\d-\d\d_\d\d\.\d\d\.\d\d-\d+\.png$/.test(pin.file));
            probe.look("sh", "-c", "ls \"$1\" 2>/dev/null; echo done", "sh", root.frozen);
        }],
        ["the picture of the whole screen is gone", () => probe.out !== "", () => {
            root.check("removed by the script", probe.out.trim() === "done");
            // Something on the other screen: a window that opens here takes the focus, which ends a drag. A real pin's
            // window never has it
            Pins.put("other.png", 60, 60, {x: 1700, y: 600, w: 60, h: 60});
            const item = root.drawn("one", Pins.pins[0]);
            root.hover(item, 150, 60);
        }],
        ["the buttons, for a drag into an app", () => !!root.window("two") && root.drawn("one", Pins.pins[0]).barShown, () => {
            const item = root.drawn("one", Pins.pins[0]);
            const handle = root.chip(item, "pinDrag");
            root.kept = {item, handle};
            // The offscreen platform has no drags: what happens in one, by hand. It takes the pointer away from the window
            handle.Drag.dragStarted();
            root.hover(root.window("one").contentItem, 700, 500);
        }],
        ["the pointer is with the app", () => !root.kept.item.near, () => {
            const {item, handle} = root.kept;
            root.check("the button the drag began on is still there", item.barShown && root.chip(item, "pinDrag") === handle);
            handle?.Drag.dragFinished(Qt.CopyAction);
            root.check("dropped: no buttons", !item.barShown && !root.chip(item, "pinDrag"));
            root.check("the app can still read the file", item.pin.dragged);
            item.pin.dragged = false;
            root.hover(item, 150, 60);
        }],
        ["the buttons come with the pointer", () => !!root.window("two") && root.drawn("one", Pins.pins[0]).barShown, () => {
            const item = root.drawn("one", Pins.pins[0]);
            const handle = root.chip(item, "pinDrag");
            root.check("all six", ["pinDrag", "pinCopy", "pinDraw", "pinFade", "pinThrough", "pinClose"].every(n => !!root.chip(item, n)));
            root.check("an app gets the file", handle.Drag.mimeData["text/uri-list"] === `file://${Pins.dir}/${Pins.pins[0].file}\r\n`
                && handle.Drag.dragType === Drag.Automatic && handle.Drag.supportedActions === Qt.CopyAction);
            root.check("they take clicks too", root.masks(root.window("one")) === 2);
            root.kept = {pin: Pins.pins[0]};
            // Moved, with the button still down
            events.mousePress(item, 20, 20, Qt.LeftButton, Qt.NoModifier, 0);
            for (const by of [10, 30, 60])
                events.mouseMove(root.window("one").contentItem, 120 + by, 70 + by, 0, Qt.LeftButton, Qt.NoModifier);
        }],
        ["a drag moves it", () => Pins.dragScreen === "one", () => {
            const pin = root.kept.pin;
            root.check("with the pointer", pin.x === 160 && pin.y === 110);
            Pins.save();
            events.mouseMove(root.window("one").contentItem, 120 + 650, 70 + 60, 0, Qt.LeftButton, Qt.NoModifier);
        }],
        ["onto the other screen", () => Pins.pins.every(p => p.x > 700), () => {
            const pin = root.kept.pin;
            root.check("drawn on both", pin.x === 750 && root.drawn("one", pin).visible && root.drawn("two", pin).visible && root.drawn("two", pin).x === -50);
            events.mouseMove(root.window("one").contentItem, 120 + 900, 70 + 60, 0, Qt.LeftButton, Qt.NoModifier);
            root.check("still moved from the first window when it is all on the other", pin.x === 1000 && !!root.window("one"));
            root.check("nothing is saved meanwhile", !root.saved.some(p => p.file === pin.file && p.x !== 100));
            events.mouseRelease(root.window("one").contentItem, 120 + 900, 70 + 60, Qt.LeftButton, Qt.NoModifier, 0);
        }],
        ["let go: saved", () => Pins.dragScreen === "" && root.saved.some(p => p.x === 1000) && PinWindows.list.length === 1
            && root.chip(root.drawn("two", root.kept.pin), "pinPicture").status === Image.Ready, () => {
            const pin = root.kept.pin;
            root.check("only the window of its screen is left", !!root.window("two"));
            Pins.close(Pins.pins.find(p => p !== pin).pinId);
            const item = root.drawn("two", pin);
            // 1000 is 200 on that screen
            events.mouseWheel(item, 100, 50, Qt.NoButton, Qt.NoModifier, 0, 120, 0);
            root.check("the wheel zooms", Math.abs(pin.zoom - 1.1) < 1e-9);
            root.check("around the pointer", Math.abs(pin.x - 990) < 1e-6 && Math.abs(pin.y - 105) < 1e-6);
            // What a double click calls: QtTest puts so much time between two clicks that they never make one
            item.ownSize(Qt.point(110, 55));
            root.check("its own size again, in the same place", Math.abs(pin.zoom - 1) < 1e-9 && Math.abs(pin.x - 1000) < 1e-6);
            events.mouseWheel(item, 100, 50, Qt.NoButton, Qt.NoModifier, 0, -120, 0);
            root.check("made smaller: the picture isn't read again, which would show", pin.zoom < 1 && root.chip(item, "pinPicture").status === Image.Ready);
            item.ownSize(Qt.point(0, 0));
            Pins.moveTo(pin.pinId, 1000, 110);
            Pins.fromScreenshot(root.home + "/broken", Qt.rect(0, 0, 10, 10), Qt.rect(0, 0, 10, 10));
        }],
        ["a picture that can't be cut out", () => Pins.underway === 0, () => {
            root.check("makes no pin", Pins.pins.length === 1);
            Pins.fromClipboard();
        }],
        ["an empty clipboard", () => Pins.underway === 0, () => {
            root.check("makes no pin and says so", Pins.pins.length === 1 && Toaster.toasts.some(t => t.title === "There is no picture on the clipboard"));
            probe.look("sh", "-c", "cp \"$1\" \"$HOME/clipboard\"; echo done", "sh", Pins.pathOf(Pins.pins[0]));
        }],
        ["a picture on the clipboard", () => probe.out !== "", () => Pins.fromClipboard()],
        ["is pinned", () => Pins.pins.length === 2, () => {
            const [first, second] = Pins.pins;
            root.check("in the middle of a screen", second.x === 250 && second.y === 200);
            Pins.moveTo(second.pinId, first.x + 20, first.y + 20);
            const item = root.drawn("two", first);
            events.mousePress(item, 5, 5, Qt.LeftButton, Qt.NoModifier, 0);
            events.mouseRelease(item, 5, 5, Qt.LeftButton, Qt.NoModifier, 0);
            root.check("a press brings one to the front", Pins.pins[1] === first && Pins.pins.length === 2);
            root.kept = {first, second};
            // Where both are: 20, 20 of the lower one
            const both = root.drawn("two", first);
            root.click(both, Qt.LeftButton);
            root.check("a press where they overlap is for the one on top", Pins.pins[1] === first);
            events.mouseWheel(both, 150, 100, Qt.NoButton, Qt.NoModifier, 0, 120, 0);
            root.check("the wheel too", Math.abs(first.zoom - 1.1) < 1e-9 && second.zoom === 1);
            both.ownSize(Qt.point(150, 100));
            Pins.put("none-50.png", 60, 60, {x: first.x + 100, y: first.y + 100, w: 60, h: 60});
            const third = Pins.pins[2];
            root.click(root.drawn("two", third), Qt.MiddleButton);
            root.check("a middle click closes only that one", Pins.pins.length === 2 && Pins.pins[0] === second && Pins.pins[1] === first);
            root.hover(root.drawn("two", first), 150, 60);
        }],
        ["its buttons", () => root.drawn("two", root.kept.first).barShown, () => {
            const item = root.drawn("two", root.kept.first);
            const fade = root.chip(item, "pinFade");
            root.click(fade, Qt.LeftButton);
            root.check("a step paler", root.kept.first.fade === 0.75);
            events.mouseWheel(fade, 5, 5, Qt.NoButton, Qt.NoModifier, 0, -120, 0);
            root.check("the wheel over it: 5 %, without zooming", root.kept.first.fade === 0.7 && root.kept.first.zoom === 1);
            root.click(root.chip(item, "pinDraw"), Qt.LeftButton);
            root.check("Draw on it asks for the editor, on the pin's screen", root.asked?.pin === root.kept.first && root.asked.screen === "two");
            root.click(root.chip(item, "pinCopy"), Qt.LeftButton);
            probe.look("sh", "-c", "while [ ! -e \"$HOME/copied\" ]; do sleep .02; done; cmp \"$HOME/copied\" \"$1\" && echo same", "sh", Pins.pathOf(root.kept.first));
        }],
        ["copied", () => probe.out !== "", () => {
            root.check("the file itself", probe.out.trim() === "same");
            // The buttons may have gone while the file was awaited
            root.hover(root.drawn("two", root.kept.first), 150, 64);
        }],
        ["its buttons are there", () => root.drawn("two", root.kept.first).barShown && root.chip(root.drawn("two", root.kept.first), "pinThrough"), () => {
            root.click(root.chip(root.drawn("two", root.kept.first), "pinThrough"), Qt.LeftButton);
            root.check("clicks go through: out of the mask, no buttons", root.kept.first.through && root.masks(root.window("two")) === 1 && !root.drawn("two", root.kept.first).barShown);
            const under = root.drawn("two", root.kept.second);
            events.mouseWheel(under, 100, 100, Qt.NoButton, Qt.NoModifier, 0, 120, 0);
            root.check("so does the wheel, to the one under it", root.kept.first.zoom === 1 && Math.abs(root.kept.second.zoom - 1.1) < 1e-9);
            under.ownSize(Qt.point(100, 100));
            root.click(under, Qt.LeftButton);
            root.check("which a press brings to the front", Pins.pins[1] === root.kept.second);
            Pins.toggleHidden();
            root.check("hidden: no window", Pins.hidden && PinWindows.list.length === 0);
            root.check("and how many", Toaster.toasts.some(t => t.message === "2 pinned pictures hidden"));
            Pins.toggleHidden();
            root.check("shown again: clicks are taken again", !Pins.hidden && !root.kept.first.through && root.masks(root.window("two")) === 2);
        }],
        ["in new windows", () => root.window("two")?.backingWindowVisible ?? false, () => {
            root.kept.file = Pins.pathOf(root.kept.second);
            root.kept.secondFile = root.kept.second.file;
            root.kept.first.dragged = true;
            Pins.saveDelay = 1000000; // the list has to be written because of the file, not some time later
            const item = root.drawn("two", root.kept.second);
            // A list that is still on its way to the disk, and names the file: its end isn't the end of the next one
            root.kept.first.fade = 0.65;
            Pins.write();
            events.mouseClick(item, 295, 195, Qt.MiddleButton, Qt.NoModifier, 0);
            root.check("a middle click closes one", Pins.pins.length === 1 && Pins.pins[0] === root.kept.first);
            Pins.write();
            root.check("its file waits for the list without it", Pins.leaving.join() === root.kept.secondFile);
            root.kept.first.fade = 0.7;
            Pins.write();
            root.check("also when that list is replaced before it is on the disk", Pins.leaving.join() === root.kept.secondFile);
            probe.look("sh", "-c", "cd \"$1\"; while [ -e \"$2\" ] || [ -e old.png ] || [ -e far.png ]; do sleep .02; done; cat pins.json", "sh", Pins.dir, root.kept.file);
        }],
        ["its file is removed", () => probe.out !== "", () => {
            const listed = JSON.parse(probe.out).pins.map(p => p.file);
            root.check("not before the list is without it", listed.length === 1 && listed[0] === root.kept.first.file);
            root.kept.dragIt = () => {
                const all = root.window("two").contentItem;
                events.mousePress(all, 210, 120, Qt.LeftButton, Qt.NoModifier, 0);
                for (const by of [10, 30, 60])
                    events.mouseMove(all, 210 + by, 120, 0, Qt.LeftButton, Qt.NoModifier);
            };
            root.kept.dragIt();
        }],
        ["hidden while it is moved", () => Pins.dragScreen === "two", () => {
            Pins.toggleHidden();
            root.check("no window", PinWindows.list.length === 0);
        }],
        ["the move is over", () => Pins.dragScreen === "", () => Pins.toggleHidden()],
        ["shown again", () => root.window("two")?.backingWindowVisible ?? false, () => {
            Pins.moveTo(root.kept.first.pinId, 1000, 110);
            root.kept.dragIt();
        }],
        ["closed while it is moved", () => Pins.dragScreen === "two", () => {
            Pins.saveDelay = 0;
            Pins.closeAll();
        }],
        ["that is over too", () => Pins.dragScreen === "" && root.saved.length === 0, () => {
            root.check("no pins, no windows", PinWindows.list.length === 0);
            Pins.saveDelay = 1000000;
            Pins.fromClipboard();
        }],
        ["one that was never in the list", () => Pins.pins.length === 1, () => {
            const path = Pins.pathOf(Pins.pins[0]);
            Pins.closeAll();
            probe.look("sh", "-c", "while [ -e \"$1\" ]; do sleep .02; done; echo gone", "sh", path);
        }],
        ["its file is removed too", () => probe.out !== "", () => {
            for (let i = 0; i < 20; i++)
                Pins.put(`none-${i}.png`, 10, 10, {x: 0, y: 0, w: 10, h: 10});
            Pins.fromClipboard();
            root.check("a 21st isn't made", Pins.underway === 0 && Toaster.toasts.some(t => t.title === "Too many pinned pictures"));
            Pins.closeAll();
            console.log("PINS DONE " + root.fails);
            Qt.quit();
        }]
    ]

    FileView {
        path: Pins.dir + "/pins.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.saved = JSON.parse(text()).pins
    }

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
