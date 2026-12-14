pragma Singleton
import Quickshell

// The built-in assistant as AcpClient.qml's panic() reaches it: stopTurn() is counted (hands.qml reads stops)
Singleton {
    property bool stale: false
    function panicChanged() { return stale; }
    property int stops: 0
    function stopTurn() {
        stops += 1;
    }
}
