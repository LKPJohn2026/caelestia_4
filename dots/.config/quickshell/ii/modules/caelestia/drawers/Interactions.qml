import QtQuick
import QtQuick.Controls
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.components.controls
import qs.modules.caelestia.bar as Bar
import qs.modules.caelestia.bar.popouts as BarPopouts
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.end4pc as E4PC // caelestia4: keep (the one switch between the Caelestia and the end-4 bar)

CustomMouseArea {
    id: root

    required property ShellScreen screen
    required property BarPopouts.Wrapper popouts
    required property ScreenState screenState
    required property Panels panels
    required property Bar.BarWrapper bar
    required property real borderThickness
    required property bool fullscreen

    property point dragStart
    property bool dashboardShortcutActive
    property bool osdShortcutActive
    property bool utilitiesShortcutActive
    property bool sidebarShortcutActive
    // caelestia4: presets on = the top edge opens no dashboard, by hover or drag; Super+M still does while the preset
    // keeps the Caelestia bar (with a preset's end-4 bar up the dashboard does not open at all: onDashboardChanged)
    readonly property bool presetsOn: E4C.Config.options.background.presetsEnabled

    // caelestia4 (plan D1, PR4): while a preset's end-4 bar is up, the Caelestia bar and frame are gone, and so are
    // their edges: no hover or drag opens the bar, launcher, utilities, sidebar or a bar popout. Drawers open from the
    // keyboard (Shortcuts, KeybindBridge, the drawers IPC) and from the end-4 bar's buttons (openInShortcutMode), and
    // every drawer that opens then is in shortcut mode, since no hover will close it.
    readonly property bool end4BarActive: E4PC.End4PcState.caelestiaHidden
    // The frame as this screen's Config has it (critique A6: Caelestia's Config is per screen), 0 while it is hidden
    readonly property real edgeThickness: Config.border.thickness * (end4BarActive ? 0 : 1)
    readonly property real minEdge: end4BarActive ? 0 : Config.border.minThickness
    // What the end-4 bar and dock take on each edge (critique E2): the drawers sit past it. 0 while it is off
    readonly property real reservedTop: E4PC.End4PcState.reservedTop
    readonly property real reservedBottom: E4PC.End4PcState.reservedBottom
    readonly property real reservedLeft: E4PC.End4PcState.reservedLeft
    readonly property real reservedRight: E4PC.End4PcState.reservedRight
    // Where the drawer area starts (as Panels is laid out): the frame or the Caelestia bar, plus the reserved edge
    readonly property real insetTop: borderThickness + reservedTop
    readonly property real insetLeft: bar.implicitWidth + reservedLeft

    // caelestia4 (critique E1): opens (or closes) a drawer the way a shortcut does, for a click in another window such
    // as an end-4 bar button. Hover and drag decide shortcut mode from this window's last pointer position, which is
    // stale for a click elsewhere, so such a drawer could close at once or never: the drawer's shortcut flag is set
    // first, so only the keyboard, a click outside or a second click closes it. Only the drawers below; returns
    // whether the name was one of them. Callers outside go through ShellState.openInShortcutMode(screen, drawer, open).
    function openInShortcutMode(drawer: string, open: bool): bool {
        switch (drawer) {
        case "dashboard":
            root.dashboardShortcutActive = open;
            break;
        case "osd":
            root.osdShortcutActive = open;
            break;
        case "utilities":
            root.utilitiesShortcutActive = open;
            break;
        case "sidebar":
            root.sidebarShortcutActive = open;
            break;
        case "launcher":
        case "session":
        case "assistant":
            break; // no hover closes these
        default:
            return false;
        }
        root.screenState[drawer] = open;
        return true;
    }

    // caelestia4 (plan D1): at the switch, drop what the Caelestia bar left behind: a hover that would show it again
    // when it comes back, and an open bar popout or tray menu, which would otherwise stay beside the end-4 bar until
    // the pointer moves (the bar they belong to is unloaded at once). closeTray first, while the bar may still exist.
    // A detached popout (window info, the "any" panel) is not the bar's and stays.
    // The dashboard open when a preset brings its end-4 bar closes then (onDashboardChanged keeps it shut after), and it
    // does not come back by itself when the Caelestia bar returns.
    onEnd4BarActiveChanged: {
        bar.closeTray();
        bar.isHovered = false;
        if (!popouts.isDetached)
            popouts.hasCurrent = false;
        if (end4BarActive)
            screenState.dashboard = false;
    }

    // caelestia4: the bar popouts while the end-4 bar is up: hovering one of its buttons opens Caelestia's popout for
    // it. The end-4 bar is another window, so it asks through ShellState.showBarPopout / hideBarPopout, which land
    // here; BarPopoutDriver keeps the rules (who holds the popout, the hand-off between the two windows, the Wi-Fi
    // password step). barPopoutOwner is "" unless that driver opened the popout, which it only does while
    // end4BarActive: with the Caelestia bar up every branch below that reads it is upstream's.
    readonly property BarPopoutDriver barPopout: BarPopoutDriver {
        popouts: root.popouts
        clip: root.panels.popoutsWrapper
        active: root.end4BarActive
        fullscreen: root.fullscreen
        blocked: root.screenState.sidebar || root.screenState.launcher || root.screenState.session || root.screenState.assistant
        pointerInside: root.containsMouse && root.inBarPopout(root.mouseX, root.mouseY)
    }
    readonly property string barPopoutOwner: barPopout.owner

    function showBarPopout(request: var): bool {
        return root.barPopout.show(request);
    }

    function hideBarPopout(owner: string, how: string): void {
        root.barPopout.hide(owner, how);
    }

    // On the popout as it is drawn now (its visible rectangle, also in the middle of opening and closing)
    function inBarPopout(x: real, y: real): bool {
        const panel = root.panels.popoutsWrapper;
        const left = root.insetLeft + panel.x;
        const top = root.insetTop + panel.y;
        return panel.width > 0 && panel.height > 0 && x >= left && x <= left + panel.width && y >= top && y <= top + panel.height;
    }

    function withinPanelHeight(panel: Item, x: real, y: real): bool {
        const panelY = root.insetTop + panel.y;
        return y >= panelY - Config.border.rounding && y <= panelY + panel.height + Config.border.rounding;
    }

    function withinPanelWidth(panel: Item, x: real, y: real): bool {
        const panelX = root.insetLeft + panel.x;
        return x >= panelX - Config.border.rounding && x <= panelX + panel.width + Config.border.rounding;
    }

    function inLeftPanel(panel: Item, x: real, y: real): bool {
        return x < root.insetLeft + panel.x + panel.width && withinPanelHeight(panel, x, y);
    }

    function inRightPanel(panel: Item, x: real, y: real): bool {
        return x > Math.min(width - root.reservedRight - root.minEdge, root.insetLeft + panel.x) && withinPanelHeight(panel, x, y);
    }

    function inTopPanel(panel: Item, x: real, y: real): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        return y < root.reservedTop + Math.max(root.minEdge, root.edgeThickness + panelHeight) && withinPanelWidth(panel, x, y);
    }

    function inBottomPanel(panel: Item, x: real, y: real, isCorner = false): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        return y > height - root.reservedBottom - Math.max(root.minEdge, root.edgeThickness + panelHeight) - (isCorner ? Config.border.rounding : 0) && withinPanelWidth(panel, x, y);
    }

    function onWheel(event: WheelEvent): void {
        if (fullscreen)
            return;
        if (!end4BarActive && event.x < bar.implicitWidth) {
            bar.handleWheel(event.y, event.angleDelta);
        }
    }

    anchors.fill: parent
    acceptedButtons: fullscreen ? Qt.NoButton : Qt.AllButtons
    hoverEnabled: true

    onPressed: event => dragStart = Qt.point(event.x, event.y)
    onContainsMouseChanged: {
        if (!containsMouse) {
            // Only hide if not activated by shortcut
            if (!osdShortcutActive) {
                screenState.osd = false;
                root.panels.osd.hovered = false;
            }

            if (!dashboardShortcutActive)
                screenState.dashboard = false;

            if (!utilitiesShortcutActive)
                screenState.utilities = false;

            if (root.barPopoutOwner !== "") {
                // caelestia4: the end-4 bar's popout. The pointer may be on its way back to the bar's window, so
                // leaving this one closes nothing: the driver's hand-off does, if it turns up on neither
            } else if (!popouts.currentName.startsWith("traymenu") || ((popouts.current as StackView)?.depth ?? 0) <= 1) {
                popouts.hasCurrent = false;
                bar.closeTray();
            }

            if (Config.bar.showOnHover)
                bar.isHovered = false;

            if (Config.sidebar.showOnHover && !sidebarShortcutActive)
                screenState.sidebar = false;
        }
    }

    onPositionChanged: event => {
        if (popouts.isDetached)
            return;

        const x = event.x;
        const y = event.y;
        const dragX = x - dragStart.x;
        const dragY = y - dragStart.y;

        if (fullscreen) {
            root.panels.osd.hovered = inRightPanel(panels.osdWrapper, x, y);
            return;
        }

        // Show bar in non-exclusive mode on hover (caelestia4: not while the end-4 bar replaces it)
        if (!end4BarActive && !screenState.bar && Config.bar.showOnHover && x < bar.clampedWidth)
            bar.isHovered = true;

        // Show/hide bar on drag
        if (!end4BarActive && pressed && dragStart.x < bar.clampedWidth) {
            if (dragX > Config.bar.dragThreshold)
                screenState.bar = true;
            else if (dragX < -Config.bar.dragThreshold)
                screenState.bar = false;
        }

        if (panels.sidebar.offsetScale === 1) {
            // Show osd on hover
            const showOsd = inRightPanel(panels.osdWrapper, x, y);

            // Always update visibility based on hover if not in shortcut mode
            if (!osdShortcutActive) {
                screenState.osd = showOsd;
                root.panels.osd.hovered = showOsd;
            } else if (showOsd) {
                // If hovering over OSD area while in shortcut mode, transition to hover control
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            const showSidebar = !end4BarActive && pressed && dragStart.x > Math.min(width - minEdge - reservedRight, insetLeft + panels.sidebar.x);

            // Show sidebar on hover (top-right corner, bounded by notification panel height)
            if (!end4BarActive && Config.sidebar.showOnHover && Config.sidebar.enabled) {
                const sidebarTriggerY = Math.max(Config.sidebar.minHoverThreshold, panels.notifications.y + panels.notifications.height + insetTop);
                const showSidebarHover = x > Math.min(width - minEdge - reservedRight, insetLeft + panels.sidebar.x) && y <= sidebarTriggerY;
                if (showSidebarHover && !screenState.sidebar)
                    screenState.sidebar = true;
            }

            // Show/hide session on drag
            if (pressed && inRightPanel(panels.sessionWrapper, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                if (dragX < -Config.session.dragThreshold)
                    screenState.session = true;
                else if (dragX > Config.session.dragThreshold)
                    screenState.session = false;

                // Show sidebar on drag if in session area and session is nearly fully visible
                if (showSidebar && panels.session.offsetScale <= 0 && dragX < -Config.sidebar.dragThreshold)
                    screenState.sidebar = true;
            } else if (showSidebar && dragX < -Config.sidebar.dragThreshold) {
                // Show sidebar on drag if not in session area
                screenState.sidebar = true;
            }
        } else {
            const outOfSidebar = x < width - panels.sidebar.width * (1 - panels.sidebar.offsetScale);
            // Show osd on hover
            const showOsd = outOfSidebar && inRightPanel(panels.osdWrapper, x, y);

            // Always update visibility based on hover if not in shortcut mode
            if (!osdShortcutActive) {
                screenState.osd = showOsd;
                root.panels.osd.hovered = showOsd;
            } else if (showOsd) {
                // If hovering over OSD area while in shortcut mode, transition to hover control
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            // Show/hide session on drag
            if (pressed && outOfSidebar && inRightPanel(panels.sessionWrapper, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                if (dragX < -Config.session.dragThreshold)
                    screenState.session = true;
                else if (dragX > Config.session.dragThreshold)
                    screenState.session = false;
            }

            // Show/hide sidebar on hover (caelestia4: the hover opening is off while the end-4 bar is up; the sidebar is in
            // shortcut mode then, so the branches below leave it open)
            if (Config.sidebar.showOnHover && Config.sidebar.enabled && !pressed) {
                const sidebarTriggerY = Math.max(Config.sidebar.minHoverThreshold, panels.notifications.y + panels.notifications.height + insetTop);
                const showSidebarHover = !end4BarActive && x > Math.min(width - minEdge - reservedRight, insetLeft + panels.sidebar.x) && y <= sidebarTriggerY;
                if (showSidebarHover && !screenState.sidebar) {
                    screenState.sidebar = true;
                } else if (!sidebarShortcutActive) {
                    const inSidebarArea = inRightPanel(panels.sidebar, x, y) || inRightPanel(panels.sessionWrapper, x, y) || inRightPanel(panels.utilities, x, y);
                    if (!inSidebarArea)
                        screenState.sidebar = false;
                } else if (showSidebarHover) {
                    // If hovering over sidebar area while in shortcut mode, transition to hover control
                    sidebarShortcutActive = false;
                }
            }

            // Hide sidebar on drag
            if (pressed && inRightPanel(panels.sidebar, dragStart.x, 0) && dragX > Config.sidebar.dragThreshold)
                screenState.sidebar = false;
        }

        // Show launcher on hover, or show/hide on drag if hover is disabled (caelestia4: neither while the end-4 bar is
        // up: the bottom edge may be its bar or dock)
        if (end4BarActive) {
            // the keyboard and the end-4 bar's buttons open it
        } else if (Config.launcher.showOnHover) {
            if (!screenState.launcher && inBottomPanel(panels.launcher, x, y))
                screenState.launcher = true;
        } else if (pressed && inBottomPanel(panels.launcher, dragStart.x, dragStart.y) && withinPanelWidth(panels.launcher, x, y)) {
            if (dragY < -Config.launcher.dragThreshold)
                screenState.launcher = true;
            else if (dragY > Config.launcher.dragThreshold)
                screenState.launcher = false;
        }

        // Show dashboard on hover
        const showDashboard = !presetsOn && Config.dashboard.showOnHover && inTopPanel(panels.dashboard, x, y);

        // Always update visibility based on hover if not in shortcut mode
        if (!dashboardShortcutActive) {
            screenState.dashboard = showDashboard;
        } else if (showDashboard) {
            // If hovering over dashboard area while in shortcut mode, transition to hover control
            dashboardShortcutActive = false;
        }

        // Show/hide dashboard on drag (for touchscreen devices)
        if (pressed && inTopPanel(panels.dashboard, dragStart.x, dragStart.y) && withinPanelWidth(panels.dashboard, x, y)) {
            if (dragY > Config.dashboard.dragThreshold && !presetsOn)
                screenState.dashboard = true;
            else if (dragY < -Config.dashboard.dragThreshold)
                screenState.dashboard = false;
        }

        // Show utilities on hover (caelestia4: while the end-4 bar is up, hover never opens it, since the bottom edge may
        // be the end-4 bar or dock; but once a shortcut has opened it, hovering it hands it over to hover as before, so
        // moving away closes it. It is not in the focus grab, so without this only the shortcut again would close it)
        const showUtilities = inBottomPanel(panels.utilities, x, y, true) && (!end4BarActive || screenState.utilities);

        // Always update visibility based on hover if not in shortcut mode
        if (!utilitiesShortcutActive) {
            screenState.utilities = showUtilities;
        } else if (showUtilities) {
            // If hovering over utilities area while in shortcut mode, transition to hover control
            utilitiesShortcutActive = false;
        }

        // Show popouts on hover (caelestia4: there is no Caelestia bar to show them from while the end-4 bar is up)
        if (!end4BarActive && x < bar.implicitWidth) {
            bar.checkPopout(y);
        } else if (root.barPopoutOwner !== "") {
            // caelestia4: the end-4 bar's popout: over another drawer of this window the pointer is off it, and the
            // driver closes it after the hand-off (pointerInside), not at once
        } else if ((!popouts.currentName.startsWith("traymenu") || ((popouts.current as StackView)?.depth ?? 0) <= 1) && !inLeftPanel(panels.popoutsWrapper, x, y)) {
            popouts.hasCurrent = false;
            bar.closeTray();
        }
    }

    // caelestia4: the utilities drawer opening (a right click on the end-4 bar's bluetooth item) ends the end-4 bar's
    // popout too. It takes no clicks from the rest of the screen, so unlike the drawers in `blocked` it does not keep
    // the next hover from opening one
    Connections {
        function onUtilitiesChanged() {
            if (root.screenState.utilities)
                root.barPopout.hide("", "now");
        }

        target: root.screenState
    }

    // Monitor individual visibility changes
    Connections {
        function onLauncherChanged() {
            // If launcher is hidden, clear shortcut flags for dashboard and OSD
            if (!root.screenState.launcher) {
                if (!root.presetsOn) // caelestia4: no hover to hand it over to
                    root.dashboardShortcutActive = false;
                root.osdShortcutActive = false;
                if (!root.end4BarActive) { // caelestia4: nor while the end-4 bar is up
                    root.utilitiesShortcutActive = false;
                    root.sidebarShortcutActive = false;
                }

                // Also hide dashboard and OSD if they're not being hovered
                const inDashboardArea = root.inTopPanel(root.panels.dashboard, root.mouseX, root.mouseY);
                const inOsdArea = root.inRightPanel(root.panels.osdWrapper, root.mouseX, root.mouseY);

                if (!inDashboardArea) {
                    root.screenState.dashboard = false;
                }
                if (!inOsdArea) {
                    root.screenState.osd = false;
                    root.panels.osd.hovered = false;
                }
            }
        }

        function onDashboardChanged() {
            // caelestia4: the owner's rule (2026-12-21): while a preset's end-4 bar is up the Caelestia dashboard never
            // opens, from any writer (the dashboard and showall shortcuts, the drawers IPC, anything else that sets the
            // flag); Super+M expands the dynamic island instead (KeybindBridge). This one place catches them all.
            if (root.screenState.dashboard && root.end4BarActive) {
                root.screenState.dashboard = false;
                return;
            }
            if (root.screenState.dashboard) {
                // Dashboard became visible, immediately check if this should be shortcut mode
                const inDashboardArea = root.inTopPanel(root.panels.dashboard, root.mouseX, root.mouseY);
                if (!inDashboardArea || root.presetsOn) { // presets on: only a shortcut opens it, wherever the mouse is
                    root.dashboardShortcutActive = true;
                }
            } else {
                // Dashboard hidden, clear shortcut flag
                root.dashboardShortcutActive = false;
            }
        }

        function onOsdChanged() {
            if (root.screenState.osd) {
                // OSD became visible, immediately check if this should be shortcut mode
                const inOsdArea = root.inRightPanel(root.panels.osdWrapper, root.mouseX, root.mouseY);
                if (!inOsdArea) {
                    root.osdShortcutActive = true;
                }
            } else {
                // OSD hidden, clear shortcut flag
                root.osdShortcutActive = false;
            }
        }

        function onUtilitiesChanged() {
            if (root.screenState.utilities) {
                // Utilities became visible, immediately check if this should be shortcut mode
                const inUtilitiesArea = root.inBottomPanel(root.panels.utilities, root.mouseX, root.mouseY);
                if (!inUtilitiesArea || root.end4BarActive) { // caelestia4: end-4 bar up: only a shortcut opens it
                    root.utilitiesShortcutActive = true;
                }
            } else {
                // Utilities hidden, clear shortcut flag
                root.utilitiesShortcutActive = false;
            }
        }

        function onSidebarChanged() {
            if (root.screenState.sidebar) {
                // Sidebar became visible, immediately check if this should be shortcut mode
                const inSidebarArea = root.inRightPanel(root.panels.sidebar, root.mouseX, root.mouseY) || root.inRightPanel(root.panels.sessionWrapper, root.mouseX, root.mouseY) || root.inRightPanel(root.panels.utilities, root.mouseX, root.mouseY);
                if (!inSidebarArea || root.end4BarActive) // caelestia4: end-4 bar up: only a shortcut opens it
                    root.sidebarShortcutActive = true;
            } else {
                // Sidebar hidden, clear shortcut flag
                root.sidebarShortcutActive = false;
            }
        }

        target: root.screenState
    }
}
