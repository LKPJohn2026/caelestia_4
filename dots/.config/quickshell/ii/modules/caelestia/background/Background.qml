pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.containers
import qs.modules.caelestia.adapters
import qs as E4Q // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep (end-4 background widgets / parallax settings)
import qs.modules.common.widgets.widgetCanvas as E4Canvas // caelestia4: keep
import qs.modules.end4pc as E4PC // caelestia4: keep (the end-4 bar switch: which bar and edges to keep clear of)

Variants {
    model: Screens.screens.filter(s => GlobalConfig.forScreen(s.name).background.enabled)

    StyledWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        name: "background"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        // caelestia4: while a video wallpaper plays (mpvpaper, background layer), sit above it and stay transparent
        // (unless this screen's workspace has a still of its own, upstream #2210)
        readonly property bool videoShowing: Wallpapers.videoShowingOn(modelData)
        WlrLayershell.layer: contentItem.Config.background.wallpaperEnabled && !videoShowing ? WlrLayer.Background : WlrLayer.Bottom
        color: contentItem.Config.background.wallpaperEnabled && !videoShowing ? "black" : "transparent"
        // caelestia4: the keyboard only while a desktop widget asks for it (a click on one, notes / to-do / text editing,
        // the world clock's city search). Hyprland gives a layer the keyboard when it turns exclusive, not when it turns
        // on-demand, so it is exclusive for a moment to take it, then on-demand: a click on a window still takes it back
        property bool grabbingKeyboard: false
        WlrLayershell.keyboardFocus: grabbingKeyboard ? WlrKeyboardFocus.Exclusive : E4Q.GlobalStates.desktopWidgetKeyboardFocus ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Connections {
            target: E4Q.GlobalStates

            function onDesktopWidgetKeyboardFocusChanged(): void {
                // the overlay's widgets (the same widget canvas) have a window of their own
                if (E4Q.GlobalStates.desktopWidgetKeyboardFocus && !E4Q.GlobalStates.overlayOpen && Hypr.focusedMonitor?.name === win.modelData.name) {
                    win.grabbingKeyboard = true;
                    grabTimer.restart();
                }
            }
        }

        Timer {
            id: grabTimer

            interval: 150
            onTriggered: win.grabbingKeyboard = false
        }
        surfaceFormat.opaque: false

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        // caelestia4: end-4's workspace parallax (Settings > Desktop > Background): the wallpaper is zoomed in and
        // slides with the active workspace's place in its group; the background widgets follow at widgetsFactor
        readonly property var parallax: E4C.Config.options.background.parallax
        readonly property real zoom: parallax.enableWorkspace ? Math.max(1, parallax.workspaceZoom) : 1
        readonly property bool verticalParallax: parallax.vertical
        readonly property int groupSize: Math.max(1, contentItem.Config.bar.workspaces.shown)
        readonly property int wsId: Hypr.monitorFor(modelData)?.activeWorkspace?.id ?? 1
        readonly property real fraction: groupSize <= 1 ? 0.5 : ((Math.max(1, wsId) - 1) % groupSize) / (groupSize - 1)

        // on whole device pixels: the widgets' place is the canvas's offset plus the loader's margins plus their own
        // (each snapped), and a third of a pixel off anywhere in that sum at 1.5x blurs them all
        function snapToDevice(pos: real): real {
            return Math.round(pos * devicePixelRatio) / devicePixelRatio;
        }

        ShellState.ComponentRef {
            screen: win.screen
            slot: "background"
            component: win
        }

        Item {
            id: behindClock

            anchors.fill: parent

            Item {
                id: wallLayer

                readonly property real extraW: width - parent.width
                readonly property real extraH: height - parent.height
                // the slide is animated here and the layer put on the device pixel nearest it each frame, so the
                // wallpaper is drawn unshifted by a fraction of a pixel (and in step with the widgets, which follow x)
                readonly property real endX: win.verticalParallax ? -extraW / 2 : -extraW * win.fraction
                readonly property real endY: win.verticalParallax ? -extraH * win.fraction : -extraH / 2
                property real slideX: endX
                property real slideY: endY

                // a zoomed layer a whole number of device pixels across too
                width: win.snapToDevice(parent.width * win.zoom)
                height: win.snapToDevice(parent.height * win.zoom)
                x: win.snapToDevice(slideX)
                y: win.snapToDevice(slideY)

                Behavior on slideX {
                    NumberAnimation {
                        duration: 600
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on slideY {
                    NumberAnimation {
                        duration: 600
                        easing.type: Easing.OutCubic
                    }
                }

                Loader {
                    id: wallpaper

                    // caelestia4: what is drawn here, for text on it (services/WallpaperTone.qml): "" while the shell
                    // draws no wallpaper; a video's first frame while mpvpaper plays it under this window (moving).
                    // sliding: the parallax is on its way, so what is under the text isn't what will stay there
                    readonly property string wallpaperPath: Config.background.wallpaperEnabled ? Wallpapers.forScreen(win.modelData) : ""
                    readonly property bool moving: win.videoShowing
                    readonly property bool sliding: wallLayer.slideX !== wallLayer.endX || wallLayer.slideY !== wallLayer.endY

                    // where its subject is, for the clock to stand behind (pcwidgets/ClockBehindSubject.qml)
                    readonly property Item subjectMask: mask

                    asynchronous: true

                    anchors.fill: parent
                    active: Config.background.wallpaperEnabled && !win.videoShowing

                    sourceComponent: Wallpaper {}
                }

                // caelestia4: never drawn itself
                SubjectMask {
                    id: mask

                    anchors.fill: parent
                    wallpaperPath: wallpaper.wallpaperPath
                    settled: (wallpaper.item as Wallpaper)?.settled ?? false
                    screenName: win.modelData.name
                }
            }

            Visualiser {
                anchors.fill: parent
                screen: win.modelData
                wallpaper: wallpaper
            }
        }

        // caelestia4: end4-pC's background widgets (clock, weather, calendar, media, custom image), draggable when their
        // placement is "free", else put on the wallpaper's least / most busy area. Settings > Desktop.
        E4Canvas.WidgetCanvas {
            readonly property real factor: E4C.Config.options.background.parallax.widgetsFactor / win.zoom

            width: parent.width
            height: parent.height
            // (the parallax slide steps a device pixel at a time)
            x: win.snapToDevice((wallLayer.x + wallLayer.extraW / 2) * factor)
            y: win.snapToDevice((wallLayer.y + wallLayer.extraH / 2) * factor)

            // the room beside the bar and the border, so a preset's widgets against an edge aren't under them
            // (critique E8: while a preset's end-4 bar is up, Caelestia's bar and frame are gone and the room is what
            // the end-4 bar and dock leave instead; the widgets move a little whenever the bar switches, as expected)
            PcWidgetsLoader {
                // this screen's frame as drawn (Caelestia's Config is per screen), 0 while the end-4 bar is up
                readonly property real frame: Config.border.thickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)

                anchors.fill: parent
                anchors.topMargin: win.snapToDevice(frame + E4PC.End4PcState.reservedTop)
                anchors.bottomMargin: win.snapToDevice(frame + E4PC.End4PcState.reservedBottom)
                anchors.rightMargin: win.snapToDevice(frame + E4PC.End4PcState.reservedRight)
                anchors.leftMargin: win.snapToDevice(E4PC.End4PcState.caelestiaHidden ? E4PC.End4PcState.reservedLeft : Math.round(Tokens.sizes.bar.innerWidth * Math.max(1, Config.appearance.font.scale)) + Math.max(Tokens.padding.small, Config.border.thickness))
                wallpaperItem: wallpaper
            }
        }

        Loader {
            id: clockLoader

            // caelestia4: for the clock below, where "wallpaper" is its own property of that name
            readonly property Item picture: wallpaper

            asynchronous: true
            active: Config.background.desktopClock.enabled

            // caelestia4 (critique E8): beside the Caelestia bar, or past the end-4 bar and dock while that is up (the
            // reserved edges are 0 otherwise)
            anchors.margins: Tokens.padding.extraLargeIncreased
            anchors.topMargin: Tokens.padding.extraLargeIncreased + E4PC.End4PcState.reservedTop
            anchors.bottomMargin: Tokens.padding.extraLargeIncreased + E4PC.End4PcState.reservedBottom
            anchors.rightMargin: Tokens.padding.extraLargeIncreased + E4PC.End4PcState.reservedRight
            anchors.leftMargin: Tokens.padding.extraLargeIncreased + (E4PC.End4PcState.caelestiaHidden ? E4PC.End4PcState.reservedLeft : Math.round(Tokens.sizes.bar.innerWidth * Math.max(1, Config.appearance.font.scale)) + Math.max(Tokens.padding.small, Config.border.thickness))

            state: Config.background.desktopClock.position
            states: [
                State {
                    name: "top-left"

                    AnchorChanges {
                        target: clockLoader
                        anchors.top: parent.top
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "top-center"

                    AnchorChanges {
                        target: clockLoader
                        anchors.top: parent.top
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "top-right"

                    AnchorChanges {
                        target: clockLoader
                        anchors.top: parent.top
                        anchors.right: parent.right
                    }
                },
                State {
                    name: "middle-left"

                    AnchorChanges {
                        target: clockLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "middle-center"

                    AnchorChanges {
                        target: clockLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "middle-right"

                    AnchorChanges {
                        target: clockLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                    }
                },
                State {
                    name: "bottom-left"

                    AnchorChanges {
                        target: clockLoader
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "bottom-center"

                    AnchorChanges {
                        target: clockLoader
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "bottom-right"

                    AnchorChanges {
                        target: clockLoader
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                    }
                }
            ]

            transitions: Transition {
                AnchorAnim {}
            }

            sourceComponent: DesktopClock {
                wallpaper: behindClock
                picture: clockLoader.picture
                absX: clockLoader.x
                absY: clockLoader.y
            }
        }
    }
}
