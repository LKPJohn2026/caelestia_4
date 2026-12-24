import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

// The shell's own settings file (modules/common/SettingsFile.qml) with a small adapter. run.sh prepares the file, and
// says with CHANGE_AFTER (ms after ready) when a setting changes, as in Nexus
ShellRoot {
    id: root

    function say(what: string): void {
        console.log(`${what} name=${options.name} size=${options.size} on=${options.sub.on}`);
    }

    SettingsFile {
        id: file

        path: Quickshell.env("FILE")
        onReadyChanged: {
            root.say("READY");
            if (Number(Quickshell.env("CHANGE_AFTER")) > 0)
                change.start();
        }
        onFoundDamaged: (start, restored, keptAs) => console.log(`DAMAGED start=${start} restored=${restored} kept=${keptAs !== ""}`)

        JsonAdapter {
            id: options

            property string name: "default"
            property int size: 1
            property JsonObject sub: JsonObject {
                property bool on: false
            }
        }
    }

    Timer {
        id: change
        interval: Number(Quickshell.env("CHANGE_AFTER"))
        onTriggered: {
            options.size = 99;
            if (!Quickshell.env("CHANGE_AGAIN"))
                return;
            // Another change once the write of that one has started, and before it can be done
            file.writeTimer.stop();
            file.writeTimer.triggered();
            options.name = "later";
        }
    }

    Timer {
        running: true
        interval: Number(Quickshell.env("RUN_FOR") || 1800)
        onTriggered: {
            root.say("END");
            Qt.quit();
        }
    }
}
