import QtQuick
import Caelestia.I18n

// caelestia4: Nexus registry entries for the "health" page (merged by Registry.qml). See RegPanels.qml for the format
QtObject {
    readonly property var entries: ({
            // System check (pages/SystemCheckPage.qml): not a setting, so a title and search words only; the page's row is
            // found through ActionMark
            "x:health.check": {
                route: "health",
                section: Tr.mark("System check"),
                title: Tr.mark("System check"),
                desc: Tr.mark("Looks for failed services, missing packages, little disk space and other known problems"),
                keywords: [Tr.mark("problem"), Tr.mark("error"), Tr.mark("health"), Tr.mark("diagnose"), Tr.mark("repair"), Tr.mark("crash"), Tr.mark("disk"), Tr.mark("services"), Tr.mark("packages")]
            }
        })
}
