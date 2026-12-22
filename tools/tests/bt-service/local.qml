import QtQuick
import Quickshell
import Caelestia4.Native
import qs
import qs.services
import qs.modules.common

ShellRoot {
    id: root
    readonly property var service: BluetoothAgentService
    property int completions: 0
    Connections {
        target: root.service
        function onPairedHere(item: QtObject): void { ++root.completions; }
    }
    QtObject {
        id: device
        readonly property string dbusPath: "/device"
        property bool pairing: false
        property bool connected: false
        property bool paired: false
        property bool bonded: true
        property bool trusted: false
        function pair(): void { console.error("SERVICE FAIL used short Pair call"); }
    }

    QtObject {
        id: replacement
        readonly property string dbusPath: device.dbusPath
        property bool pairing: false
        property bool connected: false
        property bool paired: false
        property bool bonded: true
        property bool trusted: false
        function pair(): void { console.error("SERVICE FAIL used short Pair call"); }
    }

    function request(key, path, method): void {
        BluetoothAgent.request = {token: key, device: path, method: method ?? "RequestPinCode"};
    }

    Timer {
        interval: 50
        running: true
        repeat: true
        property int step: 0
        property real deadlineStart
        onTriggered: {
            switch (step) {
            case 0:
                Bluetooth.devices.values = [device];
                Config.optIn = true;
                ++step;
                return;
            case 1:
                if (service.locked) return;
                device.pairing = true; // a flag alone never proves origin
                root.request("peer", device.dbusPath);
                ++step;
                return;
            case 2:
                if (!service.active) return;
                if (service.startedHere !== false || !service.answer("peer", true, "1234")) break;
                device.paired = true;
                device.pairing = false;
                ++step;
                return;
            case 3:
                if (device.trusted) break;
                device.paired = false;
                service.startPairing(device);
                root.request("other", "/other");
                ++step;
                return;
            case 4:
                if (!service.active) return;
                if (service.startedHere || BluetoothAgent.marked) break;
                BluetoothAgent.request = {};
                root.request("here", device.dbusPath);
                ++step;
                return;
            case 5:
                if (!service.active) return;
                if (!service.startedHere || BluetoothAgent.marked !== "here"
                    || service.answer("peer", true, "1234") || !service.answer("here", true, "1234")
                    || device.trusted) break;
                device.paired = true; // no page needed
                if (device.trusted || BluetoothAgent.pending !== device.dbusPath) break;
                BluetoothAgent.finish(true);
                device.pairing = false;
                ++step;
                return;
            case 6:
                if (!device.trusted) break;
                device.trusted = false;
                device.paired = false;
                service.startPairing(device);
                root.request("wrong-pin", device.dbusPath);
                ++step;
                return;
            case 7:
                if (!service.active) return;
                if (!service.answer("wrong-pin", true, "1234")) break;
                BluetoothAgent.finish(false); // accepted here but BlueZ failed
                ++step;
                return;
            case 8:
                if (device.trusted || service.localDevice) break;
                root.request("retry", device.dbusPath);
                ++step;
                return;
            case 9:
                if (!service.active) return;
                if (service.startedHere || !service.answer("retry", false, "")) break;
                BluetoothAgent.pairingPaused();
                BluetoothAgent.blocked = true;
                service.startPairing(device);
                if (service.localDevice !== device || !BluetoothAgent.pending)
                    console.error("SERVICE FAIL peer pause blocked Nexus");
                BluetoothAgent.blocked = false;
                BluetoothAgent.finish(false);
                root.request("audio", device.dbusPath, "AuthorizeService");
                ++step;
                return;
            case 10:
                if (!service.active) return;
                if (!service.answer("audio", false, "")) break;
                device.paired = true;
                device.pairing = false;
                ++step;
                return;
            case 11:
                if (device.trusted) break;
                device.paired = false;
                service.startPairing(device);
                root.request("decline", device.dbusPath, "RequestConfirmation");
                ++step;
                return;
            case 12:
                if (!service.active) return;
                if (!service.startedHere || !service.answer("decline", false, "")) break;
                if (BluetoothAgent.cancels !== 1 || BluetoothAgent.pending) break;
                device.paired = true; // even a late success after a local rejection cannot grant trust
                device.pairing = false;
                if (service.localDevice || device.trusted) break;
                device.paired = false;
                service.startPairing(device);
                root.request("locked", device.dbusPath, "RequestConfirmation");
                ++step;
                return;
            case 13:
                if (!service.active) return;
                if (!service.answer("locked", true, "")) break;
                GlobalStates.screenLocked = true;
                device.paired = true;
                device.pairing = false;
                BluetoothAgent.finish(true);
                if (!device.trusted || service.localDevice) console.error("SERVICE FAIL locked completion");
                GlobalStates.screenLocked = false;
                device.trusted = device.paired = false;
                service.startPairing(device);
                root.request("keyboard", device.dbusPath, "DisplayPasskey");
                ++step;
                return;
            case 14:
                if (!service.active) return;
                if (!service.startedHere) break;
                // Quickshell's old 25 s timer must not end native pairing.
                device.pairing = true;
                device.pairing = false;
                ++step;
                return;
            case 15:
                if (!service.startedHere || !service.active || !service.isPairing(device)) break;
                device.paired = true;
                BluetoothAgent.finish(true);
                if (!device.trusted || service.token || service.isPairing(device)) break;
                device.trusted = device.paired = false;
                Config.optIn = false;
                service.startPairing(device);
                device.paired = true;
                device.pairing = false;
                if (BluetoothAgent.pending !== device.dbusPath || BluetoothAgent.enabled) break;
                BluetoothAgent.finish(true);
                if (!device.trusted) break;
                device.trusted = device.paired = device.bonded = false;
                service.startPairing(device);
                device.paired = true;
                BluetoothAgent.finish(true);
                if (device.trusted) break;
                device.bonded = true;
                device.trusted = device.paired = false;
                Config.optIn = true;
                ++step;
                return;
            case 16:
                if (service.locked) return;
                service.startPairing(device);
                root.request("lost", device.dbusPath, "DisplayPinCode");
                ++step;
                return;
            case 17:
                if (!service.active) return;
                Bluetooth.devices.values = [replacement]; // same path, no final pairingChanged
                ++step;
                return;
            case 18:
                if (service.localDevice || service.token || BluetoothAgent.cancels !== 2) break;
                device.paired = true;
                if (device.trusted || replacement.trusted) break;
                service.startPairing(replacement);
                if (BluetoothAgent.pending !== replacement.dbusPath || service.localDevice !== replacement) break;
                deadlineStart = Date.now();
                ++step;
                return;
            case 19:
                // The short deadline applies only before the first sign of life.
                if (service.localDevice && Date.now() - deadlineStart < 1000) return;
                if (service.localDevice || Date.now() - deadlineStart < 300 || BluetoothAgent.cancels !== 3) break;
                replacement.paired = true; // expired attempt
                if (replacement.trusted || root.completions !== 5) break;
                replacement.paired = false;
                service.startPairing(replacement);
                replacement.connected = true;
                service.leavePairingPage(replacement);
                replacement.connected = false;
                deadlineStart = Date.now();
                ++step;
                return;
            case 20:
                if (Date.now() - deadlineStart < 650) return;
                if (!BluetoothAgent.pending || !service.localDevice) break;
                service.cancelAttempt(device); // stale row with the same path
                if (!BluetoothAgent.pending) break;
                service.cancelAttempt(replacement);
                if (BluetoothAgent.pending || service.localDevice || BluetoothAgent.cancels !== 4) break;
                service.startPairing(replacement);
                service.leavePairingPage(replacement);
                if (BluetoothAgent.pending || service.localDevice || BluetoothAgent.cancels !== 5) break;
                service.startPairing(replacement);
                root.request("keep", replacement.dbusPath, "DisplayPasskey");
                service.leavePairingPage(replacement);
                deadlineStart = Date.now();
                ++step;
                return;
            case 21:
                if (Date.now() - deadlineStart < 650) return;
                if (!service.startedHere || !BluetoothAgent.pending) break;
                BluetoothAgent.request = {};
                ++step;
                return;
            case 22:
                if (service.localDevice && Date.now() - deadlineStart < 2500) return;
                if (service.localDevice || Date.now() - deadlineStart < 1500 || BluetoothAgent.cancels !== 6) break;
                console.log("SERVICE PASS");
                Qt.quit();
                return;
            }
            console.error("SERVICE FAIL", step);
            Qt.quit();
        }
    }
}
