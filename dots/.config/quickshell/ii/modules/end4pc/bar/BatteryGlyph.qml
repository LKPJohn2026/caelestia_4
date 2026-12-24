// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BatteryGlyph.qml; caelestia4 changes: ClippedProgressBar from the port's widgets folder
import qs.modules.end4pc.widgets
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property string style: "bar"
    property real percentage: 0.78
    property bool isCharging: false
    property bool isLow: false
    property bool showPercentage: true
    property bool showCharging: true
    property bool vertical: false
    property color contentColor: Appearance.colors.colOnSecondaryContainer

    readonly property bool showBolt: root.showCharging && root.isCharging && root.percentage < 1
    readonly property int percentValue: Math.round(root.percentage * 100)
    readonly property string numberText: root.showPercentage ? String(root.percentValue) : ""
    readonly property color accentColor: (root.isLow && !root.isCharging) ? Appearance.m3colors.m3error : root.contentColor
    readonly property string levelIcon: {
        const level = Math.min(6, Math.floor(root.percentage * 7));
        return root.percentage >= 0.97 ? "battery_android_full" : `battery_android_${level}`;
    }

    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    Loader {
        id: content
        anchors.centerIn: parent
        sourceComponent: root.style === "ios" ? iosComponent
            : root.style === "macos" ? macosComponent
            : root.style === "windows" ? windowsComponent
            : root.style === "ring" ? ringComponent
            : root.style === "icon" ? iconComponent
            : root.style === "number" ? numberComponent
            : barComponent
    }

    Component {
        id: barComponent

        Item {
            implicitWidth: root.vertical ? batteryProgress.valueBarHeight + Appearance.scaled(8) : batteryProgress.valueBarWidth
            implicitHeight: root.vertical ? batteryProgress.valueBarWidth : batteryProgress.valueBarHeight

            ClippedProgressBar {
                id: batteryProgress
                anchors.centerIn: parent
                value: root.percentage
                text: root.numberText
                rotation: root.vertical ? -90 : 0
                highlightColor: root.accentColor

                Item {
                    anchors.centerIn: parent
                    width: batteryProgress.valueBarWidth
                    height: batteryProgress.valueBarHeight

                    Loader {
                        active: !root.vertical
                        visible: active
                        anchors.centerIn: parent
                        sourceComponent: RowLayout {
                            spacing: 0
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.topMargin: Appearance.scaled(2)
                                Layout.leftMargin: -Appearance.scaled(2)
                                Layout.rightMargin: -Appearance.scaled(2)
                                fill: 1
                                text: "bolt"
                                iconSize: Appearance.font.pixelSize.smaller
                                visible: root.showBolt
                            }
                            StyledText {
                                textFormat: Text.PlainText
                                Layout.alignment: Qt.AlignVCenter
                                Layout.topMargin: Appearance.scaled(2)
                                font: batteryProgress.font
                                text: root.numberText
                            }
                        }
                    }

                    Loader {
                        active: root.vertical
                        visible: active
                        anchors.centerIn: parent
                        sourceComponent: ColumnLayout {
                            rotation: 90
                            spacing: -Appearance.scaled(7)
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                fill: 1
                                text: "bolt"
                                Layout.topMargin: Appearance.scaled(4)
                                iconSize: Appearance.font.pixelSize.smaller
                                visible: root.showBolt
                            }
                            StyledText {
                                textFormat: Text.PlainText
                                Layout.alignment: Qt.AlignHCenter
                                Layout.topMargin: root.showBolt ? Appearance.scaled(2) : Appearance.scaled(4)
                                font: batteryProgress.font
                                text: root.numberText
                                visible: root.percentage < 1 && root.showPercentage
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: ringComponent

        Item {
            implicitWidth: Appearance.scaled(30)
            implicitHeight: Appearance.scaled(30)

            CircularProgress {
                anchors.centerIn: parent
                implicitSize: Appearance.scaled(28)
                lineWidth: Appearance.scaled(3)
                value: root.percentage
                colPrimary: root.accentColor
                colSecondary: Qt.alpha(root.accentColor, 0.25)
            }

            StyledText {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                visible: root.showPercentage && !root.showBolt
                text: root.numberText
                font.pixelSize: root.percentValue > 99 ? Appearance.scaled(9) : Appearance.scaled(11)
                font.weight: Font.DemiBold
                color: root.accentColor
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: root.showBolt || (!root.showPercentage && root.isCharging)
                text: "bolt"
                fill: 1
                iconSize: Appearance.scaled(16)
                color: root.accentColor
            }
        }
    }

    Component {
        id: iconComponent

        GridLayout {
            columns: root.vertical ? 1 : 2
            rowSpacing: 0
            columnSpacing: Appearance.scaled(2)

            MaterialSymbol {
                Layout.alignment: Qt.AlignCenter
                fill: 1
                text: root.showBolt ? "battery_android_bolt" : root.levelIcon
                iconSize: Appearance.font.pixelSize.huge
                color: root.accentColor
                rotation: root.vertical ? 0 : 0
            }
            StyledText {
                textFormat: Text.PlainText
                Layout.alignment: Qt.AlignCenter
                visible: root.showPercentage && !(root.vertical && root.percentage > 0.99)
                text: root.numberText
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: root.accentColor
            }
        }
    }

    Component {
        id: numberComponent

        RowLayout {
            spacing: 1

            MaterialSymbol {
                visible: root.showBolt
                fill: 1
                text: "bolt"
                iconSize: Appearance.font.pixelSize.small
                color: root.accentColor
            }
            StyledText {
                textFormat: Text.PlainText
                text: root.showPercentage ? String(root.percentValue) : (root.showBolt ? "" : String(root.percentValue))
                font.pixelSize: root.vertical && root.percentValue > 99 ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: root.accentColor
            }
        }
    }

    Component {
        id: iosComponent

        Item {
            implicitWidth: Appearance.scaled(34)
            implicitHeight: Appearance.scaled(18)

            Rectangle {
                id: iosBody
                width: Appearance.scaled(30)
                height: Appearance.scaled(16)
                radius: Appearance.scaled(5)
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.alpha(root.contentColor, 0.28)

                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: Math.max(parent.height, parent.width * root.percentage)
                    radius: parent.radius
                    color: root.isCharging ? Appearance.m3colors.m3success : (root.isLow ? "#E3C65A" : root.contentColor)
                }

                StyledText {
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    visible: root.showPercentage && !root.showBolt
                    text: root.numberText
                    font.pixelSize: root.percentValue > 99 ? Appearance.scaled(9) : Appearance.scaled(11)
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3surface
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: root.showBolt
                    text: "bolt"
                    fill: 1
                    iconSize: Appearance.scaled(13)
                    color: Appearance.m3colors.m3surface
                }
            }
            Rectangle {
                anchors.left: iosBody.right
                anchors.leftMargin: 1
                anchors.verticalCenter: iosBody.verticalCenter
                width: Appearance.scaled(2)
                height: Appearance.scaled(6)
                radius: 1
                color: Qt.alpha(root.contentColor, 0.45)
            }
        }
    }

    Component {
        id: macosComponent

        RowLayout {
            spacing: Appearance.scaled(4)

            StyledText {
                textFormat: Text.PlainText
                visible: root.showPercentage
                text: root.numberText
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.contentColor
            }

            Item {
                implicitWidth: Appearance.scaled(27)
                implicitHeight: Appearance.scaled(14)

                Rectangle {
                    id: macBody
                    width: Appearance.scaled(24)
                    height: Appearance.scaled(12)
                    radius: Appearance.scaled(3.5)
                    anchors.verticalCenter: parent.verticalCenter
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.alpha(root.contentColor, 0.6)

                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: Appearance.scaled(1.5) }
                        width: Math.max(Appearance.scaled(3), (parent.width - Appearance.scaled(3)) * root.percentage)
                        radius: Appearance.scaled(2)
                        color: root.isCharging ? Appearance.m3colors.m3success : root.accentColor
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: root.showBolt
                        text: "bolt"
                        fill: 1
                        iconSize: Appearance.scaled(11)
                        color: Appearance.m3colors.m3surface
                    }
                }
                Rectangle {
                    anchors.left: macBody.right
                    anchors.leftMargin: 1
                    anchors.verticalCenter: macBody.verticalCenter
                    width: Appearance.scaled(2)
                    height: Appearance.scaled(5)
                    radius: 1
                    color: Qt.alpha(root.contentColor, 0.6)
                }
            }
        }
    }

    Component {
        id: windowsComponent

        RowLayout {
            spacing: Appearance.scaled(4)

            Item {
                implicitWidth: Appearance.scaled(28)
                implicitHeight: Appearance.scaled(16)

                Rectangle {
                    id: winBody
                    width: Appearance.scaled(25)
                    height: Appearance.scaled(14)
                    radius: Appearance.scaled(2)
                    anchors.verticalCenter: parent.verticalCenter
                    color: "transparent"
                    border.width: 1.5
                    border.color: root.contentColor

                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: Appearance.scaled(2) }
                        width: Math.max(Appearance.scaled(2), (parent.width - Appearance.scaled(4)) * root.percentage)
                        radius: 1
                        color: root.isCharging ? Appearance.m3colors.m3success : (root.isLow ? Appearance.m3colors.m3error : root.contentColor)
                    }
                }
                Rectangle {
                    anchors.left: winBody.right
                    anchors.verticalCenter: winBody.verticalCenter
                    width: Appearance.scaled(2.5)
                    height: Appearance.scaled(6)
                    radius: 1
                    color: root.contentColor
                }
            }

            MaterialSymbol {
                visible: root.showBolt
                text: "bolt"
                fill: 1
                iconSize: Appearance.font.pixelSize.small
                color: root.contentColor
            }
            StyledText {
                textFormat: Text.PlainText
                visible: root.showPercentage
                text: root.numberText
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.contentColor
            }
        }
    }
}
