// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Resources.qml; caelestia4 changes: reads end4pc.bar, holds the disk and CPU temperature readers only while they are shown
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Caelestia.Services as CS
import qs.modules.end4pc.widgets

// caelestia4: the bar's RAM, CPU, temperature, disk and swap meters (layout id "resources"). ResourceUsage polls while
// anything counts itself as a consumer, as in the fork. Two of its readers cost more and run only on request here:
// df for the disk (diskConsumers) and the plugin's CPU sensor service for the temperature (a ServiceRef). This item
// holds them only while it shows that meter, or while its popup (which shows both) is open.
BarWidgetSwitcherArea {
    id: root
    Component.onCompleted: {
        ResourceUsage.consumers++;
        root.alive = true;
        root.syncDiskRef();
    }
    Component.onDestruction: {
        ResourceUsage.consumers--;
        root.alive = false;
        root.syncDiskRef();
    }

    property bool alive: false
    property bool holdsDiskRef: false
    readonly property bool wantsDisk: root.alive && (Config.options.end4pc.bar.resources.alwaysShowDisk || resourcesPopup.active)
    readonly property bool wantsCpuTemp: Config.options.end4pc.bar.resources.alwaysShowCpuTemp || resourcesPopup.active
    onWantsDiskChanged: root.syncDiskRef()
    function syncDiskRef(): void {
        if (root.wantsDisk === root.holdsDiskRef)
            return;
        root.holdsDiskRef = root.wantsDisk;
        ResourceUsage.diskConsumers += root.holdsDiskRef ? 1 : -1;
    }

    CS.ServiceRef {
        service: root.wantsCpuTemp ? CS.Cpu : null
    }

    property color contentColor: Appearance.colors.colOnSecondaryContainer
    property bool contentColorOverridden: false
    property bool alwaysShowAllResources: false
    // The labels below are the "text" style's, drawn above a 24 px bar: a translation has room for three Latin letters
    // or two CJK characters (TMP is the CPU temperature, DSK the disk, SWP the swap)
    horizontalExtraPadding: 12
    leftExtraPadding: Config.options.end4pc.bar.resources.style === "text" ? Appearance.scaled(4) : 0

    hoverEnabled: !Config.options.end4pc.bar.tooltips.clickToShow

    rowDefault: Component {
        RowLayout {
            spacing: 0
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "memory"
                label: Translation.tr("RAM")
                shown: Config.options.end4pc.bar.resources.alwaysShowRam
                percentage: ResourceUsage.memoryUsedPercentage
                warningThreshold: Config.options.end4pc.bar.resources.memoryWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "planner_review"
                label: Translation.tr("CPU")
                shown: Config.options.end4pc.bar.resources.alwaysShowCpu
                percentage: ResourceUsage.cpuUsage
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
                warningThreshold: Config.options.end4pc.bar.resources.cpuWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "thermostat"
                label: Translation.tr("TMP")
                shown: Config.options.end4pc.bar.resources.alwaysShowCpuTemp
                percentage: ResourceUsage.cpuTemp / 100
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "hard_drive"
                label: Translation.tr("DSK")
                shown: Config.options.end4pc.bar.resources.alwaysShowDisk
                percentage: ResourceUsage.diskUsedPercentage
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "swap_horiz"
                label: Translation.tr("SWP")
                shown: Config.options.end4pc.bar.resources.alwaysShowSwap
                percentage: ResourceUsage.swapUsedPercentage
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
                warningThreshold: Config.options.end4pc.bar.resources.swapWarningThreshold
            }
        }
    }

    rowMaterial: Component {
        RowLayout {
            spacing: 0
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "memory"
                label: Translation.tr("RAM")
                shown: Config.options.end4pc.bar.resources.alwaysShowRam
                percentage: ResourceUsage.memoryUsedPercentage
                warningThreshold: Config.options.end4pc.bar.resources.memoryWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "planner_review"
                label: Translation.tr("CPU")
                shown: Config.options.end4pc.bar.resources.alwaysShowCpu
                percentage: ResourceUsage.cpuUsage
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
                warningThreshold: Config.options.end4pc.bar.resources.cpuWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "thermostat"
                label: Translation.tr("TMP")
                shown: Config.options.end4pc.bar.resources.alwaysShowCpuTemp
                percentage: ResourceUsage.cpuTemp / 100
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "hard_drive"
                label: Translation.tr("DSK")
                shown: Config.options.end4pc.bar.resources.alwaysShowDisk
                percentage: ResourceUsage.diskUsedPercentage
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                iconName: "swap_horiz"
                label: Translation.tr("SWP")
                shown: Config.options.end4pc.bar.resources.alwaysShowSwap
                percentage: ResourceUsage.swapUsedPercentage
                Layout.leftMargin: shown ? Appearance.scaled(6) : 0
                warningThreshold: Config.options.end4pc.bar.resources.swapWarningThreshold
            }
        }
    }

    colDefault: Component {
        ColumnLayout {
            spacing: Appearance.scaled(7)
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "memory"
                label: Translation.tr("RAM")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowRam
                percentage: ResourceUsage.memoryUsedPercentage
                warningThreshold: Config.options.end4pc.bar.resources.memoryWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "planner_review"
                label: Translation.tr("CPU")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowCpu
                percentage: ResourceUsage.cpuUsage
                warningThreshold: Config.options.end4pc.bar.resources.cpuWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "thermostat"
                label: Translation.tr("TMP")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowCpuTemp
                percentage: ResourceUsage.cpuTemp / 100
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "hard_drive"
                label: Translation.tr("DSK")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowDisk
                percentage: ResourceUsage.diskUsedPercentage
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "swap_horiz"
                label: Translation.tr("SWP")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowSwap
                percentage: ResourceUsage.swapUsedPercentage
                warningThreshold: Config.options.end4pc.bar.resources.swapWarningThreshold
            }
        }
    }

    colMaterial: Component {
        ColumnLayout {
            spacing: Appearance.scaled(7)
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "memory"
                label: Translation.tr("RAM")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowRam
                percentage: ResourceUsage.memoryUsedPercentage
                warningThreshold: Config.options.end4pc.bar.resources.memoryWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "planner_review"
                label: Translation.tr("CPU")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowCpu
                percentage: ResourceUsage.cpuUsage
                warningThreshold: Config.options.end4pc.bar.resources.cpuWarningThreshold
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "thermostat"
                label: Translation.tr("TMP")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowCpuTemp
                percentage: ResourceUsage.cpuTemp / 100
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "hard_drive"
                label: Translation.tr("DSK")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowDisk
                percentage: ResourceUsage.diskUsedPercentage
            }
            Resource {
                contentColor: root.contentColor
                contentColorOverridden: root.contentColorOverridden
                Layout.alignment: Qt.AlignHCenter
                iconName: "swap_horiz"
                label: Translation.tr("SWP")
                vertical: true
                visible: Config.options.end4pc.bar.resources.alwaysShowSwap
                percentage: ResourceUsage.swapUsedPercentage
                warningThreshold: Config.options.end4pc.bar.resources.swapWarningThreshold
            }
        }
    }

    ResourcesPopup {
        id: resourcesPopup
        hoverTarget: root
    }
}