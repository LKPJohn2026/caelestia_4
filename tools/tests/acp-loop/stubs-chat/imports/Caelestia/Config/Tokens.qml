pragma Singleton
import QtQuick

// acp-loop's chat run: the Caelestia plugin's Tokens, only the sizes and fonts the chat reads (the real plugin is not
// needed)
QtObject {
    property QtObject padding: QtObject {
        property real extraSmall: 2
        property real small: 4
        property real medium: 8
        property real large: 12
    }
    property QtObject rounding: QtObject {
        property real extraSmall: 2
        property real small: 4
        property real medium: 8
        property real large: 12
        property real extraLarge: 20
        property real full: 100
    }
    property QtObject spacing: QtObject {
        property real extraSmall: 2
        property real small: 4
        property real medium: 8
    }
    property QtObject font: QtObject {
        property QtObject body: QtObject {
            property font small: Qt.font({ "pixelSize": 12 })
            property font medium: Qt.font({ "pixelSize": 14 })
        }
        property QtObject label: QtObject {
            property font small: Qt.font({ "pixelSize": 11 })
            property font medium: Qt.font({ "pixelSize": 12 })
        }
    }
}
