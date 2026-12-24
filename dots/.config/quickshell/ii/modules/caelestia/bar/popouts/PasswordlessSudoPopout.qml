pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters

// caelestia4: the popout of the bar's red icon while sudo asks for no password: until when, what that means, and off
ColumnLayout {
    id: root

    required property PopoutState popouts

    spacing: Tokens.spacing.medium

    // Its icon is gone then
    Connections {
        function onActiveChanged(): void {
            if (!PasswordlessSudo.active)
                root.popouts.hasCurrent = false;
        }

        target: PasswordlessSudo
    }

    RowLayout {
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: PasswordlessSudo.active ? "lock_open" : "lock"
            color: PasswordlessSudo.active ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            fill: 1
        }

        StyledText {
            text: PasswordlessSudo.active ? Tr.tr("Passwordless sudo is on") : Tr.tr("Passwordless sudo is off")
            font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
        }
    }

    StyledText {
        visible: PasswordlessSudo.active
        text: PasswordlessSudo.untilText
        color: Colours.palette.m3error
    }

    StyledText {
        Layout.preferredWidth: Math.round(280 * Math.max(1, Config.appearance.font.scale))
        text: PasswordlessSudo.active ? Tr.tr("Any program running as you, AI agents included, can change anything on this computer now. What it changes stays after this ends") : Tr.tr("sudo asks for your password again")
        color: Colours.palette.m3onSurfaceVariant
        wrapMode: Text.Wrap
    }

    IconTextButton {
        visible: PasswordlessSudo.active
        inactiveColour: Colours.palette.m3error
        inactiveOnColour: Colours.palette.m3onError
        verticalPadding: Tokens.padding.extraSmall
        icon: "lock"
        text: Tr.tr("Turn off now")
        disabled: PasswordlessSudo.busy
        onClicked: PasswordlessSudo.turnOff()
    }
}
