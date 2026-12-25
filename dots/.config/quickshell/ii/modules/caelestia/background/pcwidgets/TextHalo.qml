import QtQuick
import Qt5Compat.GraphicalEffects

/**
 * caelestia4: a soft edge around text on the bare wallpaper, as a layer's effect, for where the picture is too mixed for
 * any one colour of text. halo: black around light text, white around dark. Close and dense, since a wide soft shadow
 * leaves nothing around thin letters.
 */
DropShadow {
    property color halo: "black"

    radius: 8
    samples: 17
    spread: 0.5
    color: Qt.rgba(halo.r, halo.g, halo.b, 0.8)
    transparentBorder: true
}
