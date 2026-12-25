pragma Singleton
import Quickshell
import qs.modules.caelestia.adapters as CA

// Test-only stand-in, copied over the shell copy by run.sh: the real one locks and suspends through commands
Singleton {
    function lock() { CA.SessionCommands.exec(["lock"]); }
    function suspend() { CA.SessionCommands.exec(["suspend"]); }
    function launchTaskManager() { CA.SessionCommands.exec(["taskManager"]); }
    function rebootToFirmware() { CA.SessionCommands.exec(["firmware"]); }
}
