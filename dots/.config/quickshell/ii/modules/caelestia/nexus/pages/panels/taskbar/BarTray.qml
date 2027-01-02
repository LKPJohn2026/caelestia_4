pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Quickshell.Services.SystemTray
import Caelestia.Config
import Caelestia.I18n
import qs.modules.caelestia.nexus.common

// caelestia4: reference page for registry rows (registry/RegPanels.qml): `setting` gives each row its title, value and
// write; RowGroup sets first/last
PageBase {
    id: root

    title: Tr.tr("Tray")
    isSubPage: true

    RowGroup {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        // caelestia4: what this page does while a preset's end-4 bar is up (common/PresetBarNote)
        PresetBarNote {
            subtext: Tr.tr("The pin list, Swap pinned and unpinned and the Preset's bar and lock screen rows also apply to the preset's bar. The rest is for the standard bar.")
        }

        // caelestia4: General and Style, as on the other taskbar pages
        SectionHeader {
            text: Tr.tr("General")
        }

        // caelestia4: the apps in the tray now; hidden ids of apps that are not running stay listed
        MultiSelectRow {
            setting: "c:bar.tray.hiddenIcons"
            options: SystemTray.items.values.map(i => ({
                        value: i.id,
                        label: i.title && i.title !== i.id ? `${i.title} (${i.id})` : i.id
                    }))
        }

        ToggleRow {
            setting: "c:bar.popouts.tray"
        }

        SectionHeader {
            text: Tr.tr("Style")
        }

        ToggleRow {
            setting: "c:bar.tray.background"
        }

        ToggleRow {
            setting: "c:bar.tray.recolour"
        }

        ToggleRow {
            setting: "c:bar.tray.compact"
        }

        // caelestia4: the owner's tray settings that only a preset's end-4 bar tray and the lock screen tray read
        SectionHeader {
            text: Tr.tr("Preset's bar and lock screen")
        }

        ToggleRow {
            setting: "e4:tray.monochromeIcons"
        }

        AdvancedSection {
            ToggleRow {
                setting: "e4:tray.invertPinnedItems"
            }

            KeyValueListRow {
                setting: "e4:tray.pinnedItems"
            }

            ToggleRow {
                setting: "e4:tray.filterPassive"
            }

            ToggleRow {
                setting: "e4:tray.showItemId"
            }

            KeyValueListRow {
                setting: "c:bar.tray.iconSubs"
            }
        }
    }
}
