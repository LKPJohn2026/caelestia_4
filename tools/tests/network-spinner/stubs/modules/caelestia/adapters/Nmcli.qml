pragma Singleton

import QtQuick
import Quickshell

// caelestia4: a stand-in for adapters/Nmcli.qml with only what the bar's Network popout and NetworkConnection use. No
// nmcli runs: each connect is recorded with its callback, and the test answers it as nmcli or NM would
Singleton {
    id: root

    property bool wifiEnabled: true
    readonly property bool scanning: false
    property var networks: []
    property var active: null
    property var ethernetDevices: []
    property var wirelessInterfaces: []
    property list<string> savedSsids: []
    // key-mgmt of each saved profile by SSID, as the real savedConnectionSecurity (lower-case keys there)
    property var savedSecurity: ({})
    readonly property string keyMgmtWpaPsk: "wpa-psk"
    property var pendingConnection: null
    property var calls: []

    readonly property alias connectionCheckTimer: checkTimer
    readonly property alias immediateCheckTimer: immediateTimer

    signal connectionFailed(string ssid)

    function isConnectingState(state: string): bool {
        return !!state && state.startsWith("connecting");
    }

    function connectingSsid(): string {
        const iface = root.wirelessInterfaces.find(i => isConnectingState(i.state));
        return iface ? iface.connection : "";
    }

    function hasSavedProfile(ssid: string): bool {
        return root.savedSsids.includes(ssid);
    }

    function savedSecurityFor(ssid: string): string {
        return root.savedSecurity[ssid] || "";
    }

    function record(kind: string, ssid: string, callback: var): void {
        root.calls = root.calls.concat([{ kind: kind, ssid: ssid, callback: callback }]);
    }

    function connectToNetwork(ssid: string, password: string, bssid: string, callback: var): void {
        record("connect", ssid, callback);
    }

    function connectToNetworkWithPasswordCheck(ssid: string, isSecure: bool, callback: var, bssid: string): void {
        record("check", ssid, callback);
    }

    function disconnectFromNetwork(): void {}
    function loadSavedConnections(callback: var): void {
        if (callback)
            callback(root.savedSsids);
    }
    function enableWifi(enabled: bool, callback: var): void {}
    function rescanWifi(): void {}
    function connectEthernet(connectionName: string, interfaceName: string, callback: var): void {}
    function disconnectEthernet(connectionName: string, callback: var): void {}

    Timer {
        id: checkTimer
    }

    Timer {
        id: immediateTimer

        property int checkCount: 0
    }
}
