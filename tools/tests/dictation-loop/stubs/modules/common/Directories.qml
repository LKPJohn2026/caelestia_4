pragma Singleton
import Quickshell

// The one folder Dictation.qml uses, under the made-up runtime directory of run.sh
Singleton {
    readonly property string tempBase: Quickshell.env("XDG_RUNTIME_DIR") + "/caelestia4-temp"
}
