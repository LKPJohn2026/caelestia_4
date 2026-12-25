pragma Singleton
import Quickshell

// services/SelectionAsk.qml as the bind calls it: each call is logged with the window's class, nothing is read
Singleton {
    property var calls: []
    signal failed(why: string)
    function ask(windowClass) {
        calls = calls.concat([windowClass]);
    }
}
