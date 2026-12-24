// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/ClockWidget.qml; caelestia4 changes: reads end4pc.bar, no minute timer of its own, the date always shown (no time.showDate key here)
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

// caelestia4: the bar's clock (layout id "clockWidget"), with the week and to-do card on hover (ClockWidgetPopup). The
// fork kept its own Date refreshed by a one-minute timer that ran all the time; the popup now reads the shell's
// clock (DateTime.clock, which ticks once a minute anyway), so this item has no timer. The fork's time.showDate is
// not a key of this shell (its default, true, is kept), and its bool `borderless` (a string now) was never read.
BarWidgetSwitcher {
    id: root
    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    readonly property bool showDate: true
    // caelestia4: the time and its AM/PM marker apart ({time, marker, markerFirst}; no marker on a 24-hour clock). The
    // fork looked for the letters am and pm, but the marker is the language's own (CH, 午後, 오후), and Japanese, Korean
    // and Chinese write it before the time.
    readonly property var timeParts: Translation.timeParts(DateTime.clock.date)
    readonly property bool hasAmPm: timeParts.marker !== ""
    // One entry per line of the vertical bar's clock
    readonly property var timeLines: {
        const lines = root.timeParts.time.split(":");
        if (!root.hasAmPm)
            return lines;
        return root.timeParts.markerFirst ? [root.timeParts.marker].concat(lines) : lines.concat([root.timeParts.marker]);
    }

    colDefault: Component {
        ColumnLayout {
            id: column
            anchors.centerIn: parent
            spacing: root.hasAmPm ? 1 : 0

            Column {
                Layout.alignment: Qt.AlignHCenter
                spacing: -Appearance.scaled(4)

                Repeater {
                    model: root.timeLines
                    delegate: StyledText {
                        textFormat: Text.PlainText
                        required property string modelData
                        width: implicitWidth
                        horizontalAlignment: Text.AlignHCenter
                        font.letterSpacing: -0.9
                        font.features: { "tnum": 1 }
                        font.pixelSize: {
                            if (modelData === root.timeParts.marker)
                                return Appearance.font.pixelSize.smaller;
                            else
                                return Appearance.font.pixelSize.large;
                        }
                        color: root.contentColor
                        text: modelData.padStart(2, "0")
                    }
                }
            }

            StyledText {
                textFormat: Text.PlainText
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: Appearance.scaled(5)
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: root.contentColor
                text: DateTime.shortDate
            }
        }
    }

    colMaterial: Component {
        ColumnLayout {
            id: clockWidget
            spacing: Appearance.scaled(2)
            Layout.alignment: Qt.AlignHCenter

            Column {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Appearance.scaled(2)
                spacing: -Appearance.scaled(4)

                Repeater {
                    model: root.timeLines
                    delegate: StyledText {
                        textFormat: Text.PlainText
                        required property string modelData
                        width: implicitWidth
                        horizontalAlignment: Text.AlignHCenter
                        font.letterSpacing: -0.2
                        font.features: { "tnum": 1 }
                        // Two letters stay readable at 8 px; Japanese, Korean and Chinese characters need more
                        font.pixelSize: modelData === root.timeParts.marker
                            ? Appearance.font.pixelSize.smallest - (root.timeParts.markerFirst ? 0 : Appearance.scaled(2))
                            : Appearance.font.pixelSize.small
                        color: Appearance.colors.colPrimary
                        text: modelData.padStart(2, "0")
                    }
                }
            }

            Rectangle {
                width: Appearance.scaled(25)
                height: Appearance.scaled(25)
                radius: Appearance.rounding.full
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignHCenter

                MaterialSymbol {
                    anchors.centerIn: parent
                    fill: 0
                    text: "calendar_clock"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    rowDefault: Component {
        RowLayout {
            spacing: Appearance.scaled(4)
            StyledText {
                textFormat: Text.PlainText
                visible: root.showDate
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.contentColor
                text: DateTime.longDate
            }
            StyledText {
                visible: root.showDate
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.contentColor
                text: "•"
            }
            StyledText {
                textFormat: Text.PlainText
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.contentColor
                text: DateTime.time
                font.letterSpacing: -0.4
                font.features: { "tnum": 1 }
            }
        }
    }

    rowMaterial: Component {
        RowLayout {
            spacing: Appearance.scaled(4)

            StyledText {
                textFormat: Text.PlainText
                visible: root.showDate
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnLayer0
                text: DateTime.longDate
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredHeight: Appearance.scaled(24)
                verticalAlignment: Text.AlignVCenter
                leftPadding: Appearance.scaled(5)
            }

            // The time and, partly over its edge, the marker: the other way round where the language puts it first
            RowLayout {
                spacing: Appearance.scaled(4)
                layoutDirection: root.timeParts.markerFirst ? Qt.RightToLeft : Qt.LeftToRight

                Rectangle {
                    implicitWidth: timeText.implicitWidth + Appearance.scaled(16)
                    implicitHeight: Appearance.scaled(24)
                    Layout.alignment: Qt.AlignVCenter
                    radius: Appearance.rounding.full
                    color: Appearance.colors.colPrimary

                    StyledText {
                        id: timeText
                        textFormat: Text.PlainText
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colOnPrimary
                        font.weight: Font.Bold
                        text: root.timeParts.time
                        font.features: { "tnum": 1 }
                        font.letterSpacing: -0.4
                    }
                }

                Rectangle {
                    visible: root.hasAmPm
                    z: 1
                    implicitWidth: ampmText.implicitWidth + Appearance.scaled(8)
                    implicitHeight: Appearance.scaled(24)
                    radius: Appearance.rounding.full
                    color: Appearance.colors.colTertiaryContainer
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: root.timeParts.markerFirst ? 0 : -Appearance.scaled(10)
                    Layout.rightMargin: root.timeParts.markerFirst ? -Appearance.scaled(10) : 0
                    StyledText {
                        id: ampmText
                        textFormat: Text.PlainText
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colPrimary
                        text: root.timeParts.marker
                    }
                }
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: !Config.options.end4pc.bar.tooltips.clickToShow
        ClockWidgetPopup {
            hoverTarget: mouseArea
        }
    }
}
