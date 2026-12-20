// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiTimers.qml; caelestia4 changes: the island is reached through `di`, the value shown as plain text
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// caelestia4: the timer last started (TimerService's pomodoro, countdown or stopwatch): pause or go on, stop, time left
RowLayout {
    id: diTimersRoot
    required property Item di
    anchors {
        fill: parent
        leftMargin: diTimersRoot.di.isMaterial ? 4 : 8
        rightMargin: 10
    }
    spacing: 6

    Item {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 16
        implicitHeight: 16

        MaterialSymbol {
            anchors.fill: parent
            text: diTimersRoot.di.timerRunning() ? "pause" : "play_arrow"
            fill: 1
            iconSize: diTimersRoot.di.isMaterial ? 24 : 16
            color: Appearance.colors.colOnLayer0
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: diTimersRoot.di.toggleActiveTimer()
        }
    }

    Item {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 16
        implicitHeight: 16

        MaterialSymbol {
            anchors.fill: parent
            text: "stop_circle"
            fill: 1
            iconSize: diTimersRoot.di.isMaterial ? 24 : 16
            color: Appearance.colors.colOnLayer0
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: diTimersRoot.di.resetActiveTimer()
        }
    }

    Item {
        Layout.fillWidth: true
    }

    StyledText {
        Layout.alignment: Qt.AlignVCenter
        text: diTimersRoot.di.timerValueText()
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.small
        font.features: {
            "tnum": 1
        }
        color: Appearance.colors.colOnLayer0
    }
}
