// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BluetoothPopup.qml; caelestia4 changes: the port's StyledPopup, devices from End4PcBluetooth
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets

// caelestia4: the connected devices as the fork counts them (End4PcBluetooth: a device reporting a battery counts as
// connected even when BlueZ says it is not), so the popup lists the same devices the bar item names.
StyledPopup {
    id: root

    function deviceType(device) {
        switch (Icons.getBluetoothDeviceMaterialSymbol(device?.icon || "")) {
        case "headphones": return Translation.tr("Headphones")
        case "earbuds": return Translation.tr("Earbuds")
        case "speaker": return Translation.tr("Speaker")
        case "keyboard": return Translation.tr("Keyboard")
        case "mouse": return Translation.tr("Mouse")
        case "gamepad": return Translation.tr("Game controller")
        case "phone": return Translation.tr("Phone")
        case "tablet": return Translation.tr("Tablet")
        case "computer": return Translation.tr("Computer")
        case "printer": return Translation.tr("Printer")
        default: return Translation.tr("Bluetooth device")
        }
    }

    function hasBattery(device) {
        return End4PcBluetooth.hasBattery(device)
    }

    ColumnLayout {
        id: contentLayout
        implicitWidth: Appearance.scaled(280)
        spacing: 8

        Rectangle {
            visible: End4PcBluetooth.connectedDevices.length === 0
            implicitWidth: Appearance.scaled(280)
            implicitHeight: visible ? emptyText.implicitHeight + 24 : 0
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1Base

            StyledText {
                id: emptyText
                textFormat: Text.PlainText
                anchors.centerIn: parent
                color: Appearance.colors.colOnSurfaceVariant
                text: BluetoothStatus.enabled
                    ? Translation.tr("No connected devices")
                    : Translation.tr("Bluetooth is off")
            }
        }

        Repeater {
            model: End4PcBluetooth.connectedDevices

            delegate: Rectangle {
                required property var modelData
                implicitWidth: Appearance.scaled(280)
                implicitHeight: cardContent.implicitHeight + 24
                radius: Appearance.rounding.normal
                color: Appearance.colors.colSurfaceContainerLow

                ColumnLayout {
                    id: cardContent
                    anchors {
                        horizontalCenter: parent.horizontalCenter
                        top: parent.top
                        topMargin: 16
                    }
                    width: parent.width - 32
                    spacing: 4

                    StyledText {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: modelData?.name || Translation.tr("Unknown device")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: Translation.tr("%1 · Connected").arg(root.deviceType(modelData))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurfaceVariant
                        opacity: 0.7
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        implicitWidth: parent.width
                        spacing: 8

                        MaterialShapeWrappedMaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            shape: MaterialShape.Shape.ClamShell
                            text: Icons.getBluetoothDeviceMaterialSymbol(modelData?.icon || "")
                            iconSize: Appearance.font.pixelSize.large
                            implicitSize: Appearance.font.pixelSize.hugeass * 2
                            color: Appearance.colors.colPrimaryContainer
                            colSymbol: Appearance.colors.colPrimary
                        }

                        Item { Layout.fillWidth: true }

                        StyledText {
                            textFormat: Text.PlainText
                            visible: root.hasBattery(modelData)
                            Layout.alignment: Qt.AlignVCenter
                            text: `${Math.round(Number(modelData.battery) * 100)}%`
                            font.pixelSize: Appearance.font.pixelSize.hugeass * 2
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                            color: Appearance.colors.colPrimary
                        }
                    }
                }

            }
        }
    }
}
