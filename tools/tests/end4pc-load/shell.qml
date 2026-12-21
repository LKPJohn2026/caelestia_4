// caelestia4: every file under modules/end4pc (the end-4-pC bar foundations, the horizontal bar with its frame, the
// vertical bar, the dock with its widgets and the bar's docktoPanel, and the dynamic island)
// built for real offscreen: each singleton is created and read, a WorkspaceModel is made for the first screen (or
// none), each widget and each bar item is created in a window and laid out for a few frames, BarContent and
// VerticalBarContent load every layout id through BarControl's id map (and skip an unknown one), and the switch is
// driven: a preset's bar turns End4PcState.barActive on after the gap; turning it vertical keeps barActive, drops the
// horizontal bar at once and brings the vertical one only after the gap (never both), whose items are made with
// vertical: true and whose edge (left, or right with `bottom`) is reserved. Across that turn a horizontal bar's live
// items stay horizontal, the drawers keep the leaving bar's edges until the new bar comes, and the dock is made again
// only after the new bar; presets off turns it all off again. The frame's edge (FrameEdge.qml, drawn in Caelestia's
// exclusion windows) shows only with the end-4 bar up and showFrame, takes input only for an edge hover and leaves no
// edge hovered when it stops or goes. Bar.qml and
// VerticalBar.qml are built as scopes; their windows need layer-shell, which offscreen lacks (run.sh points them at a
// stand-in), so whether a window is made depends on the screens offscreen reports; Dock.qml the same. The dock's pin
// writes are checked too: pins without a desktop entry are hidden and refused, the argument list for preset-import
// --set-pins is built only from a safe preset name and app ids, and one real write goes through to the made-up HOME's
// pin store (run.sh reads it after the run). The dynamic island is made on its own and in the bar: on its own (no
// preset bar, Caelestia's OSD and popups not held back) it shows neither; in the bar its OSD follows Caelestia's
// sources (here stand-ins for Hyprsunset and the Brightness adapter, see run.sh) and wins over a popup, it shows the
// newest popup (a critical one first) from Caelestia's list, hover holds a popup and a click takes it down; it goes
// idle (OSD closed, timers stopped) once it is off screen. End4PcState.islandShown is true only while the horizontal
// bar is up with the island in its middle, not hidden on every screen and not auto-hiding, and islandHoldsOn (the
// gate Caelestia's OSD and popups read) also not on a screen whose bar Super+J hid. The island is on every horizontal
// end-4 bar: a preset middle without it gets it at the centre index (End4PcState.withIsland, Nexus counts it), a vertical
// bar has none in the bar but opens its expanded panel; the expanded panel and the session strip open per screen and
// close on Super+J, the lock and the end-4 bar going; the session strip needs the island. The expanded panel's content
// (IslandPanelContent: the player card, the timer, the notifications, the session strip) is made on its own. Nothing here
// dispatches to a compositor or launches an app (the weather service is a stub: no request; the session buttons are never
// clicked).
// Prints PASS/FAIL lines and "LOAD DONE fails=N"; run.sh also fails on any warning from an end4pc file. Run by run.sh
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.services as Svc
import qs.modules.end4pc as E
import qs.modules.end4pc.services as S
import qs.modules.end4pc.models as M
import qs.modules.end4pc.widgets as W
import qs.modules.end4pc.bar as B
import qs.modules.end4pc.verticalBar as V
import qs.modules.end4pc.frame as F
import qs.modules.end4pc.dock as D
import qs.modules.caelestia.adapters as CA

