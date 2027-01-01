pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import qs.modules.end4pc as E4PC // caelestia4: keep (the end-4 bar switch: the frame is hidden while it is up)
import Caelestia.I18n
import Caelestia.Services
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.adapters
import qs.modules.caelestia.utils
import qs.services as E4 // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.common.widgets as E4W // caelestia4: keep (HoldToConfirm)
import qs.modules.common.functions as E4F // caelestia4: keep

Column {
    id: root

    // caelestia4 (plan PR4): the frame as drawn on this screen (critique A6: Caelestia's Config is per screen): 0 while
    // a preset's end-4 bar replaces the Caelestia bar and frame. border.thickness itself stays the owner's setting.
    readonly property real frameThickness: Config.border.thickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)

    required property ScreenState screenState

    padding: Tokens.padding.large
    rightPadding: CUtils.clamp(padding - root.frameThickness, 0, padding)
    spacing: Tokens.spacing.large

    // caelestia4: end-4's session-screen warnings (package manager running / download in progress), refreshed on open
    Connections {
        function onSessionChanged(): void {
            if (root.screenState.session)
                E4.SessionWarnings.refresh();
        }

        target: root.screenState
    }

    Repeater {
        model: [
            {
                shown: E4.SessionWarnings.packageManagerRunning,
                icon: "deployed_code_update",
                text: Tr.tr("Updating")
            },
            {
                shown: E4.SessionWarnings.downloadRunning,
                icon: "downloading",
                text: Tr.tr("Downloading")
            }
        ]

        StyledRect {
            required property var modelData

            visible: modelData.shown
            implicitWidth: Tokens.sizes.session.button
            implicitHeight: warnCol.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.large
            color: Colours.palette.m3errorContainer

            Column {
                id: warnCol

                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: modelData.icon
                    color: Colours.palette.m3onErrorContainer
                }

                StyledText {
                    // caelestia4: inside the card: a longer word a little smaller, then on two lines
                    width: Tokens.sizes.session.button - Tokens.padding.extraSmall * 2
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap // Japanese and Chinese have no spaces to break at
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    fontSizeMode: Text.HorizontalFit
                    minimumPointSize: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: modelData.text
                    color: Colours.palette.m3onErrorContainer
                    font: Tokens.font.label.builders.small.size(8).build()
                }
            }
        }
    }

    // caelestia4: end-4's extra session actions (lock, sleep), through end-4's Session functions
    SessionButton {
        id: lock

        icon: "lock"
        action: () => E4F.Session.lock()

        KeyNavigation.down: sleep
    }

    SessionButton {
        id: sleep

        icon: "dark_mode"
        action: () => E4F.Session.suspend()

        KeyNavigation.up: lock
        KeyNavigation.down: logout
    }

    SessionButton {
        id: logout

        icon: Config.session.icons.logout
        command: Config.session.commands.logout
        confirmHold: true

        KeyNavigation.up: sleep
        KeyNavigation.down: shutdown

        Component.onCompleted: forceActiveFocus()

        Connections {
            function onLauncherChanged(): void {
                if (!root.screenState.launcher)
                    logout.forceActiveFocus();
            }

            target: root.screenState
        }
    }

    SessionButton {
        id: shutdown

        icon: Config.session.icons.shutdown
        command: Config.session.commands.shutdown
        confirmHold: true

        KeyNavigation.up: logout
        KeyNavigation.down: hibernate
    }

    Loader {
        active: Config.paths.sessionGif.trim() !== "" // no GIF configured: no empty slot (upstream 588562ea)

        sourceComponent: AnimatedImage {
            id: gif

            width: Tokens.sizes.session.button
            height: Tokens.sizes.session.button
            sourceSize: E4F.WidgetScale.sourceSize(gif, width, 0) // caelestia4: sharp on a scaled screen

            playing: visible
            asynchronous: true
            speed: Config.general.sessionGifSpeed
            source: Paths.absolutePath(Config.paths.sessionGif)
            fillMode: AnimatedImage.PreserveAspectFit
        }
    }

    SessionButton {
        id: hibernate

        icon: Config.session.icons.hibernate
        command: Config.session.commands.hibernate

        KeyNavigation.up: shutdown
        KeyNavigation.down: reboot
    }

    SessionButton {
        id: reboot

        icon: Config.session.icons.reboot
        command: Config.session.commands.reboot
        confirmHold: true

        KeyNavigation.up: hibernate
        KeyNavigation.down: firmware.visible ? firmware : taskManager
    }

    // caelestia4: end-4's reboot to firmware settings (UEFI; not on a computer that can't) and task manager
    SessionButton {
        id: firmware

        visible: SessionCommands.canRestartToFirmware

        icon: "settings_applications"
        action: () => E4F.Session.rebootToFirmware()
        confirmHold: true

        KeyNavigation.up: reboot
        KeyNavigation.down: taskManager
    }

    SessionButton {
        id: taskManager

        icon: "browse_activity"
        action: () => E4F.Session.launchTaskManager()

        KeyNavigation.up: firmware.visible ? firmware : reboot
    }

    component SessionButton: IconButton {
        id: button

        property list<string> command
        property var action: null // caelestia4: a function instead of a command (end-4 Session actions)
        // caelestia4: Hold to confirm (caelestia.session.holdToConfirm) covers the buttons that end the session. Lock,
        // sleep, hibernate and the task manager lose no work, so they always run at once
        property bool confirmHold: false
        readonly property bool needsHold: confirmHold && E4C.Config.options.caelestia.session.holdToConfirm
        property bool keyHeld: false // Enter or Return is down on this button, and it needs a hold

        // Enter and Return, down or up; true when it was one of them. Holding a key sends it again and again, a press
        // and a release each time: those repeats are neither a new press nor the end of the hold
        function confirmKey(key: int, isAutoRepeat: bool, down: bool): bool {
            if (key !== Qt.Key_Return && key !== Qt.Key_Enter)
                return false;
            if (isAutoRepeat)
                return true;
            if (!down)
                keyHeld = false;
            else if (needsHold)
                keyHeld = true;
            else
                exec();
            return true;
        }

        function cancelHold(): void {
            hold.cancel();
            keyHeld = false;
        }

        function exec(): void {
            if (action) {
                root.screenState.session = false;
                action();
                return;
            }
            // caelestia4: through SessionCommands, which updates first before a Shutdown or Restart when Update before
            // shutting down is on; the drawer closes first, so it isn't left open over that update's terminal
            root.screenState.session = false;
            SessionCommands.exec(command);
        }

        implicitWidth: Tokens.sizes.session.button
        implicitHeight: Tokens.sizes.session.button

        inactiveColour: activeFocus ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
        inactiveOnColour: activeFocus ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
        radius: pressed ? Tokens.rounding.medium : activeFocus ? Tokens.rounding.extraLarge : Tokens.rounding.largeIncreased
        font: Tokens.font.icon.builders.large.scale(1.3).build()
        onClicked: {
            if (!needsHold)
                exec();
        }
        onActiveFocusChanged: {
            if (!activeFocus && keyHeld)
                cancelHold();
        }

        Keys.onEscapePressed: root.screenState.session = false
        Keys.onReleased: event => {
            event.accepted = confirmKey(event.key, event.isAutoRepeat, false);
        }
        Keys.onPressed: event => {
            if (confirmKey(event.key, event.isAutoRepeat, true)) {
                event.accepted = true;
                return;
            }

            if (!Config.session.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if ((event.key === Qt.Key_J || event.key === Qt.Key_N) && KeyNavigation.down) {
                    KeyNavigation.down.focus = true;
                    event.accepted = true;
                } else if ((event.key === Qt.Key_K || event.key === Qt.Key_P) && KeyNavigation.up) {
                    KeyNavigation.up.focus = true;
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Tab && KeyNavigation.down) {
                KeyNavigation.down.focus = true;
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                if (KeyNavigation.up) {
                    KeyNavigation.up.focus = true;
                    event.accepted = true;
                }
            }
        }

        E4W.HoldToConfirm {
            id: hold

            objectName: "hold"
            needed: button.needsHold
            holding: (button.pressed && button.hovered) || button.keyHeld
            onConfirmed: button.exec()
            // Dragged off the button to let go elsewhere: a change of mind, which needs no hint
            onTooShort: {
                if (!button.pressed)
                    SessionCommands.showHoldHint();
            }
        }

        Connections {
            function onSessionChanged(): void {
                if (!root.screenState.session)
                    button.cancelHold();
            }

            target: root.screenState
        }

        Loader {
            anchors.centerIn: parent
            active: button.needsHold

            sourceComponent: CircularProgress {
                implicitSize: Math.round(button.width * 0.8)
                visible: hold.progress > 0
                value: hold.progress
                fgColour: Colours.palette.m3error
                bgColour: "transparent"
                hasEndIndicator: false
            }
        }
    }
}
