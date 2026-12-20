// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/FrostedGlass.qml; caelestia4 changes: a stub that draws nothing (glass is not ported)
import QtQuick

// caelestia4: the fork's FrostedGlass was the shader WindowGlass drew through (a capture of `blurSource` bent and
// tinted per the fork's glass settings). Glass is not ported here (Config.options.background.widgets.glass), so this
// is a plain rectangle that is never drawn and captures nothing. blurSource is optional here, unlike the fork's
// required one, so a stub never forces a caller to find a source. The fork's other inputs are kept so callers compile.
Rectangle {
    id: root

    property Item blurSource: null
    property real cardRadius: 30
    property color tint: "white"
    property real tintOpacity: 0
    property real flareLeft: 0
    property real flareRight: 0
    property real hangLeft: 0
    property real hangRight: 0
    property int edge: 0
    property real trackX: 0
    property real trackY: 0

    radius: root.cardRadius
    color: "transparent"
    visible: false
}
