// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/WindowGlass.qml; caelestia4 changes: a stub that draws nothing (glass is not ported)
import QtQuick

// caelestia4: the fork's WindowGlass blurred the wallpaper behind a bar, dock or popup surface (wallpaper capture,
// GlassFloating window tracking, a shader through FrostedGlass). This shell marks that glass "not ported"
// (Config.options.background.widgets.glass), so this is a plain rectangle that is never drawn: the fork's callers set
// it on top of a surface that already paints its own colour (`tint` is that same colour), so drawing nothing keeps
// their look and costs nothing. It keeps the fork's properties so the bar, dock and frame files compile unchanged.
// The four corner radii are Rectangle's own; like the fork, they follow cardRadius unless set.
Rectangle {
    id: root

    property real cardRadius: 0
    property color tint: "transparent"
    property bool glassEnabled: true
    property bool fullscreenSurface: false
    property real tintStrength: 0
    property real flareLeft: 0
    property real flareRight: 0
    property real hangLeft: 0
    property real hangRight: 0
    property int edge: 0
    // The fork's "glass is on" flags, constant here so callers that read them take the solid path
    readonly property bool live: false
    readonly property bool tracking: false

    radius: root.cardRadius
    color: "transparent"
    visible: false
}
