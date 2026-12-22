pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Caelestia4.Native
import Caelestia.I18n
import qs
import qs.modules.common
import "ai/safety.js" as Safety

Singleton {
    id: root

    readonly property bool enabled: Config.ready && Config.options?.bluetooth?.answerPairingRequests === true
    property bool hyprlockUp: true
    readonly property bool locked: !enabled || GlobalStates.screenLocked || hyprlockUp
    readonly property string token: BluetoothAgent.request.token ?? ""
    property string checkedToken: ""
    readonly property bool active: !locked && BluetoothAgent.registered && token !== "" && checkedToken === token
    readonly property var request: active ? BluetoothAgent.request : ({})
    readonly property bool needsInput: request.method === "RequestPinCode" || request.method === "RequestPasskey"
    readonly property string deviceName: {
        if (!active)
            return "";
        const device = Bluetooth.devices.values.find(d => d.dbusPath === request.device);
        return safeName(device?.deviceName ?? "");
    }

    // Only the foreground page that initiated this pairing can replace the shell window.
    property Item pairingPage: null
    readonly property bool inlinePrompt: startedHere && pairingPage !== null && pairingPage.pairingDevice?.dbusPath === request.device

    // The page can close before BlueZ replies. Only an explicit Nexus click
    // can start an attempt. Never promote a peer request already on screen.
    property QtObject localDevice: null
    property string localToken: ""
    // Keep the path for CancelPairing even if the device object disappears.
    property string localPath: ""

    // A replacement device may reuse the same BlueZ path. Only the object
    // selected in Nexus owns the attempt, even when no agent is enabled.
    function present(device: QtObject): bool {
        return !!device && Bluetooth.devices.values.some(d => d === device);
    }

    Connections {
        target: root.localDevice ? Bluetooth.devices : null
        function onValuesChanged(): void {
            if (!root.present(root.localDevice))
                root.abandonAttempt();
        }
    }

    onLocalDeviceChanged: if (!localDevice && attemptDeadline.running) abandonAttempt()

    Timer {
        id: attemptDeadline
        interval: 120000
        onTriggered: root.abandonAttempt()
    }

    // Only shorten the wait for an unreachable device. Once it connects
    // or asks for input, keep Device1.Pair's full 90-second budget.
    Timer {
        id: initialWait
        interval: 25000
        onTriggered: root.abandonAttempt()
    }

    Connections {
        target: root.localDevice
        function onConnectedChanged(): void {
            if (root.localDevice?.connected)
                initialWait.stop();
        }
    }

    readonly property bool startedHere: active && token === localToken &&
        !!localDevice && localPath === request.device

    signal pairedHere(QtObject device)

    function isPairing(device: QtObject): bool {
        return !!device && (device === localDevice || device.pairing);
    }

    function startPairing(device: var): void {
        if (localDevice || token || !present(device) || device.paired || device.pairing)
            return;
        // Device1.Pair uses the agent's bus connection and a 90 s deadline.
        // Quickshell's pairing flag belongs to its own shorter Pair call.
        localDevice = device;
        localPath = device.dbusPath;
        attemptDeadline.restart();
        if (!device.connected)
            initialWait.restart();
        if (!BluetoothAgent.pairDevice(localPath)) {
            clearAttempt();
            notify(Tr.tr("Bluetooth pairing failed."));
        }
    }

    function clearAttempt(): void {
        initialWait.stop();
        attemptDeadline.stop();
        if (localToken)
            BluetoothAgent.cancelLocal(localToken);
        localToken = "";
        localPath = "";
        localDevice = null;
    }

    function leavePairingPage(device: QtObject): void {
        if (device && !device.connected && !localToken)
            cancelAttempt(device);
    }

    function cancelAttempt(device: QtObject): void {
        if (device && device === localDevice)
            abandonAttempt(true);
    }

    function abandonAttempt(silent = false): void {
        BluetoothAgent.cancelPairing(localPath);
        clearAttempt();
        if (!silent)
            notify(Tr.tr("Bluetooth pairing failed."));
    }

    function notify(text: string): void {
        if (!GlobalStates.screenLocked && (!enabled || !hyprlockUp))
            Quickshell.execDetached(["notify-send", "-e", "-a", "caelestia4", Tr.tr("Bluetooth"), text]);
    }

    Connections {
        target: BluetoothAgent
        function onPairFinished(path: string, success: bool): void {
            if (!root.localPath || path !== root.localPath)
                return;
            const device = root.localDevice;
            root.clearAttempt();
            if (!success) {
                root.notify(Tr.tr("Bluetooth pairing failed."));
                return;
            }
            // The click grants trust only to a retained bond on this object.
            if (root.present(device)) {
                if (device.bonded)
                    device.trusted = true;
                root.pairedHere(device);
            }
        }
        function onServiceRefused(): void { root.notify(Tr.tr("Bluetooth service request refused.")); }
        function onPairingRefused(): void { root.notify(Tr.tr("Bluetooth pairing refused.")); }
        function onPairingPaused(): void { root.notify(Tr.tr("Bluetooth pairing paused. Try again later.")); }
    }

    function safeName(name: string): string {
        return Safety.visibleText(name || Tr.tr("Unknown device")).replace(/\n/g, "⏎");
    }

    function answer(key: string, accept: bool, input: string): bool {
        if (!active || key !== token)
            return false;
        // answer() clears the token synchronously. A local rejection
        // revokes the click even if BlueZ subsequently reports Paired.
        const revoke = startedHere && !accept;
        if (!BluetoothAgent.answer(key, accept, input))
            return false;
        if (revoke)
            abandonAttempt(true);
        return true;
    }

    Binding {
        target: BluetoothAgent
        property: "locked"
        value: root.locked
    }

    Binding {
        target: BluetoothAgent
        property: "enabled"
        value: root.enabled
    }

    // BluetoothReceiveService asks for a file through the same lock check,
    // also while this service itself is off. fileBusy: keep checking, because
    // files are on their way without a question.
    property bool fileWatch: false
    property bool fileBusy: false
    property string fileToken: ""
    property string checkedFileToken: ""
    // Counts the checks begun. checked(n) says that the n-th has its result.
    property int probes: 0

    signal checked(n: int)

    onFileWatchChanged: {
        // Turning it on must not refuse a pairing already on screen.
        if (fileWatch && !enabled) {
            hyprlockUp = true;
            probe();
        }
    }

    onFileTokenChanged: {
        checkedFileToken = "";
        if (fileToken)
            probe();
    }

    // Hypridle can start Hyprlock without going through the shell. Check before
    // displaying each new token, and poll only while locked or holding a prompt.
    function probe(): void {
        if ((enabled || fileWatch) && !lockProbe.running) {
            lockProbe.probingToken = token;
            lockProbe.probingFile = fileToken;
            lockProbe.launch = GlobalStates.hyprlockAt;
            ++probes;
            lockProbe.running = true;
        }
    }

    onTokenChanged: {
        checkedToken = "";
        localToken = "";
        if (token) {
            const r = BluetoothAgent.request;
            if (localDevice && localPath === r.device && r.method !== "AuthorizeService") {
                initialWait.stop();
                localToken = token;
                BluetoothAgent.markLocal(token);
            }
            probe();
        }
    }

    onEnabledChanged: {
        // Already known while files are watched, and a file's question may be open.
        if (!fileWatch)
            hyprlockUp = true;
        if (enabled || fileWatch)
            probe();
    }

    Connections {
        target: GlobalStates
        function onHyprlockAtChanged(): void {
            lockProbe.seen = false;
            root.hyprlockUp = true;
            root.probe();
        }
    }

    Timer {
        interval: 1000
        running: (root.enabled || root.fileWatch) && (root.hyprlockUp || root.token !== "" || root.fileToken !== "" || root.fileBusy)
        repeat: true
        onTriggered: root.probe()
    }

    Process {
        id: lockProbe

        property string probingToken
        property string probingFile
        property real launch
        property bool seen: false
        command: ["sh", "-c", 'exec pgrep -r R,S,D,T,t,W,P,I -u "$(id -u)" -x hyprlock']
        stdout: SplitParser { onRead: line => {} }
        onExited: (code, status) => {
            if (!root.enabled && !root.fileWatch)
                return;
            // A no-match during startup is inconclusive until this launch
            // was seen. Once seen, a clean no-match means it has exited.
            if (launch !== GlobalStates.hyprlockAt) {
                Qt.callLater(root.probe);
                return;
            }
            if (status === 0 && code === 0)
                seen = true;
            root.hyprlockUp = status !== 0 || code !== 1 || (!seen && Date.now() - launch <= 10000);
            if (root.token === probingToken)
                root.checkedToken = probingToken;
            else if (root.token)
                Qt.callLater(root.probe);
            if (root.fileToken === probingFile)
                root.checkedFileToken = probingFile;
            else if (root.fileToken)
                Qt.callLater(root.probe);
            root.checked(root.probes);
        }
    }
}
