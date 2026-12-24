// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/DockPreviewCloseButton.qml; caelestia4 changes: DockStyle from qs.modules.end4pc.dock
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc.dock
import QtQuick

// Round close button used in the dock's window preview popup.
GroupButton {
    property real size: Appearance.scaled(30)
    colBackgroundHover: ColorUtils.transparentize(DockStyle.popupTextColor, 0.88)
    colBackgroundActive: ColorUtils.transparentize(DockStyle.popupTextColor, 0.8)
    baseWidth: size
    baseHeight: size
    buttonRadius: Appearance.rounding.full
    contentItem: MaterialSymbol {
        anchors.centerIn: parent
        horizontalAlignment: Text.AlignHCenter
        text: "close"
        iconSize: Appearance.font.pixelSize.normal
        color: DockStyle.popupTextColor
    }
}
