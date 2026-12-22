pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.bar as Bar
import qs.modules.end4pc as E4PC // caelestia4: keep (the one switch between the Caelestia and the end-4 bar)

Region {
    id: root

    required property Bar.BarWrapper bar
    required property Panels panels
    required property var win

    // caelestia4 (plan D1, PR4): while a preset's end-4 bar is up there is no frame, so no edge strip takes input: not
    // the 2 px minimum, not the empty-desktop drag margin. Either would sit over the end-4 bar or dock and take their
    // clicks. Only the open drawers below take input then; the keyboard, Shortcuts and IPC still open them.
    readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden
    readonly property real borderThickness: win.contentItem.Config.border.thickness * (end4BarActive ? 0 : 1)
    readonly property real clampedThickness: end4BarActive ? 0 : win.contentItem.Config.border.clampedThickness
    readonly property real edgePadding: end4BarActive ? 0 : win.dragMaskPadding

    // The window minus this rectangle (Xor) is the frame's input strip; with the end-4 bar up it is the whole window
    x: bar.clampedWidth + edgePadding
    y: clampedThickness + edgePadding
    width: win.width - bar.clampedWidth - clampedThickness - edgePadding * 2
    height: win.height - clampedThickness * 2 - edgePadding * 2
    intersection: Intersection.Xor

    R {
        panel: root.panels.dashboard
        y: root.win.reservedTop
        height: panel.height * (1 - root.panels.dashboard.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.launcher
        y: root.win.height - height - root.win.reservedBottom
        height: panel.height * (1 - root.panels.launcher.offsetScale) + root.borderThickness
    }

    R {
        id: sessionRegion

        panel: root.panels.sessionWrapper
        x: root.win.width - width - root.win.reservedRight
        width: panel.width * (1 - root.panels.session.offsetScale) + root.borderThickness + sidebarRegion.width
    }

    R {
        id: sidebarRegion

        panel: root.panels.sidebar
        x: root.win.width - width - root.win.reservedRight
        width: panel.width * (1 - root.panels.sidebar.offsetScale) + root.borderThickness
    }

    R {
        // caelestia4: Assistant drawer takes input while (partly) shown
        panel: root.panels.assistant
        width: panel.width * (1 - root.panels.assistant.offsetScale)
    }

    R {
        panel: root.panels.osdWrapper
        x: root.win.width - width - root.win.reservedRight
        width: panel.width * (1 - root.panels.osd.offsetScale) + root.borderThickness + sessionRegion.width
    }

    R {
        panel: root.panels.notifications
        y: root.win.reservedTop
        height: panel.height + root.borderThickness
    }

    R {
        panel: root.panels.utilities
        y: root.win.height - height - root.win.reservedBottom
        height: panel.height * (1 - root.panels.utilities.offsetScale) + root.borderThickness
    }

    R {
        // caelestia4: a popout the end-4 bar opened takes input exactly where it is drawn (the wrapper is already the
        // visible part; scaled again it would lag behind the picture). It starts past that bar's own input area, so a
        // click on the bar goes to the bar, also while the popout opens and closes
        panel: root.panels.popoutsWrapper
        width: root.panels.popoutsWrapper.barGeom ? panel.width : panel.width * (1 - root.panels.popoutsWrapper.offsetScale)
    }

    // A drawer's own input area. The ones against an edge above also take the frame between them and that edge, and
    // start past what the end-4 bar and dock take there (win.reserved*, 0 while the end-4 bar is off)
    component R: Region {
        required property Item panel

        x: panel.x + root.bar.implicitWidth + root.win.reservedLeft
        y: panel.y + root.borderThickness + root.win.reservedTop
        width: panel.width
        height: panel.height
        intersection: Intersection.Subtract
    }
}
