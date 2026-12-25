// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/DynamicIsland.qml; caelestia4 changes: OSD and notifications from the Caelestia adapters and only while Caelestia's own are held back, the OSD before a notification, the newest (critical first) popup, recording from Caelestia's Recorder, the session strip per screen (End4PcState.islandSessionOn), a click on the pill opens the expanded panel (IslandPanel.qml), the pill's width looked up for the view shown (widthFor), reads end4pc.bar, horizontal bar only, its handlers and timers idle while it is not on screen, one text colour that reads on the pill's fill (contentColor), views cross-fade (DiViewSwitch), larger buttons (DiButton), live badges (DiBadge), tells the panel where its pill is and leaves the pill undrawn and its controls off while the panel's shape stands in for it, a stopped timer gives way to another still running
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Caelestia.Config as CC
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA

// caelestia4: the dynamic island (layout id "dynamicIsland", the middle of a horizontal end-4 bar only: preset-import
// and BarControl.allowedIn both keep it out of anywhere else). It is on every end-4 preset: when the preset's middle
// layout lacks it, BarContent adds it (End4PcState.withIsland). One pill that shows the most pressing thing going on
// and small badges for the rest. What feeds it:
// - OSD (volume, microphone, brightness, gamma): Caelestia's own sources, the ones its OSD drawer listens to
//   (CA.Audio, CA.Brightness for this bar's screen, Hyprsunset's gamma signal), and its open request (the osdVolume
//   IPC and shortcuts set the screen's osd flag). While the island is in sight that drawer is held back
//   (End4PcState.islandHoldsOn, read in modules/caelestia/osd/Wrapper.qml), so the island is the only OSD. The fork
//   read a GlobalStates.osdVolumeOpen its own OSD window set; there is no such window here.
// - Notifications: Caelestia's popups (End4PcNotifications, a view over CA.Notifs; never end-4's Notifications service,
//   which would start a second notification server). Caelestia's popups are held back the same way
//   (modules/caelestia/notifications/Content.qml), so each notification shows once.
//   The island takes both only while End4PcState.islandShown, the state in which Caelestia's are held back: with an
//   auto-hiding bar Caelestia's OSD and popups stay, and the island showing them too when revealed would be the double.
//   It honours Caelestia's osd.enabled the way the drawer does: OSD off, no OSD in the island either.
// - Media: MprisController's player (the owner's preferred one, as the bar's media item). Cover art goes through
//   CA.Players.getArtUrl and Qt's image loader, never a process (DiMedia).
// - Timers: end-4's TimerService, the one Caelestia's desktop timer widget uses too.
// - Recording: Caelestia's Recorder adapter (the fork read a Persistent flag and counted seconds on its own 1 s timer;
//   the adapter keeps the elapsed time itself, so there is no timer here).
// - Session: the fork's session strip (DiSession), opened by Ctrl+Alt+Delete while the island is on this screen
//   (KeybindBridge, End4PcState.islandSessionOn), as the fork's session shortcut opened it. The bar's power button
//   still opens Caelestia's session drawer, as the fork's opened its session screen.
// - Expanded: a click on the pill (where no button of the view takes it), Super+M and the bar's media item open the
//   island's full panel (IslandPanel.qml, End4PcState.islandExpandedOn): a window over the bar whose shape starts as
//   this pill and grows (IslandMorph.qml, which draws the same view and reads pillOnScreen). The fork's has no such panel
//   (its Super+M opened the media card under the bar); the panel is caelestia4's, built from the fork's parts.
// Everything that reacts to the outside (the Connections below) and every timer only runs while the island is `live`:
// on screen and not behind the shell's lock. Off screen nothing restarts a timer, and the ones running are stopped.
Item {
    id: root

    readonly property var barConf: Config.options.end4pc.bar
    readonly property real pillHeight: Appearance.scaled(32)
    readonly property real idleCollapsedWidth: Appearance.scaled(144)
    property real idleTextContentWidth: 0
    readonly property real idleWidth: Math.max(root.idleCollapsedWidth, root.idleTextContentWidth)
    readonly property real mediaCollapsedWidth: Appearance.scaled(140)
    readonly property real mediaExpandedWidthCap: Appearance.scaled(220)
    property real mediaTextContentWidth: 0
    property bool mediaTrackInfoVisible: mediaHoverHandler.hovered || mediaTrackChangeTimer.running
    readonly property real mediaExpandedWidth: Math.min(root.mediaExpandedWidthCap, root.mediaTextContentWidth)
    readonly property real mediaWidth: root.mediaTrackInfoVisible ? root.mediaExpandedWidth : root.mediaCollapsedWidth
    readonly property real timerWidth: Appearance.scaled(130)
    readonly property real osdWidth: Appearance.scaled(132)
    readonly property real notificationWidth: Appearance.scaled(220)
    // As wide as its text and number in any language need, with batteryComponent's icon, margins and spacing
    readonly property real batteryWidth: Math.max(Appearance.scaled(170), Math.ceil(batteryTextMetrics.implicitWidth)
        + Math.ceil(batteryNumberMetrics.implicitWidth) + Appearance.scaled(54))
    StyledText {
        id: batteryTextMetrics
        visible: false
        text: root.batteryStatusText()
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.small
        font.weight: Font.DemiBold
    }
    StyledText {
        id: batteryNumberMetrics
        visible: false
        text: `${Math.round(Battery.percentage * 100)}`
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.small
        font.features: {
            "tnum": 1
        }
    }
    readonly property real recordingWidth: Appearance.scaled(110)
    readonly property real badgeSize: Appearance.scaled(32)
    readonly property real badgeSpacing: Appearance.scaled(6)
    readonly property bool isMaterial: root.barConf.cornerStyle === 3 || root.barConf.cornerStyle === 4

    // ---- the pill's colours, one pair: every view writes in contentColor (only the recording, battery and OSD marks
    // keep their own meaning's colour). The pill paints surfaceColor itself, or stays transparent where the bar already
    // painted that same colour behind it: the Material styles' centre group, and the centre-only Hug's one group. With
    // that group's background off, a centre-only Hug has nothing but the wallpaper behind the pill, and no text colour
    // reads on every picture: the pill paints its own fill then (the fork left it bare).
    readonly property color surfaceColor: End4PcAppearance.islandSurface
    readonly property color contentColor: End4PcAppearance.islandContent
    // Only where that group's colour is the island's own: with the "layer1" frame colour the group is the nearly clear
    // colLayer1 (End4PcAppearance.islandSurface takes the solid one), and a Material group without a frame colour paints
    // the theme's background, so the text colour picked for the island's fill would sit on another ground
    readonly property bool groupPainted: (root.isMaterial
            || (End4PcState.barCenterOnly && root.barConf.cornerStyle === 0 && root.barConf.showBackground))
        && (!root.barSurface || Qt.colorEqual(root.barSurface.color, root.surfaceColor))

    // The screen of the bar window this island is in (BarControl's drawer calls and the brightness monitor need it)
    readonly property var screen: root.QsWindow?.window?.screen ?? null
    readonly property string screenName: root.screen?.name ?? ""

    // ---- the session strip (the fork's diSessionOpen, per screen here) and the expanded panel
    readonly property real sessionWidth: Appearance.scaled(164)
    // (While the panel is open the strip is the panel's)
    readonly property bool sessionOpen: root.live && !root.expanded && End4PcState.islandSessionOn(root.screenName)
    readonly property bool expanded: End4PcState.islandExpandedOn(root.screenName)
    // DiSession's host call: the strip closes after its action
    function sessionDone(): void {
        End4PcState.setIslandSession(root.screenName, false);
    }
    function toggleExpanded(): void {
        End4PcState.setIslandExpanded(root.screenName, "toggle");
    }

    // ---- the panel's side: its shape is this pill for the first and the last moment (IslandMorph.qml)
    // The shape is drawn in the pill's place: the pill here is left out. Only its opacity, so its layout, its width and
    // its alerts go on as always and it is right when it comes back
    readonly property bool handedOver: End4PcState.islandDrawnOn(root.screenName)
    readonly property real pillWidth: pill.width
    readonly property color pillFill: pill.color
    readonly property var barWindow: root.QsWindow?.window ?? null
    // Also once made: an island loaded into a bar window that is already there (another end-4 preset applied) has its
    // screen from its first evaluation, and no change of it ever comes
    onScreenNameChanged: End4PcState.registerIsland(root.screenName, root)
    Component.onDestruction: End4PcState.unregisterIsland(root)
    // The pill alone (this item's width counts the badges too), in the screen's logical pixels; empty while the bar has
    // no window or screen. The bar ignores other windows' zones, so its margins alone place it. Not reactive: whoever
    // follows the pill asks again
    function pillOnScreen(): rect {
        return root.rectOnScreen(pill);
    }
    // The painted surface the pill sits on (BarContent.islandSurface: the whole bar, the floating bar, the centre pill or
    // the Material centre group; none on a bar that paints nothing behind it). The open card lines up with its outer
    // edge and stays over it, so it reads as that surface grown, not as a card laid on top
    property Item barSurface: null
    function surfaceOnScreen(): rect {
        return root.barSurface?.visible ? root.rectOnScreen(root.barSurface) : Qt.rect(0, 0, 0, 0);
    }
    // The surface's corner radius on the bar's outer edge (top bar: its top corners)
    function surfaceRadius(atBottom: bool): real {
        const s = root.barSurface;
        if (!s)
            return 0;
        const r = atBottom ? s.bottomLeftRadius : s.topLeftRadius;
        return typeof r === "number" && r >= 0 ? r : (s.radius ?? 0);
    }
    function rectOnScreen(item: Item): rect {
        const win = root.barWindow;
        if (!win?.anchors || !root.screen || !item)
            return Qt.rect(0, 0, 0, 0);
        const from = root.windowOrigin(win, root.screen.width, root.screen.height);
        const at = item.mapToItem(null, 0, 0);
        const end = item.mapToItem(null, item.width, item.height); // as drawn: a full bar draws its items smaller (BarContent.fit)
        return Qt.rect(from.x + at.x, from.y + at.y, end.x - at.x, end.y - at.y);
    }
    // A screen x in the bar window's own coordinates (End4PcState.islandCovers is kept in those)
    function windowX(screenX: real): real {
        const win = root.barWindow;
        return win?.anchors && root.screen ? screenX - root.windowOrigin(win, root.screen.width, root.screen.height).x : screenX;
    }
    // Where the bar's window is on its screen: anchored to an edge, inside the preset's screen frame (it pushes the window in)
    function windowOrigin(win: var, screenWidth: real, screenHeight: real): point {
        return Qt.point(win.anchors.left ? BarControl.frameInset("left") + win.margins.left
                : screenWidth - win.width - win.margins.right - BarControl.frameInset("right"),
            win.anchors.top ? BarControl.frameInset("top") + win.margins.top
                : screenHeight - win.height - win.margins.bottom - BarControl.frameInset("bottom"));
    }
    function viewFor(id: string): Component {
        return root.contentProviders.find(p => p.id === id)?.component ?? idleComponent;
    }
    // A short alert the open panel must show too: it stands in for the pill. (Notifications are in the panel's list)
    readonly property Component briefAlert: root.osdOpen ? osdComponent : root.batteryAlertActive ? batteryComponent : null

    // On screen and not behind the lock. GlobalStates.screenLocked is the shell's own lock, the one in use here (the
    // Caelestia family loads modules/ii/lock, whose LockScreen sets it; the deploy branch's animated lock too). Under
    // Hyprlock (lock.useHyprlock) it stays false and the island just keeps going behind Hyprlock, which costs nothing
    // that matters: its timers are one-shots.
    readonly property bool live: root.visible && !GlobalStates.screenLocked
    onLiveChanged: {
        if (root.live)
            return;
        mediaTrackChangeTimer.stop();
        batteryAlertTimer.stop();
        osdTimer.stop();
        idleToggleDebounceTimer.stop();
        idleToggleWheelHandler.coolingDown = false;
        root.batteryAlertActive = false;
        root.osdOpen = false;
    }
    // Caelestia's OSD and popups take over (an auto-hiding bar, the island gone from sight): the island's OSD closes at
    // once rather than showing alongside theirs until its timer runs out
    onShowsAlertsChanged: {
        if (root.showsAlerts)
            return;
        osdTimer.stop();
        root.osdOpen = false;
    }

    property string manualFocusId: ""
    property bool forceIdle: false

    readonly property var displayedProvider: root.forceIdle ? null : root.activeProvider

    onActiveProviderChanged: {
        if (root.activeProvider && root.alwaysWinIds.includes(root.activeProvider.id))
            root.forceIdle = false;
    }

    // ---- media
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property bool hasMedia: root.activePlayer !== null
        && ((root.activePlayer.trackTitle ?? "") !== "" || root.activePlayer.isPlaying)

    Timer {
        id: mediaTrackChangeTimer
        interval: 3000
        repeat: false
    }

    Connections {
        target: root.activePlayer
        enabled: root.live
        function onTrackTitleChanged() {
            mediaTrackChangeTimer.restart();
        }
        function onTrackArtistChanged() {
            mediaTrackChangeTimer.restart();
        }
    }

    // ---- OSD and notifications only while Caelestia's own are held back (see the note at the top)
    readonly property bool showsAlerts: End4PcState.islandShown
    readonly property bool osdEnabled: CC.GlobalConfig.osd?.enabled ?? true

    // ---- notifications: the Caelestia popup to show (End4PcNotifications.newestPopup: the newest critical one, else
    // the newest; Caelestia's list is newest first). Nothing while off screen or while Caelestia shows its own popups.
    readonly property var latestNotification: root.live && root.showsAlerts
        ? End4PcNotifications.newestPopup(End4PcNotifications.popupList) : null

    // The OSD or another view may outlast a queued popup. Only the
    // notification actually visible in the pill counts as presented.
    readonly property var presentedPopup: root.live && !root.handedOver && root.activeContentId === "notification"
        && viewSwitch.current?.shownId === "notification" && viewSwitch.current.opacity > 0
        ? root.latestNotification : null
    onPresentedPopupChanged: if (presentedPopup?.popup) presentedPopup.popupShown = true

    // ---- recording (Caelestia's Recorder keeps the elapsed seconds)
    readonly property bool isRecording: CA.Recorder.running
    function formatRecordingTime(s: real): string {
        const n = Math.max(0, Math.floor(s));
        return Math.floor(n / 60).toString().padStart(2, '0') + ":" + (n % 60).toString().padStart(2, '0');
    }

    // ---- timers (end-4's TimerService): the last one started is the one shown
    // Set once at start from what already runs (the island may come up mid-timer), then by the handlers below
    property string engagedTimerKind: ""
    Component.onCompleted: {
        root.engagedTimerKind = root.runningTimerKind();
        pillSpring.value = root.wantedWidth; // no longer bound: from here on it moves
        root.widthReady = true;
        if (root.screenName)
            End4PcState.registerIsland(root.screenName, root);
    }
    readonly property bool hasActiveTimer: root.engagedTimerKind !== ""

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
        function onPomodoroRunningChanged() {
            if (TimerService.pomodoroRunning)
                root.engagedTimerKind = "pomodoro";
        }
        function onCountdownRunningChanged() {
            if (TimerService.countdownRunning)
                root.engagedTimerKind = "countdown";
        }
        // A countdown that runs out ends itself (TimerService stops it and sets its duration to 0; a paused one keeps
        // its duration): the island lets go of it then, back to another timer still running or to nothing, instead
        // of holding a finished 00:00 until its stop button is clicked. Pomodoro and stopwatch never end by themselves.
        function onCountdownDurationChanged() {
            if (root.engagedTimerKind === "countdown" && !TimerService.countdownRunning && TimerService.countdownDuration <= 0)
                root.engagedTimerKind = root.runningTimerKind();
        }
        function onStopwatchRunningChanged() {
            if (TimerService.stopwatchRunning)
                root.engagedTimerKind = "stopwatch";
        }
    }

    function timerIcon(): string {
        switch (root.engagedTimerKind) {
        case "pomodoro":
            return TimerService.pomodoroBreak ? "coffee" : "visibility";
        case "countdown":
            return "hourglass_top";
        default:
            return "timer";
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

    // The time left as a share of the whole, for the timer's badge. A stopwatch has no end, so no share
    readonly property bool timerHasProgress: root.engagedTimerKind === "pomodoro" || root.engagedTimerKind === "countdown"
    function timerProgress(): real {
        const pomodoro = root.engagedTimerKind === "pomodoro";
        const left = pomodoro ? TimerService.pomodoroSecondsLeft : TimerService.countdownSecondsLeft;
        const whole = pomodoro ? TimerService.pomodoroLapDuration : TimerService.countdownDuration;
        return root.timerHasProgress && whole > 0 ? Math.max(0, Math.min(1, left / whole)) : 0;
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
        // Another timer still running is shown next: its running state does not change, so no handler above would
        // bring it back
        root.engagedTimerKind = root.runningTimerKind();
    }

    // ---- battery alerts (laptops only: a desktop's missing battery never reports plugged in)
    property bool batteryAlertActive: false
    property string batteryAlertKind: ""

    Timer {
        id: batteryAlertTimer
        interval: 4000
        repeat: false
        onTriggered: root.batteryAlertActive = false
    }

    function triggerBatteryAlert(kind: string): void {
        root.batteryAlertKind = kind;
        root.batteryAlertActive = true;
        batteryAlertTimer.restart();
    }

    Connections {
        target: Battery
        enabled: root.live && Battery.available
        function onIsCriticalAndNotChargingChanged() {
            if (Battery.isCriticalAndNotCharging)
                root.triggerBatteryAlert("critical");
        }
        function onIsLowAndNotChargingChanged() {
            if (Battery.isLowAndNotCharging && !Battery.isCriticalAndNotCharging)
                root.triggerBatteryAlert("low");
        }
        function onIsPluggedInChanged() {
            if (Battery.isPluggedIn)
                root.triggerBatteryAlert("charging");
        }
    }

    function batteryStatusText(): string {
        switch (root.batteryAlertKind) {
        case "critical":
            return Translation.tr("Critical Battery");
        case "charging":
            return Translation.tr("Charging");
        default:
            return Translation.tr("Low Battery");
        }
    }

    function batteryIcon(): string {
        if (root.batteryAlertKind === "charging" || Battery.isCharging)
            return "battery_android_frame_bolt";
        const pct = Battery.percentage;
        if (pct <= 0.1)
            return "battery_android_frame_alert";
        if (pct <= 0.2)
            return "battery_android_frame_1";
        if (pct <= 0.4)
            return "battery_android_frame_2";
        if (pct <= 0.6)
            return "battery_android_frame_3";
        if (pct <= 0.8)
            return "battery_android_frame_4";
        if (pct < 1)
            return "battery_android_frame_5";
        return "battery_android_full";
    }

    function batteryAlertColor(): color {
        return root.batteryAlertKind === "charging" ? Appearance.m3colors.m3success : Appearance.colors.colError;
    }

    // ---- OSD: what Caelestia's OSD drawer would have shown, from the same sources (see the note at the top)
    property bool osdOpen: false
    property string osdKind: "volume" // volume, mic, brightness or gamma
    readonly property var brightnessMonitor: root.screen ? CA.Brightness.getMonitorForScreen(root.screen) : null

    function showOsd(kind: string): void {
        root.osdKind = kind;
        root.osdOpen = true;
        osdTimer.restart();
    }

    Timer {
        id: osdTimer
        // The owner's OSD hide delay (Caelestia's osd.hideDelay), as the drawer it stands in for
        interval: CC.GlobalConfig.osd?.hideDelay ?? 2000
        repeat: false
        onTriggered: root.osdOpen = false
    }

    Connections {
        target: CA.Audio
        enabled: root.live && root.showsAlerts && root.osdEnabled
        function onVolumeChanged() {
            root.showOsd("volume");
        }
        function onMutedChanged() {
            root.showOsd("volume");
        }
        function onSourceVolumeChanged() {
            root.showOsd("mic");
        }
        function onSourceMutedChanged() {
            root.showOsd("mic");
        }
    }

    Connections {
        target: root.brightnessMonitor
        enabled: root.live && root.showsAlerts && root.osdEnabled
        function onBrightnessChanged() {
            root.showOsd("brightness");
        }
    }

    // Brightness asked to go below 0: end-4's gamma (Caelestia's OSD drawer listens to the same signal)
    Connections {
        target: Hyprsunset
        enabled: root.live && root.showsAlerts && root.osdEnabled
        function onGammaChangeAttempt() {
            root.showOsd("gamma");
        }
    }

    // The osdVolume IPC and the osdVolumeTrigger shortcut (KeybindBridge) open Caelestia's OSD on the focused screen by
    // setting its osd flag. Held back, that OSD would not show, so the island shows the volume for them (for its hide
    // delay; Wrapper.qml lets the held flag lapse). A value change sets the same flag (the drawer's show()): an island
    // already showing that change keeps its kind.
    Connections {
        target: root.screen ? CA.ShellState.forScreen(root.screen) : null
        enabled: root.live && root.showsAlerts && root.osdEnabled
        function onOsdChanged() {
            if (BarControl.drawerOpen(root.screen, "osd") && !root.osdOpen)
                root.showOsd("volume");
        }
    }

    function osdIcon(): string {
        switch (root.osdKind) {
        case "brightness":
            return Hyprsunset.temperatureActive ? "routine" : "light_mode";
        case "gamma":
            return "wb_twilight";
        case "mic":
            return CA.Audio.sourceMuted ? "mic_off" : "mic";
        default:
            return CA.Audio.muted ? "volume_off" : "volume_up";
        }
    }

    function osdValueText(): string {
        switch (root.osdKind) {
        case "brightness":
            return `${Math.round((root.brightnessMonitor?.brightness ?? 0) * 100)}`;
        case "gamma":
            return `${Math.round(Hyprsunset.gamma ?? 100)}`;
        case "mic":
            return `${Math.round(CA.Audio.sourceVolume * 100)}`;
        default:
            return `${Math.round(CA.Audio.volume * 100)}`;
        }
    }

    // ---- what the pill shows: the first active of the always-winning ones (in this order), else the one picked by a
    // badge click, else the first active other. The OSD comes before a notification (the fork had it the other way):
    // it is gone after the hide delay, while a popup lasts 5 s or more (forever with notifs.expire off), and with
    // Caelestia's OSD held back a volume change during a popup would show nowhere. The popup is back right after.
    // caelestia4: the entries carry no width (the fork's had one each). The media width follows the pointer over the
    // pill (mediaHoverHandler, enabled only while the media view shows, which is read from this list): with the width
    // in the list, an alert arriving under the pointer re-entered this binding (a binding loop warning). The width is
    // looked up for the one view shown instead (widthFor).
    readonly property var contentProviders: [
        { id: "osd", active: root.osdOpen, component: osdComponent },
        { id: "notification", active: root.latestNotification !== null, component: notificationComponent },
        { id: "battery", active: root.batteryAlertActive, component: batteryComponent },
        { id: "recording", active: root.isRecording, component: recordingComponent },
        { id: "timer", active: root.hasActiveTimer, component: timerComponent },
        { id: "media", active: root.hasMedia, component: mediaComponent },
        { id: "session", active: root.sessionOpen, component: sessionComponent }
    ]

    // The fork's always-winning views (its session strip among them): they take the pill whatever a badge picked
    readonly property var alwaysWinIds: ["session", "notification", "battery", "osd"]

    readonly property var activeOthers: root.contentProviders.filter(p => !root.alwaysWinIds.includes(p.id) && p.active)

    readonly property var activeProvider: {
        const forcedTop = root.contentProviders.find(p => root.alwaysWinIds.includes(p.id) && p.active);
        if (forcedTop)
            return forcedTop;
        if (root.manualFocusId !== "") {
            const forced = root.activeOthers.find(p => p.id === root.manualFocusId);
            if (forced)
                return forced;
        }
        return root.activeOthers[0] ?? null;
    }

    readonly property var badgeProviders: {
        if (root.alwaysWinIds.some(id => root.contentProviders.find(p => p.id === id)?.active))
            return [];
        return root.activeOthers.filter(p => p.id !== root.activeProvider?.id);
    }

    function iconForProviderId(id: string): string {
        switch (id) {
        case "media":
            return "music_note";
        case "recording":
            return "screen_record";
        case "timer":
            return root.timerIcon();
        case "battery":
            return root.batteryIcon();
        case "osd":
            return root.osdIcon();
        case "session":
            return "power_settings_new";
        default:
            return "circle";
        }
    }

    readonly property string activeContentId: root.displayedProvider?.id ?? "idle"

    // The pill's width for a view (contentProviders' id; null: the idle view)
    function widthFor(provider: var): real {
        switch (provider?.id ?? "") {
        case "osd":
            return root.osdWidth;
        case "notification":
            return root.notificationWidth;
        case "battery":
            return root.batteryWidth;
        case "recording":
            return root.recordingWidth;
        case "timer":
            return root.timerWidth;
        case "media":
            return root.mediaWidth;
        case "session":
            return root.sessionWidth;
        default:
            return root.idleWidth;
        }
    }

    implicitHeight: root.pillHeight
    implicitWidth: pillSpring.value + root.badgesWidth

    // The pill's width on its way to the view's own. Views can follow each other quickly (a volume step, then the next
    // track): it turns with the speed it has. The first width is there without a motion
    readonly property real wantedWidth: root.widthFor(root.displayedProvider)
    property bool widthReady: false
    onWantedWidthChanged: {
        if (root.widthReady)
            pillSpring.go(root.wantedWidth, 0.26 * End4PcAppearance.motionScale, 0.8);
    }
    SpringValue {
        id: pillSpring
        value: root.wantedWidth
        epsilon: 0.25 // px
    }

    property real badgesWidth: root.badgeProviders.length * (root.badgeSpacing + root.badgeSize)
    Behavior on badgesWidth {
        NumberAnimation {
            duration: End4PcAppearance.ms(350)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
        }
    }

    Rectangle {
        id: pill
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: pillSpring.value
        height: root.pillHeight
        color: root.groupPainted ? "transparent" : root.surfaceColor
        radius: height / 2
        clip: true
        opacity: root.handedOver ? 0 : 1

        HoverHandler {
            id: mediaHoverHandler
            enabled: root.activeContentId === "media"
        }

        // The wheel flips between the idle view and what is going on, at most once per 200 ms
        WheelHandler {
            id: idleToggleWheelHandler
            target: pill
            // Handed over, the pill is not to be seen: where it sticks out past the card, its wheel must do nothing
            enabled: !root.handedOver
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property bool coolingDown: false
            onWheel: event => {
                if (coolingDown || !root.live)
                    return;
                coolingDown = true;
                idleToggleDebounceTimer.restart();
                root.forceIdle = !root.forceIdle;
            }
        }

        Timer {
            id: idleToggleDebounceTimer
            interval: 200
            onTriggered: idleToggleWheelHandler.coolingDown = false
        }

        // caelestia4: a click on the pill opens (or closes) the island's expanded panel on this screen. Declared before
        // the views, so a button inside a view (media controls, the timer's pause and stop, the recording stop,
        // the bell, a notification, the session buttons) is above it and takes its own click first.
        MouseArea {
            id: expandArea
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton
            enabled: root.live
            onClicked: root.toggleExpanded()
        }

        // Handed over (opacity 0 still takes input), the view's buttons are off: a part of the pill left outside the card
        // must not stop a recording or skip a track unseen. A click there falls through to expandArea and closes
        DiViewSwitch {
            id: viewSwitch
            anchors.fill: parent
            enabled: !root.handedOver
            viewId: root.activeContentId
            componentFor: id => root.viewFor(id)
            live: root.live
        }

        Component {
            id: idleComponent
            DiIdle {
                di: root
            }
        }

        Component {
            id: mediaComponent
            DiMedia {
                di: root
            }
        }

        Component {
            id: osdComponent
            DiOsd {
                di: root
            }
        }

        Component {
            id: notificationComponent
            DiNotifs {
                di: root
            }
        }

        Component {
            id: sessionComponent
            DiSession {
                di: root
            }
        }

        Component {
            id: timerComponent
            DiTimers {
                di: root
            }
        }

        Component {
            id: recordingComponent
            RowLayout {
                anchors {
                    fill: parent
                    rightMargin: Appearance.scaled(10)
                }
                spacing: 0

                DiButton {
                    Layout.fillHeight: true
                    implicitWidth: Appearance.scaled(32)
                    icon: "stop_circle"
                    iconSize: root.isMaterial ? Appearance.scaled(26) : Appearance.scaled(16)
                    color: Appearance.colors.colError
                    label: Translation.tr("Stop")
                    onClicked: CA.Recorder.stop()
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.formatRecordingTime(CA.Recorder.elapsed)
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.features: {
                        "tnum": 1
                    }
                    color: root.contentColor
                }
            }
        }

        Component {
            id: batteryComponent
            RowLayout {
                anchors {
                    fill: parent
                    leftMargin: Appearance.scaled(10)
                    rightMargin: Appearance.scaled(10)
                }
                spacing: Appearance.scaled(6)

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillWidth: true // cut short only where the expanded panel has less room
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    elide: Text.ElideRight
                    text: root.batteryStatusText()
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: root.batteryAlertColor()
                }

                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.batteryIcon()
                    fill: 1
                    iconSize: Appearance.scaled(16)
                    color: root.batteryAlertColor()
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: `${Math.round(Battery.percentage * 100)}`
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.features: {
                        "tnum": 1
                    }
                    color: root.batteryAlertColor()
                }
            }
        }
    }

    Row {
        id: badgesRow
        visible: root.badgeProviders.length > 0
        // Beside the pill, so under the open card: they go with the bar's other items (BarContent.qml), in step with it
        opacity: End4PcState.islandCoverOn(root.screenName) ? 0 : 1
        // Faded is not enough: opacity 0 still takes clicks
        enabled: !End4PcState.islandCoverOn(root.screenName)
        Behavior on opacity {
            NumberAnimation {
                duration: End4PcAppearance.ms(200)
                easing.type: Easing.OutCubic
            }
        }
        anchors {
            left: pill.right
            leftMargin: root.badgeSpacing
            verticalCenter: pill.verticalCenter
        }
        spacing: root.badgeSpacing

        Repeater {
            model: root.badgeProviders
            delegate: DiBadge {
                id: badgeItem
                required property var modelData
                width: root.badgeSize
                height: root.badgeSize
                di: root
                providerId: badgeItem.modelData.id
                onClicked: root.manualFocusId = badgeItem.modelData.id
            }
        }
    }
}
