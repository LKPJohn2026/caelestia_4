pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

/**
 * A service that provides access to Hyprland keybinds.
 * Uses the `get_keybinds.py` script to parse comments in config files in a certain format and convert to JSON.
 */
Singleton {
    id: root
    property var keybinds: []
    property var keybindCategories: []
    // caelestia4: Caelestia4.Native's HyprIpc (reads Hyprland's socket, no hyprctl fork), made at run time so a missing
    // module cannot stop this singleton loading; null when it is not there
    property var _hyprIpcHolder: null
    property bool _hyprIpcTried: false

    // caelestia4: HyprIpc when it is installed and Hyprland's socket is there, else null (then the hyprctl Process)
    function _ipc() {
        if (!_hyprIpcTried) {
            _hyprIpcTried = true;
            try {
                _hyprIpcHolder = Qt.createQmlObject("import QtQml\nimport Caelestia4.Native\nQtObject { readonly property QtObject ipc: HyprIpc }", root, "HyprIpcGuard");
            } catch (e) {
                _hyprIpcHolder = null;
            }
        }
        const ipc = _hyprIpcHolder?.ipc ?? null;
        return ipc && ipc.available ? ipc : null;
    }

    function reload() {
        const ipc = _ipc();
        if (!ipc) {
            getKeybinds.running = true;
            return;
        }
        ipc.requestJson("binds", (ok, data, raw) => {
            if (ok && Array.isArray(data))
                root.applyKeybinds(data);
            else
                console.error("[CheatsheetKeybinds] Error parsing keybinds:", raw.slice(0, 200));
        });
    }

    // binds: the parsed `binds` reply
    function applyKeybinds(binds) {
        try {
            root.keybinds = binds
            var groups = []
            for (var i = 0; i < root.keybinds.length; i++) {
                var bind = root.keybinds[i].description
                var group = bind.substring(0, bind.indexOf(":"))
                if (!groups.includes(group) && group.length > 0) {
                    groups.push(group)
                }
            }
            root.keybindCategories = groups
        } catch (e) {
            console.error("[CheatsheetKeybinds] Error parsing keybinds:", e)
        }
    }

    Component.onCompleted: reload()

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name == "configreloaded") {
                root.reload()
            }
        }
    }

    // Fallback for when HyprIpc is not there (see _ipc)
    Process {
        id: getKeybinds
        command: ["hyprctl", "binds", "-j"]
        
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.applyKeybinds(JSON.parse(text))
                } catch (e) {
                    console.error("[CheatsheetKeybinds] Error parsing keybinds:", e)
                }
            }
        }
    }
}
