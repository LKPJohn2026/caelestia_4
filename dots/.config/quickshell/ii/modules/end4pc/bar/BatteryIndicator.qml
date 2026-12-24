// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BatteryIndicator.qml; caelestia4 changes: reads end4pc.bar and End4PcAppearance, hidden on a machine with no laptop battery, its popup held back while Caelestia's battery popout is up
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.end4pc
import qs.services
import QtQuick

// caelestia4: the bar's battery item (layout id "batteryIndicator"). The bar settings come from the preset's block
// (Config.options.end4pc.bar, plan D2); the low threshold is the owner's battery.low. The fork drew a full battery on a
// desktop (UPower's display device reads 100 %); here the item takes no room when there is no laptop battery.
MouseArea {
    id: root
    property color contentColor: Appearance.colors.colOnSecondaryContainer
    property bool contentColorOverridden: false
    property bool vertical: false
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    readonly property var chargeState: Battery.chargeState
    readonly property bool isCharging: Battery.isCharging
    readonly property bool isPluggedIn: Battery.isPluggedIn
    readonly property real percentage: Battery.percentage
    readonly property bool isLow: percentage <= Config.options.battery.low / 100
    // caelestia4: set by the group's hover hook (CaelestiaPopoutHover): Caelestia's popout stands in for this item's
    // own tooltip, which is held back meanwhile
    property bool caelestiaPopoutHold: false

    visible: Battery.available
    implicitWidth: !Battery.available ? 0 : vertical ? End4PcAppearance.verticalBarWidth : glyph.implicitWidth + Appearance.scaled(8)
    implicitHeight: !Battery.available ? 0 : vertical ? glyph.implicitHeight + Appearance.scaled(8) : End4PcAppearance.barHeight

    hoverEnabled: !Config.options.end4pc.bar.tooltips.clickToShow

    BatteryGlyph {
        id: glyph
        anchors.centerIn: parent
        style: Config.options.end4pc.bar.battery.style
        percentage: root.percentage
        isCharging: root.isCharging
        isLow: root.isLow
        showPercentage: Config.options.end4pc.bar.battery.showPercentage
        showCharging: Config.options.end4pc.bar.battery.showCharging
        vertical: root.vertical
        contentColor: root.contentColor
    }

    BatteryPopup {
        id: batteryPopup
        hoverTarget: root
        caelestiaHeld: root.caelestiaPopoutHold
    }
}
