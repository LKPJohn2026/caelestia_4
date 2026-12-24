// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/BarWidgetSwitcherArea.qml; caelestia4 changes: reads end4pc.bar.cornerStyle and End4PcAppearance sizes
import qs.modules.common
import qs.modules.end4pc
import QtQuick
import QtQuick.Layouts

// caelestia4: sized and styled from the preset's bar (Config.options.end4pc.bar and End4PcAppearance), not from the
// owner's own bar block, which the end-4 bar never reads (plan D2).
MouseArea {
    id: root
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property real horizontalExtraPadding: Appearance.scaled(12)
    property real leftExtraPadding: 0

    property Component colDefault
    property Component colMaterial
    property Component rowDefault
    property Component rowMaterial

    implicitWidth: root.vertical
        ? End4PcAppearance.verticalBarWidth
        : (rowLoader.item?.implicitWidth ?? 0) + (root.isMaterial ? 0 : root.horizontalExtraPadding) + root.leftExtraPadding
    implicitHeight: root.vertical
        ? (colLoader.item?.implicitHeight ?? 0)
        : End4PcAppearance.barHeight

    Loader {
        id: colLoader
        active: root.vertical
        visible: active
        anchors.centerIn: parent
        sourceComponent: root.isMaterial ? root.colMaterial : root.colDefault
    }

    Loader {
        id: rowLoader
        active: !root.vertical
        visible: active
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.leftExtraPadding / 2
        sourceComponent: root.isMaterial ? root.rowMaterial : root.rowDefault
    }
}
