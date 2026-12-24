import QtQuick
import Quickshell
import Caelestia4.Native
import qs
import qs.services
import qs.modules.common

ShellRoot {
    readonly property var service: BluetoothAgentService

    Timer {
        interval: 50
        running: true
        repeat: true
        property int step: 0
        onTriggered: {
            switch (step) {
            case 0:
                if (service.active || BluetoothAgent.enabled || !BluetoothAgent.locked
                    || service.safeName("a\nb\u202ec") !== "a⏎b⟨U+202E⟩c")
                    break;
                Config.optIn = true;
                ++step;
                return;
            case 1:
                if (BluetoothAgent.locked)
                    return;
                if (!BluetoothAgent.enabled || service.active || service.answer("stale", true, ""))
                    break;
                GlobalStates.screenLocked = true;
                ++step;
                return;
            case 2:
                if (!BluetoothAgent.locked)
                    break;
                GlobalStates.screenLocked = false;
                GlobalStates.hyprlockAt = Date.now();
                ++step;
                return;
            case 3:
                if (!BluetoothAgent.locked || !service.hyprlockUp)
                    break;
                // No-match during startup must keep the launch grace.
                if (Date.now() - GlobalStates.hyprlockAt < 2500)
                    return;
                ++step;
                return;
            case 4:
                // Below the service's launch grace of 10 s: after that it would unlock without having seen hyprlock at all
                if (BluetoothAgent.locked && Date.now() - GlobalStates.hyprlockAt < 9000)
                    return;
                if (BluetoothAgent.locked || service.hyprlockUp)
                    break;
                Config.optIn = false;
                ++step;
                return;
            case 5:
                if (BluetoothAgent.enabled || !BluetoothAgent.locked)
                    break;
                console.log("SERVICE PASS");
                Qt.quit();
                return;
            }
            console.error("SERVICE FAIL", step);
            Qt.quit();
        }
    }
}
