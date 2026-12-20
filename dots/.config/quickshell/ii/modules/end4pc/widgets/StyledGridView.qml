// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/common/widgets/StyledGridView.qml; caelestia4 changes: imports end-4's common widgets for TouchpadScrollArea (the fork had it in the same folder)
import QtQuick
import qs.modules.common.widgets

/** A GridView with the same touchpad sensitivity as lists and pages. */
GridView {
    id: root
    TouchpadScrollArea { flickable: root }
}
