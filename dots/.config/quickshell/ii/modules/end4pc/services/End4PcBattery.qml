// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), services/Battery.qml (chargeCycles only); caelestia4 changes: only the member this shell's Battery lacks
pragma Singleton

import Quickshell
import Quickshell.Services.UPower

// caelestia4: the fork's Battery.chargeCycles, for its bar's battery popup (critique B3). The rest of the fork's Battery
// API (percentage, isCharging, health, timeToEmpty, ...) is this shell's Battery service, read as before.
Singleton {
    id: root

    // Charge cycles of the laptop battery as UPower reports them; -1 when there is none or UPower does not know
    readonly property int chargeCycles: {
        const devList = UPower.devices.values;
        for (let i = 0; i < devList.length; ++i) {
            const dev = devList[i];
            if (dev.isLaptopBattery)
                return dev.chargeCycles ?? -1;
        }
        return -1;
    }
}
