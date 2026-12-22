pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls

StyledRect {
    id: root

    required property var service
    readonly property string token: service.active ? (service.request?.token ?? "") : ""
    readonly property real size: Number(service.request?.size) || 0
    // The window hangs from its bottom edge: when a row under the card goes, Accept lands where its Cancel was.
    readonly property real windowHeight: Window.height
    readonly property bool guarded: !visible || !token || delay.running
    readonly property int inset: Tokens.padding.large

    visible: !!token
    implicitHeight: content.implicitHeight + 2 * inset
    radius: Tokens.rounding.large
    color: Colours.palette.m3surfaceContainerHigh

    onTokenChanged: delay.restart()
    onVisibleChanged: delay.restart()
    onWindowHeightChanged: delay.restart()
    Component.onCompleted: delay.restart()

    // Without its middle when it is long, so the extension always shows.
    function shortened(name: string): string {
        const chars = Array.from(name);
        return chars.length > 80 ? chars.slice(0, 50).join("") + "…" + chars.slice(-29).join("") : name;
    }

    Timer {
        id: delay
        interval: 500
    }

    // As in PairingRequestCard: a press answers only the request it began on.
    component Decision: TextButton {
        required property bool accept
        property string pressedToken: ""

        disabled: root.guarded
        activeFocusOnTab: false
        onPressedChanged: {
            if (pressed)
                pressedToken = disabled ? "" : root.token;
        }
        onClicked: {
            const captured = pressedToken;
            pressedToken = "";
            if (!disabled && captured && captured === root.token)
                root.service.answer(captured, accept);
        }
    }

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.inset
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "download"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Receive this file over Bluetooth?")
                wrapMode: Text.Wrap
                font: Tokens.font.title.medium
            }
        }

        StyledText {
            objectName: "receiveDevice"
            Layout.fillWidth: true
            text: root.service.deviceName
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            maximumLineCount: 1
            font: Tokens.font.body.large
        }

        StyledText {
            objectName: "receiveUnpaired"
            Layout.fillWidth: true
            visible: !root.service.paired
            wrapMode: Text.Wrap
            color: Colours.palette.m3error
            text: Tr.tr("This device isn't paired with this computer.")
        }

        StyledText {
            objectName: "receiveCovers"
            Layout.fillWidth: true
            visible: root.service.paired
            wrapMode: Text.Wrap
            color: Colours.palette.m3onSurfaceVariant
            text: Tr.tr("Accept also covers the next files of this transfer.")
        }

        StyledText {
            objectName: "receiveName"
            Layout.fillWidth: true
            text: root.shortened(root.service.fileName)
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
        }

        StyledText {
            objectName: "receiveSize"
            Layout.fillWidth: true
            color: Colours.palette.m3onSurfaceVariant
            text: root.size > 0 || root.service.request?.sized ? Units.formatBytes(root.size) : Tr.tr("Unknown size")
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.small

            Decision {
                objectName: "receiveReject"
                accept: false
                type: TextButton.Tonal
                text: Tr.tr("Reject")
            }

            Decision {
                objectName: "receiveAccept"
                accept: true
                text: Tr.tr("Accept")
            }
        }
    }
}
