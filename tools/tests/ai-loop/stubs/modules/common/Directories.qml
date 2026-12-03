pragma Singleton
import Quickshell

Singleton {
    readonly property string home: "file://" + Quickshell.env("HOME")
    readonly property string state: "file://" + Quickshell.env("HOME") + "/.local/state/quickshell"
    property string scriptPath: Quickshell.shellPath("scripts")
    readonly property string tempBase: Quickshell.env("XDG_RUNTIME_DIR") + "/caelestia4-temp"
    property string shellConfig: Quickshell.env("HOME") + "/.config/illogical-impulse"
    property string defaultAiPrompts: Quickshell.shellPath("defaults/ai/prompts")
    property string userAiPrompts: shellConfig + "/ai/prompts"
    property string aiChats: Quickshell.env("HOME") + "/.local/state/quickshell/user/ai/chats"
    property string aiInteractions: Quickshell.env("HOME") + "/.cache/quickshell/ai/interactions"
}
