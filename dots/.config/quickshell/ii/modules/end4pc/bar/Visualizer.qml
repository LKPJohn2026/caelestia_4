// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Visualizer.qml; caelestia4 changes: levels from End4PcState.visualizerPoints (Caelestia's cava, held only while a layout uses it), reads end4pc.bar and End4PcAppearance
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs.services
import qs.modules.common
import qs.modules.end4pc

// caelestia4: the fork's bar visualizer (bar id "visualizer"). The fork fed it from its own cava process; here the
// levels are End4PcState.visualizerPoints (0 to 1000, 50 bands), which End4PcState computes from Caelestia's cava only
// while the end-4 bar is up, a layout holds "visualizer", something plays and the screen is unlocked. When nothing
// plays the list is empty and the bars rest at dot size, without any per-frame work. BarContent sets `mirrored` for
// every second visualizer in a section.
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer0
    property bool contentColorOverridden: false
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property bool mirrored: false
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property bool isPlaying: activePlayer?.isPlaying ?? false
    readonly property list<real> points: End4PcState.visualizerPoints
    property int barCount: 20
    property real dotSize: Appearance.scaled(3)
    property real dotSpacing: Appearance.scaled(3)
    property real maxBarHeight: (vertical ? End4PcAppearance.verticalBarWidth : End4PcAppearance.barHeight) * 0.7
    property real maxVisualizerValue: 1000

    implicitWidth: vertical
        ? End4PcAppearance.verticalBarWidth
        : (isMaterial
            ? barsRow.implicitWidth + 16
            : barCount * (dotSize + dotSpacing))
    implicitHeight: vertical
        ? (isMaterial
            ? barsColumn.implicitHeight + 16
            : barCount * (dotSize + dotSpacing))
        : End4PcAppearance.barHeight

    transform: Scale {
        xScale: !root.vertical && root.mirrored ? -1 : 1
        origin.x: root.width / 2
    }

    // The bar's height for one band: dot size when idle, else the level scaled to the bar's thickness
    function levelAt(index: int): real {
        const n = root.points.length;
        if (!root.isPlaying || n === 0)
            return root.dotSize;
        const idx = Math.floor(index * n / root.barCount);
        const v = root.points[idx] ?? 0;
        return Math.max(root.dotSize, (v / root.maxVisualizerValue) * root.maxBarHeight);
    }

    Row {
        id: barsRow
        visible: !root.vertical
        anchors.centerIn: parent
        spacing: root.dotSpacing

        Repeater {
            model: barsRow.visible ? root.barCount : 0
            Rectangle {
                required property int index
                width: root.dotSize
                height: root.levelAt(index)
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: root.contentColor
                opacity: root.isPlaying ? 0.85 : 0.3
                Behavior on height { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
                Behavior on opacity { NumberAnimation { duration: 300 } }
            }
        }
    }

    Column {
        id: barsColumn
        visible: root.vertical
        anchors.centerIn: parent
        spacing: root.dotSpacing

        Repeater {
            model: barsColumn.visible ? root.barCount : 0
            Rectangle {
                required property int index
                height: root.dotSize
                width: root.levelAt(root.mirrored ? (root.barCount - 1 - index) : index)
                radius: height / 2
                anchors.horizontalCenter: parent.horizontalCenter
                color: Appearance.colors.colPrimary
                opacity: root.isPlaying ? 0.85 : 0.3
                Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
                Behavior on opacity { NumberAnimation { duration: 300 } }
            }
        }
    }
}
