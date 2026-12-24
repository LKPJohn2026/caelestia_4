import QtQuick
import Quickshell
import Caelestia.Config

// shell.json, which the Caelestia plugin reads and writes (Settings/settingsfile.cpp)
ShellRoot {
    id: root

    function say(what: string): void {
        console.log(`${what} timeout=${GlobalConfig.notifs.defaultExpireTimeout} expire=${GlobalConfig.notifs.expire}`);
    }

    Timer {
        running: true
        interval: 300
        onTriggered: {
            root.say("READY");
            if (Quickshell.env("CHANGE_AFTER"))
                change.start();
        }
    }

    Timer {
        id: change
        interval: Number(Quickshell.env("CHANGE_AFTER"))
        onTriggered: GlobalConfig.notifs.groupPreviewNum = 7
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
