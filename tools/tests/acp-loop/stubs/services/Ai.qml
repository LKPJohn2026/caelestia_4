pragma Singleton
import Quickshell

// The built-in assistant as AcpClient.qml's panic() reaches it: stopTurn() is counted (hands.qml reads stops)
Singleton {
    property int stops: 0
    function stopTurn() {
        stops += 1;
    }
}
