pragma Singleton
import Quickshell
import QtQuick

// What MprisController.qml reads of the real one
Singleton {
    property QtObject options: QtObject {
        property QtObject bar: QtObject {
            property QtObject media: QtObject {
                property string preferredPlayer: ""
            }
        }
        property QtObject media: QtObject {
            property bool filterDuplicatePlayers: true
        }
    }
}
