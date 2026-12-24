// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/mediaControls/MediaControls.qml; caelestia4 changes: what the island's expanded panel holds (new: the fork's island never expands), as one card's content for any host: its media card (IslandPlayer) as an inset section or a one-line "No active player", the avatar and clock with the bell and a power button (the pill's idle view, sides kept), the timer (DiTimers), a recording with its stop button, Caelestia's notifications with their actions and close buttons, the session strip (DiSession) behind the power button; texts shown as plain text, a stopped timer gives way to another still running
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import Caelestia.I18n
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.services
import qs.modules.caelestia.adapters as CA
import qs.modules.caelestia.utils as CU

// caelestia4: what the dynamic island expands into. The fork's island is a 32 px pill that never expands: its Super+M
// opened the media card under the bar (modules/ii/mediaControls/MediaControls.qml). The owner asked for an island that
// expands (2026-12-21), so this panel is caelestia4's, built only from the fork's own parts, in the fork's look.
//
// This file is the content only and does not know what shows it. It draws no background, shadow, shape or motion.
// A host (IslandMorph.qml) does this:
// - gives it `live` (on screen and not behind the lock) and its
//   width, and paints `surfaceColor` behind it. The two colours are the island's pair, the pill's own, so pill and
//   panel match; a host that paints another colour sets both;
// - takes its size from implicitWidth / implicitHeight, `padding` included. The height changes as sections come and go;
//   the host animates that or not;
// - closes itself on closeRequested(), and on sidebarRequested() (the bell) opens that screen's sidebar once it is
//   closed. The content closes nothing;
// - may draw the player's cover and the avatar itself, over coverSlot and avatarSlot (coverElsewhere, avatarElsewhere);
// - gives it `alertView` for a short alert (a volume change, a low battery): it stands in the date's place for that
//   moment, so nothing moves under the pointer.
//
// Sections, always in this order, so nothing trades places while the panel is open: the player, the header (avatar,
// date, bell, power button, time: what the idle pill has on its left stays left, its clock right), one line when there
// is no player (left out when notifications are listed), the timer while there is one, a running recording, the
// notifications, the session strip once the power button is pressed. All of them together are under 500 px: the list
// gives up the room the strip and a second activity row take.
// Every text from outside (titles, notification texts, app names, action labels) is plain text.
Item {
    id: root

    // ---- the host's side
    property bool live: true
    property color surfaceColor: End4PcAppearance.islandSurface
    property color contentColor: End4PcAppearance.islandContent
    property real padding: 12
    property Component alertView: null
    property bool coverElsewhere: false
    property bool avatarElsewhere: false
    // The sections below the header, apart from the rest (the host brings them in after the player and the header, and
    // takes them away first)
    property real lateOpacity: 1
    // The timer the host already shows, running or paused: with two of them going this one is meant, or pause and stop
    // would act on another than the one looked at. Without one, whatever runs
    property string hostTimerKind: ""
    // The height the host has for it. Past it the list gets shorter first, then all of it scrolls
    property real maxHeight: Infinity
    signal closeRequested()
    signal sidebarRequested()

    // Where the two pictures go, in this item's coordinates; the cover's is empty without a player
    readonly property rect coverSlot: {
        const r = playerLoader.item?.coverRect;
        return r ? Qt.rect(column.x + playerLoader.x + r.x, column.y - sections.contentY + playerLoader.y + r.y, r.width, r.height)
            : Qt.rect(0, 0, 0, 0);
    }
    readonly property real coverRadius: playerLoader.item?.coverRadius ?? 0
    readonly property string coverSource: playerLoader.item?.displayedArtFilePath ?? ""
    readonly property rect avatarSlot: Qt.rect(column.x + header.x + avatar.x, column.y - sections.contentY + header.y + avatar.y, avatar.width, avatar.height)

    readonly property color subtleColor: ColorUtils.transparentize(root.contentColor, 0.3)
    readonly property real sectionSpacing: 10

    // How many notifications the panel lists (the newest); the rest are in Caelestia's sidebar. The list scrolls past
    // notifListMaxHeight (about two cards: ~90 px each, ~125 with action buttons), so the panel's height stays the
    // same however many there are
    readonly property int maxNotifications: 20
    readonly property real notifListMaxHeight: Appearance.scaled(240)
    readonly property real sessionStripHeight: Appearance.scaled(40)
    readonly property real activityHeight: Appearance.scaled(32)
    readonly property bool recording: CA.Recorder.running
    // (All sections together: under 500 px. On a lower screen the list gives up what is missing, down to one card)
    readonly property real notifListLimit: Math.max(Appearance.scaled(90), root.notifListMaxHeight - Math.max(0, Appearance.scaled(500) - root.maxHeight)
        - (root.sessionShown ? root.sessionStripHeight + root.sectionSpacing : 0)
        - (root.recording && root.engagedTimerKind !== "" ? root.activityHeight + root.sectionSpacing : 0))

    // The session strip is folded until the power button asks for it
    property bool sessionShown: false
    // DiSession's host call: an action closes the panel (the fork's strip closed itself the same way)
    function sessionDone(): void {
        root.closeRequested();
    }

    // ---- media
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    // The pill's rule (DynamicIsland.hasMedia): an app can own a player with nothing loaded in it, and the card would
    // show an empty one while the pill says there is no media. Players clear the title for a moment between two tracks,
    // so the section goes only once it has stayed empty; a new title brings it back at once
    readonly property bool playerLoaded: root.activePlayer !== null
        && ((root.activePlayer.trackTitle ?? "") !== "" || root.activePlayer.isPlaying)
    // set by hand, not bound: a binding would drop the section in the gap between two tracks
    property bool showPlayer: false
    onPlayerLoadedChanged: {
        if (root.playerLoaded)
            root.showPlayer = true;
    }
    Timer {
        interval: 1500
        running: root.live && root.showPlayer && !root.playerLoaded
        onTriggered: root.showPlayer = false
    }

    // ---- timers: DiTimers' host API, the same rule as the island (the last one started is the one shown)
    readonly property bool isMaterial: false
    property string engagedTimerKind: ""
    Component.onCompleted: {
        root.engagedTimerKind = root.hostTimerKind || root.runningTimerKind();
        root.showPlayer = root.playerLoaded;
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
        // Another timer still running is shown next (and in the pill, IslandMorph): its running state does not change,
        // so no handler above would bring it back
        root.engagedTimerKind = root.runningTimerKind();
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
    // A new one is at the top: a list scrolled down goes back there, or it would arrive unseen. New: not listed before
    // (the count tells nothing once the list is full; and when the top one is dismissed, the next was listed already)
    property var listedNotifications: []
    signal newestArrived()
    onNewestArrived: {
        if (notifFlick)
            notifFlick.contentY = 0;
        if (sections)
            sections.contentY = 0;
    }
    onShownNotificationsChanged: {
        const newest = root.shownNotifications[0] ?? null;
        if (newest && !root.listedNotifications.includes(newest))
            root.newestArrived();
        root.listedNotifications = root.shownNotifications;
    }

    function clockText(s: real): string {
        const n = Math.max(0, Math.floor(s));
        return Math.floor(n / 60).toString().padStart(2, "0") + ":" + (n % 60).toString().padStart(2, "0");
    }

    implicitWidth: Appearance.sizes.mediaControlsWidth - Appearance.sizes.elevationMargin * 2
    implicitHeight: column.implicitHeight + root.padding * 2

    // A round header button in the panel's own colours (the theme's hover colour may not suit a coloured panel)
    component HeaderButton: RippleButton {
        id: headerButton
        property string symbol: ""
        property string label: ""
        property color iconColor
        implicitWidth: Appearance.scaled(32)
        implicitHeight: Appearance.scaled(32)
        buttonRadius: Appearance.rounding.full
        colBackgroundHover: ColorUtils.transparentize(headerButton.iconColor, 0.88)
        colRipple: ColorUtils.transparentize(headerButton.iconColor, 0.8)
        Accessible.name: headerButton.label
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            iconSize: Appearance.font.pixelSize.larger
            text: headerButton.symbol
            color: headerButton.toggled ? Appearance.colors.colOnPrimary : headerButton.iconColor
        }
    }

    // Everything in one flickable, still (and out of the pointer's way) unless the screen is too low for the panel
    readonly property real overflow: Math.max(0, root.implicitHeight - root.maxHeight)
    // The strip just asked for is the last section: it must not come up out of sight
    onOverflowChanged: sections.contentY = root.sessionShown ? root.overflow : Math.min(sections.contentY, root.overflow)
    StyledFlickable {
        id: sections
        anchors.fill: parent
        interactive: root.overflow > 0
        contentWidth: width
        contentHeight: root.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            x: root.padding
            y: root.padding
            width: sections.width - root.padding * 2
            spacing: root.sectionSpacing

            // The media card (the fork's Player)
            Loader {
                id: playerLoader
                Layout.fillWidth: true
                active: root.activePlayer !== null && root.showPlayer
                visible: active
                sourceComponent: IslandPlayer {
                    player: root.activePlayer
                    live: root.live
                    coverElsewhere: root.coverElsewhere
                    radius: Appearance.rounding.small
                    visualizerPoints: End4PcState.visualizerPoints
                }
            }

            // The header: the idle pill's own things on their own sides (avatar left, clock right), the date, the bell that
            // opens Caelestia's notification sidebar, and the power button that unfolds the session strip
            RowLayout {
                id: header
                Layout.fillWidth: true
                spacing: 8

                UserAvatar {
                    id: avatar
                    implicitWidth: Appearance.scaled(32)
                    implicitHeight: Appearance.scaled(32)
                    iconSize: Appearance.font.pixelSize.larger
                    opacity: root.avatarElsewhere ? 0 : 1
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: Appearance.scaled(32)
                    StyledText {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: root.alertView === null
                        text: DateTime.longDate
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: root.subtleColor
                    }
                    Loader {
                        anchors.fill: parent
                        active: root.alertView !== null
                        sourceComponent: root.alertView
                    }
                }
                HeaderButton {
                    iconColor: root.contentColor
                    symbol: End4PcNotifications.silent ? "notifications_off" : "notifications"
                    label: Translation.tr("Notifications")
                    // On release, as Caelestia's buttons (onClicked): the panel goes away with this button, so not in the
                    // middle of its own press
                    releaseAction: () => root.sidebarRequested()
                }
                HeaderButton {
                    iconColor: root.contentColor
                    symbol: "power_settings_new"
                    label: Translation.tr("Session")
                    toggled: root.sessionShown
                    releaseAction: () => root.sessionShown = !root.sessionShown
                }
                StyledText {
                    text: DateTime.time
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.huge
                    font.weight: Font.DemiBold
                    font.features: {
                        "tnum": 1
                    }
                    color: root.contentColor
                }
            }

            // No player: one quiet line. With notifications listed the panel has something to show, and the line only takes room
            StyledText {
                Layout.fillWidth: true
                opacity: root.lateOpacity
                visible: !playerLoader.active && root.shownNotifications.length === 0
                text: Translation.tr("No active player")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.subtleColor
            }

            // The timer last started (DiTimers, at the island's own size, with its kind beside it)
            RowLayout {
                Layout.fillWidth: true
                opacity: root.lateOpacity
                visible: root.engagedTimerKind !== ""
                spacing: 8
                StyledText {
                    text: root.timerLabel()
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: root.subtleColor
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: Appearance.scaled(32)
                    Loader {
                        anchors.fill: parent
                        active: root.engagedTimerKind !== ""
                        sourceComponent: DiTimers {
                            di: root
                        }
                    }
                }
            }

            // A running recording, with the pill's own stop button (the panel covers the pill)
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: root.activityHeight
                opacity: root.lateOpacity
                visible: root.recording
                spacing: 8
                DiButton {
                    Layout.fillHeight: true
                    implicitWidth: Appearance.scaled(32)
                    icon: "stop_circle"
                    iconSize: Appearance.scaled(20)
                    color: Appearance.colors.colError
                    label: Translation.tr("Stop")
                    onClicked: CA.Recorder.stop()
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Recording")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: root.subtleColor
                }
                StyledText {
                    Layout.rightMargin: 10
                    text: root.clockText(CA.Recorder.elapsed)
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.features: {
                        "tnum": 1
                    }
                    color: root.contentColor
                }
            }

            // Caelestia's notifications not yet dismissed (newest first), with their actions. Past notifListLimit they
            // scroll (wheel, touchpad or drag) instead of making the panel grow
            Item {
                Layout.fillWidth: true
                opacity: root.lateOpacity
                visible: root.shownNotifications.length > 0
                implicitHeight: Math.min(notifList.implicitHeight, root.notifListLimit)

                StyledFlickable {
                    id: notifFlick
                    anchors.fill: parent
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
                                // The solid layer: colLayer1 is nearly clear, and its text would sit on a coloured panel
                                color: notifCard.modelData?.urgency === NotificationUrgency.Critical
                                    ? Appearance.colors.colErrorContainer : Appearance.colors.colLayer1Base
                                readonly property color textColor: notifCard.modelData?.urgency === NotificationUrgency.Critical
                                    ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnLayer1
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
                                            id: notifAppIcon
                                            readonly property string appIcon: notifCard.modelData?.appIcon ?? ""
                                            visible: appIcon !== ""
                                            source: appIcon !== ""
                                                ? IconPath.iconPath(appIcon, "notification-symbolic") : ""
                                            sourceSize: WidgetScale.sourceSize(notifAppIcon, Appearance.scaled(16), Appearance.scaled(16))
                                            Layout.preferredWidth: Appearance.scaled(16)
                                            Layout.preferredHeight: Appearance.scaled(16)
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: CU.Strings.notifApp(notifCard.modelData?.appName ?? "") // the shell's own senders are translated
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: ColorUtils.transparentize(notifCard.textColor, 0.25)
                                        }
                                        StyledText {
                                            text: notifCard.modelData?.timeStr ?? ""
                                            textFormat: Text.PlainText
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: ColorUtils.transparentize(notifCard.textColor, 0.25)
                                        }
                                        RippleButton {
                                            implicitWidth: Appearance.scaled(24)
                                            implicitHeight: Appearance.scaled(24)
                                            buttonRadius: Appearance.rounding.full
                                            // On release, as Caelestia's close button: the card goes with it
                                            releaseAction: () => End4PcNotifications.close(notifCard.modelData)
                                            contentItem: MaterialSymbol {
                                                horizontalAlignment: Text.AlignHCenter
                                                iconSize: Appearance.font.pixelSize.normal
                                                text: "close"
                                                color: notifCard.textColor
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
                                        color: notifCard.textColor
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
                                        color: notifCard.textColor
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
                                                implicitHeight: Appearance.scaled(28)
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

                // More below: the last pixels fade into the panel. It goes with the distance left to the end, so it needs
                // no animation, and it is a plain gradient over the list (no mask layer). It takes no input
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: Appearance.scaled(28)
                    opacity: Math.max(0, Math.min(1, (notifFlick.contentHeight - notifFlick.height - notifFlick.contentY) / height))
                    visible: opacity > 0
                    gradient: Gradient {
                        GradientStop {
                            position: 0
                            color: ColorUtils.transparentize(root.surfaceColor, 1)
                        }
                        GradientStop {
                            position: 1
                            color: root.surfaceColor
                        }
                    }
                }
            }

            // The fork's session strip: Lock, Sleep, Reboot, Shutdown (an action closes the panel). Made only when asked for
            Loader {
                Layout.fillWidth: true
                Layout.preferredHeight: root.sessionStripHeight
                opacity: root.lateOpacity
                active: root.sessionShown
                visible: active
                sourceComponent: DiSession {
                    di: root
                }
            }
        }
    }
}
