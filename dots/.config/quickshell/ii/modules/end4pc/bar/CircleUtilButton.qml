// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/CircleUtilButton.qml; caelestia4 changes: built on the port's PcRippleButton
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc.widgets
import QtQuick

// caelestia4: the round utility button of the non-Material bar styles (utilButtons). The fork's RippleButton is the
// port's PcRippleButton here, so it never resolves to end-4's RippleButton of the same name.
PcRippleButton {
    id: button

    required default property Item content
    property bool extraActiveCondition: false

    implicitHeight: Math.max(content.implicitHeight, Appearance.scaled(26), content.implicitHeight)
    implicitWidth: implicitHeight
    contentItem: content

}
