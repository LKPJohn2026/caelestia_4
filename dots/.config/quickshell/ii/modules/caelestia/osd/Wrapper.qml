pragma ComponentBehavior: Bound

import QtQuick
import qs.services as E4 // caelestia4: keep
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.adapters
import qs.modules.end4pc as E4PC // caelestia4: keep (held back while the end-4 bar's dynamic island shows the OSD)

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property bool sidebarOrSessionVisible

    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    // caelestia4: while a preset's dynamic island is in sight on this screen it shows volume and brightness itself, so
    // this OSD is held back (the owner's rule: no doubles). End4PcState.islandHoldsOn is the one gate
    // (tools/tests/end4pc-switch); the OSD keeps following the values meanwhile and comes back as soon as the island is
    // gone from this screen.
    readonly property bool islandHolds: E4PC.End4PcState.islandHoldsOn(root.screen, Config.general.showOverFullscreen)
    readonly property bool shouldBeActive: !islandHolds && screenState.osd && Config.osd.enabled && !(screenState.utilities && Config.utilities.enabled)
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0

    property real volume
    property bool muted
    property real sourceVolume
    property bool sourceMuted
    property real brightness

    function show(): void {
        screenState.osd = true;
        timer.restart();
    }

    Component.onCompleted: {
        volume = Audio.volume;
        muted = Audio.muted;
        sourceVolume = Audio.sourceVolume;
        sourceMuted = Audio.sourceMuted;
        brightness = root.monitor?.brightness ?? 0;
    }

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5 - sidebarOffset) * offsetScale
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        function onMutedChanged(): void {
            root.show();
            root.muted = Audio.muted;
        }

        function onVolumeChanged(): void {
            root.show();
            root.volume = Audio.volume;
        }

        function onSourceMutedChanged(): void {
            root.show();
            root.sourceMuted = Audio.sourceMuted;
        }

        function onSourceVolumeChanged(): void {
            root.show();
            root.sourceVolume = Audio.sourceVolume;
        }

        target: Audio
    }

    // caelestia4: end-4 gamma (brightness below 0)
    Connections {
        function onGammaChangeAttempt(): void {
            root.show();
        }

        target: E4.Hyprsunset
    }

    Connections {
        function onBrightnessChanged(): void {
            root.show();
            root.brightness = root.monitor?.brightness ?? 0;
        }

        target: root.monitor
    }

    // caelestia4: the osdVolume IPC and the osdVolumeTrigger shortcut open this OSD with no hide timer (until
    // osdVolumeHide). While the island holds it back, the island answers them (DynamicIsland.qml shows the volume) and
    // the open flag lapses after the hide delay here, as after a volume change, so it does not pop up later, long after
    // the request, the moment the island is gone.
    Connections {
        function onOsdChanged(): void {
            if (root.islandHolds && root.screenState.osd)
                timer.restart();
        }

        target: root.screenState
    }

    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.screenState.osd = false;
        }
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

        asynchronous: true
        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            monitor: root.monitor
            screenState: root.screenState
            volume: root.volume
            muted: root.muted
            sourceVolume: root.sourceVolume
            sourceMuted: root.sourceMuted
            brightness: root.brightness
        }
    }
}
