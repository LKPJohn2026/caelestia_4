// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/DockSeparator.qml; caelestia4 changes: DockStyle from qs.modules.end4pc.dock
import qs.modules.common
import qs.modules.end4pc.dock
import QtQuick
import QtQuick.Layouts

// The thin line between the dock's sections (pin button, pinned apps, open apps, media). Its margins come from
// DockStyle so it lines up with the buttons on a bottom, left or right dock.
Rectangle {
    Layout.topMargin: DockStyle.mTop(DockStyle.separatorInnerMargin, DockStyle.separatorOuterMargin)
    Layout.bottomMargin: DockStyle.mBottom(DockStyle.separatorInnerMargin, DockStyle.separatorOuterMargin)
    Layout.leftMargin: DockStyle.mLeft(DockStyle.separatorInnerMargin, DockStyle.separatorOuterMargin)
    Layout.rightMargin: DockStyle.mRight(DockStyle.separatorInnerMargin, DockStyle.separatorOuterMargin)
    Layout.fillHeight: !DockStyle.vertical
    Layout.fillWidth: DockStyle.vertical
    implicitWidth: 1
    implicitHeight: 1
    color: Appearance.colors.colOutlineVariant
}
