pragma Singleton
import Quickshell

// caelestia4: the chat run's stand-in for services/HyprlandKeybinds.qml: no `hyprctl binds -j`, the dictation key
// remapped (in the shape Hyprland's Lua config reports a global bind), so the input's hint must name the live keys
Singleton {
    property var keybinds: [{ "modmask": 64 + 8, "submap": "", "key": "v", "keycode": 0, "release": false,
        "dispatcher": "HL.Dispatcher(global)", "arg": "31", "description": "Shell: Dictate into the assistant" }]
}