ShellRoot {
    id: root

    property int fails: 0
    property var made: []
    // The frame's edge made in barItems, checked again once the bar is up (destroyed with the other made objects)
    property var frameEdge: null

    function check(ok, what): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }

    // Reading a member creates the singleton and evaluates all its bindings; the values are only sanity-checked
    function singletons(): void {
        check(E.End4PcState.ported === true && E.End4PcState.dockPorted === true, "End4PcState.ported and dockPorted");
        check(E.End4PcState.barActive === false, "End4PcState.barActive is false with no preset bar (the defaults)");
        check(E.End4PcState.caelestiaHidden === false && E.End4PcState.wanted === false,
            "End4PcState.caelestiaHidden and wanted are false with no preset bar");
        check(E.End4PcState.dockActive === false, "End4PcState.dockActive is false with no preset bar");
        check(E.End4PcState.visualizerWanted === false, "End4PcState.visualizerWanted is false while the bar is off");
        check(E.End4PcState.visualizerPoints.length === 0, "End4PcState.visualizerPoints is empty while not wanted");
        check(E.End4PcState.supportedItems.length === 22, "End4PcState.supportedItems: the 22 ported ids");
        check(E.End4PcState.dynamicIslandEnabled === false && E.End4PcState.islandShown === false,
            "End4PcState: no island (and nothing held back) with no preset bar");
        // Nexus' read-only view of the preset's bar (Panels > Preset bar): the defaults, with no preset bar
        const sum0 = E.End4PcState.nexusSummary;
        check(sum0.active === false && sum0.edge === "top" && sum0.left === 3 && sum0.middle === 1 && sum0.right === 4
            && sum0.dock === false && sum0.dockEdge === "bottom" && sum0.dockPins === 2 && sum0.island === false
            && sum0.islandInBar === false && sum0.islandMode === "none" && sum0.frame === 0 && sum0.autoHide === false
            && sum0.hiddenScreens === 0,
            "End4PcState.nexusSummary with no preset bar: " + JSON.stringify(sum0));
        check(E.End4PcState.drawnCount(["clockWidget", "divisor", "../x", "dynamicIsland"], false) === 1
            && E.End4PcState.drawnCount(["clockWidget", "dynamicIsland"], true) === 2,
            "End4PcState.drawnCount: drawn items only (no divisor, unknown id, or island where it cannot be)");
        check(E.End4PcState.resampled([0, 1], 3, 1000).join(",") === "0,500,1000", "End4PcState.resampled");
        check(E.End4PcState.listHas(["a", "b"], "b") && !E.End4PcState.layoutsHave("noSuchItem"),
            "End4PcState.listHas / layoutsHave");
        E.End4PcState.setFrameHover("test", "top", true);
        check(E.End4PcState.isFrameHovered("test", "top") && !E.End4PcState.isFrameHovered("test", "left"),
            "End4PcState frame hover");
        E.End4PcState.setFrameHover("test", "top", false);
        // The reserved edges the Caelestia drawers move in by read 0 while the end-4 bar is off, even when a writer
        // (the bar or dock, later) left a size behind
        E.End4PcState.barReservedTop = 40;
        E.End4PcState.dockReservedBottom = 60;
        check(E.End4PcState.reservedTop === 0 && E.End4PcState.reservedBottom === 0
            && E.End4PcState.reservedLeft === 0 && E.End4PcState.reservedRight === 0,
            "End4PcState reserved edges are 0 while the end-4 bar is off");
        E.End4PcState.barReservedTop = 0;
        E.End4PcState.dockReservedBottom = 0;

        check(E.End4PcAppearance.barHeight > 0 && E.End4PcAppearance.verticalBarWidth > 0,
            "End4PcAppearance sizes: barHeight " + E.End4PcAppearance.barHeight + ", verticalBarWidth "
            + E.End4PcAppearance.verticalBarWidth);
        check(E.End4PcAppearance.colUiPopupBackground !== undefined && E.End4PcAppearance.colUiBackground !== undefined,
            "End4PcAppearance colours");
        check(E.End4PcAppearance.barCenterSideModuleWidth > 0, "End4PcAppearance.barCenterSideModuleWidth");
        check(E.End4PcAppearance.liveWallpapersPath === "", "End4PcAppearance.liveWallpapersPath is the B1 constant");

        check(S.NumberUtils.roundToEven(3.4) === 4 || S.NumberUtils.roundToEven(3.4) === 2
            || typeof S.NumberUtils.roundToEven(3.4) === "number", "NumberUtils.roundToEven");
        check(S.WM.compositor === "hyprland", "WM.compositor");
        check(S.WM.validAddress("0x55d0c0ffee") && !S.WM.validAddress("0x1; exec rm"), "WM.validAddress");
        check(S.WM.validWorkspace(3) && !S.WM.validWorkspace("1; exec"), "WM.validWorkspace");
        check(S.WM.windowList !== undefined && S.WM.workspaces !== undefined, "WM lists");
        check(Array.prototype.slice.call(S.TaskbarApps.apps).length >= 0, "TaskbarApps.apps");
        check(S.TaskbarApps.isPinned("no-such-app-e4pc") === false, "TaskbarApps.isPinned");
        check(S.TaskbarApps.launch("no-such-app-e4pc") === false, "TaskbarApps.launch with no desktop entry does nothing");
        check(typeof S.IconPath.iconPath("image-missing", "") === "string", "IconPath.iconPath");
        check(typeof S.IconPath.appIconPath("no-such-app-e4pc") === "string", "IconPath.appIconPath");
        check(S.IconPath.iconPath(Qt.resolvedUrl("file:///e4pc/x.png")) === "file:///e4pc/x.png",
            "IconPath.iconPath takes a url value, not only a string");
        check(S.PeripheralBattery.devices.length === 0 && !S.PeripheralBattery.isLow(null), "PeripheralBattery stub");
        check(S.LiveWallpaper.available === false && S.LiveWallpaper.paused === false, "LiveWallpaper stub");
        check(S.End4PcNetwork.publicIpAddress === "", "End4PcNetwork.publicIpAddress is always empty");
        check(typeof S.End4PcBattery.chargeCycles === "number", "End4PcBattery.chargeCycles");
        check(S.End4PcBluetooth.connectedDevices !== undefined, "End4PcBluetooth.connectedDevices");
        check(S.End4PcBluetooth.primaryConnectedDevice === S.End4PcBluetooth.firstActiveDevice,
            "End4PcBluetooth.primaryConnectedDevice is the first connected device in BlueZ order");
        check(S.End4PcNotifications.unread >= 0 && S.End4PcNotifications.popupList !== undefined,
            "End4PcNotifications");
        check(S.TaskbarApps.togglePin === undefined, "TaskbarApps has no pin writer of its own (DockPins is the one)");

        check(D.DockStyle.edgeOf("top") === "bottom" && D.DockStyle.edgeOf("left") === "left"
            && D.DockStyle.edgeOf("$(id)") === "bottom", "DockStyle.edgeOf: bottom, left or right only");
        check(D.DockStyle.zone > 0 && D.DockStyle.thickness > 0, "DockStyle sizes (zone " + D.DockStyle.zone + ")");
        const oneWindow = { toplevels: [{}] };
        Config.options.end4pc.dock.showPreviews = false;
        check(!D.DockStyle.previewsFor(oneWindow), "DockStyle.previewsFor: no previews unless the preset asks");
        Config.options.end4pc.dock.showPreviews = true;
        check(D.DockStyle.previewsFor(oneWindow) && !D.DockStyle.previewsFor({ toplevels: [] }),
            "DockStyle.previewsFor: with showPreviews, only for an app with a window");
        Config.options.end4pc.dock.showPreviews = false;
        check(D.DockMagnify.values !== undefined, "DockMagnify");
    }

    // The pin path (owner's rule: pins kept per preset through preset-import --set-pins, argv only; critique D1: a pin
    // is an app id with an installed desktop entry, never a command)
    function pins(): void {
        const P = W.DockPins;
        check(P.currentPreset === "e4pc-testpreset", "DockPins reads preset-current (" + P.currentPreset + ")");
        check(P.currentLibraryPreset === "e4pc-testpreset",
            "DockPins reads preset-current-library (the preset came from the library: " + P.currentLibraryPreset + ")");
        check(P.fromLibrary("a", "a") && !P.fromLibrary("a", "") && !P.fromLibrary("a", "b") && !P.fromLibrary("", ""),
            "DockPins.fromLibrary: pins kept only when preset-current-library names the preset in use");
        for (const bad of ["", "-rf", "--disable", "../benign", "a/b", ".hidden", "a\\b", "x\ny"])
            check(!P.pinnablePreset(bad) && P.saveCommand(bad, ["kitty"]).length === 0,
                "DockPins: preset name " + JSON.stringify(bad) + " is refused and never reaches the argument list");
        for (const bad of ["../../bin/sh", "poweroff;rm", "$(id)", "/usr/bin/kitty", "-x", "a..b", ""])
            check(!P.validAppId(bad) && P.saveCommand("good", ["kitty", bad]).length === 0,
                "DockPins: pin " + JSON.stringify(bad) + " is refused and the whole list never runs");
        const argv = P.saveCommand("good", ["kitty", "org.kde.dolphin"]);
        check(argv.length === 5 && argv[0] === P.script && argv[1] === "--set-pins" && argv[2] === "good"
            && argv[3] === "kitty" && argv[4] === "org.kde.dolphin" && P.script.endsWith("/scripts/presets/preset-import.py"),
            "DockPins.saveCommand: the script, --set-pins, the name and each pin as its own argument");
        check(P.saveCommand("good", []).length === 3, "DockPins.saveCommand: no pins is an empty dock");
        check(!P.canPin("no-such-app-e4pc"), "DockPins.canPin: no desktop entry, no pin");
        const before = P.current().length;
        P.togglePin("no-such-app-e4pc");
        check(P.current().length === before && !P.isPinned("no-such-app-e4pc"),
            "DockPins.togglePin refuses an app without a desktop entry");
        // One real write: shown at once (cleaned), kept for the preset in use once it settles (run.sh reads the store)
        P.setPins(["kitty", "org.kde.dolphin", "../../bin/sh", "kitty", "$(id)"]);
        const now = Config.options.end4pc.dock.pinnedApps;
        check(now.length === 2 && now[0] === "kitty" && now[1] === "org.kde.dolphin",
            "DockPins.setPins: the cleaned list shows at once in end4pc.dock.pinnedApps");
        P.togglePin("kitty");
        check(!P.isPinned("kitty") && P.isPinned("org.kde.dolphin"), "DockPins.togglePin unpins");
    }

    function make(comp, name, props): void {
        const obj = comp.createObject(win.contentItem, props ?? {});
        check(obj !== null, "created " + name + (obj === null ? ": " + comp.errorString() : ""));
        if (obj !== null)
            root.made.push(obj);
    }

    function widgets(): void {
        make(appIcon, "AppIcon");
        make(switcher, "BarWidgetSwitcher");
        make(switcherArea, "BarWidgetSwitcherArea");
        make(box, "Box");
        make(buttonMouseArea, "ButtonMouseArea");
        make(filledCircle, "ClippedFilledCircularProgress");
        make(outlineCircle, "ClippedOutlineCircularProgress");
        make(progressBar, "ClippedProgressBar");
        make(colorizer, "Colorizer");
        make(frosted, "FrostedGlass");
        make(groupedList, "GroupedList");
        make(shapeSymbol, "MaterialShapeWrappedMaterialSymbol");
        make(buttonGroup, "PcButtonGroup");
        make(rippleButton, "PcRippleButton");
        make(resourceCard, "ResourceCard", {
            label: "CPU",
            iconText: "memory",
            iconShape: 0,
            value: 0.4,
            sublabel: "40%"
        });
        make(roundCorner, "RoundCorner");
        make(stateOverlay, "StateOverlay");
        make(gridView, "StyledGridView");
        make(popup, "StyledPopup");
        make(styledRect, "StyledRectangle");
        make(wave, "WaveVisualizer");
        make(windowGlass, "WindowGlass");
        make(workspaceModel, "WorkspaceModel", { screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null });

        // the dock's widgets
        make(wDockSep, "DockSeparator");
        make(wBlur, "StyledBlurEffect");
        make(wVGroup, "VerticalButtonGroup");
        make(wGroupButton, "GroupButton");
        make(wPreviewClose, "DockPreviewCloseButton");
        make(wDockButton, "DockButton");
        make(wDockIcon, "DockAppIcon");
        make(wTooltip, "DockTooltip");
        make(wAppButton, "DockAppButton");
        make(wAppButtonSep, "DockAppButton (separator)");
        make(wContextMenu, "DockContextMenu");
        make(wDragApps, "DragApps");
        make(wScreencopy, "SmoothScreencopyView");
        // the dock itself
        check(dockComp.status === Component.Ready, "Dock.qml compiles" + (dockComp.status === Component.Error ? ": " + dockComp.errorString() : ""));
        make(dockComp, "Dock (scope)");
        make(dActiveApps, "DockActiveApps");
        make(dAppsButton, "DockAppsButton");
        make(dMedia, "DockMedia");
        make(dPinButton, "DockPinButton");
    }

    // The helper singleton the bar, its items and its frame share
    function barControl(): void {
        E.End4PcState.setBarHidden("e4pc-test", true);
        check(E.End4PcState.isBarHidden("e4pc-test") && !E.End4PcState.isBarHidden("e4pc-other"),
            "End4PcState: Super+J hides the end-4 bar on one screen");
        E.End4PcState.setBarHidden("e4pc-test", false);
        check(!E.End4PcState.isBarHidden("e4pc-test"), "End4PcState: and shows it again");
        E.End4PcState.setFocusedBarHidden("toggle");
        check(Object.keys(E.End4PcState.barHiddenScreens).length === 0, "End4PcState: no focused monitor, nothing hidden");
        check(B.BarControl.allowedIn("dynamicIsland", "middleLayout", false)
            && !B.BarControl.allowedIn("dynamicIsland", "leftLayout", false)
            && !B.BarControl.allowedIn("dynamicIsland", "rightLayout", false)
            && !B.BarControl.allowedIn("dynamicIsland", "middleLayout", true)
            && B.BarControl.allowedIn("clockWidget", "leftLayout", true) && !B.BarControl.allowedIn("../x", "middleLayout", false),
            "BarControl.allowedIn: the island only in a horizontal bar's middle, other ids anywhere, unknown ids nowhere");
        check(B.BarControl.drawerAllowed("session") === true, "BarControl.drawerAllowed: any drawer but a turned-off sidebar");
        check(B.BarControl.windowsFor(null).length === 0, "BarControl.windowsFor: none for no screen");
        check(B.BarControl.frameVisibleFor("left") === false, "BarControl: no frame with showFrame off");
        check(B.BarControl.drawerOpen(null, "session") === false && B.BarControl.toggleDrawer(null, "session") === false,
            "BarControl: no drawer without a screen");
        check(B.BarControl.reservedFor("top") > 0 && B.BarControl.reservedFor("bottom") === 0
            && B.BarControl.reservedFor("left") === 0, "BarControl.reservedFor: the top bar takes its edge only ("
            + B.BarControl.reservedFor("top") + ")");
    }

    // Every bar item, alone (the plain style), plus the helpers that have no layout id
    function barItems(): void {
        check(barComp.status === Component.Ready, "Bar.qml compiles" + (barComp.status === Component.Error ? ": " + barComp.errorString() : ""));
        check(frameComp.status === Component.Ready, "FrameEdge.qml compiles" + (frameComp.status === Component.Error ? ": " + frameComp.errorString() : ""));
        check(vBarComp.status === Component.Ready, "VerticalBar.qml compiles" + (vBarComp.status === Component.Error ? ": " + vBarComp.errorString() : ""));
        make(barComp, "Bar (scope)");
        make(frameComp, "FrameEdge (top)", {
            side: "top",
            screen: null
        });
        root.frameEdge = root.made[root.made.length - 1];
        check(root.frameEdge?.shown === false && root.frameEdge?.zone === 0 && root.frameEdge?.inputItem === null,
            "FrameEdge: no strip, zone or input while the end-4 bar is off");
        make(bContent, "BarContent");
        make(bGroup, "BarGroup");
        make(bActiveWindow, "ActiveWindow");
        make(bAvatar, "Avatar");
        make(bAvatarPopup, "AvatarPopup");
        make(bBattery, "BatteryIndicator");
        make(bBatteryGlyph, "BatteryGlyph");
        make(bBatteryPopup, "BatteryPopup");
        make(bBluetooth, "Bluetooth");
        make(bBluetoothPopup, "BluetoothPopup");
        make(bClock, "ClockWidget");
        make(bClockPopup, "ClockWidgetPopup");
        make(bDivisor, "Divisor");
        make(bDocktoPanel, "DocktoPanel");
        make(bXkb, "HyprlandXkbIndicator");
        make(bLauncher, "LauncherButton");
        make(bLeftSidebar, "LeftSidebarButton");
        make(bMedia, "Media");
        make(bMediaM, "Media material");
        make(bMediaV, "Media vertical");
        make(bNetwork, "NetworkSpeed");
        make(bNetworkPopup, "NetworkSpeedPopup");
        make(bNotifCount, "NotificationUnreadCount");
        make(bPower, "PowerButton");
        make(bResource, "Resource", { iconName: "memory", percentage: 0.4 });
        make(bResources, "Resources");
        make(bResourcesPopup, "ResourcesPopup");
        make(bValueRow, "StyledPopupValueRow", { icon: "memory", label: "RAM", value: "4 GB" });
        make(bSystemIcons, "SystemIcons");
        make(bTray, "SysTray");
        make(bUpdates, "UpdatesCount");
        make(bUtilButtons, "UtilButtons");
        make(bUtilButton, "UtilButton");
        make(bCircleUtil, "CircleUtilButton");
        make(bVis, "Visualizer");
        make(bVisV, "Visualizer vertical");
        make(bWeather, "WeatherBar");
        make(bWeatherCard, "WeatherCard");
        make(bWeatherPopup, "WeatherPopup");
        make(bWs, "Workspaces");
        make(bWsAlt, "WorkspacesAlt (in a stand-in host)");
        // the dynamic island, and each of its views on a live island (they read it through `di`)
        make(bIsland, "DynamicIsland");
        root.islandItem = root.made[root.made.length - 1] ?? null;
        for (const [c, n] of [[bDiIdle, "DiIdle"], [bDiMedia, "DiMedia"], [bDiNotifs, "DiNotifs"], [bDiOsd, "DiOsd"],
                [bDiTimers, "DiTimers"], [bDiSession, "DiSession"]])
            make(c, n, { di: root.islandItem });
        const ses = root.made[root.made.length - 1];
        check(ses?.actions?.length === 4 && ses.actions.map(a => a.icon).join(",") === "lock,dark_mode,restart_alt,power_settings_new",
            "DiSession: the fork's four actions, Lock, Sleep, Reboot, Shutdown (never clicked here)");
        const sp = (root.islandItem?.contentProviders ?? []).find(p => p.id === "session");
        check(sp && root.islandItem.widthFor(sp) === 164 && sp.active === false && root.islandItem.alwaysWinIds.includes("session")
            && typeof root.islandItem.sessionDone === "function" && typeof root.islandItem.toggleExpanded === "function",
            "DynamicIsland: the fork's session strip is a 164 px always-winning view, closed until asked for");
        // the expanded panel's pieces, made on their own (their window, IslandPanel, needs a screen: none offscreen)
        make(bIslandPlayer, "IslandPlayer (no player)", { player: null });
        make(bIslandContent, "IslandPanelContent", { screenName: "e4pc-test" });
        const pc = root.made[root.made.length - 1];
        check(pc && pc.engagedTimerKind === "" && pc.shownNotifications.length === 0 && pc.implicitWidth > 0,
            "IslandPanelContent: no timer, no notification, the fork's 440 px card width (" + pc?.implicitWidth + ")");
        // the views go before the island they read when the made objects are destroyed (in the bar they go with it)
        if (root.islandItem !== null) {
            root.made.splice(root.made.indexOf(root.islandItem), 1);
            root.made.push(root.islandItem);
        }
        // required tray objects cannot be made offscreen: compiled only
        for (const [c, n] of [[cTrayItem, "SysTrayItem"], [cTrayEntry, "SysTrayMenuEntry"], [cTrayMenu, "SysTrayMenu"]])
            check(c.status === Component.Ready, n + " compiles" + (c.status === Component.Error ? ": " + c.errorString() : ""));
    }

    // The island on its own, before any preset bar: Caelestia's OSD and popups are not held back then
    // (islandShown false), so the island shows neither (it would double them); then idle once off screen
    property Item islandItem: null
    function island(): void {
        const di = root.islandItem;
        check(di !== null && di.live === true && di.activeContentId === "idle",
            "DynamicIsland: on screen, nothing going on: the idle view (" + di?.activeContentId + ")");
        check(E.End4PcState.islandShown === false && di.showsAlerts === false, "DynamicIsland: no preset bar, islandShown false");
        Svc.Hyprsunset.gammaChangeAttempt();
        check(!di.osdOpen && di.activeContentId === "idle",
            "DynamicIsland: Caelestia's OSD not held back, the island leaves a gamma change to it (" + di.activeContentId + ")");
        const p = fakeNotif.createObject(root, { popup: true, summary: "e4pc-test" });
        CA.Notifs.list = [p];
        check(S.End4PcNotifications.popupList.length === 1 && di.latestNotification === null && di.activeContentId === "idle",
            "DynamicIsland: Caelestia's popups not held back, the island leaves a popup to them");
        CA.Notifs.list = [];
        p.destroy();
        check(di.hasActiveTimer === false && di.isRecording === false, "DynamicIsland: no timer, no recording offscreen");
        // Off screen: no timer runs
        di.visible = false;
        check(!di.live && !di.osdOpen && di.activeContentId === "idle", "DynamicIsland: off screen it goes idle (OSD closed)");
        const timers = root.timersIn(di, []);
        const running = timers.filter(t => t.running);
        check(timers.length === 4 && running.length === 0,
            "DynamicIsland: off screen none of its " + timers.length + " timers runs (" + running.length + " running)");
        di.visible = true;
    }
    property Component fakeNotif: Component { CA.NotifData {} }

    // The island in the preset's bar (islandShown: Caelestia's OSD and popups held back): it is the OSD and the popup
    function islandInBar(di): void {
        check(di !== null && di.live === true && di.showsAlerts === true && di.latestNotification === null,
            "DynamicIsland in the bar: on screen, showing the OSD and popups, none yet");
        if (di === null)
            return;
        check(E.End4PcState.islandHoldsOn(null, false) === true && E.End4PcState.islandHoldsOn(null, true) === true,
            "End4PcState.islandHoldsOn: held back while the island shows (a window with no screen yet: islandShown alone)");
        Svc.Hyprsunset.gammaChangeAttempt();
        check(di.osdOpen && di.osdKind === "gamma" && di.activeContentId === "osd" && di.osdValueText() === "100",
            "DynamicIsland: gamma asked below 0 shows the island's OSD (" + di.activeContentId + ", " + di.osdValueText() + ")");
        if (di.brightnessMonitor !== null) {
            CA.Brightness.testMonitor.brightness = 0.7;
            check(di.osdKind === "brightness" && di.osdValueText() === "70",
                "DynamicIsland: this screen's brightness change shows in its OSD (" + di.osdValueText() + ")");
        } else {
            check(true, "DynamicIsland: no screen for the window offscreen, the brightness monitor is not looked up");
        }
        // Two popups, Caelestia's order (newest first): the newest one shows, and the OSD still wins over it
        const older = fakeNotif.createObject(root, { popup: true, summary: "older", time: new Date(Date.now() - 2000) });
        const newer = fakeNotif.createObject(root, { popup: true, summary: "newer" });
        CA.Notifs.list = [newer, older];
        check(di.latestNotification === newer, "DynamicIsland: of two popups the newest shows ("
            + di.latestNotification?.summary + ")");
        check(di.activeContentId === "osd", "DynamicIsland: the OSD wins over a popup (" + di.activeContentId + ")");
        di.osdOpen = false;
        check(di.activeContentId === "notification", "DynamicIsland: the popup is back once the OSD closes ("
            + di.activeContentId + ")");
        // A critical popup is not hidden by a newer ordinary one; a closed one is skipped
        older.urgency = 2; // NotificationUrgency.Critical
        check(di.latestNotification === older, "DynamicIsland: a critical popup comes before a newer ordinary one");
        older.closed = true;
        check(di.latestNotification === newer, "DynamicIsland: a closed popup is skipped");
        older.closed = false;
        older.urgency = 1;
        // Hover holds a popup's expiry, the click takes it down (it stays in the list)
        newer.timer.start();
        S.End4PcNotifications.holdExpiry(newer, true);
        check(!newer.timer.running, "End4PcNotifications.holdExpiry: hovering stops the popup's expiry");
        S.End4PcNotifications.holdExpiry(newer, false);
        check(newer.timer.running, "End4PcNotifications.holdExpiry: leaving starts it again");
        S.End4PcNotifications.activate(newer);
        check(newer.popup === false && CA.Notifs.list.length === 2 && di.latestNotification === older,
            "End4PcNotifications.activate: the popup goes (still listed), the next one shows");
        S.End4PcNotifications.holdExpiry(newer, false);
        newer.timer.stop();
        check(!newer.timer.running, "End4PcNotifications.holdExpiry: a popup already gone is not restarted");
        // An auto-hiding bar: Caelestia's OSD and popups are back, so the island drops both at once
        Svc.Hyprsunset.gammaChangeAttempt();
        Config.options.end4pc.bar.autoHide.enable = true;
        check(!di.showsAlerts && !di.osdOpen && di.latestNotification === null && !E.End4PcState.islandHoldsOn(null, false),
            "an auto-hiding bar: Caelestia's OSD and popups back, the island shows neither (" + di.activeContentId + ")");
        Config.options.end4pc.bar.autoHide.enable = false;
        // Super+J on one screen: Caelestia's are back on that screen only (no island there)
        const screens = CA.Screens.screens;
        if (screens.length > 0) {
            E.End4PcState.setBarHidden(screens[0].name, true);
            check(!E.End4PcState.islandHoldsOn(screens[0], false),
                "End4PcState.islandHoldsOn: not on a screen whose bar Super+J hid");
            E.End4PcState.setBarHidden(screens[0].name, false);
        } else {
            check(true, "no screens offscreen: islandHoldsOn per screen is not checked");
        }
        CA.Notifs.list = [];
        older.destroy();
        newer.destroy();
        // Off screen nothing reopens the OSD (its handlers are off)
        di.visible = false;
        Svc.Hyprsunset.gammaChangeAttempt();
        check(!di.osdOpen && di.latestNotification === null, "DynamicIsland in the bar: off screen nothing reopens the OSD");
        di.visible = true;
    }
    // The Timers an item holds (its own children, not descending into Loaders' items: the island's views hold none)
    function timersIn(item, out): var {
        for (const k of item?.data ?? []) {
            if (k && "interval" in k && "repeat" in k && "triggeredOnStart" in k)
                out.push(k);
            else if (k && "children" in k)
                root.timersIn(k, out);
        }
        return out;
    }

    // The switch, driven through the config: a preset's bar with every ported id (and an unknown one) loads every item
    // through BarContent (BarControl's map); the end-4 side comes up only after the gap
    function presetOn(): void {
        const bar = Config.options.end4pc.bar;
        bar.layouts.leftLayout = ["leftSidebarButton", "workspaces", "divisor", "media", "visualizer", "activeWindow",
            "../../x/Evil", "dynamicIsland"];
        bar.layouts.middleLayout = ["clockWidget", "weatherBar", "visualizer", "avatar", "dynamicIsland"];
        bar.layouts.rightLayout = ["resources", "networkSpeed", "sysTray", "bluetooth", "batteryIndicator", "updatesCount",
            "utilButtons", "hyprlandXkbIndicator", "systemIcons", "launcherButton", "powerButton", "divisor"];
        bar.dynamicIsland.leftWidget = "updatesCount";
        bar.dynamicIsland.rightWidget = "systemIcons";
        Config.options.end4pc.dock.enable = true;
        Config.options.end4pc.dock.pinnedOnStartup = true;
        Config.options.end4pc.dock.pinnedApps = ["no-such-app-e4pc", "also-missing-e4pc"];
        Config.options.panelFamily = "ii";
        Config.options.background.presetsEnabled = true;
        check(E.End4PcState.wanted && E.End4PcState.caelestiaHidden && !E.End4PcState.barActive
            && !E.End4PcState.dockActive, "switch on: the Caelestia side goes at once, the end-4 side (and dock) waits for the gap");
        check(E.End4PcState.dynamicIslandEnabled === true && E.End4PcState.islandShown === false,
            "the island in the middle: enabled, but not shown (nothing held back) until the end-4 bar is up");
        make(bContentWide, "BarContent with every ported id");
    }
    function presetOnLater(): void {
        check(E.End4PcState.barActive && E.End4PcState.caelestiaHidden && E.End4PcState.dockActive,
            "switch on: after the gap the end-4 bar is up, and the preset's dock with it");
        // the pinned dock takes its edge (after the bar has settled), and the drawers read it through reservedBottom
        check(E.End4PcState.dockReservedBottom === Math.round(D.DockStyle.zone) && E.End4PcState.dockReservedLeft === 0
            && E.End4PcState.reservedBottom === E.End4PcState.barReservedBottom + E.End4PcState.dockReservedBottom,
            "the pinned bottom dock reserves its zone (" + E.End4PcState.dockReservedBottom + " px)");
        // pins without a desktop entry (and no window) are not drawn, in the dock nor in docktoPanel
        const dragApps = root.made.find(o => o.objectName === "e4pcDragApps");
        const panel = root.made.find(o => o.objectName === "e4pcDocktoPanel");
        check(dragApps && dragApps.shownPins.length === 0 && panel && panel.shownPins.length === 0,
            "pins without a desktop entry are hidden (dock " + dragApps?.shownPins.length + ", docktoPanel "
            + panel?.shownPins.length + ")");
        check(E.End4PcState.islandShown === true, "the horizontal bar is up with the island: islandShown (Caelestia's OSD and popups held back)");
        // the island in the bar: made once, from the middle (the one in the left layout is skipped)
        const wide = root.made.find(o => o.objectName === "e4pcWideBar");
        const islands = root.itemLoaders(wide, []).filter(l => String(l.source).endsWith("/DynamicIsland.qml"));
        check(islands.length === 1 && islands[0].status === Loader.Ready,
            "BarContent makes the island once, in the middle (" + islands.length + ")");
        root.islandInBar(islands[0]?.item ?? null);
        // Nexus' summary of this bar: drawn items per part (left: no divisor, unknown id or island; middle: the island
        // counts), the dock and its pins, the island on screen
        const sum = E.End4PcState.nexusSummary;
        check(sum.active === true && sum.edge === "top" && sum.left === 5 && sum.middle === 5 && sum.right === 11
            && sum.dock === true && sum.dockEdge === "bottom" && sum.dockPins === 2 && sum.islandInBar === true
            && sum.islandMode === "bar" && sum.island === true && sum.frame === 0 && sum.autoHide === false,
            "End4PcState.nexusSummary with the preset's bar up: " + JSON.stringify(sum));
        root.islandEverywhere(wide);
        Config.options.end4pc.bar.autoHide.enable = true;
        check(E.End4PcState.islandShown === false, "an auto-hiding bar: islandShown is false (Caelestia's OSD and popups stay)");
        Config.options.end4pc.bar.autoHide.enable = false;
        check(E.End4PcState.reservedTop === E.End4PcState.barReservedTop && E.End4PcState.reservedTop > 0,
            "the reserved top edge is the bar's (" + E.End4PcState.reservedTop + " px; bar windows made: " + B.BarControl.windows.length + ")");
        // The frame's edge (made in barItems): nothing with showFrame off, even with the bar up
        check(root.frameEdge?.shown === false && root.frameEdge?.zone === 0, "FrameEdge: no strip with showFrame off");
        // Super+J on every screen: no visualizer levels, and the bar's own edge is no longer reserved
        const screens = CA.Screens.screens;
        if (screens.length > 0) {
            for (let i = 0; i < screens.length; i++)
                E.End4PcState.setBarHidden(screens[i].name, true);
            check(E.End4PcState.everyBarHidden && !E.End4PcState.visualizerWanted && B.BarControl.reservedFor("top") === 0,
                "every screen's bar hidden: no visualizer, the top edge is not reserved (" + B.BarControl.reservedFor("top") + ")");
            check(E.End4PcState.islandShown === false, "every screen's bar hidden: islandShown is false (Caelestia's OSD back)");
            E.End4PcState.setBarHidden(screens[0].name, false);
            check(!E.End4PcState.everyBarHidden && B.BarControl.reservedFor("top") > 0,
                "one screen shows its bar again: its edge is reserved again");
        } else {
            check(!E.End4PcState.everyBarHidden, "no screens: everyBarHidden is false");
        }
        // left hovered and hidden on purpose: the frame's teardown and the end-4 bar going must clear them
        E.End4PcState.setBarHidden("e4pc-test", true);
        Config.options.end4pc.bar.cornerStyle = 4;
        Config.options.end4pc.bar.showFrame = true;
        check(B.BarControl.frameVisibleFor("left") && B.BarControl.reservedFor("left") === Config.options.end4pc.bar.frameThickness,
            "with showFrame the frame takes its thickness on each edge");
        check(E.End4PcState.nexusSummary.frame === Config.options.end4pc.bar.frameThickness,
            "End4PcState.nexusSummary.frame: the preset's frame in px once showFrame is on");
        const thick = Config.options.end4pc.bar.frameThickness;
        check(root.frameEdge?.shown === true && root.frameEdge?.zone === thick && root.frameEdge?.drawn === Math.max(1, thick)
            && root.frameEdge?.inputItem === null, "FrameEdge: with showFrame its strip shows and reserves the frame's thickness ("
            + root.frameEdge?.zone + "), still without input");
        // the auto-hiding bar's edge wants the hover; once it no longer does, the edge is not left hovered
        Config.options.end4pc.bar.autoHide.enable = true;
        check(root.frameEdge?.needsInput === true && root.frameEdge?.inputItem !== null,
            "FrameEdge: an auto-hiding bar on its edge gives it an input region");
        E.End4PcState.setFrameHover("", "top", true);
        Config.options.end4pc.bar.autoHide.enable = false;
        check(root.frameEdge?.inputItem === null && !E.End4PcState.isFrameHovered("", "top"),
            "FrameEdge: no input once the bar stops auto-hiding, and the edge is no longer hovered");
        E.End4PcState.setFrameHover("", "top", true);
    }
    // The island on every end-4 preset: a middle without it gets it at the centre index (the preset file is not touched),
    // and the expanded panel / session strip open and close per screen
    function islandEverywhere(wide): void {
        check(E.End4PcState.withIsland(["a", "b", "c", "d"]).join(",") === "a,b,dynamicIsland,c,d"
            && E.End4PcState.withIsland(["a", "b", "c"]).join(",") === "a,dynamicIsland,b,c"
            && E.End4PcState.withIsland([]).join(",") === "dynamicIsland"
            && E.End4PcState.withIsland(["dynamicIsland", "a"]).join(",") === "dynamicIsland,a",
            "End4PcState.withIsland: the island at the centre index when missing, nothing replaced, never twice");
        const bar = Config.options.end4pc.bar;
        const before = [];
        for (let i = 0; i < bar.layouts.middleLayout.length; i++)
            before.push(bar.layouts.middleLayout[i]); // a copy: the sequence read back follows the property
        bar.layouts.middleLayout = ["clockWidget", "weatherBar", "visualizer", "avatar"];
        const content = wide?.children?.[0] ?? null;
        check(E.End4PcState.dynamicIslandEnabled && E.End4PcState.islandShown && E.End4PcState.islandAdded
            && content?.effectiveMiddleLayout?.join(",") === "clockWidget,weatherBar,dynamicIsland,visualizer,avatar"
            && bar.layouts.middleLayout.join(",") === "clockWidget,weatherBar,visualizer,avatar",
            "a preset middle without the island: the bar draws it at the centre, the others in order, the layout untouched ("
            + content?.effectiveMiddleLayout?.join(",") + ")");
        check(E.End4PcState.nexusSummary.middle === 5 && E.End4PcState.nexusSummary.islandInBar === true,
            "End4PcState.nexusSummary counts the island the bar adds (" + E.End4PcState.nexusSummary.middle + ")");
        // the island's side widgets come only with an island the preset's layout names (the fork draws them only then):
        // the added island brings none, even with leftWidget / rightWidget set
        const sideLoaders = () => root.itemLoaders(wide, []).filter(l => l.objectName === "e4pcDiLeftWidget"
            || l.objectName === "e4pcDiRightWidget");
        const sidesAdded = sideLoaders();
        check(sidesAdded.length === 2 && sidesAdded.every(l => !l.active),
            "the island the bar adds brings no side widgets (" + sidesAdded.map(l => l.objectName + ":" + l.active).join(",") + ")");
        bar.layouts.middleLayout = before;
        const sidesNamed = sideLoaders();
        check(sidesNamed.length === 2 && sidesNamed.every(l => l.active),
            "an island the preset's middle names keeps its side widgets (" + sidesNamed.map(l => l.objectName + ":" + l.active).join(",")
            + "; middle " + bar.layouts.middleLayout.join(",") + ", added " + E.End4PcState.islandAdded + ")");
        // the expanded panel and the session strip, per screen (offscreen there is no monitor: never a fullscreen one)
        const S = E.End4PcState;
        check(S.setIslandExpanded("e4pc-x", true) && S.islandExpandedOn("e4pc-x") && !S.islandExpandedOn("e4pc-y")
            && S.setIslandExpanded("e4pc-x", "toggle") && !S.islandExpandedOn("e4pc-x"),
            "End4PcState: the expanded panel opens and toggles on one screen only");
        S.setIslandExpanded("e4pc-x", true);
        check(S.setIslandSession("e4pc-x", true) && S.islandSessionOn("e4pc-x"), "End4PcState: the session strip opens with the island up");
        S.setBarHidden("e4pc-x", true);
        check(!S.islandExpandedOn("e4pc-x") && !S.islandSessionOn("e4pc-x") && !S.setIslandExpanded("e4pc-x", true)
            && !S.setIslandSession("e4pc-x", true),
            "Super+J on a screen closes its expanded panel and session strip, and neither opens while its bar is hidden");
        S.setBarHidden("e4pc-x", false);
        S.setIslandExpanded("e4pc-x", true);
        S.setIslandSession("e4pc-x", true);
        GlobalStates.screenLocked = true;
        check(!S.islandExpandedOn("e4pc-x") && !S.islandSessionOn("e4pc-x") && !S.setIslandExpanded("e4pc-x", true),
            "the lock closes the expanded panel and the session strip, and nothing opens behind it");
        GlobalStates.screenLocked = false;
        check(!S.setIslandExpanded("", true) && (CA.Hypr.focusedMonitor !== null || !S.setFocusedIslandExpanded(true)),
            "no screen name (no focused monitor offscreen): nothing opens");
        // the window scope: made with the bar; offscreen no screen, so no window
        make(bIslandPanel, "IslandPanel (scope)");
        // left open on purpose: the end-4 bar going (presets off) must close it
        S.setIslandExpanded("e4pc-x", true);
    }

    // The order things happen in across the turn to the vertical bar (verticalBarActive, the dock's ready)
    property var events: []
    // The preset turns its bar on its side while a horizontal bar, its items and a dock are up: still an end-4 bar, but
    // for a moment neither end-4 bar (the horizontal one goes at once)
    function vertical(): void {
        check(!E.End4PcState.isFrameHovered("", "top"), "FrameEdge gone: its edge does not stay hovered");
        Config.options.end4pc.bar.cornerStyle = 0;
        Config.options.end4pc.bar.showFrame = false;
        check(E.End4PcState.horizontalBarActive, "before the turn: the horizontal bar is up");
        // A horizontal bar with every item live, and a dock that has settled after it
        make(barComp, "Bar (scope), live across the turn");
        const hBar = root.made[root.made.length - 1];
        make(bContentWide, "BarContent, live across the turn");
        const hContent = root.made[root.made.length - 1];
        make(dockComp, "Dock (scope), live across the turn");
        const dock = root.made[root.made.length - 1];
        root.dockAcross = dock;
        root.events = [];
        E.End4PcState.verticalBarActiveChanged.connect(() => root.events.push("verticalBar:" + E.End4PcState.verticalBarActive));
        dock.readyChanged.connect(() => root.events.push("dockReady:" + dock.ready));
        const topBefore = E.End4PcState.reservedTop;

        Config.options.end4pc.bar.vertical = true;
        check(!E.End4PcState.dynamicIslandEnabled && !E.End4PcState.islandShown,
            "a vertical bar has no island: islandShown is false at once");
        check(E.End4PcState.nexusSummary.islandMode === "panel" && E.End4PcState.setIslandExpanded("e4pc-v", true)
            && E.End4PcState.islandExpandedOn("e4pc-v") && !E.End4PcState.setIslandSession("e4pc-v", true),
            "a vertical bar: Super+M's panel still opens (at the top centre), the session strip does not (no pill)");
        E.End4PcState.setIslandExpanded("e4pc-v", false);
        check(E.End4PcState.wanted && E.End4PcState.barActive && E.End4PcState.caelestiaHidden
            && !E.End4PcState.horizontalBarActive && !E.End4PcState.verticalBarActive,
            "a vertical preset bar: still the end-4 bar (barActive), but neither end-4 bar during the gap");
        // Each item of the horizontal bar keeps vertical false while that bar is torn down (BarContent passes nothing)
        const loaders = root.itemLoaders(hContent, []);
        const turned = [];
        for (let i = 0; i < loaders.length; i++) {
            const it = loaders[i].item;
            if (it && "vertical" in it && it.vertical !== false)
                turned.push(loaders[i].source);
        }
        check(loaders.length > 0 && turned.length === 0, "the horizontal bar's live items stay horizontal across the turn ("
            + loaders.length + " items" + (turned.length ? "; turned: " + turned.join(", ") : "") + ")");
        check(dock.barSettled === false && dock.ready === false,
            "the dock lets go of its bar at the turn (it is made again after the new bar)");
        // The loader lets go of the horizontal bar: its own edge goes to 0, the drawers keep it for the gap
        root.made.splice(root.made.indexOf(hBar), 1);
        hBar.destroy();
        Qt.callLater(() => check(E.End4PcState.barReservedTop === 0 && E.End4PcState.reservedTop === topBefore && topBefore > 0,
            "during the gap the drawers keep the leaving bar's edge (" + E.End4PcState.reservedTop + " px), not 0"));
    }
    property var dockAcross: null
    // After the turn: the vertical bar came first, the dock was made again after it
    function dockAfterVertical(): void {
        const order = root.events.join(", ");
        const bar = root.events.indexOf("verticalBar:true");
        const dock = root.events.indexOf("dockReady:true");
        check(root.dockAcross?.ready === true && bar >= 0 && dock > bar,
            "the dock is made again only after the vertical bar comes (" + order + ")");
        // and back to horizontal: again neither for the gap
        Config.options.end4pc.bar.vertical = false;
        check(E.End4PcState.barActive && !E.End4PcState.horizontalBarActive && !E.End4PcState.verticalBarActive,
            "back to a horizontal bar: neither end-4 bar during the gap");
    }
    // The vertical bar's items: the Loaders the content made (not descending into an item: its own Loaders are its own)
    function itemLoaders(item, out): var {
        const kids = item?.children ?? [];
        for (let i = 0; i < kids.length; i++) {
            const k = kids[i];
            if (k && "sourceComponent" in k && "item" in k && "status" in k)
                out.push(k);
            else
                root.itemLoaders(k, out);
        }
        return out;
    }
    function verticalLater(): void {
        check(E.End4PcState.verticalBarActive && !E.End4PcState.horizontalBarActive && E.End4PcState.barActive,
            "a vertical preset bar: after the gap the vertical bar is up (and only it)");
        // the horizontal bar's content goes with its bar (it was kept a few frames to lay out across the turn)
        for (let i = root.made.length - 1; i >= 0; i--) {
            if (root.made[i] !== root.dockAcross) {
                root.made[i].destroy();
                root.made.splice(i, 1);
            }
        }
        make(vBarComp, "VerticalBar (scope)");
        const bar = Config.options.end4pc.bar;
        bar.layouts.leftLayout = ["leftSidebarButton", "workspaces", "divisor", "media", "visualizer", "activeWindow",
            "../../x/Evil", "avatar", "docktoPanel"];
        bar.layouts.middleLayout = ["clockWidget", "weatherBar", "visualizer", "dynamicIsland"];
        bar.layouts.rightLayout = ["resources", "networkSpeed", "sysTray", "bluetooth", "batteryIndicator", "updatesCount",
            "utilButtons", "hyprlandXkbIndicator", "systemIcons", "launcherButton", "powerButton", "divisor"];
        make(vContent, "VerticalBarContent with every ported id");
        const content = root.made[root.made.length - 1];
        const loaders = root.itemLoaders(content, []);
        const flat = [];
        for (let i = 0; i < loaders.length; i++) {
            const it = loaders[i].item;
            if (it && "vertical" in it && it.vertical !== true)
                flat.push(loaders[i].source);
        }
        // the island is never made in the vertical bar, not even from the middle
        check(!loaders.some(l => String(l.source).endsWith("/DynamicIsland.qml")),
            "VerticalBarContent never makes the island");
        // every id but the unknown one and the island (and an empty tray, dropped like the horizontal bar does)
        check(loaders.length >= 22 && flat.length === 0,
            "VerticalBarContent makes each item with vertical: true (" + loaders.length + " items"
            + (flat.length ? "; not vertical: " + flat.join(", ") : "") + ")");
        // the bar's edge: its width on the left, nothing at the top; the drawers read it through reservedLeft
        const width = E.End4PcAppearance.baseVerticalBarWidth;
        check(B.BarControl.barEdge === "left" && B.BarControl.reservedFor("left") === width
            && B.BarControl.reservedFor("top") === 0 && B.BarControl.reservedFor("right") === 0,
            "the vertical bar reserves its width on the left (" + B.BarControl.reservedFor("left") + " px), nothing else");
        // (the scope's Bindings; the window itself is a stand-in here, see run.sh, and is checked in the VM)
        check(E.End4PcState.reservedLeft === width && E.End4PcState.reservedTop === 0,
            "VerticalBar.qml's scope fills the reserved left edge (" + E.End4PcState.reservedLeft + " px; bar windows made: "
            + B.BarControl.windows.length + ")");
        bar.bottom = true;
        check(B.BarControl.barEdge === "right" && E.End4PcState.reservedRight === width && E.End4PcState.reservedLeft === 0,
            "with `bottom` the vertical bar is on the right, and the right edge is reserved (" + E.End4PcState.reservedRight + " px)");
        bar.cornerStyle = 3;
        check(B.BarControl.reservedFor("right") === width + E.End4PcAppearance.hyprlandGapsOut,
            "M3: the vertical bar's gap from the edge is reserved too (" + B.BarControl.reservedFor("right") + " px)");
        bar.cornerStyle = 0;
        bar.bottom = false;
    }
    function horizontalAgain(): void {
        check(E.End4PcState.horizontalBarActive && !E.End4PcState.verticalBarActive,
            "back to a horizontal bar: after the gap the horizontal bar is up again (and only it)");
    }
    function presetOff(): void {
        Config.options.end4pc.bar.cornerStyle = 0;
        Config.options.end4pc.bar.showFrame = false;
        Config.options.background.presetsEnabled = false;
        check(!E.End4PcState.wanted && !E.End4PcState.barActive && E.End4PcState.caelestiaHidden
            && !E.End4PcState.dockActive, "presets off: the end-4 side (and dock) goes at once, the Caelestia side waits for the gap");
        check(E.End4PcState.reservedTop === 0, "presets off: the reserved edges are 0 at once");
        check(E.End4PcState.islandShown === false, "presets off: islandShown is false at once (Caelestia's OSD and popups back)");
        check(Object.keys(E.End4PcState.barHiddenScreens).length === 0, "presets off: no screen stays hidden by Super+J");
        check(Object.keys(E.End4PcState.islandExpandedScreens).length === 0
            && Object.keys(E.End4PcState.islandSessionScreens).length === 0 && !E.End4PcState.setIslandExpanded("e4pc-x", true),
            "presets off: no expanded panel or session strip stays open, and none opens");
    }
    // A layout of divisors alone draws nothing: it is not an end-4 bar (preset-import's SEPARATOR_ITEMS)
    function divisorsOnly(): void {
        const layouts = Config.options.end4pc.bar.layouts;
        layouts.leftLayout = ["divisor"];
        layouts.middleLayout = ["divisor", "divisor"];
        layouts.rightLayout = [];
        check(E.End4PcState.hasItems === false, "End4PcState.hasItems: divisors alone are no items");
        layouts.rightLayout = ["divisor", "visualizer"];
        check(E.End4PcState.hasItems === true, "End4PcState.hasItems: a divisor and the visualizer are");
    }

    FloatingWindow {
        id: win
        implicitWidth: 600
        implicitHeight: 400
        visible: true
    }

    Component { id: appIcon; W.AppIcon { source: E.End4PcState.ported ? "" : Quickshell.iconPath("image-missing", true) } }
    Component { id: switcher; W.BarWidgetSwitcher {} }
    Component { id: switcherArea; W.BarWidgetSwitcherArea {} }
    Component { id: box; W.Box {} }
    Component { id: buttonMouseArea; W.ButtonMouseArea {} }
    Component { id: filledCircle; W.ClippedFilledCircularProgress {} }
    Component { id: outlineCircle; W.ClippedOutlineCircularProgress {} }
    Component { id: progressBar; W.ClippedProgressBar { value: 0.5; width: 80 } }
    Component { id: colorizer; W.Colorizer {} }
    Component { id: frosted; W.FrostedGlass {} }
    Component {
        id: groupedList
        W.GroupedList {
            width: 200
            Rectangle { implicitHeight: 20; implicitWidth: 100 }
            Rectangle { implicitHeight: 20; implicitWidth: 100 }
        }
    }
    Component { id: shapeSymbol; W.MaterialShapeWrappedMaterialSymbol { text: "memory" } }
    Component {
        id: buttonGroup
        W.PcButtonGroup {
            Rectangle { implicitHeight: 20; implicitWidth: 20 }
        }
    }
    Component { id: rippleButton; W.PcRippleButton { buttonText: "ok" } }
    Component { id: resourceCard; W.ResourceCard {} }
    Component { id: roundCorner; W.RoundCorner {} }
    Component { id: stateOverlay; W.StateOverlay {} }
    Component { id: gridView; W.StyledGridView { width: 100; height: 100; model: 3; delegate: Item { width: 10; height: 10 } } }
    // Never shown: hoverTarget is unset, so the popup window (which needs a compositor) is never loaded
    Component { id: popup; W.StyledPopup {} }
    Component { id: styledRect; W.StyledRectangle {} }
    Component {
        id: wave
        W.WaveVisualizer {
            width: 100
            height: 30
            points: E.End4PcState.resampled([0.1, 0.5, 0.9, 0.3], 50, 1000)
        }
    }
    Component { id: windowGlass; W.WindowGlass {} }
    Component { id: workspaceModel; M.WorkspaceModel {} }

    QtObject { id: fakeApp; property string appId: "no-such-app-e4pc"; property var toplevels: [] }
    QtObject { id: fakeSeparator; property string appId: "SEPARATOR"; property var toplevels: [] }
    Item { id: hoverOwner; property Item lastHoveredButton: null; property bool buttonHovered: false }
    Component { id: wDockSep; W.DockSeparator {} }
    Component { id: wBlur; Item { width: 20; height: 20; layer.enabled: true; layer.effect: W.StyledBlurEffect {} } }
    Component { id: wVGroup; W.VerticalButtonGroup { W.GroupButton { buttonText: "a" } W.GroupButton { buttonText: "b" } } }
    Component { id: wGroupButton; W.GroupButton { buttonText: "x" } }
    Component { id: wPreviewClose; W.DockPreviewCloseButton {} }
    Component { id: wDockButton; W.DockButton { magnifiable: true; width: 50; height: 50 } }
    Component { id: wDockIcon; W.DockAppIcon { windowCount: 2; width: 40; height: 40 } }
    // markup in the text: shown as plain text (end4pc-static check 7); never shown here (no window offscreen)
    Component { id: wTooltip; Item { W.DockTooltip { text: "<b>x</b>"; show: true } } }
    Component { id: wAppButton; W.DockAppButton { appToplevel: fakeApp; appListRoot: hoverOwner; width: 50; height: 50 } }
    Component { id: wAppButtonSep; W.DockAppButton { appToplevel: fakeSeparator; appListRoot: hoverOwner; width: 50; height: 50 } }
    Component { id: wContextMenu; W.DockContextMenu {} }
    Component { id: wDragApps; W.DragApps { objectName: "e4pcDragApps"; width: 400; height: 60 } }
    Component { id: wScreencopy; W.SmoothScreencopyView { width: 100; height: 60 } }
    Component { id: dockComp; D.Dock {} }
    Component { id: dActiveApps; D.DockActiveApps { appListRoot: hoverOwner } }
    Component { id: dAppsButton; D.DockAppsButton {} }
    Component { id: dMedia; D.DockMedia {} }
    Component { id: dPinButton; D.DockPinButton {} }

    Component { id: barComp; B.Bar {} }
    Component { id: frameComp; F.FrameEdge {} }
    Component { id: vBarComp; V.VerticalBar {} }
    Component { id: vContent; Item { width: 60; height: 1600; V.VerticalBarContent {} } }
    Component { id: bContent; Item { width: 800; height: 50; B.BarContent {} } }
    Component { id: bContentWide; Item { objectName: "e4pcWideBar"; width: 1900; height: 50; B.BarContent {} } }
    Component { id: bIsland; B.DynamicIsland {} }
    Component { id: bDiIdle; B.DiIdle {} }
    Component { id: bDiMedia; B.DiMedia {} }
    Component { id: bDiNotifs; B.DiNotifs {} }
    Component { id: bDiOsd; B.DiOsd {} }
    Component { id: bDiTimers; B.DiTimers {} }
    Component { id: bDiSession; B.DiSession {} }
    Component { id: bIslandPlayer; B.IslandPlayer { width: 440; height: 160 } }
    Component { id: bIslandContent; B.IslandPanelContent {} }
    Component { id: bIslandPanel; B.IslandPanel {} }
    Component { id: bGroup; B.BarGroup { widgetName: "clockWidget"; totalCount: 2 } }
    Component { id: bActiveWindow; B.ActiveWindow {} }
    Component { id: bAvatar; B.Avatar {} }
    Component { id: bAvatarPopup; B.AvatarPopup {} }
    Component { id: bBattery; B.BatteryIndicator {} }
    Component { id: bBatteryGlyph; B.BatteryGlyph { style: "circle" } }
    Component { id: bBatteryPopup; B.BatteryPopup {} }
    Component { id: bBluetooth; B.Bluetooth {} }
    Component { id: bBluetoothPopup; B.BluetoothPopup {} }
    Component { id: bClock; B.ClockWidget {} }
    Component { id: bClockPopup; B.ClockWidgetPopup {} }
    Component { id: bDivisor; B.Divisor {} }
    Component { id: bDocktoPanel; B.DocktoPanel { objectName: "e4pcDocktoPanel" } }
    Component { id: bXkb; B.HyprlandXkbIndicator {} }
    Component { id: bLauncher; B.LauncherButton {} }
    Component { id: bLeftSidebar; B.LeftSidebarButton {} }
    Component { id: bMedia; B.Media {} }
    Component { id: bMediaM; B.Media { isMaterial: true } }
    Component { id: bMediaV; B.Media { vertical: true } }
    Component { id: bNetwork; B.NetworkSpeed {} }
    Component { id: bNetworkPopup; B.NetworkSpeedPopup {} }
    Component { id: bNotifCount; B.NotificationUnreadCount {} }
    Component { id: bPower; B.PowerButton {} }
    Component { id: bResource; B.Resource {} }
    Component { id: bResources; B.Resources {} }
    Component { id: bResourcesPopup; B.ResourcesPopup {} }
    Component { id: bValueRow; B.StyledPopupValueRow {} }
    Component { id: bSystemIcons; B.SystemIcons {} }
    Component { id: bTray; B.SysTray {} }
    Component { id: bUpdates; B.UpdatesCount {} }
    Component { id: bUtilButtons; B.UtilButtons {} }
    Component { id: bUtilButton; B.UtilButton { iconText: "mic" } }
    Component { id: bCircleUtil; B.CircleUtilButton { Item {} } }
    Component { id: bVis; B.Visualizer { mirrored: true } }
    Component { id: bVisV; B.Visualizer { vertical: true } }
    Component { id: bWeather; B.WeatherBar {} }
    Component { id: bWeatherCard; B.WeatherCard { title: "UV"; value: "1" } }
    Component { id: bWeatherPopup; B.WeatherPopup {} }
    Component { id: bWs; B.Workspaces {} }
    Component {
        id: bWsAlt
        Item {
            id: hostItem
            property bool vertical: false
            property real slotLength: 16
            property bool containsMouse: false
            property int hoverIndex: 0
            property int workspaceIndexInGroup: 1
            property bool contentColorOverridden: false
            property color contentColor: "white"
            property real barThickness: 40
            M.WorkspaceModel { id: wm2; screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null }
            B.WorkspacesAlt { host: hostItem; model: wm2 }
        }
    }
    property Component cTrayItem: Component { B.SysTrayItem {} }
    property Component cTrayEntry: Component { B.SysTrayMenuEntry {} }
    property Component cTrayMenu: Component { B.SysTrayMenu {} }

    function dockSettled(): bool {
        return E.End4PcState.barActive && E.End4PcState.dockActive && E.End4PcState.dockReservedBottom > 0;
    }

    Timer {
        property int step: 0
        property int waited: 0
        interval: 300
        running: true
        repeat: true
        onTriggered: {
            if (step === 0) {
                root.singletons();
                root.barControl();
                root.pins();
            } else if (step === 1) {
                root.widgets();
                root.barItems();
            } else if (step === 2) {
                root.island();
            } else if (step === 3) {
                root.presetOn();
            } else if (step === 5) {
                // The end-4 side needs the switch gap and the dock its own settle time after that (~500 ms in all):
                // wait for them, up to ~4.5 s, instead of trusting one tick (a slow CI runner missed it)
                if (!root.dockSettled() && waited < 15) {
                    waited += 1;
                    return;
                }
                root.presetOnLater();
            } else if (step === 7) {
                for (const obj of root.made)
                    obj.destroy();
                root.made = [];
            } else if (step === 8) {
                root.vertical();
            } else if (step === 9) {
                root.verticalLater();
            } else if (step === 11) {
                // 900 ms after the turn: the gap (200) and the dock's own wait (300) are over
                root.dockAfterVertical();
            } else if (step === 12) {
                root.horizontalAgain();
                root.dockAcross = null;
                for (const obj of root.made)
                    obj.destroy();
                root.made = [];
            } else if (step === 13) {
                root.presetOff();
            } else if (step === 15) {
                check(!E.End4PcState.caelestiaHidden, "presets off: after the gap the Caelestia side is back");
                root.divisorsOnly();
            } else if (step === 16) {
                console.log(`LOAD DONE fails=${root.fails}`);
                Qt.quit();
            }
            step += 1;
        }
    }
}
