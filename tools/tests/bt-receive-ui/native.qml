import QtQuick
import Quickshell
import Caelestia4.Native
import qs.services
import qs.modules.common

// The real service with the real BluetoothReceiver, answering obexd.cpp.
ShellRoot {
    id: root

    readonly property var service: BluetoothReceiveService
    property var asked: []
    property bool halfway: false
    property int opened: 0
    property bool registered: false

    function finish(line: string): void {
        console.log(line);
        Qt.quit();
    }

    function check(ok: bool, what: string): void {
        if (!ok)
            finish("RECEIVE FAIL " + what);
    }

    Component.onCompleted: {
        Bluetooth.devices.values = [{address: "aa:bb:cc:dd:ee:ff", paired: true, bonded: true, deviceName: "Phone"}];
        check(!BluetoothReceiver.enabled && BluetoothReceiver.locked && !service.token && service.transfers.length === 0, "the start");
        Config.receive = true;
    }

    Connections {
        target: root.service

        function onActiveChanged(): void {
            if (!root.service.active)
                return;
            const r = root.service.request;
            root.asked = [...root.asked, root.service.fileName];
            root.check(root.service.paired && root.service.deviceName === "Phone" && r.address === "AA:BB:CC:DD:EE:FF"
                && r.session === "/org/bluez/obex/server/session0", "the request " + JSON.stringify(r));
            const first = root.asked.length === 1;
            root.check(r.size === (first ? 300000 : 5), "the size " + r.size);
            // Later, as a click would: not from inside the change.
            Qt.callLater(() => root.check(root.service.answer(r.token, first), "the answer"));
        }

        function onTransfersChanged(): void {
            const row = root.service.transfers[0];
            if (row?.status === "active" && row.transferred === 100000)
                root.halfway = row.incoming === true && row.id !== "" && row.name === "holiday photo.jpg" && row.device === "Phone"
                    && row.size === 300000 && row.error === "" && root.service.transfers.length === 1;
        }

        // Accept, and the next file of the session, keep the window that is there.
        function onShowingChanged(): void {
            if (root.service.showing)
                ++root.opened;
        }
    }

    // Until the lock check is done, files are refused.
    readonly property bool ready: BluetoothReceiver.registered && !BluetoothReceiver.locked
    onReadyChanged: if (ready) Quickshell.execDetached(["touch", Quickshell.env("HOME") + "/ready"])

    Connections {
        target: BluetoothReceiver

        function onRegisteredChanged(): void {
            if (BluetoothReceiver.registered) {
                root.registered = true;
                return;
            }
            root.check(root.registered && root.asked.join() === "holiday photo.jpg,third.txt", "asked about " + root.asked);
            root.check(root.halfway, "progress");
            root.check(root.opened === 1, "the window opened " + root.opened + " times");
            root.check(root.service.transfers.length === 0 && !root.service.showing && !root.service.token, "something left");
            root.finish("RECEIVE PASS");
        }
    }
}
