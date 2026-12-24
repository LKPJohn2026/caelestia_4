import QtQuick
import Quickshell
import Caelestia4.Native
import qs
import qs.services
import qs.modules.common

ShellRoot {
    id: root

    readonly property var service: BluetoothReceiveService
    readonly property string phone: "02:00:00:00:00:01"
    readonly property string stranger: "02:00:00:00:00:02"
    readonly property string hostile: "<b>x</b> %2 __a__ my_photo[1](www.example.org)\n\u202egpj.exe"
    readonly property string flag: Quickshell.env("HOME") + "/hyprlock"
    property int shown: 0
    property int probes: 0

    // As BlueZ reports it: a stranger's device is paired, but not bonded, while it is connected.
    function devices(phoneBonded: bool, strangerBonded: bool): void {
        Bluetooth.devices.values = [
            {address: phone.toLowerCase(), paired: true, bonded: phoneBonded, deviceName: "<i>Phone</i>"},
            {address: stranger, paired: true, bonded: strangerBonded, deviceName: ""}
        ];
    }

    function receive(token: string, name: string, size: int, sized: bool): void {
        BluetoothReceiver.transfers = [{id: token, incoming: true, name, device: phone, size, sized, transferred: size, status: "complete", error: ""}];
        BluetoothReceiver.received(token, name, `/srv/${token}/${name}`, phone);
    }

    function hyprlock(up: bool): void {
        Quickshell.execDetached([up ? "touch" : "rm", flag]);
    }

    Connections {
        target: root.service
        function onActiveChanged(): void {
            if (root.service.active)
                ++root.shown;
        }
    }

    function push(token: string, session: string, address: string): void {
        BluetoothReceiver.request = {token, session, address, name: hostile, size: 0};
    }

    function answered(list: string): bool {
        return BluetoothReceiver.answers.join(" ") === list;
    }

    function finish(line: string): void {
        console.log(line);
        Qt.quit();
    }

    // Each step returns true when done, false to be called again, or a text saying what is wrong.
    readonly property var steps: [
        () => {
            devices(true, false);
            push("off", "/s0", phone);
            return !service.enabled && !BluetoothReceiver.enabled && BluetoothReceiver.locked || "enabled while off";
        },
        () => {
            if (service.active || service.answer("off", true) || shown)
                return "a request showed while off";
            BluetoothReceiver.request = {};
            Config.receive = true;
            return service.locked || "unlocked before the lock check";
        },
        () => {
            if (service.locked)
                return false;
            // The pairing agent stays out of it.
            if (!BluetoothReceiver.enabled || BluetoothReceiver.locked || BluetoothAgent.enabled || !BluetoothAgent.locked)
                return "enabling";
            Quickshell.execDetached(["touch", flag]);
            return true;
        },
        () => wait(300),
        () => { push("hyprlock", "/s1", phone); return !service.active || "shown before the lock check"; },
        () => {
            if (!service.locked)
                return false;
            if (shown || !answered("") || service.answer("hyprlock", true) || BluetoothReceiver.request.token)
                return "Hyprlock";
            Quickshell.execDetached(["rm", flag]);
            return true;
        },
        () => {
            if (service.locked)
                return false;
            GlobalStates.screenLocked = true;
            push("lock", "/s1", phone);
            return true;
        },
        () => wait(400),
        () => {
            if (shown || !answered("") || service.answer("lock", true) || !BluetoothReceiver.locked)
                return "the shell's lock";
            BluetoothReceiver.request = {};
            GlobalStates.screenLocked = false;
            return true;
        },

        // A stranger is asked about every file, also in one session.
        () => { push("a1", "/s2", stranger); return true; },
        () => {
            if (!service.active)
                return false;
            if (service.paired || service.deviceName !== "Unknown device" || service.fileName !== "<b>x</b> %2 __a__ my_photo[1](www.example.org)⏎⟨U+202E⟩gpj.exe")
                return "the request's texts";
            if (service.answer("lock", true) || service.answer("", true) || !service.answer("a1", true) || service.answer("a1", true) || !answered("a1+"))
                return "the token guard";
            push("a2", "/s2", stranger);
            return true;
        },
        () => {
            if (!service.active)
                return false;
            service.answer("a2", false);
            push("p1", "/s3", phone);
            return answered("a1+ a2-") || "a stranger's second file";
        },

        // A paired device: asked once a session.
        () => {
            if (!service.active)
                return false;
            if (!service.paired || service.deviceName !== "<i>Phone</i>" || !service.answer("p1", true))
                return "a paired request";
            shown = 0;
            push("p2", "/s3", phone);
            return true;
        },
        () => {
            if (BluetoothReceiver.request.token)
                return false;
            if (shown || !answered("a1+ a2- p1+ p2+"))
                return "a follow-up file";
            push("p3", "/s3", stranger);
            return true;
        },
        () => {
            if (!service.active)
                return false;
            push("p4", "/s4", phone);
            return true;
        },
        () => {
            if (!service.active || service.token !== "p4")
                return false;
            service.answer("p4", true);
            GlobalStates.screenLocked = true;
            GlobalStates.screenLocked = false;
            push("p5", "/s4", phone);
            return true;
        },
        () => {
            if (!service.active)
                return false;
            service.answer("p5", true);
            service.cancel("row2");
            push("p6", "/s4", phone);
            return BluetoothReceiver.cancelled.join() === "row2" || "cancel";
        },
        () => {
            if (!service.active)
                return false;
            service.answer("p6", true);
            BluetoothReceiver.lost = true; // obexd restarted: its session paths start over
            BluetoothReceiver.lost = false;
            push("p7", "/s4", phone);
            return true;
        },
        () => {
            if (!service.active)
                return false;
            service.answer("p7", true);
            BluetoothReceiver.sessionEnded("/s4");
            push("p8", "/s4", phone);
            return true;
        },
        () => {
            if (!service.active)
                return false;
            service.answer("p8", true);
            BluetoothReceiver.sessionEnded("/s3"); // another one
            push("p9", "/s4", phone);
            return true;
        },
        () => {
            if (BluetoothReceiver.request.token)
                return false;
            return answered("a1+ a2- p1+ p2+ p4+ p5+ p6+ p7+ p8+ p9+") || "consent outlived a lock, a cancel, the session or obexd";
        },

        // Only a device that was paired at the click, and as long as it is.
        () => { BluetoothReceiver.answers = []; push("u1", "/s5", stranger); return true; },
        () => {
            if (!service.active)
                return false;
            service.answer("u1", true);
            push("u2", "/s5", stranger);
            return true;
        },
        () => {
            if (!service.active)
                return false;
            devices(true, true);
            return true;
        },
        () => wait(200),
        () => {
            if (!service.active || !answered("u1+"))
                return "pairing accepted a file";
            service.answer("u2", true);
            devices(true, false);
            devices(true, true);
            push("u3", "/s5", stranger);
            return true;
        },
        () => {
            if (BluetoothReceiver.request.token && !service.active)
                return false;
            if (!service.active || !answered("u1+ u2+"))
                return "consent outlived the pairing";
            devices(true, false);
            return service.answer("u3", false);
        },

        // Rows, then the notices run.sh compares.
        () => {
            const row = {id: "row1", incoming: true, name: hostile, device: phone, size: 4, transferred: 2, status: "active", error: "", root: Quickshell.env("HOME") + "/.cache/obexd"};
            BluetoothReceiver.transfers = [row, Object.assign({}, row, {id: "row2", device: stranger, status: "error", error: "interrupted"})];
            const [a, b] = service.transfers;
            BluetoothReceiver.transfers = [Object.assign({}, row, {status: "saving"}), Object.assign({}, row, {status: "error", error: "save"})];
            if (service.transfers[0].status !== "saving" || service.transfers[1].error !== "The file couldn't be saved. It stays in ~/.cache/obexd.")
                return "saving, or where the data stays";
            BluetoothReceiver.transfers = [row, Object.assign({}, row, {id: "row2", device: stranger, status: "error", error: "interrupted"})];
            if (a.device !== "<i>Phone</i>" || a.error || b.device !== "Unknown device" || b.error !== "The connection was lost." || !service.showing)
                return "rows";
            GlobalStates.screenLocked = true;
            if (service.showing)
                return "rows on the lock screen";
            GlobalStates.screenLocked = false;
            // The pairing card first, unless the Nexus page has it
            Config.pair = true;
            BluetoothAgent.request = {token: "pin", method: "RequestConfirmation", device: "/dev"};
            return true;
        },
        () => {
            if (!BluetoothAgentService.active)
                return false;
            if (service.showing)
                return "over the pairing card";
            BluetoothAgent.request = {};
            Config.pair = false;
            const row = {id: "row1", incoming: true, name: hostile, device: phone, size: 4, sized: true, transferred: 2, status: "active", error: ""};
            BluetoothReceiver.transfers = [Object.assign({}, row, {transferred: 4, status: "complete"})];
            BluetoothReceiver.received("row1", hostile, "/srv/a folder/x", phone);
            return service.showing && !BluetoothReceiver.dismissed.length || "a finished row leaves at once";
        },
        () => wait(500),
        () => {
            BluetoothReceiver.refused("busy.txt", stranger, "busy");
            BluetoothReceiver.failed("row3", "stopped.txt", phone, "cancelled");
            BluetoothReceiver.refused("big.iso", stranger, "space");
            return true;
        },
        () => wait(300),
        () => { BluetoothReceiver.failed("row4", "cut.bin", phone, "interrupted"); return true; },
        () => wait(300),
        () => {
            if (BluetoothReceiver.dismissed.join() !== "row1,row3")
                return "dismissed " + BluetoothReceiver.dismissed;
            GlobalStates.screenLocked = true;
            BluetoothReceiver.received("row5", "late.txt", "/srv/late.txt", phone);
            return service.held.length === 1 || "a notice on the lock screen";
        },
        () => { GlobalStates.screenLocked = false; return service.held.length === 0; },
        () => wait(300),
        () => { BluetoothReceiver.refused("", "", "timeout"); return true; },
        () => wait(300),
        () => {
            BluetoothReceiver.transfers = [{id: "row6", device: phone, status: "error", error: "full", root: "/srv/__a__&b"}];
            BluetoothReceiver.failed("row6", "whole.bin", phone, "full");
            return true;
        },
        () => BluetoothReceiver.dismissed.join() === "row1,row3,row4,row5,row6",

        // Hyprlock started outside the shell. With only consent left, it is still noticed, and ends the consent.
        () => { BluetoothReceiver.transfers = []; BluetoothReceiver.answers = []; push("h1", "/s6", phone); return true; },
        () => service.active && service.answer("h1", true),
        () => { hyprlock(true); return true; },
        () => service.locked,
        () => { hyprlock(false); return true; },
        () => {
            if (service.locked)
                return false;
            push("h2", "/s6", phone);
            return true;
        },
        () => {
            if (BluetoothReceiver.request.token && !service.active)
                return false;
            return service.active && service.answer("h2", true) && answered("h1+ h2+") || "consent outlived Hyprlock";
        },
        // A check that began before the next file and the notice says nothing about them.
        () => { Quickshell.execDetached(["touch", flag + "-slow"]); return true; },
        () => wait(1500), // checks take a second now
        () => {
            probes = BluetoothAgentService.probes;
            return true;
        },
        () => BluetoothAgentService.probes > probes,
        () => wait(200),
        () => { hyprlock(true); return true; },
        () => wait(200),
        () => {
            if (service.locked)
                return "the slow check";
            push("h3", "/s6", phone);
            BluetoothReceiver.received("row7", "secret.txt", "/srv/secret.txt", phone);
            return true;
        },
        () => service.locked,
        () => {
            if (!answered("h1+ h2+") || service.held.length !== 1)
                return "a file or a notice went by an old check";
            Quickshell.execDetached(["rm", flag + "-slow"]);
            hyprlock(false);
            return true;
        },
        () => !service.locked && service.held.length === 0,
        // With only a row
        () => {
            BluetoothReceiver.transfers = [{id: "row8", incoming: true, name: "x", device: phone, size: 4, transferred: 2, status: "active", error: ""}];
            if (service.consent || !service.showing)
                return "a row alone";
            hyprlock(true);
            return true;
        },
        () => !service.showing,
        () => { hyprlock(false); return true; },
        () => service.showing,
        // Nothing left: no more checks, until a notice comes. Also with the setting off.
        () => { BluetoothReceiver.transfers = []; return true; },
        () => wait(300),
        () => {
            probes = BluetoothAgentService.probes;
            hyprlock(true);
            return true;
        },
        () => wait(1500),
        () => {
            if (BluetoothAgentService.probes !== probes)
                return "checks with nothing to check for";
            Config.receive = false;
            BluetoothReceiver.failed("row9", "off.txt", phone, "interrupted");
            return true;
        },
        () => wait(500),
        () => {
            if (service.held.length !== 1)
                return "a notice over Hyprlock";
            hyprlock(false);
            return true;
        },
        () => service.held.length === 0,
        () => { Config.receive = true; return true; },
        () => !service.locked,

        // One notification a session. The first is still on its way when two more files arrive, the last of them
        // after the session has closed.
        () => {
            Quickshell.execDetached(["touch", Quickshell.env("HOME") + "/noclick"]);
            BluetoothReceiver.answers = [];
            BluetoothReceiver.rootUnsafe(Quickshell.env("HOME") + "/.cache/obexd");
            push("b1", "/s8", phone);
            return true;
        },
        () => service.active && service.answer("b1", true),
        () => { push("b2", "/s8", phone); return true; },
        () => answered("b1+ b2+"),
        () => { push("b3", "/s8", phone); return true; },
        () => answered("b1+ b2+ b3+"),
        () => { receive("b1", "one.txt", 3, true); return true; },
        () => service.announced.length === 1,
        () => {
            receive("b2", "two.txt", 0, true);
            BluetoothReceiver.sessionEnded("/s8");
            return true;
        },
        () => service.held.length === 0,
        () => { receive("b3", "three.txt", 0, false); return true; },
        () => wait(900),
        () => {
            if (service.announced.length !== 1)
                return "more than one notify-send waits for a session's click";
            push("c1", "/s8", phone);
            return true;
        },
        // The same path, another session. Its empty file has a size. Two at once, over a lock, give one notice.
        () => service.active && service.answer("c1", true),
        () => { push("c2", "/s8", phone); return true; },
        () => answered("b1+ b2+ b3+ c1+ c2+"),
        () => { receive("c1", "empty.txt", 0, true); return true; },
        () => wait(900),
        () => {
            GlobalStates.screenLocked = true;
            receive("c2", "four.txt", 4, true);
            return true;
        },
        () => wait(1200),
        () => {
            if (service.held.length !== 1 || service.announced.length !== 2)
                return "a count over the lock screen";
            GlobalStates.screenLocked = false;
            return true;
        },
        () => service.held.length === 0,
        () => wait(600),
        () => {
            Quickshell.execDetached(["rm", Quickshell.env("HOME") + "/noclick"]);
            BluetoothReceiver.transfers = [];
            return true;
        },
        () => service.announced.length === 0,

        // Neither setting disturbs a question of the other one: they share the lock check.
        () => { push("q", "/s5", stranger); return true; },
        () => {
            if (!service.active)
                return false;
            Config.pair = true;
            if (!service.active || BluetoothAgent.locked)
                return "pairing switched on over a question";
            Config.receive = false;
            Config.receive = true;
            if (BluetoothAgent.locked)
                return "files switched on over a pairing";
            Config.pair = false;
            BluetoothReceiver.request = {};
            return true;
        },

        () => {
            if (service.conflict || service.announced.length)
                return "conflict or a notify-send left";
            BluetoothReceiver.conflict = true;
            if (!service.conflict)
                return "conflict";
            Config.receive = false;
            return !service.conflict && service.locked && !BluetoothReceiver.enabled || "switched off";
        },
        () => BluetoothReceiver.locked
    ]

    property real waitUntil: 0
    function wait(ms: int): bool {
        if (!waitUntil)
            waitUntil = Date.now() + ms;
        if (Date.now() < waitUntil)
            return false;
        waitUntil = 0;
        return true;
    }

    Timer {
        property int step: 0
        property real since: Date.now()

        interval: 50
        running: true
        repeat: true
        onTriggered: {
            const result = root.steps[step]();
            if (typeof result === "string" || (result === false && Date.now() - since > 15000)) {
                root.finish(`RECEIVE FAIL step ${step}: ${result || "timed out"} (${BluetoothReceiver.answers})`);
            } else if (result) {
                since = Date.now();
                if (++step === root.steps.length)
                    root.finish("RECEIVE PASS");
            }
        }
    }
}
