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
    // them as before. With the update, the windows aren't closed first: its countdown can cancel the shutdown, which
    // must leave them open (the power-off closes them itself)
    function closeBeforePowerOff() {
        if (!CA.SessionCommands.enabled)
            closeAllWindows();
    }

    function poweroff() {
        closeBeforePowerOff();
        CA.SessionCommands.power("poweroff", { visible: !GlobalStates.screenLocked });
    }

    function reboot() {
        closeBeforePowerOff();
        CA.SessionCommands.power("reboot", { visible: !GlobalStates.screenLocked });
    }

    // caelestia4: a restart too, so it updates first as well; the firmware setup flag stays in the command run at the end
    function rebootToFirmware() {
        closeBeforePowerOff();
        CA.SessionCommands.power("reboot", { visible: !GlobalStates.screenLocked }, ["bash", "-c", "systemctl reboot --firmware-setup || loginctl reboot --firmware-setup"]);
    }
}
