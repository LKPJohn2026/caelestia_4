// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/BluetoothStatus.qml (primary devices only); caelestia4 changes: only the members this shell's BluetoothStatus lacks
pragma Singleton

import Quickshell
import Quickshell.Bluetooth
import qs.services

// caelestia4: the fork's BluetoothStatus.primaryConnectedDevice and primaryBatteryDevice, for its bar's bluetooth item
// and battery popup (critique B3). The rest (available, enabled, connected, connectedDevices, ...) is this shell's
// BluetoothStatus, read as before.
Singleton {
    id: root

    // BlueZ can leave Device1.Connected false when a device reconnects on its own while audio and battery reporting
    // are live (https://github.com/bluez/bluez/issues/2485). Battery1 is only exported while a device is connected, so
    // it counts as connected too (the fork's rule, kept for these two members only).
    function isConnected(device: var): bool {
        return !!device && (device.connected || device.batteryAvailable);
    }
    function hasBattery(device: var): bool {
        return !!device && device.batteryAvailable && Number.isFinite(Number(device.battery));
    }

    readonly property var connectedDevices: {
        const out = [];
        const list = Bluetooth.devices.values;
        for (let i = 0; i < list.length; i++) {
            if (root.isConnected(list[i]))
                out.push(list[i]);
        }
        return out.sort(BluetoothStatus.sortFunction);
    }
    // The fork's firstActiveDevice: the first connected device in BlueZ's own order, not the sorted list's first,
    // so the bar names the same device the fork would when several are connected
    readonly property var firstActiveDevice: {
        const list = Bluetooth.devices.values;
        for (let i = 0; i < list.length; i++) {
            if (root.isConnected(list[i]))
                return list[i];
        }
        return null;
    }
    readonly property var primaryConnectedDevice: root.firstActiveDevice
    readonly property var primaryBatteryDevice: {
        if (root.hasBattery(root.primaryConnectedDevice))
            return root.primaryConnectedDevice;
        for (let i = 0; i < root.connectedDevices.length; i++) {
            if (root.hasBattery(root.connectedDevices[i]))
                return root.connectedDevices[i];
        }
        return null;
    }
}
