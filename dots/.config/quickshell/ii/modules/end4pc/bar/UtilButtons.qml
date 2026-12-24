// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/UtilButtons.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, recording through Caelestia's Recorder adapter (no 1 s poll), mode switch and launches as argv (no shell string), says that the mic toggle opens Caelestia's audio popout on hover
import qs
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.end4pc
import qs.modules.caelestia.adapters as CA
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

// caelestia4: the bar's utility buttons (layout id "utilButtons"): region screenshot, colour picker, screen record,
// on-screen keyboard, wallpaper picker, mic mute, light/dark mode and power profile, each shown as the preset's
// end4pc.bar.utilButtons says.
// - Screenshot goes to this shell's region selector over its "region" IPC, like the Caelestia recorder overlay and
//   end-4's screen snip toggle; the colour picker and mic mute are single argv commands.
// - Recording is Caelestia's Recorder adapter (modules/caelestia/adapters/Recorder.qml), not the fork's 1 s poll of a
//   persistent flag: a click starts a region recording (record.sh with no arguments, as the fork ran it) or stops the
//   running one, and the timer shows the adapter's elapsed time. The adapter polls only while a recording runs or one
//   was just asked for; hovering the button asks it to look too (its refCount), so a recording started elsewhere shows
//   as running before the click.
// - Light/dark mode runs switchwall.sh with its arguments as argv (the fork built one shell string).
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer2
    property bool contentColorOverridden: false
    property string borderless: Config.options.end4pc.bar.borderless
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4

    implicitWidth: isMaterial && !root.vertical ? flow.implicitWidth : root.vertical ? End4PcAppearance.verticalBarWidth - Appearance.scaled(14) : flow.implicitWidth + Appearance.scaled(4)
    implicitHeight: isMaterial && root.vertical ? flow.implicitHeight: isMaterial ? Appearance.scaled(32) : root.vertical ? flow.implicitHeight + Appearance.scaled(4) : End4PcAppearance.barHeight

    // caelestia4: Caelestia's audio popout for the mic toggle under (x, y), for the group's hover hook
    // (CaelestiaPopoutHover). The other buttons open nothing on hover; a click still toggles the mute
    function caelestiaPopoutAt(x: real, y: real): var {
        if (!micToggle.active || micToggle.width <= 0)
            return null;
        return micToggle.contains(root.mapToItem(micToggle, x, y)) ? {
            name: "audio",
            anchor: micToggle
        } : null;
    }

    // Start a region recording, or stop the one running
    function toggleRecording(): void {
        if (CA.Recorder.running)
            CA.Recorder.stop();
        else
            CA.Recorder.start(["-r"]);
    }

    // Holds one of the Recorder adapter's refs while `looking` (the record button is hovered), so it checks for a
    // running recorder now and keeps checking until the pointer leaves
    component RecorderLook: QtObject {
        id: look
        property bool looking: false
        property bool holds: false
        onLookingChanged: look.sync()
        Component.onDestruction: {
            look.looking = false;
            look.sync();
        }
        function sync(): void {
            if (look.looking === look.holds)
                return;
            look.holds = look.looking;
            CA.Recorder.refCount += look.holds ? 1 : -1;
        }
    }

    Flow {
        id: flow
        anchors.centerIn: parent
        flow: root.vertical ? Flow.TopToBottom : Flow.LeftToRight
        spacing: root.isMaterial ? Appearance.scaled(2) : Appearance.scaled(4)

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showScreenSnip
            visible: active
            sourceComponent: root.isMaterial ? screenSnipM3 : legacyScreenSnip
        }

        Component {
            id: screenSnipM3
            UtilButton {
                vertical: root.vertical
                iconText: "screenshot_region"
                onClicked: Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "screenshot"])
            }
        }

        Component {
            id: legacyScreenSnip
            CircleUtilButton {
                onClicked: Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "screenshot"])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 1; text: "screenshot_region"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showColorPicker
            visible: active
            sourceComponent: root.isMaterial ? colorPickerM3 : legacyColorPicker
        }
        Component {
            id: colorPickerM3
            UtilButton {
                vertical: root.vertical
                iconText: "colorize"
                onClicked: Quickshell.execDetached(["hyprpicker", "-a"])
            }
        }
        Component {
            id: legacyColorPicker
            CircleUtilButton {
                onClicked: Quickshell.execDetached(["hyprpicker", "-a"])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 1; text: "colorize"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showScreenRecord
            visible: active
            sourceComponent: root.isMaterial ? screenRecordM3 : legacyScreenRecord
        }

        Component {
            id: legacyScreenRecord
            Item {
                id: recordingItem
                implicitWidth: btn.implicitWidth + timerRevealer.implicitWidth
                implicitHeight: btn.implicitHeight

                readonly property bool isRecording: CA.Recorder.running
                readonly property int elapsedSeconds: Math.floor(CA.Recorder.elapsed)

                function formatTime(s) {
                    return Math.floor(s / 60).toString().padStart(2, '0') + ":" + (s % 60).toString().padStart(2, '0')
                }

                RecorderLook {
                    looking: btn.hovered
                }

                CircleUtilButton {
                    id: btn
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    colBackground: recordingItem.isRecording ? Appearance.colors.colPrimaryContainer : "transparent"
                    buttonRadius: recordingItem.isRecording ? Appearance.rounding.normal : implicitHeight / 2
                    onClicked: root.toggleRecording()

                    Behavior on colBackground { ColorAnimation { duration: 200 } }
                    Behavior on buttonRadius { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                    MaterialSymbol {
                        horizontalAlignment: Qt.AlignHCenter
                        fill: 1
                        text: recordingItem.isRecording ? "stop_circle" : "screen_record"
                        iconSize: Appearance.font.pixelSize.large
                        color: recordingItem.isRecording ? Appearance.colors.colPrimary : root.contentColor
                        Behavior on color { ColorAnimation { duration: 200 } }
                    }
                }

                Revealer {
                    id: timerRevealer
                    anchors.left: btn.right
                    anchors.leftMargin: Appearance.scaled(8)
                    anchors.verticalCenter: btn.verticalCenter
                    reveal: recordingItem.isRecording && !root.vertical && !End4PcState.dynamicIslandEnabled

                    StyledText {
                        textFormat: Text.PlainText
                        width: implicitWidth
                        text: recordingItem.formatTime(recordingItem.elapsedSeconds)
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.features: { "tnum": 1 }
                        font.letterSpacing: -0.3
                        color: root.contentColor
                        rightPadding: Appearance.scaled(8)
                        Component.onCompleted: width = implicitWidth
                    }
                }
            }
        }

        Component {
            id: screenRecordM3
            UtilButton {
                id: recordM3
                vertical: root.vertical
                iconText: CA.Recorder.running ? "stop_circle" : "screen_record"
                forceHovered: CA.Recorder.running
                onClicked: root.toggleRecording()

                RecorderLook {
                    looking: recordM3.hovered
                }
            }
        }

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showKeyboardToggle
            visible: active
            sourceComponent: root.isMaterial ? keyboardM3 : legacyKeyboard
        }
        Component {
            id: keyboardM3
            UtilButton {
                vertical: root.vertical
                iconText: "keyboard"
                onClicked: GlobalStates.oskOpen = !GlobalStates.oskOpen
            }
        }
        Component {
            id: legacyKeyboard
            CircleUtilButton {
                onClicked: GlobalStates.oskOpen = !GlobalStates.oskOpen
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0; text: "keyboard"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showWallpaperToggle
            visible: active
            sourceComponent: root.isMaterial ? wallpaperM3 : legacyWallpaper
        }
        Component {
            id: wallpaperM3
            UtilButton {
                vertical: root.vertical
                iconText: "imagesmode"
                onClicked: GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen
            }
        }
        Component {
            id: legacyWallpaper
            CircleUtilButton {
                onClicked: GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0; text: "imagesmode"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }

        Loader {
            id: micToggle
            active: Config.options.end4pc.bar.utilButtons.showMicToggle
            visible: active
            sourceComponent: root.isMaterial ? micM3 : legacyMic
        }
        Component {
            id: micM3
            UtilButton {
                vertical: root.vertical
                iconText: Pipewire.defaultAudioSource?.audio?.muted ? "mic_off" : "mic"
                onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_SOURCE@", "toggle"])
            }
        }
        Component {
            id: legacyMic
            CircleUtilButton {
                onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_SOURCE@", "toggle"])
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: Pipewire.defaultAudioSource?.audio?.muted ? "mic_off" : "mic"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showDarkModeToggle
            visible: active
            sourceComponent: root.isMaterial ? darkModeM3 : legacyDarkMode
        }
        Component {
            id: darkModeM3
            UtilButton {
                vertical: root.vertical
                iconText: Appearance.m3colors.darkmode ? "light_mode" : "dark_mode"
                onClicked: (e) => {
                    if (Appearance.m3colors.darkmode)
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "light", "--noswitch"])
                    else
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "dark", "--noswitch"])
                }
            }
        }
        Component {
            id: legacyDarkMode
            CircleUtilButton {
                onClicked: (e) => {
                    if (Appearance.m3colors.darkmode)
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "light", "--noswitch"])
                    else
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "dark", "--noswitch"])
                }
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: Appearance.m3colors.darkmode ? "light_mode" : "dark_mode"
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }

        Loader {
            active: Config.options.end4pc.bar.utilButtons.showPerformanceProfileToggle
            visible: active
            sourceComponent: root.isMaterial ? perfM3 : legacyPerf
        }
        Component {
            id: perfM3
            UtilButton {
                vertical: root.vertical
                iconText: switch(PowerProfiles.profile) {
                    case PowerProfile.PowerSaver: return "energy_savings_leaf"
                    case PowerProfile.Balanced: return "airwave"
                    case PowerProfile.Performance: return "local_fire_department"
                }
                onClicked: (e) => {
                    if (PowerProfiles.hasPerformanceProfile) {
                        switch(PowerProfiles.profile) {
                            case PowerProfile.PowerSaver: PowerProfiles.profile = PowerProfile.Balanced; break;
                            case PowerProfile.Balanced: PowerProfiles.profile = PowerProfile.Performance; break;
                            case PowerProfile.Performance: PowerProfiles.profile = PowerProfile.PowerSaver; break;
                        }
                    } else {
                        PowerProfiles.profile = PowerProfiles.profile == PowerProfile.Balanced ? PowerProfile.PowerSaver : PowerProfile.Balanced
                    }
                }
            }
        }
        Component {
            id: legacyPerf
            CircleUtilButton {
                onClicked: (e) => {
                    if (PowerProfiles.hasPerformanceProfile) {
                        switch(PowerProfiles.profile) {
                            case PowerProfile.PowerSaver: PowerProfiles.profile = PowerProfile.Balanced; break;
                            case PowerProfile.Balanced: PowerProfiles.profile = PowerProfile.Performance; break;
                            case PowerProfile.Performance: PowerProfiles.profile = PowerProfile.PowerSaver; break;
                        }
                    } else {
                        PowerProfiles.profile = PowerProfiles.profile == PowerProfile.Balanced ? PowerProfile.PowerSaver : PowerProfile.Balanced
                    }
                }
                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: 0
                    text: switch(PowerProfiles.profile) {
                        case PowerProfile.PowerSaver: return "energy_savings_leaf"
                        case PowerProfile.Balanced: return "airwave"
                        case PowerProfile.Performance: return "local_fire_department"
                    }
                    iconSize: Appearance.font.pixelSize.large
                    color: root.contentColor
                }
            }
        }
    }
}