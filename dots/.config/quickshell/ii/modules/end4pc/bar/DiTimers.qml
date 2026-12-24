// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DiTimers.qml; caelestia4 changes: the island is reached through `di`, the value shown as plain text, colours from the host's contentColor, pause and stop take the full height (DiButton)
import QtQuick
import QtQuick.Layouts
import Caelestia.I18n
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// caelestia4: the timer last started (TimerService's pomodoro, countdown or stopwatch): pause or go on, stop, time left
RowLayout {
    id: diTimersRoot
    required property Item di
    // Left margins that keep the fork's glyphs where they were, now in the middle of wider buttons
    anchors {
        fill: parent
        leftMargin: diTimersRoot.di.isMaterial ? Appearance.scaled(2) : Appearance.scaled(3)
        rightMargin: Appearance.scaled(10)
    }
    spacing: 0

    // The last time there was: stopping the timer clears it at once, and the island still fades this view out
    readonly property string liveValue: diTimersRoot.di.timerValueText()
    property string drawnValue: ""
    onLiveValueChanged: {
        if (diTimersRoot.liveValue !== "")
            diTimersRoot.drawnValue = diTimersRoot.liveValue;
    }
    Component.onCompleted: diTimersRoot.drawnValue = diTimersRoot.liveValue

    DiButton {
        Layout.fillHeight: true
        implicitWidth: Appearance.scaled(28)
        icon: diTimersRoot.di.timerRunning() ? "pause" : "play_arrow"
        iconSize: diTimersRoot.di.isMaterial ? Appearance.scaled(24) : Appearance.scaled(16)
        color: diTimersRoot.di.contentColor
        label: diTimersRoot.di.timerRunning() ? Tr.tr("Pause") : Tr.tr("Start")
        onClicked: diTimersRoot.di.toggleActiveTimer()
    }

    DiButton {
        Layout.fillHeight: true
        implicitWidth: Appearance.scaled(28)
        icon: "stop_circle"
        iconSize: diTimersRoot.di.isMaterial ? Appearance.scaled(24) : Appearance.scaled(16)
        color: diTimersRoot.di.contentColor
        label: Translation.tr("Stop")
        onClicked: diTimersRoot.di.resetActiveTimer()
    }

    Item {
        Layout.fillWidth: true
    }

    StyledText {
        Layout.alignment: Qt.AlignVCenter
        text: diTimersRoot.drawnValue
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.small
        font.features: {
            "tnum": 1
        }
        color: diTimersRoot.di.contentColor
    }
}
