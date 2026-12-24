pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters

// caelestia4: Passwordless sudo's panel below the quick toggles: what it allows, then for how long. Opened by a click on
// the toggle while it is off, or a right-click at any time. Choosing a time asks for the password (adapters/PasswordlessSudo)
StyledRect {
    id: root

    signal closeRequested
    signal chosen(choice: string)

    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.medium
    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Passwordless sudo")
                font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
                elide: Text.ElideRight
            }

            IconButton {
                type: IconButton.Text
                icon: "close"
                onClicked: root.closeRequested()
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: PasswordlessSudo.active
            text: PasswordlessSudo.untilText
            color: Colours.palette.m3error
        }

        StyledText {
            Layout.fillWidth: true
            text: PasswordlessSudo.active ? Tr.tr("Any program running as you, AI agents included, can change anything on this computer now. What it changes stays after this ends") : Tr.tr("Lets sudo run with no password for a while. Any program running as you, AI agents included, can then change anything on this computer, and what it changes stays")
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.Wrap
        }

        // As many in a line as fit: the last one is long in some languages
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            spacing: Tokens.spacing.small

            Repeater {
                model: PasswordlessSudo.choices

                TextButton {
                    required property string modelData

                    type: TextButton.Tonal
                    isRound: true
                    text: PasswordlessSudo.choiceLabel(modelData)
                    disabled: PasswordlessSudo.busy
                    onClicked: root.chosen(modelData)
                }
            }
        }
    }
}
