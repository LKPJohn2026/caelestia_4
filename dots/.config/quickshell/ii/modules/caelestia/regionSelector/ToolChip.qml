import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters

// caelestia4: a pill button for the region tools / screen translator toolbars. checked = filled primary;
// text is optional (icon-only when empty). compact: only a checked one shows its text.
StyledRect {
    id: root

    property string icon
    property string text
    property bool checked
    property bool danger
    property bool compact
    readonly property alias hovered: state.containsMouse // caelestia4: for a line that names it
    readonly property bool showsText: text !== "" && (checked || !compact)
    // With its text, whether that is shown or not: a toolbar finds out from it whether it has to be compact
    readonly property real fullWidth: iconItem.implicitWidth + (text ? row.spacing + label.implicitWidth + Tokens.padding.large * 2 : Tokens.padding.medium * 2)

    signal clicked

    implicitWidth: showsText ? fullWidth : iconItem.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: Math.max(row.implicitHeight + Tokens.padding.medium * 2, 44)
    radius: checked ? Tokens.rounding.medium : Tokens.rounding.full
    color: checked ? Colours.palette.m3primary : danger ? Colours.palette.m3errorContainer : "transparent"

    Behavior on radius {
        Anim {
            type: Anim.FastSpatial
        }
    }

    StateLayer {
        id: state

        radius: root.radius
        color: root.checked ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
        onClicked: root.clicked()
    }

    RowLayout {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.small

        MaterialIcon {
            id: iconItem

            text: root.icon
            fill: root.checked ? 1 : 0
            color: root.checked ? Colours.palette.m3onPrimary : root.danger ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.medium
        }

        StyledText {
            id: label

            visible: root.showsText
            text: root.text
            color: root.checked ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
            font: Tokens.font.body.medium
        }
    }
}
