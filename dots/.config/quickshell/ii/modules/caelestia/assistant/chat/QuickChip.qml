// caelestia4: a small chip of the assistant's composer: an icon, a label that elides past maximumLabelWidth (the full
// text in the tooltip) and an optional drop-down arrow. Squeezed, only the label shrinks: the icon keeps its room.
// Not an IconButton (the composer's mic is its one tonal round IconButton)
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.common.widgets as E4W // caelestia4: keep (StyledToolTip)
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

StyledRect {
    id: root

    property string icon
    property string text
    property string tooltip
    property bool dropDown: false
    property bool open: false // its picker is shown: the arrow turns, the chip is selected
    property bool selected: false
    property real maximumLabelWidth: Math.round(170 * Math.max(1, Config.appearance.font.scale))
    readonly property bool highlighted: root.open || root.selected

    signal clicked

    implicitWidth: chipRow.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: chipRow.implicitHeight + Tokens.padding.small * 2
    Layout.minimumWidth: chipIcon.implicitWidth + Tokens.padding.medium * 2
    clip: true
    radius: Tokens.rounding.full
    color: root.highlighted ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainerHighest

    Accessible.role: Accessible.Button
    Accessible.name: root.tooltip !== "" ? root.tooltip : root.text

    StateLayer {
        id: chipLayer

        color: root.highlighted ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
        onClicked: root.clicked()
    }

    Row {
        id: chipRow

        anchors.left: parent.left
        anchors.leftMargin: Tokens.padding.medium
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            id: chipIcon

            anchors.verticalCenter: parent.verticalCenter
            visible: root.icon !== ""
            text: root.icon
            fill: root.highlighted ? 1 : 0
            color: root.highlighted ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3primary
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.text !== ""
            width: Math.min(implicitWidth, root.maximumLabelWidth)
            text: root.text
            elide: Text.ElideRight
            font: Tokens.font.label.medium
            color: root.highlighted ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
        }

        MaterialIcon {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.dropDown
            text: "arrow_drop_down"
            rotation: root.open ? 180 : 0
            color: root.highlighted ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant

            Behavior on rotation {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }
    }

    E4W.StyledToolTip {
        text: root.tooltip !== "" ? root.tooltip : root.text
        extraVisibleCondition: false
        alternativeVisibleCondition: chipLayer.containsMouse
    }
}
