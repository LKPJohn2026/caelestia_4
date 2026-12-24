pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia4.Native
import Caelestia.I18n
import qs
import "ai/safety.js" as Safety

Singleton {
    id: root

    readonly property var devices: BluetoothSendDevices.devices
    readonly property var rows: BluetoothSender.transfers
    readonly property bool running: rows.some(r => r.status === "active" || r.status === "queued")
    property bool opened: false
    property bool picking: false
    property bool refreshing: false
    property bool confirming: false
    property var files: []
    // Keep the reviewed subset fixed even if a folder is replaced before Send.
    readonly property var sendable: files.filter(path => BluetoothSender.invalidCount([path]) === 0)
    readonly property int invalidCount: files.length - sendable.length
    property string selected: ""
    property string address: ""
    property string source: ""
    property bool paired: false
    property string deviceName: ""
    property string error: ""

    onRunningChanged: {
        if (running || (opened && !GlobalStates.screenLocked) || !rows.length)
            return;
        const failure = rows.find(r => r.status === "error");
        const note = failure ? explain(failure.error) : rows.every(r => r.status === "cancelled")
            ? Tr.tr("Bluetooth transfer cancelled.") : Tr.tr("Bluetooth transfer complete.");
        Quickshell.execDetached(["notify-send", "-a", "caelestia4", Tr.tr("Bluetooth"), note]);
    }

    function explain(reason: string): string {
        switch (reason) {
        case "portal": return Tr.tr("Could not open the file chooser.");
        case "file": return Tr.tr("File missing, changed or unreadable. Choose a regular local file.");
        case "unavailable": return Tr.tr("Bluetooth file transfer is unavailable. Check bluez-obex.");
        case "connection": return Tr.tr("Device out of range or Object Push unavailable.");
        case "refused": return Tr.tr("The other device refused the file.");
        case "interrupted": return Tr.tr("Bluetooth file transfer was interrupted.");
        case "timeout": return Tr.tr("Bluetooth file transfer timed out.");
        case "off": return Tr.tr("Turn on Bluetooth to send files.");
        case "opp": return Tr.tr("No paired or connected device offers Object Push.");
        case "": return "";
        default: return Tr.tr("Transfer failed. The device may have refused the file or disconnected.");
        }
    }

    function clean(text: string): string {
        return Safety.visibleText(text).replace(/\n/g, "⏎");
    }

    function deviceLabel(item: var): string {
        if (!item)
            return "";
        return item.address + (item.paired ? "" : " · " + Tr.trCtx("Not paired", "bluetooth device state"));
    }

    function refresh(): void {
        refreshing = true;
        BluetoothSendDevices.refresh();
    }

    function selectDevice(path: string): void {
        const item = devices[path];
        if (!item || refreshing)
            return;
        selected = path;
        address = item.address;
        source = item.source;
        paired = item.paired;
        deviceName = item.name;
        error = "";
    }

    function pick(path: string): void {
        if (opened || running || rows.length) {
            opened = true;
            return;
        }
        if (picking || !devices[path] || refreshing)
            return;
        selectDevice(path);
        picking = true;
        // Translation, not Tr: the window rule finds this title in translations/*.json (title_patterns in rules.lua)
        BluetoothSendDevices.chooseFiles(Translation.tr("Select files to send"));
    }

    function valid(paths: var): bool {
        return paths.length > 0 && paths.length <= 256 && paths.every(p =>
            typeof p === "string" && p.startsWith("/") && !/[\u0000\ufffd]/.test(p));
    }

    // IPC can propose a selection, never authorize a send. Show full paths
    // and require the user to pick a destination and explicitly confirm.
    function choose(json: string): string {
        if (picking || (opened && files.length) || running || GlobalStates.screenLocked) {
            if (running)
                opened = true;
            return "busy";
        }
        let paths;
        try {
            // qs splits bare arrays into multiple arguments. Atlas wraps them in an object.
            paths = JSON.parse(json)?.paths;
        } catch (e) {
            return "invalid";
        }
        if (!Array.isArray(paths) || !valid(paths))
            return "invalid";
        close();
        files = paths;
        opened = true;
        refresh();
        return "ok";
    }

    function confirm(): void {
        if (!opened || !selected || !sendable.length || refreshing || GlobalStates.screenLocked)
            return;
        // Power, service availability and the adapter may have changed
        // while the portal or confirmation window was open.
        confirming = true;
        refresh();
    }

    function close(): void {
        opened = false;
        confirming = false;
        if (running)
            return;
        const ids = rows.map(r => r.id);
        for (const id of ids)
            BluetoothSender.dismiss(id);
        files = [];
        selected = address = source = deviceName = error = "";
    }

    function cancel(id: string): void {
        BluetoothSender.cancel(id);
    }

    Connections {
        target: BluetoothSendDevices

        function onChosen(paths: list<string>, reason: string): void {
            if (!root.picking)
                return;
            root.picking = false;
            if (!reason && !paths.length) {
                root.close();
                return;
            }
            root.error = reason || (root.valid(paths) ? "" : "file");
            root.files = root.error ? [] : paths.slice();
            root.opened = true;
        }

        function onRefreshed(): void {
            root.refreshing = false;
            if (!root.opened || !root.files.length)
                return;
            const target = root.devices[root.selected];
            const send = root.confirming;
            root.confirming = false;
            root.error = !BluetoothSendDevices.available ? "unavailable" :
                !BluetoothSendDevices.powered ? "off" : !Object.keys(root.devices).length ? "opp" : "";
            if (!target || target.address !== root.address || target.source !== root.source || target.paired !== root.paired) {
                if (root.selected && !root.error)
                    root.error = "connection";
                root.selected = "";
                return;
            }
            root.deviceName = target.name;
            if (send && !GlobalStates.screenLocked && !root.error) {
                if (BluetoothSender.send(root.source, root.address, root.sendable))
                    root.files = [];
                else
                    root.error = "transfer";
            }
        }
    }
}
