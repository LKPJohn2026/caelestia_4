// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Bluetooth.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, devices from End4PcBluetooth, a right click toggles Caelestia's utilities drawer, no style editor, its popup held back while Caelestia's bluetooth popout is up
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.end4pc
import qs.modules.end4pc.services

// caelestia4: the bar's bluetooth item (layout id "bluetooth"): the first connected device's icon and its battery.
MouseArea {
    id: root
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false

    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property bool hovered: containsMouse
    // caelestia4: set by the group's hover hook (CaelestiaPopoutHover): Caelestia's popout stands in for this item's
    // own tooltip, which is held back meanwhile
    property bool caelestiaPopoutHold: false
    readonly property var screen: root.QsWindow?.window?.screen
    // caelestia4: no made-up width for a bar with no screen yet: it only counts as constrained on a known narrow screen
    readonly property bool veryConstrained: !root.vertical && !!root.screen
        && root.screen.width <= End4PcAppearance.barHellaShortenScreenWidthThreshold
    readonly property var connectedDevice: End4PcBluetooth.primaryConnectedDevice
    readonly property var batteryDevice: End4PcBluetooth.primaryBatteryDevice
    readonly property bool hasBattery: !!batteryDevice
    readonly property real batteryPercentage: hasBattery
        ? Math.max(0, Math.min(1, Number(batteryDevice.battery)))
        : 0
    readonly property bool isLow: hasBattery
        && batteryPercentage <= Config.options.battery.low / 100
    readonly property string deviceName: connectedDevice?.name ?? ""
    readonly property string stateIcon: BluetoothStatus.connected
        ? Icons.getBluetoothDeviceMaterialSymbol(connectedDevice?.icon || "")
        : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
    readonly property string percentageText: `${Math.round(batteryPercentage * 100)}%`

    visible: BluetoothStatus.available
    hoverEnabled: !Config.options.end4pc.bar.tooltips.clickToShow
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: Qt.PointingHandCursor
    implicitWidth: vertical
        ? End4PcAppearance.verticalBarWidth
        : Math.max(contentLoader.item?.implicitWidth ?? 0, Appearance.font.pixelSize.larger) + Appearance.scaled(8)
    implicitHeight: vertical
        ? Math.max(contentLoader.item?.implicitHeight ?? 0, Appearance.font.pixelSize.larger)
        : End4PcAppearance.barHeight

    // caelestia4: the fork opened its own bluetooth dialog here; this shell has none, so a right click toggles
    // Caelestia's utilities drawer (its bluetooth toggle and device list) on this bar's screen, through BarControl
    // (shortcut mode, not over a fullscreen window). The fork's right-button long press opened its bar style editor,
    // which is not ported (plan D5).
    onClicked: mouse => {
        if (mouse.button === Qt.RightButton)
            BarControl.toggleDrawer(root.QsWindow.window?.screen ?? null, "utilities");
    }

    Loader {
        id: contentLoader
        anchors.centerIn: parent
        sourceComponent: root.vertical ? columnContent : rowContent
    }

    Component {
        id: rowContent

        RowLayout {
            spacing: Appearance.scaled(4)

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: root.stateIcon
                iconSize: Appearance.font.pixelSize.larger
                color: root.isMaterial
                    ? Appearance.colors.colOnPrimaryContainer
                    : root.contentColor
            }

            StyledText {
                textFormat: Text.PlainText
                Layout.alignment: Qt.AlignVCenter
                visible: root.hasBattery && !root.veryConstrained
                font.pixelSize: Appearance.font.pixelSize.small
                font.features: { "tnum": 1 }
                color: root.isLow
                    ? Appearance.colors.colError
                    : root.isMaterial
                        ? Appearance.colors.colOnPrimaryContainer
                        : root.contentColor
                text: root.percentageText
            }
        }
    }

    Component {
        id: columnContent

        ColumnLayout {
            spacing: -Appearance.scaled(2)

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: root.stateIcon
                iconSize: Appearance.font.pixelSize.larger
                color: root.isMaterial
                    ? Appearance.colors.colOnPrimaryContainer
                    : root.contentColor
            }

            StyledText {
                textFormat: Text.PlainText
                Layout.alignment: Qt.AlignHCenter
                Layout.leftMargin: Appearance.scaled(2)
                Layout.bottomMargin: Appearance.scaled(4)
                visible: true
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.features: { "tnum": 1 }
                color: root.isLow
                    ? Appearance.colors.colError
                    : root.isMaterial
                        ? Appearance.colors.colOnPrimaryContainer
                        : root.contentColor
                text: root.percentageText
            }
        }
    }

    BluetoothPopup {
        id: bluetoothPopup
        hoverTarget: root
        caelestiaHeld: root.caelestiaPopoutHold
    }
}
