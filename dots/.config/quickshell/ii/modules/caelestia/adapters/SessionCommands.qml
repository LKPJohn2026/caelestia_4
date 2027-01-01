pragma Singleton

// caelestia4 ADAPTER: SessionCommands
// The one way the shell runs a session command (Caelestia's session drawer, the island's session strip, the launcher's
// actions and end-4's Session.poweroff() / reboot(), which the lock screen uses), so a power-off or a restart can update
// the system first: with end-4's updates.updateBeforePowerOff on (Nexus > Updates > Update before shutting down), a
// Shutdown or Restart starts scripts/caelestia4/update-before-power-off.sh as a user unit of its own, which installs
// what needs no password, shows it in a terminal (a countdown to skip or cancel it first) and then powers off or
// restarts, also when the update failed. Everything that isn't a power-off or a restart runs through Caelestia's
// SessionManager (logind over D-Bus) or, for a command it doesn't know, as a process.
// A power-off or restart can be refused: no firmware setup to restart into, a policy, a program that holds an inhibitor.
// So logind is asked first (its Can... methods), before an update starts, and the request's own result is read. Nothing
// closes the windows before logind has accepted it, so a refusal leaves every app as it was, and refused() says why.
// The worker is a unit, not a child of the shell or of the terminal: closing the terminal or restarting the shell can't
// stop an update half way, nor keep the computer from powering off afterwards. A plain `systemctl poweroff` from a
// terminal doesn't come here: the shutdown service (tools/update-at-shutdown-service.sh) updates in that case, and
// skips its own update when this one already ran (the marker in /run/caelestia4-update-at-shutdown).
// Also keeps that service's copy of the option (/var/lib/caelestia4/update-at-shutdown/enabled) in step, because root
// doesn't read files in the home at shutdown.

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import Caelestia.Services
import qs as E4Q // caelestia4: keep (GlobalStates.screenLocked, for a refusal on the lock screen)
import qs.modules.common as E4C // caelestia4: keep (end-4's updates.updateBeforePowerOff)
import "sessioncommands.js" as SC

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/caelestia4/update-before-power-off.sh")
    readonly property string unitName: "caelestia4-update-before-power-off"
    readonly property bool enabled: E4C.Config.ready && (E4C.Config.options.updates.updateBeforePowerOff ?? false)
    // An update before a power-off is under way (its unit is running): a second click doesn't start another one
    readonly property bool updating: workerProc.running
    // The value for the shutdown service's copy: -1 until config.json is read (its defaults would turn it off)
    readonly property int mirrorValue: E4C.Config.ready ? (enabled ? 1 : 0) : -1
    property bool mirrorAgain
    property bool canRestartToFirmware: true // until logind says it can't
    property var heldRefusal: null // { title, reason } of the last refusal while the screen was locked

    // command: an argument list, as session.commands.* hold them. opts.visible false: no terminal (the lock screen);
    // the update still runs, said in a notification
    function exec(command: var, opts: var): void {
        const cmd = SC.toList(command);
        if (cmd.length === 0)
            return;
        const kind = SC.kindOf(cmd);
        if (kind) {
            power(kind, opts, cmd);
            return;
        }
        if (!SessionManager.exec(cmd))
            Quickshell.execDetached(cmd);
    }

    // end-4's Session.poweroff() / reboot() / rebootToFirmware(): "poweroff" or "reboot", and the command to finish
    // with when it isn't the plain one (it counts as that kind whatever it looks like: the firmware restart)
    function power(kind: string, opts: var, command: var): void {
        const given = SC.toList(command);
        const request = {
            kind: kind,
            cmd: given.length > 0 ? given : [kind],
            opts: opts ?? ({}),
            inhibited: false
        };
        if (root.enabled && workerProc.running) {
            // Accepted before: only its update is shown again
            startUpdateThen(request);
            return;
        }
        if (askProc.running || requestProc.running)
            return; // one at a time: a second click while the first is being answered
        askProc.request = request;
        askProc.command = root.askCommand(SC.questions(kind, request.cmd));
        askProc.running = true;
    }

    // busctl prints one line for each question, nothing for one that gets no answer
    function askCommand(methods: var): var {
        return ["sh", "-c", 'for m; do busctl call --timeout=5 org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "$m" 2>/dev/null; done', "sh", ...methods];
    }

    // The request itself. A plain one is SessionManager's own call (interactive: polkit may ask for the password), made
    // with busctl because SessionManager only logs a refusal. logind ends its password question after about 25 s: the
    // prompt closes, the request fails and nothing is powered off then. The time limit here only has to be longer
    function send(request: var): void {
        requestProc.request = request;
        requestProc.ended = false;
        requestProc.command = SC.isPlain(request.cmd) ? ["busctl", "call", "--timeout=120", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", request.kind === "poweroff" ? "PowerOff" : "Reboot", "b", "true"] : request.cmd;
        requestProc.running = true;
    }

    // why: "na", "no", "blocked", or "" when only the request itself failed. That may be a refusal, a password prompt
    // that was closed or one that ran out, and nothing tells them apart for sure: the text fits all three
    function refused(request: var, why: string): void {
        const title = SC.isFirmware(request.cmd) ? Tr.tr("Couldn't restart into the firmware settings") : request.kind === "reboot" ? Tr.tr("Couldn't restart") : Tr.tr("Couldn't shut down");
        const reason = why === "na" ? Tr.tr("This computer doesn't support it") : why === "no" ? Tr.tr("This account isn't allowed to do it") : why === "blocked" ? Tr.tr("Another program is blocking it. Try again once it's done") : Tr.tr("Your apps are still open");
        // Behind the lock a toast or a notification's popup would be gone before anyone sees it
        if (E4Q.GlobalStates.screenLocked)
            root.heldRefusal = {
                title: title,
                reason: reason
            };
        else
            Toaster.toast(title, reason, "error", Toast.Warning);
    }

    // After unlocking: a notification, as it stays in the sidebar's list, and a toast isn't shown over a fullscreen app
    Connections {
        target: E4Q.GlobalStates
        function onScreenLockedChanged(): void {
            const held = root.heldRefusal;
            if (E4Q.GlobalStates.screenLocked || !held)
                return;
            root.heldRefusal = null;
            Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "critical", held.title, held.reason]);
        }
    }

    // Hold to confirm (caelestia.session.holdToConfirm): a button was let go too early. Without a word the tap would
    // look broken. The drawer and the island's strip both say it here
    function showHoldHint(): void {
        Toaster.toast(Tr.tr("Hold to confirm"), Tr.tr("Keep the button or Enter pressed until the ring is full"), "touch_app");
    }

    function startUpdateThen(request: var): void {
        const opts = request.opts;
        if (workerProc.running) {
            // Already updating: show it again instead of starting a second one
            if (opts.visible !== false && !viewProc.running)
                viewProc.running = true;
            return;
        }
        const args = ["systemd-run", "--user", "--wait", "--collect", "--quiet", `--unit=${root.unitName}`, "--description=caelestia_4: update before shutting down", root.script, "run", request.kind];
        if (root.nothingPending())
            args.push("--nothing-pending");
        if (opts.visible === false)
            args.push("--no-countdown");
        args.push("--");
        for (const c of request.cmd)
            args.push(c);
        workerProc.request = request;
        workerProc.command = args;
        workerProc.running = true;
        if (opts.visible !== false)
            viewProc.running = true;
    }

    // The bar's last check, when it is fresh (10 minutes) and found nothing: the worker then powers off without asking
    // the servers again. New commits of caelestia_4 don't count: they never install here
    function nothingPending(): bool {
        const checked = SystemUpdates.checked;
        if (!checked || SystemUpdates.error || SystemUpdates.checking)
            return false;
        const age = Date.now() - new Date(checked).getTime();
        return age >= 0 && age < 10 * 60000 && SystemUpdates.count === 0;
    }

    function writeMirror(): void {
        if (root.mirrorValue < 0)
            return;
        if (mirrorProc.running) {
            root.mirrorAgain = true;
            return;
        }
        mirrorProc.command = ["bash", root.script, "mirror", String(root.mirrorValue)];
        mirrorProc.running = true;
    }

    onMirrorValueChanged: writeMirror()
    Component.onCompleted: writeMirror()

    // For the drawer's button: whether this computer can restart into its firmware setup at all. Shown when there is no
    // answer
    Process {
        running: true
        command: root.askCommand(["CanRebootToFirmwareSetup"])
        stdout: StdioCollector {
            onStreamFinished: {
                const said = SC.verdict(text);
                root.canRestartToFirmware = said !== "na" && said !== "no";
            }
        }
    }

    Process {
        id: askProc

        property var request

        stdout: StdioCollector {
            id: answers
        }
        onExited: {
            const said = SC.verdict(answers.text);
            if (said === "inhibited")
                request.inhibited = true;
            else if (said) {
                root.refused(request, said);
                return;
            }
            if (root.enabled)
                root.startUpdateThen(request);
            else
                root.send(request);
        }
    }

    Process {
        id: requestProc

        property var request
        property bool ended

        onExited: code => {
            ended = true;
            if (code !== 0)
                root.refused(request, request.inhibited ? "blocked" : "");
        }
        onRunningChanged: {
            // It couldn't start at all (no busctl): as before, with no result to read
            if (!running && !ended && !SessionManager.exec(request.cmd))
                Quickshell.execDetached(request.cmd);
        }
    }

    Process {
        id: workerProc

        property var request // what the button asked for

        // systemd-run --wait returns when the worker ends: 0 when it powered off or was cancelled. Else it couldn't be
        // started at all (the unit name taken, no user manager), or logind refused it without a password (another
        // account logged in): the person asked to shut down, so the shell asks logind itself, which can ask them
        onExited: code => {
            if (code !== 0) {
                console.warn("[caelestia4] update before shutting down didn't start or couldn't power off (exit", code + "): powering off without it");
                root.send(workerProc.request);
            }
        }
    }

    Process {
        id: viewProc

        // The default terminal (uwsm -T), as Update everything uses; the script waits for the worker and follows its log
        command: ["uwsm-app", "-T", "--", root.script, "view"]
    }

    Process {
        id: mirrorProc

        onExited: {
            if (root.mirrorAgain) {
                root.mirrorAgain = false;
                root.writeMirror();
            }
        }
    }
}
