// caelestia4: refused power actions, with the real Session.qml, SessionCommands.qml and session drawer (see run.sh).
// `plan` runs in order: a step's `run` starts it; then the calls of the stand-ins are read every 100 ms until `until`
// is true (or `limit` ms passed), `grace` ms more go by for anything that would still follow, and `then` looks.
// Prints PASS/FAIL lines and "POWER DONE fails=N"
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Caelestia
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions as E4F
import qs.modules.common.panels.lock
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.session
import qs.modules.caelestia.utilities.toasts as T
import qs.modules.ii.lock as L

ShellRoot {
    id: root

    readonly property string phase: Quickshell.env("POWER_PHASE")
    property int fails: 0
    property int at: 0
    property bool started: false
    property int waited: 0
    property int graceLeft: -1
    property int toastsSeen: 0
    property int toastsLast: 0
    property int toastsBefore: 0
    property int logFrom: 0

    function check(ok, what) {
        console.log((ok ? "PASS " : "FAIL ") + root.phase + ": " + what);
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
    function firmwareButton() {
        return find(drawer.item, x => x.confirmHold !== undefined && x.icon === "settings_applications");
    }
    // Every call of the stand-ins since the shell started, and those since this step began
    function all() {
        log.reload();
        return log.text();
    }
    function calls() {
        return root.all().substring(root.logFrom);
    }
    function count(text, re) {
        return text.split("\n").filter(l => re.test(l)).length;
    }
    function has(text, re) {
        return text.split("\n").some(l => re.test(l));
    }
    // The open program is the one window the shell knows, as HyprlandData would list it. Started again when an
    // earlier step lost it, so each step is judged alone
    function openApp() {
        HyprlandData.windowList = [{ pid: app.processId }];
        root.logFrom = root.all().length;
        root.toastsBefore = root.toastsSeen;
    }
    function said() {
        return root.toastsSeen > root.toastsBefore;
    }
    function updateFirst(on) {
        Config.options.updates.updateBeforePowerOff = on;
    }

    readonly property var asked: /^busctl .*CanRebootToFirmwareSetup/
    readonly property var firmwareRequest: /^systemctl reboot --firmware-setup/
    readonly property var powerOffRequest: /^busctl call .*Manager PowerOff b true$/
    readonly property var restartRequest: /^busctl call .*Manager Reboot b true$/
    readonly property var updateStarted: /^systemd-run /

    readonly property var notified: /^notify-send /
    readonly property bool lockPhase: phase === "lock" || phase === "guarded"

    // The lock screen: a button's place is asked of the button, so the layout is free to change. Nothing moves the
    // pointer after the click, as a movement gives the keyboard back to the password field by itself
    function lockButton(icon) {
        return find(surface.item, x => x.colBackgroundToggled !== undefined && x.visible && (x.text === icon || x.contentItem?.text === icon));
    }
    function lockAndClick(icon) {
        GlobalStates.screenLocked = true;
        root.openApp();
        root.context.clearText();
        const b = lockButton(icon);
        root.check(b !== null, "the lock screen has the button " + icon);
        if (b)
            events.mouseClick(b, b.width / 2, b.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
    }
    function typed(word) {
        for (const c of word)
            events.keyClickChar(c, Qt.NoModifier, -1);
        const got = root.context.currentText;
        root.context.clearText();
        return got;
    }
    // The real lock screen (LockScreen.qml) and the option that asks for the password before a power button's action.
    // Its PAM is not asked: the step says yes in its place, as tryUnlock() and a right password do together
    function guardedStep(icon, action, what, request) {
        return { name: what, run: () => {
            Config.options.lock.security.requirePasswordToPower = true;
            root.lockAndClick(icon);
            root.check(root.context.targetAction === action, `lock screen, ${what}, password asked first: the button only chooses the action`);
            for (const c of "arch")
                events.keyClickChar(c, Qt.NoModifier, -1);
            root.check(root.context.currentText === "arch" && !root.has(root.calls(), request), `lock screen, ${what}, password asked first: the password is typed, nothing is requested yet`);
            root.context.unlockInProgress = true;
            root.context.unlocked(root.context.targetAction);
        }, until: t => root.has(t, request) && SessionCommands.heldRefusal !== null, limit: 10000, grace: 300, then: t => {
            root.check(root.has(t, request) && SessionCommands.heldRefusal !== null && GlobalStates.screenLocked, `lock screen, ${what}, password asked first: it was asked for and refused, the screen is still locked`);
            root.check(!root.context.unlockInProgress && root.context.currentText === "" && root.context.targetAction === LockContext.ActionEnum.Unlock, `lock screen, ${what}, password asked first: after the refusal the field is empty and takes a password to unlock (in progress ${root.context.unlockInProgress}, ${root.context.currentText.length} characters, action ${root.context.targetAction})`);
            const got = root.typed("next");
            root.check(got === "next", `lock screen, ${what}, password asked first: every key typed after the refusal is in the password field (typed "next", got "${got}")`);
            SessionCommands.heldRefusal = null;
        } };
    }
    function keyStep(icon, what, until) {
        return { name: what, run: () => root.lockAndClick(icon), until: until, limit: 10000, grace: 700, then: t => {
            root.check(until(t), "lock screen, " + what + ": it was asked for");
            const got = root.typed("arch");
            root.check(got === "arch", `lock screen, ${what}: every key typed after it is in the password field (typed "arch", got "${got}")`);
        } };
    }

    // The toasts' texts (run.sh takes them from the code and the translations): four at a time, as many as are shown
    property int toastAt: 0
    readonly property var toastTexts: phase === "toasts" ? JSON.parse(Quickshell.env("POWER_TEXTS")) : []
    function shownToasts() {
        const out = [];
        const look = item => {
            if (item.modelData !== undefined && item.radius !== undefined && !item.modelData.closed)
                out.push(item);
            else
                for (const child of item.children)
                    look(child);
        };
        look(toasts.item);
        return out;
    }
    function cutTexts(item) {
        const out = [];
        const look = i => {
            if (i.truncated === true)
                out.push(i.text);
            for (const child of i.children)
                look(child);
        };
        look(item);
        return out;
    }
    function cutLines(item) {
        const out = [];
        const look = i => {
            if (i.truncated === true)
                out.push(i.lineCount);
            for (const child of i.children)
                look(child);
        };
        look(item);
        return out;
    }
    function inside(item) {
        const look = i => (i.truncated === undefined || (i.mapToItem(item, 0, 0).y >= 0 && i.mapToItem(item, 0, i.height).y <= item.height)) && Array.from(i.children).every(look);
        return look(item);
    }
    function toastPlan() {
        const steps = [];
        for (let i = 0; i < root.toastTexts.length; i += 4) {
            const four = root.toastTexts.slice(i, i + 4);
            steps.push({ name: "toasts", run: () => {
                // What the shell itself said as it started
                for (const item of root.shownToasts())
                    item.modelData.close();
                for (const t of four)
                    Toaster.toast(t.title, t.message, "error", Toast.Warning);
            }, until: () => root.shownToasts().length === four.length, limit: 5000, grace: 300, then: () => {
                const shown = root.shownToasts();
                root.check(shown.length === four.length, `${four[0].lang}: ${four.length} toasts are shown`);
                for (const item of shown) {
                    const cut = root.cutTexts(item);
                    root.check(cut.length === 0 && root.inside(item), `${four[0].lang}: the whole text is there: ${item.modelData.title} / ${item.modelData.message}` + (cut.length ? " -- cut: " + cut.join(" | ") : ""));
                    item.modelData.close();
                }
            } });
        }
        steps.push({ name: "short", run: () => Toaster.toast("Short", "One line", "error", Toast.Warning), until: () => root.shownToasts().length === 1, limit: 5000, grace: 300, then: () => {
            root.shortHeight = root.shownToasts()[0].height;
            root.shownToasts()[0].modelData.close();
        } });
        steps.push({ name: "endless", run: () => Toaster.toast("title ".repeat(400), "word ".repeat(400), "error", Toast.Warning), until: () => root.shownToasts().length === 1, limit: 5000, grace: 300, then: () => {
            const item = root.shownToasts()[0];
            const lines = root.cutLines(item);
            root.check(lines.length === 2 && lines.every(n => n === 3) && item.height > root.shortHeight && root.inside(item), `an endless title and an endless text make the toast higher, and each ends after three lines (lines: ${lines.join(" and ")}; height ${root.shortHeight} -> ${item.height})`);
        } });
        return steps;
    }
    property real shortHeight: 0

    readonly property var plans: ({
        toasts: root.toastPlan(),
        lock: [
            { name: "no button", run: () => {
                GlobalStates.screenLocked = true;
                events.mouseClick(surface.item, 20, 20, Qt.LeftButton, Qt.NoModifier, -1);
            }, grace: 700, then: t => {
                const got = root.typed("arch");
                root.check(got === "arch", `lock screen, a click beside the buttons: the keys are in the password field (got "${got}")`);
            } },
            root.keyStep("dark_mode", "sleep, refused", t => root.has(t, /^loginctl suspend/)),
            root.keyStep("power_settings_new", "power-off, refused", t => root.has(t, root.powerOffRequest)),
            root.keyStep("restart_alt", "restart, refused", t => root.has(t, root.restartRequest)),
            root.keyStep("arrow_right_alt", "a wrong password", t => lockContext.tries > 0 && !lockContext.unlockInProgress)
        ],
        guarded: [
            { name: "no password asked", run: () => {
                root.lockAndClick("dark_mode"); // any click: the pointer is on the toolbar from here on
                for (const c of "ar")
                    events.keyClickChar(c, Qt.NoModifier, -1);
                const b = root.lockButton("power_settings_new");
                events.mouseClick(b, b.width / 2, b.height / 2, Qt.LeftButton, Qt.NoModifier, -1);
            }, until: t => root.has(t, root.powerOffRequest) && SessionCommands.heldRefusal !== null, limit: 10000, grace: 300, then: t => {
                root.check(root.has(t, root.powerOffRequest) && SessionCommands.heldRefusal !== null, "lock screen, power-off with no password asked: it was asked for and refused");
                for (const c of "ch")
                    events.keyClickChar(c, Qt.NoModifier, -1);
                root.check(root.context.currentText === "arch", `lock screen, power-off with no password asked: a refusal leaves what was typed before it (typed "ar", the button, "ch"; got "${root.context.currentText}")`);
                SessionCommands.heldRefusal = null;
            } },
            root.guardedStep("power_settings_new", LockContext.ActionEnum.Poweroff, "power-off", root.powerOffRequest),
            root.guardedStep("restart_alt", LockContext.ActionEnum.Reboot, "restart", root.restartRequest)
        ],
        late: [
            { name: "asked for, then locked", run: () => { root.openApp(); E4F.Session.poweroff(); }, until: t => root.has(t, root.powerOffRequest), limit: 10000, then: t => {
                root.check(root.has(t, root.powerOffRequest) && !root.said(), "power-off, then locked: no answer yet");
                GlobalStates.screenLocked = true;
            } },
            { name: "refused behind the lock", run: () => {}, grace: 2500, then: t => {
                root.check(!root.said() && !root.has(t, root.notified), "power-off, then locked, refused: nothing runs out behind the lock");
                GlobalStates.screenLocked = false;
            } },
            { name: "unlocked", run: () => {}, until: t => root.has(t, root.notified), limit: 3000, grace: 300, then: t => {
                root.check(root.count(t, root.notified) === 1, "power-off, then locked, refused: a notification says so after unlocking");
            } },
            { name: "asked for on the lock screen", run: () => { GlobalStates.screenLocked = true; root.openApp(); E4F.Session.reboot(); }, until: t => root.has(t, root.restartRequest), limit: 10000, then: t => {
                root.check(root.has(t, root.restartRequest) && !root.said(), "restart on the lock screen: no answer yet");
                GlobalStates.screenLocked = false;
            } },
            { name: "refused after unlocking", run: () => {}, until: t => root.said(), limit: 5000, grace: 300, then: t => {
                root.check(root.said() && !root.has(t, root.notified), "restart on the lock screen, refused after unlocking: a toast says so at once");
            } }
        ],
        cannot: [
            { name: "the button", run: () => {}, grace: 1500, then: t => {
                const b = root.firmwareButton();
                root.check(b !== null && !(b.visible && b.enabled), "the drawer's firmware button is hidden or off when this computer has no firmware setup");
            } },
            { name: "firmware", run: () => { root.openApp(); E4F.Session.rebootToFirmware(); }, until: t => root.has(root.all(), root.asked), limit: 3000, grace: 700, then: t => {
                root.check(root.has(root.all(), root.asked), "logind is asked whether it can restart into the firmware setup");
                root.check(app.running, "firmware restart, not possible: the open program is still running");
                root.check(!root.has(t, root.firmwareRequest), "firmware restart, not possible: the restart isn't requested");
                root.check(root.said(), "firmware restart, not possible: a toast says so");
            } },
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, grace: 1000, then: t => {
                root.check(root.has(root.all(), /^busctl .*CanPowerOff/), "logind is asked whether it can power off");
                root.check(app.running, "power-off, not allowed: the open program is still running");
                root.check(root.said(), "power-off, not allowed: a toast says so");
            } },
            { name: "restart", run: () => { root.openApp(); E4F.Session.reboot(); }, grace: 1000, then: t => {
                root.check(root.has(root.all(), /^busctl .*CanReboot( |$)/), "logind is asked whether it can restart");
                root.check(app.running, "restart, not allowed: the open program is still running");
                root.check(root.said(), "restart, not allowed: a toast says so");
            } },
            { name: "the drawer's own command", run: () => { root.openApp(); SessionCommands.exec(["systemctl", "poweroff"]); }, grace: 1000, then: t => {
                root.check(root.said(), "the drawer's Shutdown, not allowed: a toast says so");
                root.check(!root.has(t, root.powerOffRequest), "the drawer's Shutdown, not allowed: it isn't requested");
            } },
            { name: "with the update: firmware", run: () => { root.updateFirst(true); root.openApp(); E4F.Session.rebootToFirmware(); }, until: t => root.said() || root.has(t, root.updateStarted), limit: 8000, grace: 500, then: t => {
                root.check(SessionCommands.enabled, "Update before shutting down is on");
                root.check(!root.has(t, root.updateStarted), "firmware restart, not possible: no update is started for it");
                root.check(root.said(), "firmware restart with the update, not possible: a toast says so");
            } },
            { name: "with the update: the drawer's command", run: () => { root.openApp(); SessionCommands.exec(["systemctl", "reboot"]); }, until: t => root.said() || root.has(t, root.updateStarted), limit: 8000, grace: 500, then: t => {
                root.check(!root.has(t, root.updateStarted), "the drawer's Restart, not allowed: no update is started for it");
                root.check(root.said(), "the drawer's Restart with the update, not allowed: a toast says so");
            } }
        ],
        can: [
            { name: "the button", run: () => {}, grace: 1500, then: t => {
                const b = root.firmwareButton();
                root.check(b !== null && b.visible && b.enabled, "the drawer's firmware button is there when logind says yes");
            } },
            { name: "firmware", run: () => { root.openApp(); E4F.Session.rebootToFirmware(); }, until: t => root.has(t, root.firmwareRequest), limit: 10000, grace: 300, then: t => {
                root.check(root.count(t, root.firmwareRequest) === 1, "firmware restart, possible: systemctl reboot --firmware-setup is run, once");
                root.check(!root.said(), "firmware restart, possible: no toast");
            } },
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, until: t => root.has(t, root.powerOffRequest), limit: 10000, grace: 300, then: t => {
                root.check(root.has(t, root.powerOffRequest), "power-off, possible: it is requested");
                root.check(app.running && !root.said(), "power-off, possible: the shell itself closes nothing, no toast");
            } },
            { name: "the drawer's own command", run: () => { root.openApp(); SessionCommands.exec(["systemctl", "reboot"]); }, until: t => root.has(t, root.restartRequest), limit: 10000, grace: 300, then: t => {
                root.check(root.has(t, root.restartRequest), "the drawer's Restart, possible: it is requested");
            } },
            { name: "with the update", run: () => { root.updateFirst(true); root.openApp(); E4F.Session.rebootToFirmware(); }, until: t => root.has(t, root.updateStarted), limit: 10000, grace: 300, then: t => {
                root.check(root.has(t, /^systemd-run .* run reboot .*--firmware-setup/), "firmware restart with the update: the update runs first and ends with the firmware restart");
            } }
        ],
        denied: [
            { name: "firmware", run: () => { root.openApp(); E4F.Session.rebootToFirmware(); }, until: t => root.has(t, root.firmwareRequest), limit: 10000, grace: 1000, then: t => {
                root.check(root.count(t, root.firmwareRequest) === 1, "firmware restart: the request is made, once");
                root.check(app.running, "firmware restart, refused after all: the open program is still running");
                root.check(root.said(), "firmware restart, refused after all: a toast says so");
            } },
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, until: t => root.said(), limit: 10000, grace: 300, then: t => {
                // It may be a refusal, a password prompt that was closed or one that ran out: the text fits all three
                root.check(Toaster.toasts[0]?.title === "Couldn't shut down" && Toaster.toasts[0]?.message === "Your apps are still open", `power-off, refused after all: the toast blames nobody (${Toaster.toasts[0]?.message})`);
            } },
            { name: "on the lock screen", run: () => { GlobalStates.screenLocked = true; root.openApp(); E4F.Session.reboot(); }, until: t => root.has(t, root.restartRequest), limit: 10000, grace: 1000, then: t => {
                root.check(root.has(t, root.restartRequest), "restart on the lock screen: the request is made");
                root.check(app.running, "restart on the lock screen, refused after all: the open program is still running");
                root.check(!root.said() && !root.has(t, root.notified), "restart on the lock screen, refused after all: nothing runs out behind the lock");
            } },
            { name: "on the lock screen, again", run: () => E4F.Session.poweroff(), until: t => root.has(t, root.powerOffRequest), limit: 10000, grace: 1000, then: t => {
                root.check(!root.said() && !root.has(t, root.notified), "power-off on the lock screen, refused after all: nothing runs out behind the lock");
                GlobalStates.screenLocked = false;
            } },
            { name: "after unlocking", run: () => {}, until: t => root.has(t, root.notified), limit: 3000, grace: 500, then: t => {
                root.check(root.count(t, root.notified) === 1 && root.has(t, /^notify-send .*Couldn't shut down Your apps are still open$/), "after unlocking: one notification says what was refused last");
                GlobalStates.screenLocked = true;
                GlobalStates.screenLocked = false;
            } },
            { name: "the next unlocking", run: () => {}, grace: 1000, then: t => {
                root.check(root.count(t, root.notified) === 1, "the next unlocking says nothing again");
            } }
        ],
        held: [
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, until: t => root.said(), limit: 10000, grace: 300, then: t => {
                root.check(root.has(t, root.powerOffRequest), "power-off: the request is made, a password may overrule the inhibitor");
                root.check(app.running, "power-off, refused: the open program is still running");
                root.check(root.said(), "power-off, refused: a toast says so");
            } }
        ],
        blocked: [
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, until: t => root.said(), limit: 10000, grace: 700, then: t => {
                root.check(!root.has(t, root.powerOffRequest), "power-off, blocked: it isn't requested");
                root.check(app.running, "power-off, blocked: the open program is still running");
                root.check(root.said() && Toaster.toasts.some(x => x.message.startsWith("Another program is blocking it")), "power-off, blocked: a toast says what blocks it");
            } }
        ],
        nobusctl: [
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, grace: 2500, then: t => {
                root.check(!root.has(root.all(), /^busctl /), "busctl can't be found");
                root.check(app.running && !root.said(), "power-off without busctl: the shell itself closes nothing, no toast");
            } }
        ],
        silent: [
            { name: "power off", run: () => { root.openApp(); E4F.Session.poweroff(); }, until: t => root.has(t, root.powerOffRequest), limit: 10000, grace: 300, then: t => {
                const b = root.firmwareButton();
                root.check(b !== null && b.visible && b.enabled, "the drawer's firmware button is there");
                root.check(root.has(t, root.powerOffRequest) && !root.said(), "power-off: requested all the same");
            } }
        ]
    })
    readonly property var plan: plans[phase] ?? []

    function finish() {
        console.log("POWER DONE fails=" + root.fails);
        Qt.quit();
    }

    Process {
        id: app
        command: ["sleep", "600"]
        running: true
    }

    FileView {
        id: log
        path: Quickshell.env("POWER_LOG")
        blockLoading: true
        blockAllReads: true // each look is at the file as it is now, not as the last reload left it
        printErrors: false
    }

    Connections {
        target: Toaster
        function onToastsChanged() {
            const n = Toaster.toasts.length;
            if (n > root.toastsLast)
                root.toastsSeen += n - root.toastsLast;
            root.toastsLast = n;
        }
    }

    ScreenState {
        id: screen
        modelData: Quickshell.screens[0]
    }

    TestEvent { id: events }

    // Phase "guarded": the real lock screen, for what it does once the password was right. Its session lock has no
    // compositor to lock here, and its surface is the window's below
    readonly property LockScreen lockScreen: phase === "guarded" ? realLock.createObject(root) : null
    readonly property LockContext context: lockScreen ? lockScreen.context : lockContext
    Component {
        id: realLock
        LockScreen {
            lockSurface: Item {}
        }
    }

    // Phase "lock": as the lock screen's own (LockScreen.qml), without PAM: a password is always wrong, a moment later
    LockContext {
        id: lockContext
        property int tries: 0
        function tryUnlock() {
            unlockInProgress = true;
            wrong.start();
        }
        onUnlocked: action => {
            if (action === LockContext.ActionEnum.Poweroff)
                E4F.Session.poweroff();
            else if (action === LockContext.ActionEnum.Reboot)
                E4F.Session.reboot();
        }
    }
    Timer {
        id: wrong
        interval: 200
        onTriggered: {
            lockContext.clearText();
            lockContext.unlockInProgress = false;
            lockContext.tries += 1;
        }
    }

    FloatingWindow {
        implicitWidth: root.lockPhase ? 1280 : 400
        implicitHeight: root.lockPhase ? 800 : 1200
        visible: true

        Loader {
            id: drawer
            active: Config.ready && !root.lockPhase
            sourceComponent: Content { screenState: screen }
        }
        Loader {
            id: surface
            anchors.fill: parent
            active: Config.ready && root.lockPhase
            sourceComponent: L.LockSurface { context: root.context }
        }
        Loader {
            id: toasts
            active: root.phase === "toasts" && drawer.item !== null // after it: made first, Caelestia's Config waits for itself
            sourceComponent: T.Toasts {
                width: implicitWidth
                height: implicitHeight
            }
        }
    }

    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            root.waited += interval;
            if (root.at >= root.plan.length) {
                running = false;
                if (root.plan.length === 0)
                    root.check(false, "unknown phase");
                root.finish();
                return;
            }
            const step = root.plan[root.at];
            if (!root.started) {
                // a step starts once the drawer is built and the open program runs (again)
                if (root.waited > 30000) {
                    running = false;
                    root.check(false, step.name + ": the drawer or the open program did not start");
                    root.finish();
                    return;
                }
                if (!app.running)
                    app.running = true;
                if (!(Config.ready && (drawer.item || surface.item) && app.running && app.processId > 0))
                    return;
                step.run();
                root.started = true;
                root.waited = 0;
                root.graceLeft = -1;
                return;
            }
            if (root.graceLeft < 0) {
                if (step.until && !step.until(root.calls()) && root.waited < (step.limit ?? 0))
                    return;
                root.graceLeft = step.grace ?? 0;
            }
            root.graceLeft -= interval;
            if (root.graceLeft > 0)
                return;
            step.then(root.calls());
            root.at += 1;
            root.started = false;
            root.waited = 0;
        }
    }
}
