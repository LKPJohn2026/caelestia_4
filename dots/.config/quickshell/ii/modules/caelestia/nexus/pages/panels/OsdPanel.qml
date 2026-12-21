pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.nexus.common
import qs.modules.end4pc as E4PC // caelestia4: keep (the note while a preset's dynamic island shows the OSD)

// caelestia4: Panels > OSD (shell.json osd.*), which upstream's Nexus has no page for; the same keys as end-4's
// Settings app (Desktop > On-screen display). The other rows need "Show when volume or brightness changes" (registry
// `requires`)
PageBase {
    id: root

    title: Tr.tr("On-screen display")
    isSubPage: true

    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        // caelestia4: while a preset's dynamic island is on screen it shows the OSD instead (osd/Wrapper.qml holds this
        // one back), and it follows only the global Enabled and Hide after (modules/end4pc/bar/DynamicIsland.qml).
        // nexusSummary.island is that very state (End4PcState.islandShown), read-only for Nexus
        InfoRow {
            visible: E4PC.End4PcState.nexusSummary.island
            icon: "info"
            label: Tr.tr("The preset's dynamic island is in use")
            subtext: Tr.tr("The island shows volume, microphone and brightness instead. Only “Show when volume or brightness changes” and “Hide after” apply to it.")
        }

        SectionHeader {
            text: Tr.tr("General")
        }

        ToggleRow {
            setting: "c:osd.enabled"
        }

        DurationRow {
            setting: "c:osd.hideDelay"
        }

        ToggleRow {
            setting: "c:osd.enableBrightness"
        }

        ToggleRow {
            setting: "c:osd.enableMicrophone"
        }
    }
}
