pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.utils
import qs.modules.caelestia.bar.popouts as BarPopouts
import qs.modules.end4pc as E4PC // caelestia4: keep (the one switch between this bar and the end-4 bar)

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts
    required property bool fullscreen

    readonly property bool disabled: Strings.testRegexList(Config.bar.excludedScreens, screen?.name ?? "")
    // caelestia4 (plan D1, PR4): while a preset's end-4 bar is on screen this bar is gone, with its frame edge: no
    // width, no exclusive zone, no hover strip, and its content unloaded. This is the only thing that hides it.
    readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden

    readonly property int clampedWidth: end4BarActive ? 0 : Math.max(Config.border.minThickness, implicitWidth)
    readonly property int padding: Math.max(Tokens.padding.small, Config.border.thickness)
    // caelestia4: the bar grows with the text size (Nexus), as its icons and clock do; its parts and the desktop
    // (background/Background.qml, the lock's LockBackdrop.qml) use the same width
    readonly property int contentWidth: Math.round(Tokens.sizes.bar.innerWidth * Math.max(1, Config.appearance.font.scale)) + padding * 2
    // caelestia4: barHidden (Super+J) overrides the persistent bar for this screen
    readonly property bool persistentNow: Config.bar.persistent && !screenState.barHidden
    readonly property int exclusiveZone: end4BarActive ? 0 : !disabled && (persistentNow || screenState.bar) ? contentWidth : Config.border.thickness
    readonly property bool shouldBeVisible: !end4BarActive && !fullscreen && !disabled && (persistentNow || screenState.bar || isHovered)
    property bool isHovered

    function closeTray(): void {
        (content.item as Bar)?.closeTray();
    }

    function checkPopout(y: real): void {
        (content.item as Bar)?.checkPopout(y);
    }

    function handleWheel(y: real, angleDelta: point): void {
        (content.item as Bar)?.handleWheel(y, angleDelta);
    }

    clip: true
    visible: width > Config.border.thickness
    implicitWidth: fullscreen ? 0 : Config.border.thickness

    // caelestia4: "end4" comes first, so it wins whenever the end-4 bar is up. No transition goes into or out of it,
    // so the switch is instant both ways: the two bars are never on screen together, not even for an animation.
    states: [
        State {
            name: "end4"
            when: root.end4BarActive

            PropertyChanges {
                root.implicitWidth: 0
            }
        },
        State {
            name: "visible"
            when: root.shouldBeVisible

            PropertyChanges {
                root.implicitWidth: root.contentWidth
            }
        }
    ]

    transitions: [
        Transition {
            from: ""
            to: "visible"

            Anim {
                target: root
                property: "implicitWidth"
            }
        },
        Transition {
            from: "visible"
            to: ""

            Anim {
                target: root
                property: "implicitWidth"
                type: Anim.Emphasized
            }
        }
    ]

    Loader {
        id: content

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right

        active: root.shouldBeVisible

        sourceComponent: Bar {
            width: root.contentWidth
            screen: root.screen
            screenState: root.screenState
            popouts: root.popouts
            fullscreen: root.fullscreen
        }
    }
}
