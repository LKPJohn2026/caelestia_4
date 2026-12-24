// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/SystemIcons.qml; caelestia4 changes: reads end4pc.bar, a click toggles Caelestia's sidebar on this bar's screen, port services for peripherals and notifications, no glass, says which Caelestia popout each icon opens on hover
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.services as ES

// caelestia4: the bar's status icons (layout id "systemIcons"): volume (scroll to change it), muted mic, keyboard
// layout, network, bluetooth, low peripheral batteries and notifications. A click toggles Caelestia's sidebar (the
// fork's right sidebar) on this bar's screen, in shortcut mode and not over a fullscreen window (BarControl). The
// fork's glass look is not ported, so the Material colours always take its plain branch.
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    property string borderless: Config.options.end4pc.bar.borderless
    property bool showDate: Config.options.end4pc.bar.verbose
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property bool isDi: End4PcState.dynamicIslandEnabled && Config.options.end4pc.bar.dynamicIsland.rightWidget === "systemIcons" 

    readonly property color iconColor: root.contentColorOverridden ? root.contentColor : (root.isDi ? Appearance.colors.colOnLayer1 : (root.isMaterial ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1))

    implicitWidth: root.vertical ? Appearance.scaled(32) : flow.implicitWidth + (root.isMaterial ? Appearance.scaled(12) : Appearance.scaled(4))
    implicitHeight: root.vertical ? flow.implicitHeight + Appearance.scaled(4) : Appearance.scaled(32)

    function toggleSidebar(): void {
        BarControl.toggleDrawer(root.QsWindow.window?.screen ?? null, "sidebar");
    }

    // caelestia4: Caelestia's popout for the icon under (x, y), for the group's hover hook (CaelestiaPopoutHover): the
    // volume and the muted mic open audio, then the keyboard layout, network, bluetooth, and a low peripheral battery
    // opens battery. The notification bell has none. The icons sit in one line along the bar, so only the place along
    // it counts, and the gap between two icons goes half to each (no flicker while the pointer crosses it). An icon
    // that takes no room (a hidden one, or one the row does not place) has no part. A click anywhere still toggles the
    // sidebar: the hook takes no press.
    property bool caelestiaPopoutHold: false
    function caelestiaPopoutAt(x: real, y: real): var {
        const parts = [[volumeReveal, "audio"], [micReveal, "audio"], [kbLayout, "kblayout"], [networkIcon, "network"], [bluetoothIcon, "bluetooth"]];
        for (let i = 0; i < parts.length; i++) {
            if (root.overPart(parts[i][0], x, y))
                return {
                    name: parts[i][1],
                    anchor: parts[i][0]
                };
        }
        for (let i = 0; i < peripherals.count; i++) {
            const icon = peripherals.itemAt(i);
            if (root.overPart(icon, x, y))
                return {
                    name: "battery",
                    anchor: icon
                };
        }
        return null;
    }
    function overPart(part: Item, x: real, y: real): bool {
        if (!part || !part.visible || part.width <= 0 || part.height <= 0)
            return false;
        const at = root.mapToItem(part, x, y);
        const pad = flow.spacing / 2;
        const size = root.vertical ? part.height : part.width;
        const pos = root.vertical ? at.y : at.x;
        return pos >= -pad && pos <= size + pad;
    }

    MouseArea {
        anchors.fill: parent
        onPressed: root.toggleSidebar()
    }

    Flow {
        id: flow
        anchors.centerIn: parent
        flow: root.vertical ? Flow.TopToBottom : Flow.LeftToRight
        spacing: isMaterial ? Appearance.scaled(2) : root.vertical ? Appearance.scaled(6) : Appearance.scaled(10)

        Revealer {
            id: volumeReveal
            reveal: true
            Item {
                id: volumeItem
                implicitWidth: root.vertical ? volumeColLayout.implicitWidth : volumeRowLayout.implicitWidth
                implicitHeight: root.vertical ? volumeColLayout.implicitHeight : volumeRowLayout.implicitHeight
                property bool hovered: false

                RowLayout {
                    id: volumeRowLayout
                    visible: !root.vertical
                    anchors.centerIn: parent
                    spacing: Appearance.scaled(3)

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: {
                            if (Audio.sink?.audio?.muted) return "volume_off"
                            return "volume_up";
                        }
                        iconSize: Appearance.font.pixelSize.larger
                        color: root.iconColor
                    }

                    StyledText {
                        textFormat: Text.PlainText
                        Layout.alignment: Qt.AlignVCenter
                        visible: false
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.features: { "tnum": 1 }
                        color: root.iconColor
                        text: `${Math.round((Audio.sink?.audio?.volume ?? 0) * 100)}`
                    }
                }

                ColumnLayout {
                    id: volumeColLayout
                    visible: root.vertical
                    anchors.centerIn: parent
                    spacing: 1

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: {
                            if (Audio.sink?.audio?.muted) return "volume_off";
                            return "volume_up";
                        }
                        iconSize: Appearance.font.pixelSize.larger
                        color: root.iconColor
                    }

                    StyledText {
                        textFormat: Text.PlainText
                        Layout.alignment: Qt.AlignHCenter
                        visible: false
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.features: { "tnum": 1 }
                        color: root.iconColor
                        text: `${Math.round((Audio.sink?.audio?.volume ?? 0) * 100)}`
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    hoverEnabled: true
                    onEntered: volumeItem.hovered = true
                    onExited: volumeItem.hovered = false
                    onWheel: wheel => {
                        if (wheel.angleDelta.y > 0) {
                            Audio.incrementVolume();
                        } else if (wheel.angleDelta.y < 0) {
                            Audio.decrementVolume();
                        }
                    }
                    onPressed: mouse => root.toggleSidebar()
                }
            }
        }
        Revealer {
            id: micReveal
            reveal: Audio.source?.audio?.muted ?? false
            MaterialSymbol {
                text: "mic_off"
                iconSize: Appearance.font.pixelSize.larger
                color: root.iconColor
            }
        }
        // The keyboard layout item is the hyprlandXkbIndicator bar item's file, in this folder
        Loader {
            id: kbLayout
            source: Qt.resolvedUrl("HyprlandXkbIndicator.qml")
            onLoaded: {
                if (item && "color" in item)
                    item.color = Qt.binding(() => root.iconColor);
            }
        }
        MaterialSymbol {
            id: networkIcon
            text: Network.materialSymbol
            iconSize: Appearance.font.pixelSize.larger
            color: root.iconColor
        }
        MaterialSymbol {
            id: bluetoothIcon
            visible: BluetoothStatus.available
            text: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
            iconSize: Appearance.font.pixelSize.larger
            color: root.iconColor
        }
        Repeater {
            id: peripherals
            model: ScriptModel {
                values: ES.PeripheralBattery.lowDevices
                objectProp: "nativePath"
            }
            delegate: MaterialSymbol {
                id: peripheralIcon
                required property var modelData
                readonly property bool critical: ES.PeripheralBattery.isCritical(modelData)
                property bool hovered: peripheralMouse.containsMouse
                text: {
                    switch (modelData.type) {
                    case UPowerDeviceType.Mouse: return "mouse";
                    case UPowerDeviceType.Keyboard: return "keyboard";
                    case UPowerDeviceType.Headset:
                    case UPowerDeviceType.Headphones: return "headphones";
                    case UPowerDeviceType.GamingInput: return "sports_esports";
                    case UPowerDeviceType.Phone: return "smartphone";
                    default: return "battery_alert";
                    }
                }
                iconSize: Appearance.font.pixelSize.larger
                color: critical ? Appearance.colors.colError : root.iconColor
                fill: 1

                MouseArea {
                    id: peripheralMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                }

                StyledToolTip {
                    textFormat: Text.PlainText
                    // caelestia4: not while Caelestia's battery popout stands in for it
                    extraVisibleCondition: !root.caelestiaPopoutHold
                    text: `${modelData.model || Translation.tr("Device")} • ${Math.round(modelData.percentage * 100)}%`
                }
            }
        }
        Loader {
            id: notifLoader
            active: ES.End4PcNotifications.silent || ES.End4PcNotifications.unread > 0
            visible: active
            // caelestia4: no explicit width/height. A Loader without a size takes its item's implicit size, and an
            // inactive one has no item, so it is 0. Setting height from item.implicitHeight also resized the bell
            // (a Text), whose implicit height then moved: the live shell logged a binding loop on "height".
            source: Qt.resolvedUrl("NotificationUnreadCount.qml")
            onLoaded: {
                if (item && "contentColorOverridden" in item) {
                    item.contentColor = Qt.binding(() => root.contentColor);
                    item.contentColorOverridden = Qt.binding(() => root.contentColorOverridden);
                }
            }
        }
    }
}