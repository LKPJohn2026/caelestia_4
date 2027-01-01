pragma Singleton
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.caelestia.adapters as CA // caelestia4: keep (SessionCommands: an update before a power-off)

Singleton {
    id: root

    function closeAllWindows() {
        HyprlandData.windowList.map(w => w.pid).forEach(pid => {
            Quickshell.execDetached(["kill", pid]);
        });
    }

    function changePassword() {
        AppLauncher.exec(["bash", "-c", `${Config.options.apps.changePassword}`]);
    }

    function lock() {
        Quickshell.execDetached(["loginctl", "lock-session"]);
    }

    function suspend() {
        Quickshell.execDetached(["bash", "-c", "systemctl suspend || loginctl suspend"]);
    }

    function logout() {
        closeAllWindows();
        Quickshell.execDetached(["pkill", "-i", "Hyprland"]);
    }

    function launchTaskManager() {
        AppLauncher.exec(["bash", "-c", `${Config.options.apps.taskManager}`]);
    }

    function hibernate() {
        Quickshell.execDetached(["bash", "-c", `systemctl hibernate || loginctl hibernate`]);
    }

    // caelestia4: power-offs and restarts go through SessionCommands, which installs updates first when Update before
    // shutting down is on (the lock screen's buttons: no terminal over the lock, the update still runs), else runs
    // at once. The windows aren't closed first: the request can still be refused, or cancelled in the update's
    // countdown, which must leave them open. Once it is accepted, the power-off closes them itself
    function poweroff() {
        CA.SessionCommands.power("poweroff", { visible: !GlobalStates.screenLocked });
    }

    function reboot() {
        CA.SessionCommands.power("reboot", { visible: !GlobalStates.screenLocked });
    }

    // caelestia4: a restart too, so it updates first as well; the firmware setup flag stays in the command run at the end
    function rebootToFirmware() {
        CA.SessionCommands.power("reboot", { visible: !GlobalStates.screenLocked }, ["systemctl", "reboot", "--firmware-setup"]);
    }
}
