pragma Singleton
import Quickshell

// The folders AcpClient.qml, Dictation.qml and AiChat.qml use, under the made-up HOME and runtime directory of run.sh
Singleton {
    readonly property string home: "file://" + Quickshell.env("HOME")
    readonly property string state: "file://" + Quickshell.env("HOME") + "/.local/state/quickshell"
    property string scriptPath: Quickshell.shellPath("scripts")
    readonly property string tempBase: Quickshell.env("XDG_RUNTIME_DIR") + "/caelestia4-temp"
    property string shellConfig: Quickshell.env("HOME") + "/.config/illogical-impulse"
    property string cliphistDecode: Quickshell.env("XDG_RUNTIME_DIR") + "/cliphist-decode"
}
