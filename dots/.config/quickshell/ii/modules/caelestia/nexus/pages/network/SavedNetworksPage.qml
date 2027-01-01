pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.modules.caelestia.nexus.common

PageBase {
    id: root

    title: Tr.tr("Saved networks")
    isSubPage: true

    Component.onCompleted: Nmcli.loadSavedConnections(() => {})

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        ItemList {
            id: savedList

            showList: true
            first: true
            last: true
            placeholderIcon: "wifi_find"
            placeholderText: Tr.tr("No saved networks")

            ActionMark {
                sid: "x:network.savedNetworks"
            }

            // caelestia4: a row per saved profile, not per network name: the row opens that very profile
            model: ScriptModel {
                objectProp: "uuid"
                values: [...Nmcli.savedProfiles].sort((a, b) => a.ssid.localeCompare(b.ssid) || a.name.localeCompare(b.name))
            }

            delegate: StateLayer {
                id: saved

                required property int index
                required property var modelData
                readonly property var ap: Nmcli.findNetwork(modelData.ssid)
                readonly property bool isActive: Nmcli.activeProfileUuid === modelData.uuid

                anchors.left: savedList.list.contentItem.left
                anchors.right: savedList.list.contentItem.right
                implicitHeight: savedLayout.implicitHeight + savedLayout.anchors.margins * 2
                radius: Tokens.rounding.extraSmall
                topLeftRadius: index === 0 ? Tokens.rounding.extraLarge : radius
                topRightRadius: index === 0 ? Tokens.rounding.extraLarge : radius
                bottomLeftRadius: index === savedList?.list.count - 1 ? Tokens.rounding.extraLarge : radius
                bottomRightRadius: index === savedList?.list.count - 1 ? Tokens.rounding.extraLarge : radius
                anchors.fill: undefined

                onClicked: {
                    root.nState.selectedNetworkSsid = saved.modelData.ssid;
                    root.nState.selectedNetworkUuid = saved.modelData.uuid;
                    root.nState.networkDetailsFromSaved = true;
                    root.nState.openSubPage("detail");
                }

                RowLayout {
                    id: savedLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    anchors.leftMargin: Tokens.padding.extraLarge
                    anchors.rightMargin: Tokens.padding.extraLarge
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: saved.ap ? Icons.getNetworkIcon(saved.ap.strength, !["", "none"].includes(saved.modelData.keyMgmt)) : "signal_wifi_off"
                        color: saved.isActive ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            // (the profile's name too when it isn't the network's, to tell two rows apart)
                            text: saved.modelData.name === saved.modelData.ssid ? saved.modelData.ssid : `${saved.modelData.ssid} (${saved.modelData.name})`
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                let security;
                                if (saved.ap)
                                    security = saved.ap.security || Tr.trCtx("Open", "wifi security type");
                                else
                                    security = Nmcli.securityLabel(saved.modelData.keyMgmt) || Tr.trCtx("Unknown", "unknown wifi security");
                                if (saved.isActive)
                                    // TRANSLATORS: %1 = security type
                                    return Tr.trCtx("Connected • %1", "network connected with security").arg(security);
                                return security;
                            }
                            color: saved.isActive ? Colours.palette.m3primary : Colours.palette.m3outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    MaterialIcon {
                        text: "chevron_right"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }
                }
            }
        }
    }
}
