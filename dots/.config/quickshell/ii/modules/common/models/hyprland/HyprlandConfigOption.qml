pragma ComponentBehavior: Bound
import QtQml
import QtQuick
import Quickshell.Io
import qs.services
import "../"

NestableObject {
    id: root

    required property string key
    // true while a read is under way (through HyprIpc, or the hyprctl fallback)
    property bool fetching: pending > 0 || fetchProc.running
    property bool set
    property var value

    property int pending: 0

    Component.onCompleted: fetch()

    Connections {
        target: HyprlandConfig
        function onReloaded() {
            root.fetch();
        }
    }

    // caelestia4: the read goes through HyprlandData's HyprIpc bridge (Hyprland's socket, no hyprctl fork per row);
    // without Caelestia4.Native it falls back to hyprctl
    function fetch() {
        const key = root.key;
        root.pending += 1;
        const sent = HyprlandData.requestJson("getoption " + key, (ok, data, raw) => {
            // the row may be gone by now (a settings page closed): its id reads as null then
            if (!root)
                return;
            root.pending -= 1;
            // "no such option" is not JSON: ok is false and nothing changes
            if (ok)
                root.apply(data);
            else if (raw.trim() != "no such option")
                console.log(`[HyprlandConfigOption] Failed to fetch option "${key}":\n  - Output: ${raw.trim()}`);
        });
        if (sent)
            return;
        root.pending -= 1;
        fetchProc.command = fetchProc.baseCommand.concat([key]);
        fetchProc.running = true;
    }

    // Note that the value is returned as "<data type>": <value>
    // It's the only field that isn't always in the same key so we put it in an else
    function apply(obj) {
        for (const key in obj) {
            if (key == "option")
                continue;
            else if (key == "set")
                root.set = obj[key];
            else
                root.value = obj[key];
        }
    }

    function setValue(newValue) {
        HyprlandConfig.set(root.key, newValue)
    }

    function reset() {
        HyprlandConfig.reset(root.key)
    }

    Process {
        id: fetchProc
        property list<string> baseCommand: ["hyprctl", "getoption", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text == "no such option")
                    return;
                try {
                    root.apply(JSON.parse(text));
                } catch (e) {
                    console.log(`[HyprlandConfigOption] Failed to fetch option "${root.key}":\n  - Output: ${text.trim()}\n  - Error: ${e}`);
                }
            }
        }
    }
}
