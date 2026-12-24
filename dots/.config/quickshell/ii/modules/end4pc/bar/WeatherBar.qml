// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/WeatherBar.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, weather from the owner's weather service and settings, no style editor
pragma ComponentBehavior: Bound
import qs.modules.end4pc
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts

// caelestia4: the bar's weather item (layout id "weatherBar"). The weather is the owner's: the shell's Weather service
// with the owner's city, units and refresh interval (the owner's own weather settings), never a preset's (plan D2).
// A right click refreshes it now, as in the fork. The fork's right-button long press opened its bar style editor,
// which is not ported (plan D5).
MouseArea {
    id: root
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    property bool hovered: false
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4

    implicitWidth: vertical ? Appearance.scaled(32) : isMaterial ? (contentLoader.item?.implicitWidth ?? 0) : ((contentLoader.item?.implicitWidth ?? 0) + Appearance.scaled(8))
    implicitHeight: vertical ? (contentLoader.item?.implicitHeight ?? 0) : End4PcAppearance.barHeight

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    hoverEnabled: !Config.options.end4pc.bar.tooltips.clickToShow

    onClicked: (mouse) => {
        if (mouse.button === Qt.RightButton) {
            Weather.getData();
            Quickshell.execDetached(["notify-send",
                Translation.tr("Weather"),
                Translation.tr("Refreshing (manually triggered)"),
                "-a", "Shell"
            ])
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
            spacing: Appearance.scaled(6)

            MaterialSymbol {
                visible: !root.isMaterial
                fill: 0
                text: Icons.getWeatherIcon(Weather.data?.wCode) ?? "cloud"
                iconSize: Appearance.font.pixelSize.large
                color: root.contentColor
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                textFormat: Text.PlainText
                visible: !root.isMaterial
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.contentColor
                text: Weather.data?.temp ?? "--°"
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                textFormat: Text.PlainText
                visible: root.isMaterial
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnLayer0
                text: Weather.data?.temp ?? "--°"
                Layout.alignment: Qt.AlignVCenter
                leftPadding: Appearance.scaled(5)
            }

            Rectangle {
                visible: root.isMaterial
                width: Appearance.scaled(25)
                height: Appearance.scaled(25)
                radius: Appearance.rounding.full
                color: Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    fill: 0
                    text: Icons.getWeatherIcon(Weather.data?.wCode) ?? "cloud"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    Component {
        id: colContent
        ColumnLayout {
            spacing: root.isMaterial ? Appearance.scaled(2) : 0

            MaterialSymbol {
                visible: !root.isMaterial
                fill: 0
                text: Icons.getWeatherIcon(Weather.data?.wCode) ?? "cloud"
                iconSize: Appearance.font.pixelSize.large
                color: root.contentColor
                Layout.alignment: Qt.AlignHCenter
            }

            StyledText {
                textFormat: Text.PlainText
                visible: !root.isMaterial
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.contentColor
                text: String(Weather.data?.temp ?? "--°").replace(/[CF]$/, "")
                Layout.alignment: Qt.AlignHCenter
            }

            StyledText {
                textFormat: Text.PlainText
                visible: root.isMaterial
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colPrimary
                text: String(Weather.data?.temp ?? "--°").replace(/[CF]$/, "")
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Appearance.scaled(3)
            }

            Rectangle {
                visible: root.isMaterial
                width: Appearance.scaled(25)
                height: Appearance.scaled(25)
                radius: Appearance.rounding.full
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignHCenter

                MaterialSymbol {
                    anchors.centerIn: parent
                    fill: 0
                    text: Icons.getWeatherIcon(Weather.data?.wCode) ?? "cloud"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    WeatherPopup {
        id: weatherPopup
        hoverTarget: root
    }
}