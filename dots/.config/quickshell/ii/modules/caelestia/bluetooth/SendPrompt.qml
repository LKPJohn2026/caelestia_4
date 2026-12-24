pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs
import qs.services as E4
import qs.modules.caelestia.adapters
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls

Scope {
    id: root
    readonly property var service: E4.BluetoothSendService
    readonly property alias windowLoader: loader

    IpcHandler {
        target: "bluetoothSend"
        function choose(paths: string): string { return root.service.choose(paths); }
    }

    LazyLoader {
        id: loader
        // Recreating the window on unlock puts it on the temporary lock workspace.
        active: root.service.opened

        FloatingWindow {
            id: win
            objectName: "sendWindow"
            readonly property var service: root.service
            readonly property ScreenName configScreenName: ScreenName { window: win }
            contentItem.Config.screen: configScreenName.name
            contentItem.Tokens.screen: configScreenName.name
            // Not Tr: the window rule finds this title in translations/*.json (title_patterns in rules.lua)
            title: E4.Translation.tr("Send via Bluetooth")
            color: Colours.palette.m3surface
            readonly property real textScale: Math.max(1, contentItem.Config.appearance.font.scale) // the text size set in Nexus
            implicitWidth: Math.round(500 * textScale)
            implicitHeight: Math.round(440 * textScale)
            minimumSize.width: Math.round(350 * textScale)
            minimumSize.height: Math.round(280 * textScale)
            onVisibleChanged: if (!visible && !GlobalStates.screenLocked) service.close()

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                StyledText {
                    Layout.fillWidth: true
                    text: win.title
                    font: Tokens.font.title.large
                }

                ListView {
                    id: fileList
                    StyledScrollBar.vertical: StyledScrollBar { flickable: fileList }
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: win.service.files.length > 0
                    clip: true
                    model: win.service.files
                    spacing: Tokens.spacing.small
                    delegate: StyledText {
                        required property string modelData
                        width: ListView.view.width
                        text: win.service.clean(modelData)
                        color: win.service.sendable.includes(modelData) ? Colours.palette.m3onSurface : Colours.palette.m3error
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: !!text
                    text: win.service.refreshing ? Tr.tr("Checking Bluetooth devices…") : win.service.explain(win.service.error)
                    color: win.service.refreshing ? Colours.palette.m3onSurface : Colours.palette.m3error
                    wrapMode: Text.Wrap
                }

                ListView {
                    id: deviceList
                    StyledScrollBar.vertical: StyledScrollBar { flickable: deviceList }
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: win.service.files.length > 0 && count > 0
                    clip: true
                    spacing: Tokens.spacing.small
                    model: Object.keys(win.service.devices)
                    delegate: TextButton {
                        required property string modelData
                        objectName: "sendDevice"
                        readonly property var device: win.service.devices[modelData]
                        width: ListView.view.width
                        type: win.service.selected === modelData ? TextButton.Filled : TextButton.Tonal
                        text: win.service.clean(device?.name ?? "") + "  ·  " + win.service.deviceLabel(device)
                        label.width: width - horizontalPadding * 2
                        label.elide: Text.ElideMiddle
                        label.textFormat: Text.PlainText
                        disabled: win.service.refreshing
                        onClicked: win.service.selectDevice(modelData)
                    }
                }

                StyledText {
                    objectName: "batchProgress"
                    Layout.fillWidth: true
                    visible: win.service.rows.length > 1
                    text: Tr.tr("%1 of %2 sent, %3 failed, %4 cancelled")
                        .arg(win.service.rows.filter(r => r.status === "complete").length)
                        .arg(win.service.rows.length)
                        .arg(win.service.rows.filter(r => r.status === "error").length)
                        .arg(win.service.rows.filter(r => r.status === "cancelled").length)
                    wrapMode: Text.Wrap
                }

                ListView {
                    id: transferList
                    StyledScrollBar.vertical: StyledScrollBar { flickable: transferList }
                    // Follow each new file once. Progress ticks must not fight manual scrolling.
                    readonly property int currentFile: win.service.rows.findIndex(r =>
                        r.status === "active" || r.status === "queued")
                    function reveal(): void {
                        if (currentFile >= 0 && currentFile < count)
                            positionViewAtIndex(currentFile, ListView.Contain);
                    }
                    onCurrentFileChanged: Qt.callLater(reveal)
                    onHeightChanged: Qt.callLater(reveal)
                    Component.onCompleted: Qt.callLater(reveal)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    objectName: "sendRows"
                    visible: count > 0
                    clip: true
                    spacing: Tokens.spacing.large
                    // Keep delegates stable across progress changes.
                    model: win.service.rows.length
                    delegate: Column {
                        required property int index
                        width: ListView.view.width
                        readonly property var row: win.service.rows[index]
                        TransferRow {
                            width: parent.width
                            transfer: Object.assign({}, parent.row, {device: win.service.deviceName, error: ""})
                            onCancelRequested: id => win.service.cancel(id)
                        }
                        StyledText {
                            width: parent.width
                            objectName: "sendError"
                            visible: parent.row?.status === "error"
                            text: win.service.explain(parent.row?.error ?? "")
                            wrapMode: Text.Wrap
                            color: Colours.palette.m3error
                        }
                    }
                }

                StyledText {
                    objectName: "invalidFiles"
                    Layout.fillWidth: true
                    visible: win.service.files.length > 0 && win.service.invalidCount > 0
                    text: Tr.tr("Invalid files: %1").arg(win.service.invalidCount)
                    color: Colours.palette.m3error
                }

                // The file count and destination must stay visible even when
                // either list is scrolled. Only the device name can elide.
                StyledText {
                    id: summary
                    objectName: "sendSummary"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 0
                    readonly property int validCount: Math.max(0, win.service.files.length - win.service.invalidCount)
                    visible: win.service.files.length > 0
                    textFormat: Text.PlainText
                    readonly property string lead: Tr.trN("Send %n file to %1", "Send %n files to %1", validCount)
                    text: win.service.selected
                        ? lead.arg(nameMetrics.elidedText) + "\n" + win.service.deviceLabel(win.service)
                        : Tr.trN("%n file", "%n files", validCount)

                    TextMetrics {
                        id: prefixMetrics
                        font: summary.font
                        text: summary.lead.arg("")
                    }
                    TextMetrics {
                        id: nameMetrics
                        font: summary.font
                        text: win.service.clean(win.service.deviceName)
                        elide: Text.ElideMiddle
                        elideWidth: Math.max(0, win.width - 2 * summary.Tokens.padding.large - prefixMetrics.advanceWidth - 4)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    TextButton {
                        visible: win.service.files.length > 0
                        text: Tr.tr("Refresh")
                        type: TextButton.Text
                        disabled: win.service.refreshing
                        onClicked: win.service.refresh()
                    }
                    Item { Layout.fillWidth: true }
                    TextButton {
                        objectName: "sendClose"
                        text: win.service.running ? Tr.tr("Hide") : Tr.tr("Close")
                        type: TextButton.Tonal
                        onClicked: win.service.close()
                    }
                    TextButton {
                        visible: win.service.files.length > 0
                        objectName: "sendConfirm"
                        text: Tr.tr("Send")
                        disabled: !win.service.selected || win.service.refreshing || !summary.validCount
                        onClicked: win.service.confirm()
                    }
                }
            }
        }
    }
}
