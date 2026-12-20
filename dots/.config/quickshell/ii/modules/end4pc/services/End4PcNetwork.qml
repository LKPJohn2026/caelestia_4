// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/Network.qml (the connection details only); caelestia4 changes: read with `ip` and sysfs instead of nmcli and sh, no public-IP lookup
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// caelestia4: the members of the fork's Network service that this shell's Network lacks (critique B3), for the bar's
// network popup: the interface, local IPv4 address, gateway and MAC address of the connection in use. Everything else
// (wifiStatus, ethernet, networkName, materialSymbol, ...) is read from this shell's Network as before.
//
// - No nmcli and no shell: one `ip -j route get` (argv, JSON out) answers which interface and gateway the default route
//   uses and the source address. A route lookup sends no packet; the address is only the destination it is asked
//   about. The MAC address is the interface's sysfs file.
// - publicIpAddress stays empty on purpose: the fork asked a third-party server on a timer with retries (critique B3).
// - Asked once when first used, again when this shell's Network sees the connection change, and when a popup calls
//   refresh(); never on a timer.
Singleton {
    id: root

    property string networkInterface: ""
    property string ipAddress: ""
    property string gateway: ""
    property string macAddress: ""
    readonly property string publicIpAddress: ""

    function refresh(): void {
        if (routeProc.running)
            routeProc.again = true;
        else
            routeProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Connections {
        target: Network
        function onWifiStatusChanged() { root.refresh(); }
        function onEthernetChanged() { root.refresh(); }
        function onNetworkNameChanged() { root.refresh(); }
    }

    Process {
        id: routeProc
        // a refresh asked for while one runs: run once more after it, so the last change is not missed
        property bool again: false
        command: ["ip", "-j", "-4", "route", "get", "1.1.1.1"]
        stdout: StdioCollector {
            onStreamFinished: {
                let route = null;
                try {
                    const parsed = JSON.parse(text);
                    route = parsed.length > 0 ? parsed[0] : null;
                } catch (e) {
                    route = null; // offline: `ip` prints an error and nothing on stdout
                }
                root.networkInterface = route?.dev ?? "";
                root.ipAddress = route?.prefsrc ?? "";
                root.gateway = route?.gateway ?? "";
            }
        }
        onExited: {
            if (routeProc.again) {
                routeProc.again = false;
                routeProc.running = true;
            }
        }
    }

    // Only interface names the kernel could have (never "." or ".."): they become part of a sysfs path
    FileView {
        id: macFile
        path: /^[A-Za-z0-9][A-Za-z0-9_.:-]{0,14}$/.test(root.networkInterface) ? `/sys/class/net/${root.networkInterface}/address` : ""
        blockLoading: false
        printErrors: false
        onPathChanged: root.macAddress = ""
        onLoaded: root.macAddress = macFile.text().trim()
        onLoadFailed: root.macAddress = ""
    }
}
