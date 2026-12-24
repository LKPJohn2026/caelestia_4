// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/UpdatesCount.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, counts and updates through Caelestia's SystemUpdates adapter (no hard-coded terminal, shell or AUR helper), no style editor
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA

// caelestia4: the bar's pending updates (layout id "updatesCount"): repo and AUR packages, from the same source as
// Caelestia's bar and Nexus > Updates (modules/caelestia/adapters/SystemUpdates.qml).
MouseArea {
    id: root
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property string borderless: Config.options.end4pc.bar.borderless

    implicitWidth: vertical ? End4PcAppearance.verticalBarWidth : (contentLoader.item?.implicitWidth ?? 0) 
    implicitHeight: vertical ? (contentLoader.item?.implicitHeight ?? 0) : End4PcAppearance.barHeight

    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    // caelestia4: the fork ran its own terminal, shell and AUR helper here. A left click runs this shell's system
    // update instead (SystemUpdates.updatePackages: the default terminal through uwsm, asking only for the password
    // where sudo needs it) and a right click checks again. When the update terminal closes, the adapter checks again on
    // its own; once that check is done the result is told in a notification, as the fork did.
    onClicked: (mouse) => {
        if (mouse.button === Qt.LeftButton) {
            if (!CA.SystemUpdates.terminalOpen) {
                root.notifyAfterCheck = false
                CA.SystemUpdates.updatePackages()
            }
        } else if (mouse.button === Qt.RightButton) {
            CA.SystemUpdates.refresh()
            Quickshell.execDetached(["notify-send",
                Translation.tr("Updates"),
                Translation.tr("Checking for updates..."),
                "-a", "Shell"
            ])
        }
    }

    property bool notifyAfterCheck: false
    Connections {
        target: CA.SystemUpdates
        function onTerminalOpenChanged() {
            if (!CA.SystemUpdates.terminalOpen)
                root.notifyAfterCheck = true
        }
        function onCheckingChanged() {
            if (CA.SystemUpdates.checking || !root.notifyAfterCheck)
                return
            root.notifyAfterCheck = false
            if (CA.SystemUpdates.count === 0) {
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Updates"),
                    Translation.tr("System up to date"),
                    "-a", "Shell"
                ])
            } else {
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Updates"),
                    Translation.tr("Update cancelled — %1 updates still pending").arg(CA.SystemUpdates.count),
                    "-a", "Shell", "-u", "normal"
                ])
            }
        }
    }

    Component {
        id: textComp
        StyledText {
            textFormat: Text.PlainText
            leftPadding: Appearance.scaled(5)
            rightPadding: Appearance.scaled(3)
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.isMaterial ? Appearance.colors.colPrimary : root.contentColor
            text: CA.SystemUpdates.count
        }
    }

    Component {
        id: spinnerComp
        MaterialSymbol {
            leftPadding: Appearance.scaled(5)
            rightPadding: Appearance.scaled(3)
            text: "progress_activity"
            iconSize: Appearance.font.pixelSize.normal
            color: root.isMaterial ? Appearance.colors.colPrimary : root.contentColor
            RotationAnimation on rotation {
                from: 0; to: 360
                duration: 1000
                loops: Animation.Infinite
                running: root.visible
            }
        }
    }

    Loader {
        id: contentLoader
        anchors.centerIn: parent
        sourceComponent: root.vertical ? colContent : rowContent
    }

    Component {
        id: rowContent
        RowLayout {
            spacing: Appearance.scaled(4)

            // Default
            MaterialSymbol {
                visible: !root.isMaterial
                Layout.alignment: Qt.AlignVCenter
                text: "deployed_code_update"
                iconSize: Appearance.font.pixelSize.normal
                color: CA.SystemUpdates.updateStronglyAdvised ? Appearance.m3colors.m3error
                    : CA.SystemUpdates.updateAdvised ? Appearance.colors.colTertiary
                    : root.contentColor
            }

            // Material
            Rectangle {
                visible: root.isMaterial
                width: Appearance.scaled(24)
                height: Appearance.scaled(24)
                radius: Appearance.rounding.full
                color: CA.SystemUpdates.updateStronglyAdvised ? Appearance.m3colors.m3error
                    : CA.SystemUpdates.updateAdvised ? Appearance.colors.colTertiary
                    : Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "deployed_code_update"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }

            Loader {
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: CA.SystemUpdates.checking ? spinnerComp : textComp
            }
        }
    }

    Component {
        id: colContent
        ColumnLayout {
            spacing: Appearance.scaled(4)

            MaterialSymbol {
                visible: !root.isMaterial
                Layout.alignment: Qt.AlignHCenter
                text: "deployed_code_update"
                iconSize: Appearance.font.pixelSize.normal
                color: CA.SystemUpdates.updateStronglyAdvised ? Appearance.m3colors.m3error
                    : CA.SystemUpdates.updateAdvised ? Appearance.colors.colTertiary
                    : root.contentColor
            }

            Rectangle {
                visible: root.isMaterial
                width: Appearance.scaled(24)
                height: Appearance.scaled(24)
                radius: Appearance.rounding.full
                color: CA.SystemUpdates.updateStronglyAdvised ? Appearance.m3colors.m3error
                    : CA.SystemUpdates.updateAdvised ? Appearance.colors.colTertiary
                    : Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignHCenter

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "deployed_code_update"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }

            Loader {
                Layout.alignment: Qt.AlignHCenter
                sourceComponent: CA.SystemUpdates.checking ? spinnerComp : textComp
            }
        }
    }
}