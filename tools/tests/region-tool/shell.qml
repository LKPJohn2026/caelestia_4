import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.caelestia.regionSelector
import qs.modules.caelestia.shot
import qs.services

// Steps: [what, when, act]. act runs once when() is true; run.sh ends a step that never comes
ShellRoot {
    id: root

    property int fails: 0
    property int step: 0

    TestEvent { id: events }

    RegionSelector { id: selector }

    Process {
        id: probe
        property string out
        stdout: StdioCollector { onStreamFinished: probe.out = text }
        function look(script: string, ...args): void { out = ""; command = ["sh", "-c", script, "sh", ...args]; running = true; }
    }

    function check(what: string, ok: bool): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails++;
    }

    function window(kind: string): var {
        return ToolWindows.list.find(w => w.kind === kind && w.backingWindowVisible) ?? null;
    }

    function all(item: Item, test: var): var {
        const found = test(item) ? [item] : [];
        for (const child of item.children)
            found.push(...root.all(child, test));
        return found;
    }

    function chip(icon: string): var {
        return root.all(root.window("regionSelector").contentItem, i => i.icon === icon && i.clicked !== undefined)[0];
    }

    function click(item: Item): void {
        events.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
    }

    // From (40, 30) to (140, 110): 125 x 100 pixels at (50, 38)
    function select(button: int): void {
        const over = root.window("regionSelector").contentItem;
        events.mousePress(over, 40, 30, button, Qt.NoModifier, 0);
        events.mouseMove(over, 90, 60, 0, button, Qt.NoModifier);
        events.mouseMove(over, 140, 110, 0, button, Qt.NoModifier);
        events.mouseRelease(over, 140, 110, button, Qt.NoModifier, 0);
    }

    readonly property string cut: "-crop 125x100+50+38"
    readonly property var annotation: Config.options.regionSelector.annotation

    readonly property var steps: [
        ["ready", () => Pins.restored && !Pins.waiting, () => selector.screenshot()],
        ["the frozen screen", () => !!root.window("regionSelector"), () => {
            root.select(Qt.LeftButton);
            root.check("left button: gone", !GlobalStates.regionSelectorOpen);
            probe.look("while [ ! -e \"$HOME/copied\" ]; do sleep .02; done; cat \"$HOME/cut\"; rm \"$HOME/cut\"");
        }],
        ["copied", () => probe.out !== "", () => {
            root.check("the selection, in the picture's pixels", probe.out.trim() === root.cut);
            selector.screenshot();
        }],
        ["again", () => !!root.window("regionSelector"), () => {
            events.keyClick(Qt.Key_P, Qt.NoModifier, 0);
            root.check("P picks Pin", root.chip("push_pin").checked && !root.chip("screenshot_region").checked);
            root.select(Qt.LeftButton);
            root.check("gone", !GlobalStates.regionSelectorOpen);
        }],
        ["pinned", () => Pins.pins.length === 1, () => {
            const pin = Pins.pins[0];
            root.check("exactly where it was, on whole pixels", pin.x === 40 && pin.y === 38 / 1.25 && pin.w === 100 && pin.h === 80 && pin.pxW === 125);
            probe.look("cat \"$HOME/cut\"; rm \"$HOME/cut\"");
        }],
        ["cut out", () => probe.out !== "", () => {
            root.check("the same part", probe.out.trim() === root.cut);
            root.check("drawing in place is the default", root.annotation.inPlace && !root.annotation.useSatty);
            selector.screenshot();
        }],
        ["to draw on it", () => !!root.window("regionSelector"), () => {
            root.select(Qt.RightButton);
            root.check("right button: it waits for the editor", GlobalStates.regionSelectorOpen && !root.window("shot"));
        }],
        ["the editor is there, and only then the selector goes", () => !!root.window("shot") && !GlobalStates.regionSelectorOpen, () => {
            const stage = root.all(root.window("shot").contentItem, i => i.objectName === "shot-stage")[0];
            root.check("on the selection", stage.crop.x === 50 && stage.crop.y === 38 && stage.crop.w === 125 && stage.crop.h === 100 && stage.x === 40 && stage.y === 38 / 1.25);
            selector.screenshot();
        }],
        ["another screenshot meanwhile", () => !!root.window("regionSelector"), () => {
            root.select(Qt.RightButton);
            root.check("one drawing at a time", !GlobalStates.regionSelectorOpen && ToolWindows.list.filter(w => w.kind === "shot").length === 1);
            root.all(root.window("shot").contentItem, i => i.objectName === "shot-content")[0].leave();
            root.check("closed", ToolWindows.list.length === 0);
            selector.screenshot();
        }],
        ["with the chip", () => !!root.window("regionSelector"), () => {
            root.click(root.chip("draw"));
            root.check("Draw is picked", root.chip("draw").checked && !root.chip("screenshot_region").checked);
            root.select(Qt.LeftButton);
        }],
        ["the left button draws too", () => !!root.window("shot") && !GlobalStates.regionSelectorOpen, () => {
            root.all(root.window("shot").contentItem, i => i.objectName === "shot-content")[0].leave();
            Pins.drawRequested(Pins.pins[0], Quickshell.screens[0]);
        }],
        ["on a pin", () => !!root.window("shot"), () => {
            const stage = root.all(root.window("shot").contentItem, i => i.objectName === "shot-stage")[0];
            root.check("where the pin is, in its size", stage.x === 40 && stage.y === 38 / 1.25 && Math.abs(stage.scale - 0.8) < 1e-9 && stage.source.toString().endsWith(Pins.pins[0].file));
            root.all(root.window("shot").contentItem, i => i.objectName === "shot-content")[0].leave();
            root.annotation.useSatty = false;
            root.annotation.inPlace = false;
            selector.screenshot();
        }],
        ["switched off", () => !!root.window("regionSelector"), () => {
            root.select(Qt.RightButton);
            root.check("right button: gone at once", !GlobalStates.regionSelectorOpen);
            probe.look("while [ ! -e \"$HOME/swappy\" ]; do sleep .02; done; cat \"$HOME/swappy\"");
        }],
        ["Swappy has it", () => probe.out !== "", () => {
            root.check("from its input", probe.out.trim() === "-f -" && !root.window("shot"));
            console.log("REGION DONE " + root.fails);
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
