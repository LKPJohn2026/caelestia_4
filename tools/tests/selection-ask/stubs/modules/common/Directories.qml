pragma Singleton
import Quickshell

Singleton {
    readonly property string scriptPath: Quickshell.shellPath("scripts")
}
