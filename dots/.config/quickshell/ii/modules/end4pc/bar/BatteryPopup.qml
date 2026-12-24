// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/BatteryPopup.qml; caelestia4 changes: the port's StyledPopup and ResourceCard, charge cycles from End4PcBattery
import qs.modules.end4pc.services
import qs.modules.end4pc.widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root

    // The estimate moves all the time, so no seconds
    function wholeMinutes(seconds) {
        return Translation.duration(Math.floor(seconds / 60) * 60, 2)
    }

    readonly property bool healthKnown: Battery.health > 0

    readonly property bool showTime: !(Battery.chargeState == 4
        || (Battery.isCharging ? Battery.timeToFull : Battery.timeToEmpty) <= 0
        || Battery.energyRate <= 0.01)

    ColumnLayout {
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 3
            spacing: 7

            MaterialShapeWrappedMaterialSymbol {
                shape: MaterialShape.Shape.ClamShell
                text: "battery_android_full"
                iconSize: Appearance.font.pixelSize.large
                implicitSize: Appearance.scaled(36)
                color: Appearance.colors.colPrimaryContainer
                colSymbol: Appearance.colors.colPrimary
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: -3

                StyledText {
                    text: Translation.tr("Battery")
                    font {
                        weight: Font.Medium
                        pixelSize: Appearance.font.pixelSize.normal
                    }
                    color: Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurfaceVariant
                    opacity: 0.6
                    text: {
                        if (Battery.chargeState == 4)
                            return Translation.tr("Fully charged")
                        if (Battery.isCharging)
                            return root.showTime
                                ? Translation.tr("Charging · %1").arg(root.wholeMinutes(Battery.timeToFull))
                                : Translation.tr("Charging")
                        return root.showTime
                            ? Translation.tr("Time to empty · %1").arg(root.wholeMinutes(Battery.timeToEmpty))
                            : Translation.tr("Time to empty")
                    }
                }
            }

            Item { Layout.fillWidth: true }

            StyledText {
                textFormat: Text.PlainText
                Layout.rightMargin: 8
                font.pixelSize: Appearance.font.pixelSize.huge
                font.weight: Font.Bold
                color: Appearance.colors.colPrimary
                text: `${Math.round(Battery.percentage * 100)}`
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            ResourceCard {
                label: Translation.tr("Health")
                iconText: "heart_check"
                iconShape: MaterialShape.Shape.Clover4Leaf
                value: root.healthKnown ? Battery.health / 100 : 0
                valueText: root.healthKnown ? "" : "—"
                sublabel: End4PcBattery.chargeCycles > 0
                    ? Translation.tr("%1 cycles").arg(End4PcBattery.chargeCycles)
                    : Translation.tr("N/A")
                sublabelColor: Appearance.colors.colOnSurfaceVariant
                cardWidth: Appearance.scaled(160)
            }

            ResourceCard {
                label: Battery.isCharging
                    ? Translation.tr("Charge rate")
                    : Translation.tr("Draw")
                iconText: "bolt"
                iconShape: MaterialShape.Shape.Pentagon
                value: Math.min(Battery.energyRate / 60, 1.0)
                valueText: Battery.chargeState == 4 ? "0 W" : `${Battery.energyRate.toFixed(1)} W`
                sublabel: Battery.chargeState == 4
                    ? Translation.tr("Full")
                    : Battery.isCharging
                        ? Translation.tr("Plugged in")
                        : Translation.tr("On battery")
                sublabelColor: Appearance.colors.colOnSurfaceVariant
                cardWidth: Appearance.scaled(160)
            }
        }
    }
}
