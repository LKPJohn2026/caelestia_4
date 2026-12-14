pragma Singleton
import QtQuick
import Quickshell

// caelestia4: only the two Nexus settings read by the fake workers.
Singleton {
    property QtObject options: QtObject {
        property QtObject policies: QtObject { property int ai: 1 }
        property QtObject ai: QtObject {
            property QtObject review: QtObject { property bool enabled: false }
        }
    }
}
