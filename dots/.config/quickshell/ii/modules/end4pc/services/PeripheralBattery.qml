// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/PeripheralBattery.qml; caelestia4 changes: a stub with the same API that reports no devices and sends no notifications
pragma Singleton

import Quickshell

// caelestia4: the fork's battery list for mice, keyboards and headsets, read by its bar's battery popup. A stub here
// (plan PR3 allows it): the fork's version also sends its own low-battery notifications, which needs battery.peripheral*
// keys this shell does not have, and a second notifier beside this shell's battery warnings would only duplicate them.
// With no devices the popup's peripheral section stays empty.
Singleton {
    id: root

    readonly property var devices: []
    readonly property var lowDevices: []

    function isDraining(dev: var): bool {
        return false;
    }
    function isLow(dev: var): bool {
        return false;
    }
    function isCritical(dev: var): bool {
        return false;
    }
}
