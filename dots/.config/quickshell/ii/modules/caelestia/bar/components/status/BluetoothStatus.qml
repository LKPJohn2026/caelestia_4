pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.utils

Item {
    id: root

    required property color colour

    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight

    Behavior on implicitHeight {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    ColumnLayout {
        id: layout

        spacing: Tokens.spacing.medium / 2

        // Bluetooth icon
        MaterialIcon {
            animate: true
            text: {
                if (!Bluetooth.defaultAdapter?.enabled)
                    return "bluetooth_disabled";
                if (Bluetooth.devices.values.some(d => d.connected))
                    return "bluetooth_connected";
                return "bluetooth";
            }
            color: root.colour
        }

        // Connected bluetooth devices
        Repeater {
            model: ScriptModel {
                values: Bluetooth.devices.values.filter(d => d.state !== BluetoothDeviceState.Disconnected)
            }

            MaterialIcon {
                id: device

                required property BluetoothDevice modelData
                // caelestia4: pulses only while connecting or disconnecting, for at most 30 s per state (CappedPulse)
                readonly property int btState: modelData?.state ?? BluetoothDeviceState.Disconnected

                onBtStateChanged: pulse.reset()

                animate: true
                text: Icons.getBluetoothIcon(modelData?.icon)
                color: root.colour
                fill: 1

                CappedPulse {
                    id: pulse

                    target: device
                    name: "the bar's Bluetooth pulse"
                    active: device.btState === BluetoothDeviceState.Connecting || device.btState === BluetoothDeviceState.Disconnecting
                    alwaysRunToEnd: true
                    fadeOut.from: 1
                    fadeOut.to: 0
                    fadeOut.duration: Tokens.anim.durations.large
                    fadeOut.easing: Tokens.anim.standardAccel
                    fadeIn.from: 0
                    fadeIn.to: 1
                    fadeIn.duration: Tokens.anim.durations.large
                    fadeIn.easing: Tokens.anim.standardDecel
                }
            }
        }
    }
}
