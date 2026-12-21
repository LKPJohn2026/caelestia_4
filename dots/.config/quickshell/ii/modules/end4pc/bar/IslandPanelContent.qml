// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/mediaControls/MediaControls.qml; caelestia4 changes: the island's expanded panel (new: the fork's island never expands): its media card (IslandPlayer) and "No active player" placeholder, then a card with the clock, the timer (DiTimers), Caelestia's notifications with their actions and close buttons, and the session strip (DiSession); the fork's resize animation; texts shown as plain text
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets

// caelestia4: what the dynamic island expands into (IslandPanel.qml puts it in a window under the island; on a vertical
// end-4 bar at the top centre of the screen). The fork's island is a 32 px pill that never expands: its Super+M opened
// the media card under the bar (modules/ii/mediaControls/MediaControls.qml, a Player card 440 px wide, growing from the
// bar's edge). The owner asked for an island that expands (2026-12-21), so this panel is caelestia4's, built only from
// the fork's own parts, in the fork's look:
// - the media card first: the fork's Player (IslandPlayer.qml), or its "No active player" placeholder;
// - then one card with the island's other views at full size: the clock and date (DiIdle's), the timer last started
//   with pause and stop (DiTimers), the notifications not yet dismissed with their action buttons and a close button
//   (Caelestia's: End4PcNotifications, never end-4's notification service), and the session strip (DiSession);
// - the fork's island resize: 350 ms on the expressiveDefaultSpatial curve, here on the panel's height as it opens and
//   as its content changes, growing from the bar's edge as the fork's Player card does (growFrom).
// Every text from outside (titles, notification texts, app names, action labels) is plain text.
// `live`: the panel is on screen and not behind the lock (it exists only while expanded): only then do the player's
// position timer and the timer handlers run.
Item {
    id: root

    property string screenName: ""
    property var screen: null
    property bool live: true
    // "top": the panel hangs under a top bar (or at the top of a vertical bar's screen); "bottom": over a bottom bar
    property string growFrom: "top"

    readonly property real popupRounding: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
    readonly property real cardMargin: Appearance.sizes.elevationMargin
    readonly property real cardPadding: 12
    // How many notifications the panel lists (the newest); the rest are in Caelestia's sidebar. The list scrolls past
    // notifListMaxHeight (about two cards: ~90 px each, ~125 with action buttons), so the panel's height stays the
    // same however many there are
    readonly property int maxNotifications: 20
    readonly property real notifListMaxHeight: 240

    // DiSession's host call: an action closes the panel (the fork's strip closed itself the same way)
    function sessionDone(): void {
        End4PcState.setIslandExpanded(root.screenName, false);
    }
    function close(): void {
        End4PcState.setIslandExpanded(root.screenName, false);
    }

    // ---- media
    readonly property MprisPlayer activePlayer: MprisController.activePlayer

    // ---- timers: DiTimers' host API, the same rule as the island (the last one started is the one shown)
    readonly property bool isMaterial: false
    property string engagedTimerKind: ""
    Component.onCompleted: {
        root.engagedTimerKind = root.runningTimerKind();
        root.reveal = 1;
    }
    function runningTimerKind(): string {
        if (TimerService.pomodoroRunning)
            return "pomodoro";
        if (TimerService.countdownRunning)
            return "countdown";
        if (TimerService.stopwatchRunning)
            return "stopwatch";
        return "";
    }
    Connections {
        target: TimerService
        enabled: root.live
        function onPomodoroRunningChanged() {
            if (TimerService.pomodoroRunning)
                root.engagedTimerKind = "pomodoro";
        }
        function onCountdownRunningChanged() {
            if (TimerService.countdownRunning)
                root.engagedTimerKind = "countdown";
        }
        function onCountdownDurationChanged() {
            if (root.engagedTimerKind === "countdown" && !TimerService.countdownRunning && TimerService.countdownDuration <= 0)
                root.engagedTimerKind = root.runningTimerKind();
        }
        function onStopwatchRunningChanged() {
            if (TimerService.stopwatchRunning)
                root.engagedTimerKind = "stopwatch";
        }
    }
    function timerValueText(): string {
        switch (root.engagedTimerKind) {
        case "pomodoro":
            return TimerService.formatSeconds(TimerService.pomodoroSecondsLeft);
        case "countdown":
            return TimerService.formatSeconds(TimerService.countdownSecondsLeft);
        case "stopwatch":
            return TimerService.formatSeconds(TimerService.stopwatchTime / 100);
        default:
            return "";
        }
    }
    function timerRunning(): bool {
        switch (root.engagedTimerKind) {
        case "pomodoro":
            return TimerService.pomodoroRunning;
        case "countdown":
            return TimerService.countdownRunning;
        case "stopwatch":
            return TimerService.stopwatchRunning;
        default:
            return false;
        }
    }
    function toggleActiveTimer(): void {
        switch (root.engagedTimerKind) {
        case "pomodoro":
            TimerService.togglePomodoro();
            break;
        case "countdown":
            TimerService.toggleCountdown();
            break;
        case "stopwatch":
            TimerService.toggleStopwatch();
            break;
        }
    }
    function resetActiveTimer(): void {
        switch (root.engagedTimerKind) {
        case "pomodoro":
            TimerService.resetPomodoro();
            break;
        case "countdown":
            TimerService.resetCountdown();
            break;
        case "stopwatch":
            TimerService.stopwatchReset();
            break;
        }
        root.engagedTimerKind = "";
    }
    function timerLabel(): string {
        switch (root.engagedTimerKind) {
        case "pomodoro":
            return TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus");
        case "countdown":
            return Translation.tr("Countdown");
        default:
            return Translation.tr("Stopwatch");
        }
    }

    // ---- notifications: the newest not yet dismissed, as a plain array (the list is a Qt sequence: a plain loop)
    readonly property var shownNotifications: {
        const list = End4PcNotifications.notClosed;
        const out = [];
        const n = list?.length ?? 0;
        for (let i = 0; i < n && out.length < root.maxNotifications; i++) {
            if (list[i] && !list[i].closed)
                out.push(list[i]);
        }
        return out;
    }

    // ---- the fork's resize: the panel opens from the bar's edge and follows its content's height
    property real reveal: 0
    Behavior on reveal {
        NumberAnimation {
            duration: 350
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
    }
    readonly property real fullHeight: column.implicitHeight
    property real shownHeight: root.fullHeight * root.reveal
    Behavior on shownHeight {
        enabled: root.reveal >= 1
        NumberAnimation {
            duration: 350
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
    }

    implicitWidth: Appearance.sizes.mediaControlsWidth
    implicitHeight: root.fullHeight
    // The part drawn so far (IslandPanel's input mask: the part still to grow in passes clicks on to what is below)
    readonly property Item shownArea: clipper

    Item {
        id: clipper
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: root.growFrom === "bottom" ? undefined : parent.top
        anchors.bottom: root.growFrom === "bottom" ? parent.bottom : undefined
        height: root.shownHeight
        clip: true
        opacity: Math.min(1, root.reveal * 1.5)

        ColumnLayout {
            id: column
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: root.growFrom === "bottom" ? undefined : parent.top
            anchors.bottom: root.growFrom === "bottom" ? parent.bottom : undefined
            spacing: -root.cardMargin // the cards' shadows overlap, as the fork's stacked player cards

            // The media card (the fork's Player), or its placeholder below
            Loader {
                Layout.fillWidth: true
                active: root.activePlayer !== null
                visible: active
                sourceComponent: IslandPlayer {
                    player: root.activePlayer
                    live: root.live
                    radius: root.popupRounding
                    visualizerPoints: End4PcState.visualizerPoints
                }
            }

            // The island's other views at full size
            Item {
                Layout.fillWidth: true
                implicitHeight: infoCard.implicitHeight + root.cardMargin * 2

                StyledRectangularShadow {
                    target: infoCard
                }

                Rectangle {
                    id: infoCard
                    anchors.fill: parent
                    anchors.margins: root.cardMargin
                    color: Appearance.colors.colLayer0
                    radius: root.popupRounding
                    implicitHeight: infoColumn.implicitHeight + root.cardPadding * 2

                    ColumnLayout {
                        id: infoColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: root.cardPadding
                        spacing: 10

                        // The clock and date (DiIdle's), and the bell that opens Caelestia's notification sidebar
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            StyledText {
                                text: DateTime.time
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.huge
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: DateTime.longDate
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                            RippleButton {
                                implicitWidth: 32
                                implicitHeight: 32
                                buttonRadius: Appearance.rounding.full
                                // On release, as Caelestia's buttons (onClicked): the panel goes away with this
                                // button, so not in the middle of its own press
                                releaseAction: () => {
                                    const screen = root.screen;
                                    root.close();
                                    if (screen)
                                        BarControl.toggleDrawer(screen, "sidebar");
                                }
                                contentItem: MaterialSymbol {
                                    horizontalAlignment: Text.AlignHCenter
                                    iconSize: Appearance.font.pixelSize.larger
                                    text: End4PcNotifications.silent ? "notifications_off" : "notifications"
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        // The fork's placeholder when no player is there
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: root.activePlayer === null
                            spacing: 2
                            StyledText {
                                text: Translation.tr("No active player")
                                font.pixelSize: Appearance.font.pixelSize.large
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Make sure your player has MPRIS support")
                                wrapMode: Text.Wrap
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                        }

                        // The timer last started (DiTimers, at the island's own size, with its kind beside it)
                        RowLayout {
                            Layout.fillWidth: true
                            visible: root.engagedTimerKind !== ""
                            spacing: 8
                            StyledText {
                                text: root.timerLabel()
                                textFormat: Text.PlainText
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                            Item {
                                Layout.fillWidth: true
                                implicitHeight: 32
                                Loader {
                                    anchors.fill: parent
                                    active: root.engagedTimerKind !== ""
                                    sourceComponent: DiTimers {
                                        di: root
                                    }
                                }
                            }
                        }

                        // Caelestia's notifications not yet dismissed (newest first), with their actions. Past
                        // notifListMaxHeight they scroll (wheel, touchpad or drag) instead of making the panel
                        // grow, so the panel keeps the same size however many there are
                        StyledFlickable {
                            id: notifFlick
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(notifList.implicitHeight, root.notifListMaxHeight)
                            visible: root.shownNotifications.length > 0
                            clip: true
                            contentWidth: width
                            contentHeight: notifList.implicitHeight
                            // No bounce: a short list does not move, a long one stops at its ends
                            boundsBehavior: Flickable.StopAtBounds

                            ColumnLayout {
                                id: notifList
                                width: notifFlick.width
                                spacing: 10

                                Repeater {
                                    model: root.shownNotifications
                                    delegate: Rectangle {
                                        id: notifCard
                                        required property var modelData
                                        Layout.fillWidth: true
                                        radius: Appearance.rounding.normal
                                        color: notifCard.modelData?.urgency === NotificationUrgency.Critical
                                            ? Appearance.colors.colErrorContainer : Appearance.colors.colLayer1
                                        implicitHeight: notifColumn.implicitHeight + 16

                                        ColumnLayout {
                                            id: notifColumn
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 8
                                            spacing: 4

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Image {
                                                    readonly property string appIcon: notifCard.modelData?.appIcon ?? ""
                                                    visible: appIcon !== ""
                                                    source: appIcon !== ""
                                                        ? IconPath.iconPath(appIcon, "notification-symbolic") : ""
                                                    sourceSize.width: 32
                                                    sourceSize.height: 32
                                                    Layout.preferredWidth: 16
                                                    Layout.preferredHeight: 16
                                                    fillMode: Image.PreserveAspectFit
                                                    asynchronous: true
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: notifCard.modelData?.appName ?? ""
                                                    textFormat: Text.PlainText
                                                    elide: Text.ElideRight
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colSubtext
                                                }
                                                StyledText {
                                                    text: notifCard.modelData?.timeStr ?? ""
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colSubtext
                                                }
                                                RippleButton {
                                                    implicitWidth: 24
                                                    implicitHeight: 24
                                                    buttonRadius: Appearance.rounding.full
                                                    // On release, as Caelestia's close button: the card goes with it
                                                    releaseAction: () => End4PcNotifications.close(notifCard.modelData)
                                                    contentItem: MaterialSymbol {
                                                        horizontalAlignment: Text.AlignHCenter
                                                        iconSize: Appearance.font.pixelSize.normal
                                                        text: "close"
                                                        color: Appearance.colors.colOnLayer1
                                                    }
                                                }
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: notifCard.modelData?.summary ?? ""
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer1
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                visible: text !== ""
                                                text: notifCard.modelData?.body ?? ""
                                                textFormat: Text.PlainText
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                color: Appearance.colors.colOnLayer1
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                visible: (notifCard.modelData?.actions?.length ?? 0) > 0
                                                spacing: 6
                                                Repeater {
                                                    model: notifCard.modelData?.actions ?? []
                                                    delegate: RippleButton {
                                                        id: actionButton
                                                        required property var modelData
                                                        implicitHeight: 28
                                                        implicitWidth: actionLabel.implicitWidth + 20
                                                        buttonRadius: Appearance.rounding.full
                                                        colBackground: Appearance.colors.colSecondaryContainer
                                                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                                                        colRipple: Appearance.colors.colSecondaryContainerActive
                                                        // On release, as Caelestia's action buttons (onClicked)
                                                        releaseAction: () =>
                                                            End4PcNotifications.invokeAction(actionButton.modelData)
                                                        contentItem: StyledText {
                                                            id: actionLabel
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: actionButton.modelData?.text ?? ""
                                                            textFormat: Text.PlainText
                                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                                            color: Appearance.m3colors.m3onSecondaryContainer
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // The fork's session strip: Lock, Sleep, Reboot, Shutdown (an action closes the panel)
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            DiSession {
                                di: root
                            }
                        }
                    }
                }
            }
        }
    }
}
