pragma Singleton
import Quickshell

// The two folders CrashWatch.qml uses. state is a file:// URL, as StandardPaths gives it; scriptPath is changed by
// shell.qml between the real crash-report.py (CW_REAL) and the scripted one (CW_FAKE)
Singleton {
    readonly property string state: "file://" + Quickshell.env("XDG_STATE_HOME")
    property string scriptPath: Quickshell.env("CW_REAL")
}
