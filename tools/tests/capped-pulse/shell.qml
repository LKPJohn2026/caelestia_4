// caelestia4: CappedPulse (modules/caelestia/components) and RedrawWatch's list of running animations
// (services/RedrawWatch.qml), both the real files, offscreen with short limits: the pulse runs only while active and
// visible, stops at its limit with the target dimmed, starts again on reset(), is back at opacity 1 when no longer
// active (at once, or at the end of its cycle with alwaysRunToEnd), and reports itself to RedrawWatch only while it
// runs (also when destroyed running); RedrawWatch names what runs. Prints PASS/FAIL lines and "PULSE DONE fails=N".
// Run by run.sh
import QtQuick
import Quickshell
import qs.services
import qs.modules.caelestia.components

ShellRoot {
    id: root

    property int fails: 0
    property int step: 0

    function check(ok, what): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }
    function count(name): int {
        return RedrawWatch.animations[name] ?? 0;
    }

    // under a parent: a parentless item turns invisible for good once its visible is set
    property Item holder: Item {
        Item {
            id: icon
        }
        Item {
            id: icon2
        }
    }
    readonly property Item icon: icon
    readonly property Item icon2: icon2

    property CappedPulse pulse: CappedPulse {
        target: root.icon
        name: "test pulse"
        limit: 600
        fadeOut.to: 0.35
        fadeOut.duration: 40
        fadeIn.duration: 40
    }

    // alwaysRunToEnd, as the Bluetooth one: a long cycle so a stop lands mid-cycle
    property CappedPulse pulse2: CappedPulse {
        target: root.icon2
        name: "test pulse 2"
        limit: 5000
        alwaysRunToEnd: true
        fadeOut.from: 1
        fadeOut.to: 0
        fadeOut.duration: 300
        fadeIn.from: 0
        fadeIn.to: 1
        fadeIn.duration: 300
    }

    property Component dynamic: Component {
        CappedPulse {
            target: root.icon
            name: "test pulse"
            fadeOut.duration: 40
            fadeIn.duration: 40
        }
    }
    property var made: null

    // each step checks what the last one set up, then sets up the next; 100 ms apart unless it says otherwise
    property var steps: [
        () => {
            check(!pulse.running && pulse.target.opacity === 1 && count("test pulse") === 0, "inactive: no pulse, opacity 1, nothing reported");
            pulse.active = true;
        },
        () => {
            check(pulse.running && !pulse.expired, "active: pulses");
            check(count("test pulse") === 1, "active: RedrawWatch lists it");
            check(RedrawWatch.runningNow() === "; running now: test pulse", "RedrawWatch names it: " + RedrawWatch.runningNow());
            root.icon.visible = false;
        },
        () => {
            check(!pulse.running && root.icon.opacity === 1, "hidden: no pulse, opacity 1");
            check(count("test pulse") === 0, "hidden: not listed");
            root.icon.visible = true;
        },
        () => {
            check(pulse.running, "visible again: pulses");
            return 700; // past the 600 ms limit
        },
        () => {
            check(pulse.expired && !pulse.running, "the limit stops it");
            check(Math.abs(root.icon.opacity - 0.5) < 0.001, "stopped by the limit: dimmed (" + root.icon.opacity + ")");
            check(count("test pulse") === 0 && RedrawWatch.runningNow() === "", "stopped by the limit: not listed");
            pulse.reset();
        },
        () => {
            check(pulse.running && !pulse.expired, "reset() (a new state): pulses again");
            pulse.active = false;
        },
        () => {
            check(!pulse.running && root.icon.opacity === 1 && !pulse.expired, "no longer active: stopped at opacity 1");
            pulse.active = true;
            return 700;
        },
        () => {
            check(pulse.expired, "active again: limited again");
            pulse.active = false;
        },
        () => {
            check(root.icon.opacity === 1 && !pulse.expired, "inactive after the limit: opacity 1, limit cleared");
            pulse2.active = true;
            return 150; // mid fade-out
        },
        () => {
            check(pulse2.running && root.icon2.opacity < 0.9, "alwaysRunToEnd: pulsing (" + root.icon2.opacity.toFixed(2) + ")");
            pulse2.active = false;
        },
        () => {
            check(pulse2.running, "alwaysRunToEnd: finishes its cycle after active turns false (" + root.icon2.opacity.toFixed(2) + ")");
            return 700;
        },
        () => {
            check(!pulse2.running && root.icon2.opacity === 1, "alwaysRunToEnd: then stops at opacity 1");
            check(count("test pulse 2") === 0, "alwaysRunToEnd: not listed once stopped");
            pulse2.limit = 450; // mid fade-in (300 ms out, then 300 ms in)
            pulse2.active = true;
            return 300;
        },
        () => {
            check(pulse2.running && !pulse2.expired, "alwaysRunToEnd with a limit: pulsing");
            return 600;
        },
        () => {
            check(pulse2.expired && !pulse2.running, "alwaysRunToEnd with a limit: stopped after its cycle");
            check(Math.abs(root.icon2.opacity - 0.5) < 0.001, "alwaysRunToEnd with a limit: then dimmed (" + root.icon2.opacity + ")");
            pulse2.active = false;
        },
        () => {
            check(root.icon2.opacity === 1, "alwaysRunToEnd, no longer active: opacity 1");
            pulse.active = true;
            root.made = root.dynamic.createObject(root, { active: true });
        },
        () => {
            check(count("test pulse") === 2 && RedrawWatch.runningNow() === "; running now: test pulse (x2)", "two of a name: counted (" + RedrawWatch.runningNow() + ")");
            root.made.destroy();
        },
        () => {
            check(count("test pulse") === 1, "destroyed while running: no longer counted");
            pulse.active = false;
        },
        () => {
            check(count("test pulse") === 0 && Object.keys(RedrawWatch.animations).length === 0, "all stopped: the list is empty");
        }
    ]

    Timer {
        id: ticker

        interval: 100
        running: true
        onTriggered: {
            const wait = root.steps[root.step]();
            root.step += 1;
            if (root.step >= root.steps.length) {
                console.log("PULSE DONE fails=" + root.fails);
                Qt.quit();
                return;
            }
            ticker.interval = wait || 100;
            ticker.start();
        }
    }
}
