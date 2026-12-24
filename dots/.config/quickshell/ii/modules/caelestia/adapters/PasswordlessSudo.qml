pragma Singleton

// caelestia4 ADAPTER: PasswordlessSudo
// sudo without a password for a while (15 minutes, 1 hour, 4 hours, until restart): what the bar's red icon, the quick
// toggle and Nexus > Updates show and start. The root side is one helper (tools/passwordless-sudo, installed by
// tools/passwordless-sudo-setup.sh): it writes the sudo rule and ends it by itself. Nothing here decides how long a grant
// lasts or whether it is on; this reads the helper's state file and says what it says.
//   Turning on goes through pkexec, which asks for the password in the shell's own dialog, every time. Turning off asks
// nothing: the grant itself lets sudo run the helper.
//   The state file is watched, so a grant started or ended elsewhere (a terminal, the end of its time) shows at once.
// Nothing runs while it is off; while a timed one is on, one timer, for the time left and its end.
//   SystemUpdates is only named inside functions: it reads this file while it is being made, and the other way round the
// two would make each other without end.

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.services as E4 // caelestia4: keep (Translation: times and lengths of time in the chosen language)

Singleton {
    id: root

    readonly property string helper: "/usr/local/lib/caelestia4/passwordless-sudo"
    readonly property string stamp: "/usr/local/lib/caelestia4/passwordless-sudo.stamp"
    readonly property string stateDir: "/run/caelestia4-sudo"

    // The one-time setup. installed: its stamp is there, of any version. outdated: from another version of this clone, once
    // asked for (checkSetup)
    property bool installed
    property bool outdated
    property bool setupChecked

    // The grant, as last read. A state that isn't whole counts as none
    property var grant: null
    property real now: Date.now()
    readonly property bool active: grant !== null && (grant.until === 0 || grant.until * 1000 > now)
    // Epoch seconds; until 0: until restart (and while off)
    readonly property real until: active ? grant.until : 0
    readonly property real since: active ? grant.since : 0
    readonly property real msLeft: active && until > 0 ? until * 1000 - now : 0

    // For the bar: "14 min", "3 h", rounded up so that it never says less than is left; empty until restart and while off
    readonly property string remaining: {
        if (msLeft <= 0)
            return "";
        const mins = Math.ceil(msLeft / 60000);
        return E4.Translation.duration(mins < 60 ? mins * 60 : Math.ceil(mins / 60) * 3600, 1);
    }
    readonly property string untilText: !active ? "" : until === 0 ? Tr.tr("Until restart") : Tr.tr("Until %1").arg(E4.Translation.formatTime(new Date(until * 1000)))

    readonly property bool busy: starting || stopping
    property bool starting
    property bool stopping

    readonly property list<string> choices: ["900", "3600", "14400", "restart"]

    property string uid
    // The id of the grant the last toast was about, empty for none
    property string told

    function choiceLabel(choice: string): string {
        return choice === "restart" ? Tr.tr("Until restart") : E4.Translation.duration(Number(choice), 1);
    }

    function turnOn(choice: string): void {
        if (busy || !choices.includes(choice))
            return;
        starting = true;
        onProc.command = ["pkexec", helper, "on", choice];
        onProc.running = true;
    }

    function turnOff(): void {
        if (busy)
            return;
        stopping = true;
        offProc.running = true;
    }

    // The setup's own word on its version (needs no root), and a fresh look at both files: a folder that wasn't there when
    // the shell started isn't watched
    function checkSetup(): void {
        look();
        const clone = SystemUpdates.caelestia4.path;
        if (clone && !setupProc.running) {
            setupProc.command = ["bash", `${clone}/tools/passwordless-sudo-setup.sh`, "status"];
            setupProc.running = true;
        }
    }

    // In a terminal: sudo asks for the password there
    function setUp(on: bool): void {
        const clone = SystemUpdates.caelestia4.path;
        if (clone)
            SystemUpdates.runInTerminal(`sudo '${clone}/tools/passwordless-sudo-setup.sh' ${on ? "enable" : "disable"}`);
    }

    function look(): void {
        stampFile.reload();
        if (uid)
            stateFile.reload();
    }

    // The state file, now: for right after the helper ran, before the watch has told
    function readNow(): void {
        if (!uid)
            return;
        stateFile.reload();
        stateFile.waitForJob();
    }

    // One JSON line from the helper: {"id": "...", "since": EPOCH, "until": EPOCH}
    function parse(text: string): var {
        try {
            const s = JSON.parse(text);
            const time = t => Number.isSafeInteger(t) && t >= 0;
            if (s && typeof s.id === "string" && s.id && time(s.since) && time(s.until) && (s.until === 0 || s.until > s.since))
                return {
                    id: s.id,
                    since: s.since,
                    until: s.until
                };
        } catch (e) {}
        return null;
    }

    function take(next: var): void {
        now = Date.now();
        grant = next;
        tell();
    }

    // A toast for every grant that starts or ends, whoever did it. Not while the helper is at it: another time chosen while
    // one is on takes the old grant out first, which is no end
    function tell(): void {
        if (starting)
            return;
        const id = active ? grant.id : "";
        if (id === told)
            return;
        told = id;
        if (id)
            Toaster.toast(Tr.tr("Passwordless sudo is on"), untilText, "lock_open", Toast.Warning);
        else
            Toaster.toast(Tr.tr("Passwordless sudo is off"), Tr.tr("sudo asks for your password again"), "lock");
    }

    // (The end of its time. Later, as what the toast says isn't worked out yet when this comes)
    onActiveChanged: Qt.callLater(root.tell)

    // Set up while the shell runs: the state's folder is new, and only watched from now on
    onInstalledChanged: {
        if (installed && uid)
            stateFile.reload();
    }

    // No way to turn it on from here: that is the user's, with the password
    IpcHandler {
        function isActive(): bool {
            root.now = Date.now();
            return root.active;
        }

        function disable(): void {
            root.turnOff();
        }

        target: "passwordlessSudo"
    }

    // Runs only while a timed grant is on, to the next change of what is shown: the next whole minute left, or the end. (So
    // it is at most a minute late after a suspend, and the helper takes the file away by the clock anyway)
    Timer {
        interval: Math.max(50, Math.min(root.msLeft, root.msLeft % 60000 || 60000))
        repeat: true
        running: root.msLeft > 0
        onTriggered: root.now = Date.now()
    }

    Process {
        running: true
        command: ["id", "-u"]
        stdout: StdioCollector {
            onStreamFinished: root.uid = /^\d+$/.test(text.trim()) ? text.trim() : ""
        }
    }

    // The folder is there from boot once set up, the file only while a grant is on: the folder is watched too, so it is
    // seen when it comes
    FileView {
        id: stateFile

        path: root.uid ? `${root.stateDir}/state-${root.uid}` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.take(root.parse(text()))
        onLoadFailed: root.take(null)
    }

    FileView {
        id: stampFile

        path: root.stamp
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.installed = true
        onLoadFailed: {
            root.installed = false;
            root.outdated = false;
        }
    }

    Process {
        id: onProc

        onRunningChanged: {
            if (!running) // (after onExited, and also where it couldn't start at all)
                Qt.callLater(() => root.starting = false);
        }
        stderr: StdioCollector {}
        onExited: code => {
            root.readNow();
            root.starting = false;
            root.tell();
            if (code === 0 || code === 126) // 126: the dialog was dismissed
                return;
            const why = code === 3 ? Tr.tr("This account isn't allowed to run everything with sudo, so it can't turn this on") : code === 4 ? Tr.tr("Another sudo rule on this computer still asks for the password") : code === 127 ? Tr.tr("The password wasn't accepted, or the password dialog couldn't open") : Tr.tr("Failed (exit code %1)").arg(code);
            Toaster.toast(Tr.tr("Couldn't turn on passwordless sudo"), why, "error", Toast.Error);
        }
    }

    Process {
        id: offProc

        onRunningChanged: {
            if (!running)
                Qt.callLater(() => root.stopping = false);
        }
        command: ["sudo", "-n", root.helper, "off"]
        stderr: StdioCollector {}
        onExited: code => {
            root.readNow();
            root.stopping = false;
            // It may just have ended by itself: then sudo refuses, and nothing is wrong
            if (code !== 0 && root.active)
                Toaster.toast(Tr.tr("Couldn't turn off passwordless sudo"), Tr.tr("Run this in a terminal: %1").arg(`sudo ${root.helper} off`), "error", Toast.Error);
        }
    }

    Process {
        id: setupProc

        stdout: StdioCollector {
            id: setupOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            root.outdated = code === 0 && setupOut.text.trim() === "outdated";
            root.setupChecked = true;
        }
    }
}
