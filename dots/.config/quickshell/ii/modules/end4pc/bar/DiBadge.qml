// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DynamicIsland.qml; caelestia4 changes: the badge delegate in its own file, a ring with the time left for the pomodoro and the countdown, a red dot for a recording
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.end4pc.widgets

// caelestia4: one small badge beside the pill, for something going on that the pill does not show; a click brings it
// into the pill. It says how things stand, not only that they exist: a pomodoro or countdown has a ring of the time
// left, a recording a red dot. Neither moves by itself (no pulse, no animated ring): the ring steps with the timer's
// whole seconds, so a badge costs one small repaint a second at most.
Item {
    id: root
    required property Item di
    property string providerId: ""
    signal clicked()

    readonly property bool recording: root.providerId === "recording"
    readonly property bool ringShown: root.providerId === "timer" && root.di.timerHasProgress
    readonly property color symbolColor: root.di.isMaterial ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0

    MaterialShapeWrappedMaterialSymbol {
        anchors.fill: parent
        wrappedShape: root.ringShown ? MaterialShape.Shape.Circle : MaterialShape.Shape.Cookie7Sided
        // The red dot needs a neutral ground: on the Material styles' primary it could vanish. The solid layer1, not
        // colLayer1, which is nearly clear and would leave the dot on the wallpaper
        color: !root.di.isMaterial ? Appearance.colors.colLayer0
            : root.recording ? Appearance.colors.colLayer1Base : Appearance.colors.colPrimary
        colSymbol: root.symbolColor
        text: root.recording ? "" : root.di.iconForProviderId(root.providerId)
        iconSize: Appearance.scaled(16)
        fill: 1
        padding: Appearance.scaled(4)
    }

    Loader {
        anchors.fill: parent
        active: root.ringShown
        sourceComponent: CircularProgress {
            implicitSize: root.width
            value: root.di.timerProgress()
            colPrimary: root.di.isMaterial ? root.symbolColor : Appearance.colors.colPrimary
            colSecondary: ColorUtils.transparentize(colPrimary, 0.75)
            enableAnimation: false
        }
    }

    Rectangle {
        anchors.centerIn: parent
        visible: root.recording
        width: Appearance.scaled(10)
        height: Appearance.scaled(10)
        radius: Appearance.scaled(5)
        color: Appearance.colors.colError
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
