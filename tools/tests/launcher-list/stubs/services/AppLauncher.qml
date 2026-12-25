pragma Singleton
import Quickshell

// Test-only stand-in for services/AppLauncher.qml: what would be started is noted, nothing is
Singleton {
    property var calls: []
    function exec(command) {
        calls = calls.concat([command.join(" ")]);
    }
    function execInTerminal(command) {
        calls = calls.concat(["terminal " + command.join(" ")]);
    }
    function launch(entry) {
        calls = calls.concat(["app " + entry.id]);
    }
    function launchAction(entry, action) {
        calls = calls.concat(["app " + entry.id + ":" + action.id]);
    }
}
