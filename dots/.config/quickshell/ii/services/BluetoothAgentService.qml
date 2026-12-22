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
    readonly property bool inlinePrompt: active && pairingPage !== null && pairingPage.pairingDevice?.dbusPath === request.device

    function safeName(name: string): string {
        return Safety.visibleText(name || Tr.tr("Unknown device")).replace(/\n/g, "⏎");
    }

    function answer(key: string, accept: bool, input: string): bool {
        return active && key === token && BluetoothAgent.answer(key, accept, input);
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

    // Hypridle can start Hyprlock without going through the shell. Check before
    // displaying each new token, and poll only while locked or holding a prompt.
    function probe(): void {
        if (enabled && !lockProbe.running) {
            lockProbe.probingToken = token;
            lockProbe.running = true;
        }
    }

    onTokenChanged: {
        checkedToken = "";
        if (token)
            probe();
    }

    onEnabledChanged: {
        hyprlockUp = true;
        if (enabled)
            probe();
    }

    Connections {
        target: GlobalStates
        function onHyprlockAtChanged(): void {
            root.hyprlockUp = true;
        }
    }

    Timer {
        interval: 1000
        running: root.enabled && (root.hyprlockUp || root.token !== "")
        repeat: true
        onTriggered: root.probe()
    }

    Process {
        id: lockProbe

        property string probingToken
        command: ["sh", "-c", 'exec pgrep -r R,S,D,T,t,W,P,I -u "$(id -u)" -x hyprlock']
        stdout: SplitParser { onRead: line => {} }
        onExited: (code, status) => {
            if (!root.enabled)
                return;
            // Only a clean no-match unlocks. Keep the shell's launch grace
            // even if an older probe completes just after lock() was called.
            root.hyprlockUp = status !== 0 || code !== 1 || Date.now() - GlobalStates.hyprlockAt <= 10000;
            if (root.token === probingToken)
                root.checkedToken = probingToken;
            else if (root.token)
                Qt.callLater(root.probe);
        }
    }
}
