pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Caelestia.Components
import Caelestia.Config
import Caelestia.Services
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.end4pc as E4PC // caelestia4: keep (the end-4 bar switch: which bar and edges to keep clear of)

Item {
    id: root

    required property ShellScreen screen
    required property Item wallpaper

    readonly property bool shouldBeActive: Config.background.visualiser.enabled && (!Config.background.visualiser.autoHide || (Hypr.monitorFor(screen)?.activeWorkspace?.toplevels?.values.every(t => t.lastIpcObject?.floating) ?? true))
    property real offset: shouldBeActive ? 0 : (screen?.height ?? 0) * 0.2 // caelestia4: the screen can go (monitor drop)

    opacity: shouldBeActive ? 1 : 0

    Loader {
        asynchronous: true
        anchors.fill: parent
        active: root.opacity > 0 && Config.background.visualiser.blur

        sourceComponent: MultiEffect {
            source: root.wallpaper
            maskSource: wrapper
            maskEnabled: true
            blurEnabled: true
            blur: 1
            blurMax: 32
            autoPaddingEnabled: false
        }
    }

    Item {
        id: wrapper

        anchors.fill: parent
        // caelestia4: the layer is a screen-sized offscreen texture; once shown it stayed allocated after the visualiser
        // was turned off or auto-hidden. Keep it only while something is drawn (fades included), the same gate as the
        // bars Loader and the blur that masks with this layer, so all three come and go together
        layer.enabled: root.opacity > 0

        Loader {
            asynchronous: true
            anchors.fill: parent
            anchors.topMargin: root.offset
            anchors.bottomMargin: -root.offset

            active: root.opacity > 0

            sourceComponent: Item {
                ServiceRef {
                    service: Audio.cava
                }

                VisualiserBars {
                    id: bars

                    // caelestia4 (critique E8): clear of the frame and the Caelestia bar, or, while a preset's end-4 bar is
                    // up (frame and bar gone, the bar's exclusive zone 0), of what the end-4 bar and dock take
                    readonly property real frame: Config.border.thickness * (E4PC.End4PcState.caelestiaHidden ? 0 : 1)

                    anchors.fill: parent
                    anchors.topMargin: frame + E4PC.End4PcState.reservedTop
                    anchors.bottomMargin: frame + E4PC.End4PcState.reservedBottom
                    anchors.rightMargin: frame + E4PC.End4PcState.reservedRight
                    anchors.leftMargin: (E4PC.End4PcState.caelestiaHidden ? E4PC.End4PcState.reservedLeft : (ShellState.componentsFor(root.screen)?.bar?.exclusiveZone ?? 0)) + Tokens.spacing.small * Config.background.visualiser.spacing

                    values: Audio.cava.values
                    primaryColor: Qt.alpha(Colours.palette.m3primary, 0.7)
                    secondaryColor: Qt.alpha(Colours.palette.m3inversePrimary, 0.7)
                    rounding: Tokens.rounding.medium * Config.background.visualiser.rounding
                    spacing: Tokens.spacing.extraSmall * Config.background.visualiser.spacing
                    animationDuration: Tokens.anim.durations.normal

                    Behavior on anchors.leftMargin {
                        Anim {}
                    }
                }

                FrameAnimation {
                    running: root.opacity > 0 && !bars.settled
                    onTriggered: bars.advance(frameTime)
                }
            }
        }
    }

    Behavior on offset {
        Anim {}
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
