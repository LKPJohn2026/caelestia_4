// caelestia4: refused power actions, with the real Session.qml, SessionCommands.qml and session drawer (see run.sh).
// `plan` runs in order: a step's `run` starts it; then the calls of the stand-ins are read every 100 ms until `until`
// is true (or `limit` ms passed), `grace` ms more go by for anything that would still follow, and `then` looks.
// Prints PASS/FAIL lines and "POWER DONE fails=N"
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions as E4F
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.session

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

    readonly property var plans: ({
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
            { name: "on the lock screen", run: () => { GlobalStates.screenLocked = true; root.openApp(); E4F.Session.poweroff(); }, until: t => root.has(t, /^notify-send /), limit: 10000, grace: 300, then: t => {
                root.check(root.has(t, root.powerOffRequest), "power-off on the lock screen: the request is made");
                root.check(root.has(t, /^notify-send /), "power-off on the lock screen, refused after all: a notification says so");
                root.check(app.running, "power-off on the lock screen, refused after all: the open program is still running");
                GlobalStates.screenLocked = false;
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

    FloatingWindow {
        implicitWidth: 400
        implicitHeight: 1200
        visible: true

        Loader {
            id: drawer
            active: Config.ready
            sourceComponent: Content { screenState: screen }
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
                if (!(Config.ready && drawer.item && app.running && app.processId > 0))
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
