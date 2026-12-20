// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/VerticalButtonGroup.qml; caelestia4 changes: the column states its childrenCount (GroupButton reads it to find the ends)
import qs.modules.common
import QtQuick
import QtQuick.Layouts

/**
 * A container that supports GroupButton children for bounciness.
 * See https://m3.material.io/components/button-groups/overview
 */
// caelestia4: the column twin of PcButtonGroup, used by the dock's pin button. GroupButton children read clickIndex
// from it (through `parentGroup`, their parent: the ColumnLayout below) to grow the pressed button and its neighbours.
Rectangle {
    id: root
    default property alias content: columnLayout.data
    property real spacing: 5
    property real padding: 0
    property int clickIndex: columnLayout.clickIndex

    property real contentHeight: {
        let total = 0;
        for (let i = 0; i < columnLayout.children.length; ++i) {
            const child = columnLayout.children[i];
            total += child.baseHeight ?? child.implicitHeight ?? child.height;
        }
        return total + columnLayout.spacing * (columnLayout.children.length - 1);
    }

    topLeftRadius: columnLayout.children.length > 0 ? (columnLayout.children[0].radius + padding) : Appearance?.rounding?.small
    topRightRadius: topLeftRadius
    bottomLeftRadius: columnLayout.children.length > 0 ? (columnLayout.children[columnLayout.children.length - 1].radius + padding) : Appearance?.rounding?.small
    bottomRightRadius: bottomLeftRadius

    color: "transparent"
    height: root.contentHeight + padding * 2
    implicitWidth: columnLayout.implicitWidth + padding * 2
    implicitHeight: root.contentHeight + padding * 2

    children: [
        ColumnLayout {
            id: columnLayout
            anchors.fill: parent
            anchors.margins: root.padding
            spacing: root.spacing
            property int clickIndex: -1
            // GroupButton reads its group's childrenCount to know whether it is at either end
            readonly property int childrenCount: children.length
        }
    ]
}
