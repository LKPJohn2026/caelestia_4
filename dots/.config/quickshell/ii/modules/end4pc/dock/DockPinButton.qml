// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/dock/DockPinButton.qml; caelestia4 changes: reads end4pc.dock
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets
import QtQuick
import QtQuick.Layouts

// caelestia4: the dock's first button (end4pc.dock.showPinButton): keeps the dock on screen (Dock.qml's `pinned`, which
// also gives the dock its exclusive zone) or lets it hide at its edge. It pins the dock, not an app: app pins go through
// DockPins (modules/end4pc/widgets).
VerticalButtonGroup {
    id: root

    property bool pinned: false
    readonly property real alongMargin: Appearance.sizes.hyprlandGapsOut + (pinned ? 4 : 0)
    signal toggled()

    visible: Config.options.end4pc.dock.showPinButton
    Layout.alignment: DockStyle.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
    Layout.topMargin: DockStyle.mTop(DockStyle.pinInnerMargin, 0, alongMargin)
    Layout.bottomMargin: DockStyle.mBottom(DockStyle.pinInnerMargin, 0, alongMargin)
    Layout.leftMargin: DockStyle.mLeft(DockStyle.pinInnerMargin, 0, alongMargin)
    Layout.rightMargin: DockStyle.mRight(DockStyle.pinInnerMargin, 0, alongMargin)

    GroupButton {
        baseWidth: DockStyle.pinButtonSize
        baseHeight: DockStyle.pinButtonSize
        clickedWidth: baseWidth
        clickedHeight: baseHeight + 20
        buttonRadius: Appearance.rounding.normal
        toggled: root.pinned
        onClicked: root.toggled()
        DockTooltip {
            text: root.pinned ? Translation.tr("Unpin dock") : Translation.tr("Pin dock")
            show: parent.hovered
        }
        contentItem: MaterialSymbol {
            text: "keep"
            horizontalAlignment: Text.AlignHCenter
            iconSize: Appearance.font.pixelSize.larger
            color: root.pinned ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
        }
    }
}
