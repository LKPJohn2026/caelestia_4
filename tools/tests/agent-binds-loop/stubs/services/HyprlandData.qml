pragma Singleton
import Quickshell

// The focused window's class and the list of windows, set by shell.qml
Singleton {
    property string activeClass: ""
    property var windowList: []
}
