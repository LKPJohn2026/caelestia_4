// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiIdle.qml; caelestia4 changes: the owner's avatar through UserAvatar (no path built from $USER), mute state from CA.Audio, unread count from End4PcNotifications, the bell opens Caelestia's sidebar through BarControl, reads end4pc.bar, its text and icons in the island's contentColor, the avatar can be left to the panel's shape (lead*)
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.end4pc.services
import qs.modules.caelestia.adapters as CA

// caelestia4: the island with nothing going on: the owner's avatar, a few state icons (muted, offline, unread
// notifications) and the clock, or the weather when the clock already sits beside the island (its leftWidget).
Item {
    id: diIdleRoot
    required property Item di
    anchors.fill: parent

    readonly property var barConf: Config.options.end4pc.bar
    // The bar shows its own system icons elsewhere: the island leaves the muted / offline icons to them. Plain loops:
    // the layouts are Qt sequences.
    readonly property bool systemIconsElsewhere: End4PcState.listHas(diIdleRoot.barConf.layouts.leftLayout, "systemIcons")
        || End4PcState.listHas(diIdleRoot.barConf.layouts.rightLayout, "systemIcons")

    UserAvatar {
        id: avatar
        width: diIdleRoot.di.isMaterial ? diIdleRoot.di.pillHeight : diIdleRoot.di.pillHeight - Appearance.scaled(8)
        height: width
        anchors {
            left: parent.left
            leftMargin: diIdleRoot.di.isMaterial ? 0 : Appearance.scaled(4)
            verticalCenter: parent.verticalCenter
        }
        iconSize: Appearance.font.pixelSize.normal
        opacity: diIdleRoot.leadHidden ? 0 : 1
    }
    // As DiMedia's: the avatar goes from the pill into the panel's header
    readonly property string leadKind: "avatar"
    readonly property rect leadRect: Qt.rect(avatar.x, (diIdleRoot.di.pillHeight - avatar.height) / 2, avatar.width, avatar.height)
    readonly property real leadRadius: avatar.width / 2
    property bool leadHidden: false

    RowLayout {
        id: rightSideRow
        anchors {
            right: parent.right
            rightMargin: Appearance.scaled(10)
            verticalCenter: parent.verticalCenter
        }
        spacing: Appearance.scaled(8)

        RowLayout {
            Layout.alignment: Qt.AlignVCenter
            spacing: Appearance.scaled(4)

            Revealer {
                reveal: !diIdleRoot.systemIconsElsewhere && CA.Audio.sourceMuted
                MaterialSymbol {
                    text: "mic_off"
                    iconSize: Appearance.font.pixelSize.normal
                    color: diIdleRoot.di.contentColor
                }
            }

            Revealer {
                reveal: !diIdleRoot.systemIconsElsewhere && CA.Audio.muted
                MaterialSymbol {
                    text: "volume_off"
                    iconSize: Appearance.font.pixelSize.normal
                    color: diIdleRoot.di.contentColor
                }
            }

            Revealer {
                reveal: !diIdleRoot.systemIconsElsewhere && !Network.ethernet
                    && (Network.wifiStatus === "disconnected" || Network.wifiStatus === "disabled")
                MaterialSymbol {
                    text: "wifi_off"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colError
                }
            }

            Revealer {
                reveal: End4PcNotifications.unread > 0
                Item {
                    implicitWidth: notifRow.implicitWidth
                    implicitHeight: notifRow.implicitHeight

                    RowLayout {
                        id: notifRow
                        spacing: Appearance.scaled(2)
                        MaterialSymbol {
                            text: "notifications"
                            iconSize: Appearance.font.pixelSize.normal
                            color: diIdleRoot.di.contentColor
                        }
                        StyledText {
                            text: `${End4PcNotifications.unread}`
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.features: {
                                "tnum": 1
                            }
                            color: diIdleRoot.di.contentColor
                        }
                    }

                    // The fork opened its right sidebar; here Caelestia's sidebar (the notification list), on this
                    // bar's screen, through BarControl's shortcut-mode toggle (critique E1)
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: BarControl.toggleDrawer(diIdleRoot.di.screen, "sidebar")
                    }
                }
            }
        }

        Loader {
            Layout.alignment: Qt.AlignVCenter
            sourceComponent: diIdleRoot.barConf.dynamicIsland.leftWidget === "clockWidget" ? weatherComponent : clockComponent

            Component {
                id: clockComponent
                StyledText {
                    text: DateTime.time
                    textFormat: Text.PlainText
                    font.pixelSize: diIdleRoot.di.isMaterial ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.small
                    font.features: {
                        "tnum": 1
                    }
                    color: diIdleRoot.di.contentColor
                }
            }

            Component {
                id: weatherComponent
                RowLayout {
                    spacing: Appearance.scaled(4)

                    MaterialSymbol {
                        fill: 0
                        text: Icons.getWeatherIcon(Weather.data?.wCode) ?? "cloud"
                        iconSize: Appearance.font.pixelSize.normal
                        color: diIdleRoot.di.contentColor
                        Layout.alignment: Qt.AlignVCenter
                    }

                    StyledText {
                        text: Weather.data?.temp ?? "--°"
                        textFormat: Text.PlainText
                        font.pixelSize: diIdleRoot.di.isMaterial ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.small
                        font.features: {
                            "tnum": 1
                        }
                        color: diIdleRoot.di.contentColor
                        Layout.alignment: Qt.AlignVCenter
                    }
                }
            }
        }

        // The idle pill grows to fit what it shows (the island reads idleTextContentWidth)
        readonly property real computedIdleWidth: avatar.width + (diIdleRoot.di.isMaterial ? 0 : Appearance.scaled(4)) + Appearance.scaled(10)
            + rightSideRow.implicitWidth + Appearance.scaled(10)
        onComputedIdleWidthChanged: diIdleRoot.di.idleTextContentWidth = rightSideRow.computedIdleWidth
        Component.onCompleted: diIdleRoot.di.idleTextContentWidth = rightSideRow.computedIdleWidth
    }
}
