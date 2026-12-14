pragma Singleton
import Quickshell

Singleton {
    readonly property string scriptPath: Quickshell.shellPath("scripts")
    readonly property string tempBase: Quickshell.env("XDG_RUNTIME_DIR") + "/caelestia4-temp"
}
