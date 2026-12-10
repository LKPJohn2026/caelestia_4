// caelestia4: base for the Assistant's small pill buttons (search query, source, language): Caelestia surface,
// state layer, clicked signal. Put the content inside; size follows it.
import QtQuick
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

StyledRect {
    id: root

    default property alias content: row.data
    property color colBackground: Colours.palette.m3surfaceContainerHighest
    property real horizontalPadding: Tokens.padding.medium
    readonly property alias hovered: stateLayer.containsMouse
    // caelestia4: never wider than its parent (a Flow of chips); a label sets its width from labelRoom and elides
    property real maximumWidth: parent ? parent.width : Infinity
    readonly property real labelRoom: Math.max(0, maximumWidth - horizontalPadding * 2)

    signal clicked

    implicitWidth: Math.min(row.implicitWidth + horizontalPadding * 2, maximumWidth)
    implicitHeight: Math.max(30, row.implicitHeight + Tokens.padding.small * 2)
    radius: Tokens.rounding.full
    color: colBackground
    clip: true

    StateLayer {
        id: stateLayer

        radius: root.radius
        onClicked: root.clicked()
    }

    Row {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall
    }
}
