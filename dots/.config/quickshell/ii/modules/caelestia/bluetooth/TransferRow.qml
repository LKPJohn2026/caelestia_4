pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import "../../../services/ai/safety.js" as Safety

// One file sent or received over Bluetooth. transfer: { id, incoming, name, device, size (0 = unknown), transferred,
// status: "queued"|"active"|"saving"|"complete"|"error"|"cancelled", error (a text to show) }. Names may come from the other
// device: they are cleaned here and shown as plain text. In a list, key the rows by id: a model of the objects
// themselves would rebuild the row, and drop a press on Cancel, at every progress update.
Item {
    id: root

    required property var transfer
    readonly property string transferId: transfer?.id ?? ""
    readonly property string status: transfer?.status ?? ""
    readonly property bool running: status === "queued" || status === "active"
    readonly property real size: Math.max(0, Number(transfer?.size) || 0)
    readonly property real transferred: Math.max(0, Number(transfer?.transferred) || 0)
    readonly property string statusText: {
        if (running && transfer.cancelling)
            return Tr.tr("Cancelling…");
        if (running && transfer.connecting)
            return Tr.tr("Connecting…");
        switch (status) {
        case "queued":
            return Tr.trCtx("Waiting", "bluetooth file transfer state");
        case "active":
            // TRANSLATORS: %1 = amount transferred so far, %2 = file size, both with units
            return size > 0 ? Tr.trCtx("%1 of %2", "bluetooth file transfer progress").arg(Units.formatBytes(Math.min(transferred, size))).arg(Units.formatBytes(size)) : Units.formatBytes(transferred);
        case "saving":
            return Tr.tr("Saving…");
        case "complete":
            return Tr.tr("Done");
        case "cancelled":
            return Tr.trCtx("Cancelled", "bluetooth file transfer state");
        case "error":
            return oneLine(transfer?.error) || Tr.trCtx("Failed", "bluetooth file transfer state");
        default:
            return "";
        }
    }

    signal cancelRequested(id: string)

    function oneLine(text: string): string {
        return Safety.visibleText(text ?? "").replace(/\n/g, "⏎");
    }

    implicitWidth: Math.round(360 * Math.max(1, Config.appearance.font.scale))
    implicitHeight: content.implicitHeight

    RowLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.medium

        MaterialIcon {
            objectName: "transferIcon"
            text: root.status === "complete" ? "check_circle" : root.status === "cancelled" ? "cancel"
                : root.status === "error" ? "error" : root.transfer?.incoming ? "download" : "upload"
            color: root.status === "error" ? Colours.palette.m3error
                : root.status === "cancelled" ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3primary
            fontStyle: Tokens.font.icon.medium
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            StyledText {
                objectName: "transferName"
                Layout.fillWidth: true
                text: root.oneLine(root.transfer?.name)
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                maximumLineCount: 1
            }

            StyledProgressBar {
                objectName: "transferProgress"
                Layout.fillWidth: true
                visible: root.running || root.status === "saving"
                // Stopped when hidden, so a finished row does not keep the window redrawing.
                indeterminate: visible && root.status === "active" && root.size <= 0
                value: root.status === "saving" ? 1 : root.size > 0 ? Math.min(1, root.transferred / root.size) : 0
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    objectName: "transferDevice"
                    Layout.fillWidth: true
                    text: root.oneLine(root.transfer?.device)
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    maximumLineCount: 1
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }

                StyledText {
                    objectName: "transferStatus"
                    Layout.maximumWidth: root.width * 0.6
                    text: root.statusText
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: root.status === "error" ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }

        TextButton {
            // The row can be given another transfer while the button is held down.
            property string pressedId: ""

            objectName: "transferCancel"
            visible: root.running && !root.transfer.cancelling
            activeFocusOnTab: false
            type: TextButton.Tonal
            text: Tr.tr("Cancel")
            onPressedChanged: if (pressed) pressedId = root.transferId
            onClicked: {
                if (pressedId && pressedId === root.transferId)
                    root.cancelRequested(pressedId);
            }
        }
    }
}
