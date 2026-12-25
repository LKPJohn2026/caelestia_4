// caelestia4: Hold to confirm, pressed for real offscreen (see run.sh). `plan` runs in order: a step starts when its
// `wait` is true. Prints PASS/FAIL lines and "HOLD DONE fails=N"
import QtQuick
import QtTest
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.session
import qs.modules.end4pc.bar as B

ShellRoot {
    id: root

    readonly property int never: 3600000 // a hold that must not fill while the test looks
    readonly property int quick: 5
    property int fails: 0
    property int at: 0
    property int confirms: 0
    property int shorts: 0
    property int closed: 0

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function find(item, test) {
        if (test(item))
            return item;
        for (const child of item.children) {
            const f = find(child, test);
            if (f)
                return f;
        }
        return null;
    }
    function button(icon) {
        return find(drawer.item, x => x.confirmHold !== undefined && x.icon === icon);
    }
    function entry(icon) {
        return find(strip, x => x.modelData !== undefined && x.modelData?.icon === icon);
    }
    function hold(item) {
        return find(item, x => x.objectName === "hold");
    }
    function press(item) {
        events.mouseMove(item, item.width / 2, item.height / 2, -1, Qt.NoButton, Qt.NoModifier);
        events.mousePress(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
    }
    function release(item) {
        events.mouseRelease(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
    }
    function click(item) {
        press(item);
        release(item);
    }
    // Opens the drawer afresh, every hold taking `ms`, and forgets what ran before
    function open(ms) {
        screen.session = true;
        for (const icon of ["logout", "power_settings_new", "cached", "settings_applications"])
            hold(button(icon)).holdMs = ms;
        for (const icon of ["restart_alt", "power_settings_new"])
            hold(entry(icon)).holdMs = ms;
        SessionCommands.calls = [];
        SessionCommands.hints = 0;
        root.closed = 0;
    }
    function ran() {
        return SessionCommands.calls.join(", ");
    }
    function setOption(on) {
        Config.options.caelestia.session.holdToConfirm = on;
    }

    TestEvent { id: events }

    ScreenState {
        id: screen
        modelData: Quickshell.screens[0]
    }

    Item {
        id: host
        function sessionDone() { root.closed += 1; }
    }

    FloatingWindow {
        id: win
        implicitWidth: 400
        implicitHeight: 1200
        visible: true

        HoldToConfirm {
            id: alone
            needed: true
            onConfirmed: root.confirms += 1
            onTooShort: root.shorts += 1
        }

        Loader {
            id: drawer
            active: Config.ready
            sourceComponent: Content { screenState: screen }
        }

        Item {
            id: strip
            x: 200
            width: 164
            height: 40
            Loader {
                anchors.fill: parent
                active: Config.ready
                sourceComponent: B.DiSession { di: host }
            }
        }
    }

    property var plan: [
        { name: "the logic: a full hold", wait: () => Config.ready && drawer.item && root.entry("restart_alt"), run: () => {
            root.check(Config.options.caelestia.session.holdToConfirm === false, "the option is off by default");
            root.check(alone.holdMs === 800, "a hold takes 800 ms");
            alone.holdMs = root.quick;
            alone.holding = true;
        } },
        { name: "the logic: confirmed", wait: () => root.confirms > 0, run: () => {
            root.check(root.confirms === 1 && root.shorts === 0 && alone.progress === 0, "a full hold confirms, and the ring is empty again");
            // the press goes on: nothing may start again (progress would be under way at once)
            alone.holdMs = root.never;
            alone.holdingChanged();
            root.check(alone.progress === 0 && alone.spent, "the rest of that press does nothing");
            alone.holding = false;
            root.check(root.confirms === 1 && root.shorts === 0, "letting go after it was confirmed is not too short");
            alone.holding = true;
        } },
        { name: "the logic: let go early", wait: () => alone.progress > 0, run: () => {
            alone.holding = false;
            root.check(root.shorts === 1 && root.confirms === 1 && alone.progress === 0, "let go early: too short, not confirmed, the ring empties");
            alone.holding = true;
            alone.cancel();
            root.check(root.shorts === 1 && root.confirms === 1 && alone.progress === 0 && alone.spent, "cancel() ends the press without a word");
            alone.holding = false;
            root.check(root.shorts === 1, "and letting go of a cancelled press isn't too short either");
            alone.holding = true;
            alone.visible = false;
            alone.holding = false;
            alone.visible = true;
            root.check(root.shorts === 1 && root.confirms === 1, "hidden while pressed: cancelled");
            alone.needed = false;
            alone.holdMs = 0;
            alone.holding = true;
            alone.holding = false;
            root.check(root.shorts === 1 && root.confirms === 1, "not needed: nothing happens");
            alone.needed = true;
            alone.holdMs = root.quick;
            alone.holding = true;
        } },
        { name: "the logic: again", wait: () => root.confirms > 1, run: () => {
            alone.holding = false;
            root.check(root.confirms === 2 && root.shorts === 1, "a later press confirms again");
        } },

        // the drawer, with the option off: as before
        { name: "off", run: () => {
            root.open(root.never);
            root.click(root.button("power_settings_new"));
            root.check(root.ran() === "systemctl poweroff" || root.ran() === "poweroff", "off: a click shuts down at once: " + root.ran());
            root.check(!screen.session, "off: and closes the drawer");
            root.open(root.never);
            root.button("logout").forceActiveFocus();
            events.keyClick(Qt.Key_Return, Qt.NoModifier, -1);
            root.check(SessionCommands.calls.length === 1, "off: Enter on Log out runs it at once: " + root.ran());
            root.open(root.never);
            root.click(root.entry("power_settings_new"));
            root.check(SessionCommands.calls.length === 1 && root.closed === 1, "off: a click in the island's strip runs at once: " + root.ran());
        } },

        // the drawer, with the option on
        { name: "on: clicks", run: () => {
            root.setOption(true);
            for (const icon of ["logout", "power_settings_new", "cached", "settings_applications"]) {
                root.open(root.never);
                root.click(root.button(icon));
                root.check(root.ran() === "" && screen.session, "on: a click on " + icon + " runs nothing");
                root.check(SessionCommands.hints === 1, "on: and says to hold it");
            }
            for (const [icon, what] of [["lock", "lock"], ["dark_mode", "suspend"], ["browse_activity", "taskManager"]]) {
                root.open(root.never);
                root.click(root.button(icon));
                root.check(root.ran() === what && SessionCommands.hints === 0, "on: " + what + " still runs at once");
            }
            root.open(root.never);
            root.click(root.button("downloading"));
            root.check(SessionCommands.calls.length === 1, "on: hibernate still runs at once: " + root.ran());

            root.open(root.never);
            const b = root.button("power_settings_new");
            root.press(b);
            root.check(root.hold(b).holding, "on: pressing starts the hold");
            events.mouseMove(b, -60, 10, -1, Qt.LeftButton, Qt.NoModifier);
            root.check(!root.hold(b).holding && root.hold(b).progress === 0, "on: dragged off the button: cancelled");
            events.mouseRelease(b, -60, 10, Qt.LeftButton, Qt.NoModifier, -1);
            root.check(root.ran() === "" && SessionCommands.hints === 0, "on: let go outside: nothing runs, no hint");

            root.open(root.quick);
            root.press(b);
        } },
        { name: "on: a full press", wait: () => SessionCommands.calls.length > 0, run: () => {
            const b = root.button("power_settings_new");
            root.release(b);
            root.check(SessionCommands.calls.length === 1 && SessionCommands.hints === 0 && !screen.session,
                "on: held until full: shuts down once, the drawer closes, the click after it counts for nothing");

            // keys
            root.open(root.never);
            const l = root.button("logout");
            l.forceActiveFocus();
            events.keyPress(Qt.Key_Return, Qt.NoModifier, -1);
            root.check(l.keyHeld && root.hold(l).holding && root.ran() === "", "on: Enter down starts the hold");
            for (let i = 0; i < 5; i++) {
                l.confirmKey(Qt.Key_Return, true, false);
                l.confirmKey(Qt.Key_Return, true, true);
            }
            root.check(l.keyHeld && root.hold(l).holding && SessionCommands.hints === 0, "on: the repeats of a held key neither end nor restart it");
            events.keyRelease(Qt.Key_Return, Qt.NoModifier, -1);
            root.check(!l.keyHeld && root.ran() === "" && SessionCommands.hints === 1, "on: Enter let go early: nothing runs, the hint shows");

            events.keyPress(Qt.Key_Enter, Qt.NoModifier, -1);
            root.button("power_settings_new").forceActiveFocus();
            root.check(!l.keyHeld && !root.hold(l).holding && SessionCommands.hints === 1, "on: the focus moves on: cancelled without a hint");
            events.keyRelease(Qt.Key_Enter, Qt.NoModifier, -1);
            root.check(root.ran() === "" && SessionCommands.hints === 1, "on: and the key let go on the next button does nothing");

            l.forceActiveFocus();
            events.keyPress(Qt.Key_Return, Qt.NoModifier, -1);
            screen.session = false;
            root.check(!l.keyHeld && root.hold(l).progress === 0 && SessionCommands.hints === 1, "on: the drawer closes meanwhile: cancelled");
            events.keyRelease(Qt.Key_Return, Qt.NoModifier, -1);

            root.button("lock").forceActiveFocus();
            events.keyClick(Qt.Key_Return, Qt.NoModifier, -1);
            root.check(root.ran() === "lock", "on: Enter on Lock runs it at once");
            root.open(root.never);
            root.button("lock").confirmKey(Qt.Key_Return, true, true);
            root.check(root.ran() === "", "the repeats of an Enter that was down already start nothing");

            root.open(root.quick);
            l.forceActiveFocus();
            events.keyPress(Qt.Key_Return, Qt.NoModifier, -1);
        } },
        { name: "on: a full Enter", wait: () => SessionCommands.calls.length > 0, run: () => {
            const l = root.button("logout");
            l.confirmKey(Qt.Key_Return, true, true);
            events.keyRelease(Qt.Key_Return, Qt.NoModifier, -1);
            root.check(SessionCommands.calls.length === 1 && SessionCommands.hints === 0, "on: Enter held until full logs out once: " + root.ran());

            // the island's strip
            for (const icon of ["restart_alt", "power_settings_new"]) {
                root.open(root.never);
                root.click(root.entry(icon));
                root.check(root.ran() === "" && root.closed === 0 && SessionCommands.hints === 1, "the island, on: a click on " + icon + " runs nothing and says to hold it");
            }
            root.open(root.never);
            root.click(root.entry("lock"));
            root.check(root.ran() === "lock" && root.closed === 1, "the island, on: Lock runs at once");
            root.open(root.never);
            root.click(root.entry("dark_mode"));
            root.check(root.ran() === "suspend", "the island, on: Sleep runs at once");
            root.open(root.quick);
            root.press(root.entry("restart_alt"));
        } },
        { name: "on: the island, held", wait: () => SessionCommands.calls.length > 0, run: () => {
            root.release(root.entry("restart_alt"));
            root.check(SessionCommands.calls.length === 1 && /reboot/.test(root.ran()) && root.closed === 1, "the island, on: Reboot held until full runs once: " + root.ran());
            console.log("HOLD DONE fails=" + root.fails);
            Qt.exit(root.fails > 0 ? 1 : 0);
        } }
    ]

    // Not repeating: the made-up key and mouse events let other events through, so a timer that repeats would now and then
    // start the next step in the middle of this one
    Timer {
        id: next
        interval: 10
        running: true
        onTriggered: {
            const step = root.plan[root.at];
            try {
                if (step && (!step.wait || step.wait())) {
                    root.at += 1;
                    console.log("AT " + step.name);
                    step.run();
                }
            } finally {
                next.start();
            }
        }
    }
}
