pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.modules.caelestia.nexus.common
import qs.modules.caelestia.bluetooth
import qs.services as E4

PageBase {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter

    // Keep the initiating page separate from the lifetime of a scan row.
    property BluetoothDevice pairingDevice

    readonly property var agent: E4.BluetoothAgentService
    readonly property bool foreground: visible && isCurrent && Window.active && nState.route === "bluetooth/pairing"
        && !nState.searchOverlayOpen && !nState.animatingContainer

    function updatePage(): void {
        if (foreground)
            agent.pairingPage = root;
        else if (agent.pairingPage === root)
            agent.pairingPage = null;
    }

    onForegroundChanged: updatePage()

    function setScan(on: bool): void {
        if (adapter?.enabled)
            adapter.discovering = on;
    }

    title: Tr.tr("Pair new device")
    isSubPage: true

    Component.onCompleted: {
        updatePage();
        setScan(true);
    }
    Component.onDestruction: {
        agent?.leavePairingPage(pairingDevice);
        if (agent?.pairingPage === root)
            agent.pairingPage = null;
        setScan(false);
    }
    onVisibleChanged: {
        if (!visible) {
            agent.leavePairingPage(pairingDevice);
            pairingDevice = null;
        }
        setScan(visible);
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            function onEnabledChanged(): void {
                if (root.adapter && !root.adapter.enabled)
                    root.nState.closeSubPage();
            }

            target: root.adapter
        }

        Connections {
            target: root.agent

            function onPairedHere(device: QtObject): void {
                if (root.visible && root.pairingDevice === device) {
                    root.pairingDevice = null;
                    root.nState.closeSubPage();
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            active: root.agent.inlinePrompt && root.agent.pairingPage === root
            visible: active
            onLoaded: root.flickable.contentY = root.flickable.originY - root.flickable.topMargin

            sourceComponent: PairingRequestCard {
                service: root.agent
            }
        }

        ConnectedRect {
            Layout.fillWidth: true
            implicitHeight: headerText.implicitHeight + Tokens.padding.medium * 2
            first: true

            StyledText {
                id: headerText

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.large
                anchors.verticalCenterOffset: Math.round(fontInfo.pointSize * 0.2)

                text: Tr.tr("Available devices")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
            }
        }

        ItemList {
            id: deviceList

            Layout.fillWidth: true
            showList: true
            extraHeight: scanIndicator.implicitHeight
            last: true
            placeholderIcon: "bluetooth_searching"
            placeholderText: Tr.tr("Searching for devices…")
            list.anchors.top: scanIndicator.bottom

            model: ScriptModel {
                values: Bluetooth.devices.values.filter(d => !d.paired || d === root.agent.localDevice).sort((a, b) =>
                    (root.agent.isPairing(b) - root.agent.isPairing(a)) || (!a.deviceName - !b.deviceName)
                    || a.name.localeCompare(b.name) || a.address.localeCompare(b.address))
            }

            delegate: Item {
                id: newDevice

                required property BluetoothDevice modelData
                required property int index
                readonly property bool pairing: root.agent.isPairing(modelData)
                property real textOpacity: pairing ? 0.5 : 1

                anchors.left: deviceList.list.contentItem.left
                anchors.right: deviceList.list.contentItem.right
                implicitHeight: newLayout.implicitHeight + newLayout.anchors.margins * 2

                Behavior on textOpacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                StateLayer {
                    radius: Tokens.rounding.extraSmall
                    bottomLeftRadius: newDevice.index === deviceList?.list.count - 1 ? Tokens.rounding.extraLarge : radius
                    bottomRightRadius: newDevice.index === deviceList?.list.count - 1 ? Tokens.rounding.extraLarge : radius
                    disabled: !newDevice.modelData || newDevice.modelData.pairing || !!root.agent.localDevice || !!root.agent.token

                    onClicked: {
                        root.pairingDevice = newDevice.modelData;
                        root.agent.startPairing(root.pairingDevice);
                    }
                }

                RowLayout {
                    id: newLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: Icons.getBluetoothIcon(newDevice.modelData?.icon ?? "")
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                        opacity: newDevice.textOpacity
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        opacity: newDevice.textOpacity

                        StyledText {
                            Layout.fillWidth: true
                            text: root.agent.safeName(newDevice.modelData?.name ?? "")
                            textFormat: Text.PlainText
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: newDevice.pairing ? Tr.tr("Pairing...") : (newDevice.modelData?.address ?? "")
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                            animate: true
                        }
                    }

                    PairingCancelButton {
                        service: root.agent
                        device: newDevice.modelData
                    }

                    Loader {
                        asynchronous: true
                        active: opacity > 0
                        opacity: newDevice.pairing ? 1 : 0

                        sourceComponent: LoadingIndicator {
                            implicitSize: Math.round(Tokens.font.icon.medium.pointSize * 1.3)
                        }

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }
                    }
                }
            }

            StyledProgressBar {
                id: scanIndicator

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 1
                implicitHeight: Tokens.rounding.extraSmall
                indeterminate: true

                Behavior on implicitHeight {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }
}
