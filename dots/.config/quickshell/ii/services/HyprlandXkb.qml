pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common

/**
 * Exposes the active Hyprland Xkb keyboard layout name and code for indicators.
 */
Singleton {
    id: root
    // You can read these
    property list<string> layoutCodes: []
    property var cachedLayoutCodes: ({})
    property string currentLayoutName: ""
    property string currentLayoutCode: ""
    // For the service
    property var baseLayoutFilePath: "/usr/share/X11/xkb/rules/base.lst"
    property bool needsLayoutRefresh: false
    // caelestia4: Caelestia4.Native's HyprIpc (reads Hyprland's socket, no hyprctl fork), made at run time so a missing
    // module cannot stop this singleton (and the lock screen that reads it) loading; null when it is not there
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

    // Find out available layouts and current active layout. Should only be necessary on init
    function fetchLayouts() {
        const ipc = _ipc();
        if (!ipc) {
            fetchLayoutsProc.running = true;
            return;
        }
        ipc.requestJson("devices", (ok, data) => {
            if (ok)
                root.applyDevices(data);
            else
                console.warn("[HyprlandXkb] Could not read Hyprland's devices");
        });
    }

    // parsedOutput: the parsed `devices` reply
    function applyDevices(parsedOutput) {
        const hyprlandKeyboard = parsedOutput["keyboards"].find(kb => kb.main === true);
        root.layoutCodes = hyprlandKeyboard["layout"].split(",");
        root.currentLayoutName = hyprlandKeyboard["active_keymap"];
        // console.log("[HyprlandXkb] Fetched | Layouts (multiple: " + (root.layoutCodes.length > 1) + "): "
        //     + root.layoutCodes.join(", ") + " | Active: " + root.currentLayoutName);
    }

    Component.onCompleted: fetchLayouts()

    // Update the layout code according to the layout name (Hyprland gives the name not the code)
    onCurrentLayoutNameChanged: root.updateLayoutCode()
    function updateLayoutCode() {
        if (cachedLayoutCodes.hasOwnProperty(currentLayoutName)) {
            root.currentLayoutCode = cachedLayoutCodes[currentLayoutName];
        } else {
            getLayoutProc.running = true;
        }
    }

    // Get the layout code from the base.lst file by grabbing the line with the current layout name
    Process {
        id: getLayoutProc
        command: ["cat", root.baseLayoutFilePath]

        stdout: StdioCollector {
            id: layoutCollector

            onStreamFinished: {
                const lines = layoutCollector.text.split("\n");
                const targetDescription = root.currentLayoutName;
                const foundLine = lines.find(line => {
                    // Skip comment lines and empty lines
                    if (!line.trim() || line.trim().startsWith('!'))
                        return false;

                    // Match layout: (whitespace + ) key + whitespace + description
                    const matchLayout = line.match(/^\s*(\S+)\s+(.+)$/);
                    if (matchLayout && matchLayout[2] === targetDescription) {
                        root.cachedLayoutCodes[matchLayout[2]] = matchLayout[1];
                        root.currentLayoutCode = matchLayout[1];
                        return true;
                    }

                    // Match variant: (whitespace + ) variant + whitespace + key + whitespace + description
                    const matchVariant = line.match(/^\s*(\S+)\s+(\S+)\s+(.+)$/);
                    if (matchVariant && matchVariant[3] === targetDescription) {
                        const complexLayout = matchVariant[2] + matchVariant[1];
                        root.cachedLayoutCodes[matchVariant[3]] = complexLayout;
                        root.currentLayoutCode = complexLayout;
                        return true;
                    }
                    
                    return false;
                });
                // console.log("[HyprlandXkb] Found line:", foundLine);
                // console.log("[HyprlandXkb] Layout:", root.currentLayoutName, "| Code:", root.currentLayoutCode);
                // console.log("[HyprlandXkb] Cached layout codes:", JSON.stringify(root.cachedLayoutCodes, null, 2));
            }
        }
    }

    // Fallback for when HyprIpc is not there (see _ipc)
    Process {
        id: fetchLayoutsProc
        command: ["hyprctl", "-j", "devices"]

        stdout: StdioCollector {
            id: devicesCollector
            onStreamFinished: root.applyDevices(JSON.parse(devicesCollector.text))
        }
    }

    // Update the layout name when it changes
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activelayout") {
                if (root.needsLayoutRefresh) {
                    root.needsLayoutRefresh = false;
                    root.fetchLayouts();
                }

                // If there's only one layout, the updated layout is always the same
                if (root.layoutCodes.length <= 1) return;

                // Update when layout might have changed
                const dataString = event.data;
                root.currentLayoutName = dataString.substring(dataString.indexOf(",") + 1);

                // Update layout for on-screen keyboard (osk)
                Config.options.osk.layout = root.currentLayoutName.split(" (")[0];
            } else if (event.name == "configreloaded") {
                // Mark layout code list to be updated when config is reloaded
                root.needsLayoutRefresh = true;
            }
        }
    }
}
