pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components

// Rows for a list of transfers (see TransferRow), on a card of their own.
StyledRect {
    id: root

    required property var transfers

    signal cancelRequested(id: string)

    visible: transfers.length > 0
    implicitHeight: rows.implicitHeight + 2 * Tokens.padding.large
    radius: Tokens.rounding.large
    color: Colours.palette.m3surfaceContainerHigh

    ColumnLayout {
        id: rows

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        Repeater {
            model: ScriptModel {
                values: root.transfers.map(t => t.id)
            }

            TransferRow {
                required property string modelData

                Layout.fillWidth: true
                transfer: root.transfers.find(t => t.id === modelData) ?? null
                onCancelRequested: id => root.cancelRequested(id)
            }
        }
    }
}
