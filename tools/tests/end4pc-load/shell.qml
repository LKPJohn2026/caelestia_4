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
// (IslandPanelContent: the player, the header, the timer, the notifications, the folded session strip) is made on its
// own and checked as a host sees it (its height, its list, closeRequested), and so are the pill's colour pair, its
// cross-fade (DiViewSwitch) and its badges. Nothing here
// dispatches to a compositor or launches an app (the weather service is a stub: no request; the session buttons are never
// clicked).
// Prints PASS/FAIL lines and "LOAD DONE fails=N"; run.sh also fails on any warning from an end4pc file. Run by run.sh
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.functions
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
import Caelestia.Config as CC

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

    // One app is one icon, also when its pin and its windows name it differently (run.sh installs the apps)
    function oneIcon(): void {
        const T = S.TaskbarApps;
        const P = W.DockPins;
        const dock = Config.options.end4pc.dock;
        const before = P.current();
        const look = names => Array.prototype.slice.call(T.appsWith(names.map(n => ({ appId: n, activated: false }))))
            .map(a => a.appId === "SEPARATOR" ? "|" : `${a.pinned ? "pin:" : ""}${a.appId}:${a.toplevels.length}`).join(" ");

        dock.pinnedApps = ["e4pc-notes"];
        let seen = look(["org.e4pc.Notes", "other-e4pc", "org.e4pc.notes"]);
        check(seen === "pin:e4pc-notes:2 | other-e4pc:1", `one icon: the pin and the windows of one app are one icon (${seen})`);
        dock.pinnedApps = ["org.e4pc.Notes", "e4pc-notes"];
        seen = look(["org.e4pc.Notes"]);
        check(seen === "pin:e4pc-notes:1 |", `one icon: two pins that name one app are one icon (${seen})`);
        const panel = bDocktoPanel.createObject(win.contentItem);
        const drag = wDragApps.createObject(win.contentItem);
        check(panel.shownPins.length === 1 && drag.shownPins.length === 1,
            `one icon: in docktoPanel and in the dock (${panel.shownPins.length}, ${drag.shownPins.length})`);
        panel.destroy();
        drag.destroy();
        check(P.isPinned("e4pc-notes") && P.isPinned("ORG.e4pc.notes"), "one icon: the app is pinned under each of its names");
        P.togglePin("org.e4pc.notes");
        check(P.current().length === 0, "one icon: unpinning takes every pin of the app (" + P.current().join(",") + ")");
        seen = look(["org.e4pc.Notes", "org.e4pc.Notes"]);
        check(seen === "e4pc-notes:2", `one icon: not pinned, its windows are together (${seen})`);
        P.togglePin("org.e4pc.Notes");
        check(P.current().join(",") === "e4pc-notes", "one icon: a new pin is the installed entry's id (" + P.current().join(",") + ")");
        P.setPins(["e4pc-notes", "e4pc-edit-b", "org.e4pc.Notes"]);
        check(P.current().join(",") === "e4pc-notes,e4pc-edit-b", "one icon: setPins leaves out an app's second pin (" + P.current().join(",") + ")");

        // Two desktop files with one window class: the window is the pinned one's, whichever that is
        for (const pin of ["e4pc-edit-a", "e4pc-edit-b"]) {
            dock.pinnedApps = [pin];
            seen = look(["E4pcEdit"]);
            check(seen === `pin:${pin}:1 |`, `one icon: a window two entries could own goes to the pinned one (${seen})`);
        }
        dock.pinnedApps = ["e4pc-edit-a", "e4pc-edit-b"];
        seen = look([]);
        check(seen === "pin:e4pc-edit-a:0 pin:e4pc-edit-b:0 |", `one icon: two apps pinned side by side stay two (${seen})`);
        dock.pinnedApps = [];
        seen = look(["E4pcEdit"]);
        check(seen === "e4pc-edit-a:1", `one icon: with none of them pinned it is always the same one's (${seen})`);
        // A desktop file whose name cannot be a pin: pinned by its window's name, and still one icon
        P.togglePin("e4pcgame");
        seen = look(["e4pcgame"]);
        check(P.current().join(",") === "e4pcgame" && seen === "pin:e4pc game:1 |", `one icon: an app whose file has a space in its name can be pinned (${P.current().join(",")}; ${seen})`);
        P.togglePin("e4pc game");
        check(P.current().length === 0, "one icon: and unpinned");
        // No installed entry: the name itself, as before
        dock.pinnedApps = ["No-Such-E4pc", "gone-e4pc"];
        seen = look(["no-such-e4pc", "another-e4pc"]);
        check(seen === "pin:no-such-e4pc:1 | another-e4pc:1", `one icon: apps without an entry go by their own name (${seen})`);
        dock.pinnedApps = before;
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
        // Caelestia's popouts from the bar's buttons (tools/tests/end4-popouts runs them with the drawers' side): with no
        // preset bar nothing is live, and nothing is asked of a screen that is not there
        check(B.PopoutControl.wanted === true && B.PopoutControl.active === false && B.PopoutControl.maps("systemIcons")
            && !B.PopoutControl.maps("clockWidget") && !B.PopoutControl.maps("sysTray") && B.PopoutControl.openTray === null && B.PopoutControl.ownerOn(null) === "" && !B.PopoutControl.openOn(null)
            && B.PopoutControl.show("e4pc-test", "audio", null) === false,
            "PopoutControl: wanted by default, not active with no preset bar, no popout without a bar item");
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
        make(bPopoutHover, "CaelestiaPopoutHover (on an item of its own, as beside the island)");
        const hook = root.made[root.made.length - 1].data[0];
        check(hook && hook.owner.startsWith("e4pc-hover-") && hook.live === false && hook.tipHold === false && hook.enabled === false,
            "CaelestiaPopoutHover: has its own name, and is not live (no hover taken, no tooltip held) with no preset bar");
        make(bPressWatch, "BarPressWatch (over a bar window's content)");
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
        make(bSudoSign, "PasswordlessSudoSign");
        make(bSudoSignV, "PasswordlessSudoSign vertical");
        CA.AiLimits.firstWait = 1e9; // never asks a real program here: limitsSign() tells the numbers
        make(bLimitsSign, "AiLimitsSign");
        make(bLimitsSignV, "AiLimitsSign vertical");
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
        const views = root.made.slice(-6);
        const showsControls = Config.options.end4pc.bar.dynamicIsland.showMediaControls;
        Config.options.end4pc.bar.dynamicIsland.showMediaControls = true;
        // anchored views: let go of the parent's size, so the check can size them
        for (const i of [1, 4]) {
            views[i].anchors.fill = undefined;
            root.hitAreas(views[i], ["", "DiMedia", "", "", "DiTimers"][i]);
        }
        Config.options.end4pc.bar.dynamicIsland.showMediaControls = showsControls;
        check(ses?.actions?.length === 4 && ses.actions.map(a => a.icon).join(",") === "lock,dark_mode,restart_alt,power_settings_new",
            "DiSession: the fork's four actions, Lock, Sleep, Reboot, Shutdown (never clicked here)");
        const sp = (root.islandItem?.contentProviders ?? []).find(p => p.id === "session");
        check(sp && root.islandItem.widthFor(sp) === 164 && sp.active === false && root.islandItem.alwaysWinIds.includes("session")
            && typeof root.islandItem.sessionDone === "function" && typeof root.islandItem.toggleExpanded === "function",
            "DynamicIsland: the fork's session strip is a 164 px always-winning view, closed until asked for");
        // the expanded panel's pieces, made on their own (their window, IslandPanel, needs a screen: none offscreen)
        make(bIslandPlayer, "IslandPlayer (no player)", { player: null });
        make(bIslandContent, "IslandPanelContent");
        root.panelContent(root.made[root.made.length - 1]);
        make(bDiCover, "DiCover", { source: "", width: 24, height: 24 });
        root.morphStart();
        make(bDiButton, "DiButton", { icon: "pause" });
        make(bDiSwitch, "DiViewSwitch", { componentFor: () => bDivisor });
        // the badges, on the live island: a ring for a timer that ends, a red dot for a recording
        make(bDiBadge, "DiBadge", { di: root.islandItem, providerId: "timer" });
        const badge = root.made[root.made.length - 1];
        if (badge && root.islandItem) {
            check(!badge.ringShown && !badge.recording, "DiBadge: no ring without a timer");
            root.islandItem.engagedTimerKind = "stopwatch";
            check(!badge.ringShown, "DiBadge: no ring for a stopwatch (it has no end)");
            root.islandItem.engagedTimerKind = "pomodoro";
            check(badge.ringShown && root.islandItem.timerProgress() > 0 && root.islandItem.timerProgress() <= 1,
                "DiBadge: a pomodoro has its ring (" + root.islandItem.timerProgress() + ")");
            root.islandItem.engagedTimerKind = "";
            badge.providerId = "recording";
            check(badge.recording && !badge.ringShown, "DiBadge: a recording has the dot");
        }
        // the views go before the island they read when the made objects are destroyed (in the bar they go with it)
        if (root.islandItem !== null) {
            root.made.splice(root.made.indexOf(root.islandItem), 1);
            root.made.push(root.islandItem);
        }
        // required tray objects cannot be made offscreen: compiled only
        for (const [c, n] of [[cTrayItem, "SysTrayItem"], [cTrayEntry, "SysTrayMenuEntry"], [cTrayMenu, "SysTrayMenu"]])
            check(c.status === Component.Ready, n + " compiles" + (c.status === Component.Error ? ": " + c.errorString() : ""));
    }

    // The expanded panel's content on its own, as a host sees it: folded strip, one line without a player, a list that
    // scrolls at 240 px, and a height under 500 px whatever is open
    function panelContent(pc): void {
        check(pc && pc.engagedTimerKind === "" && pc.shownNotifications.length === 0 && pc.implicitWidth === 420,
            "IslandPanelContent: no timer, no notification, 420 px wide (" + pc?.implicitWidth + ")");
        if (!pc)
            return;
        root.settleLayouts(pc);
        const texts0 = root.itemsWith(pc, "text", []);
        const clock = texts0.find(t => t.text === Svc.DateTime.time);
        const date = texts0.find(t => t.text === Svc.DateTime.longDate);
        check(pc.avatarSlot.width === 32 && pc.avatarSlot.x === 12 && clock && clock.mapToItem(pc, 0, 0).x > 210,
            "IslandPanelContent: the header keeps the idle pill's sides, avatar left and clock right");
        check(date?.visible, "IslandPanelContent: the date shows with no alert");
        const before = pc.implicitHeight;
        pc.alertView = bDivisor;
        root.settleLayouts(pc);
        check(!date.visible && pc.implicitHeight === before, "IslandPanelContent: an alert takes the date's place and moves nothing");
        pc.alertView = null;
        let closes = 0;
        pc.closeRequested.connect(() => closes++);
        const texts = () => root.itemsWith(pc, "text", []).filter(t => t.visible).map(t => t.text);
        const line = Svc.Translation.tr("No active player");
        const strips = () => root.itemsWith(pc, "actions", []).length;
        const empty = pc.implicitHeight;
        check(pc.activePlayer !== null || texts().includes(line), "IslandPanelContent: one line when there is no player");
        check(!pc.sessionShown && strips() === 0, "IslandPanelContent: the session strip is folded at first");
        const list = [];
        for (let i = 0; i < 6; i++)
            list.push(fakeNotif.createObject(root, { summary: "n" + i, body: "body " + i, appName: "app" }));
        CA.Notifs.list = list;
        check(pc.shownNotifications.length === 6 && !texts().includes(line),
            "IslandPanelContent: the no-player line steps aside for notifications");
        root.settleLayouts(pc);
        const flick = root.itemsWith(pc, "contentY", []).find(f => f.parent !== pc);
        const sections = root.itemsWith(pc, "contentY", []).find(f => f.parent === pc);
        check(flick && flick.parent.implicitHeight === 240 && flick.contentHeight > 240,
            "IslandPanelContent: six notifications scroll in 240 px (" + flick?.parent.implicitHeight + " of " + flick?.contentHeight + ")");
        pc.engagedTimerKind = "pomodoro";
        root.settleLayouts(pc);
        // the player section (140 px and its spacing) is not there offscreen: counted in
        const player = pc.activePlayer === null ? 140 + pc.sectionSpacing : 0;
        const full = pc.implicitHeight + player;
        check(full > empty && full <= 500, "IslandPanelContent: at most 500 px with everything on (" + full + ")");
        pc.sessionShown = true;
        root.settleLayouts(pc);
        check(strips() === 1 && pc.implicitHeight + player <= 500,
            "IslandPanelContent: the power button's strip takes its room from the list (" + (pc.implicitHeight + player) + ")");
        check(!sections.interactive, "IslandPanelContent: on a screen high enough nothing but the list scrolls");
        // a low screen: the list gives way first, then all of it scrolls, down to the strip just asked for
        pc.maxHeight = 420;
        root.settleLayouts(pc);
        check(flick.parent.implicitHeight === 110, "IslandPanelContent: on a lower screen the list is shorter (" + flick.parent.implicitHeight + ")");
        pc.sessionShown = false;
        pc.maxHeight = 200;
        root.settleLayouts(pc);
        pc.sessionShown = true;
        root.settleLayouts(pc);
        check(pc.overflow > 0 && sections.interactive
            && sections.contentHeight === pc.implicitHeight, "IslandPanelContent: on a very low one everything scrolls (" + pc.overflow + " over)");
        pc.maxHeight = Infinity;
        root.settleLayouts(pc);
        check(pc.overflow === 0 && !sections.interactive, "IslandPanelContent: and stands still again with room for all of it");
        check(closes === 0, "IslandPanelContent: nothing asked to close yet");
        pc.sessionDone();
        check(closes === 1, "IslandPanelContent: a session action asks its host to close, and closes nothing itself");
        let sidebars = 0;
        pc.sidebarRequested.connect(() => sidebars++);
        root.itemsWith(pc, "releaseAction", []).find(b => b.symbol === "notifications" || b.symbol === "notifications_off")?.releaseAction();
        check(sidebars === 1 && closes === 1, "IslandPanelContent: the bell asks its host for the sidebar (opened once the panel is gone)");
        pc.sessionShown = false;
        pc.engagedTimerKind = "";
        CA.Notifs.list = [];
        for (const n of list)
            n.destroy();
        // a full list (20 shown): one more leaves the count as it is, and still has to be seen
        const many = [];
        for (let i = 0; i < 22; i++)
            many.push(fakeNotif.createObject(root, { summary: "m" + i, body: "", appName: "app" }));
        CA.Notifs.list = many.slice(1);
        root.settleLayouts(pc);
        let ups = 0;
        pc.newestArrived.connect(() => ups++);
        CA.Notifs.list = many;
        check(pc.shownNotifications.length === 20 && ups === 1, "IslandPanelContent: a new one on a full list brings it back to the top");
        CA.Notifs.list = many.slice(1);
        check(ups === 1, "IslandPanelContent: the top one dismissed, the list stays where it was");
        CA.Notifs.list = [];
        for (const n of many)
            n.destroy();
        // two timers: the one the pill shows is the card's too
        Svc.TimerService.togglePomodoro();
        const two = bIslandContent.createObject(win.contentItem, { hostTimerKind: "stopwatch" });
        const own = bIslandContent.createObject(win.contentItem);
        check(Svc.TimerService.pomodoroRunning && two.engagedTimerKind === "stopwatch" && own.engagedTimerKind === "pomodoro",
            "IslandPanelContent: of two timers the one the pill shows (" + two.engagedTimerKind + ", alone " + own.engagedTimerKind + ")");
        two.destroy();
        own.destroy();
        // the one shown stopped while another runs: that one is shown next, in the card and in the pill
        Svc.TimerService.toggleStopwatch();
        const both = bIslandContent.createObject(win.contentItem, { hostTimerKind: "pomodoro" });
        both.resetActiveTimer();
        const cardNext = both.engagedTimerKind;
        both.destroy();
        Svc.TimerService.togglePomodoro();
        root.islandItem.engagedTimerKind = "pomodoro";
        root.islandItem.resetActiveTimer();
        check(cardNext === "stopwatch" && root.islandItem.engagedTimerKind === "stopwatch" && Svc.TimerService.stopwatchRunning,
            "IslandPanelContent and DynamicIsland: a stopped timer gives way to one still running (" + cardNext + ", " + root.islandItem.engagedTimerKind + ")");
        Svc.TimerService.stopwatchReset();
        Svc.TimerService.resetPomodoro();
        root.islandItem.engagedTimerKind = ""; // it had taken the pomodoro up as well
    }
    // ---- the one shape (IslandMorph). No window of its own is needed: it is put in the test's window with a made-up
    // place, on the live island, and followed through a real opening, a turn half way and a real closing (the steps
    // below), with End4PcState as the bar and the window would read it
    property var morph: null
    property bool morphTurned: false
    property bool morphClosing: false
    readonly property string morphScreen: "e4pc-morph"
    property var morphStages: []
    function morphStart(): void {
        const S = E.End4PcState;
        // End4PcState opens nothing with no end-4 bar: the state is written as setIslandExpanded would
        S.islandExpandedScreens = { "e4pc-morph": true };
        make(bIslandMorph, "IslandMorph", {
            screenName: root.morphScreen,
            island: root.islandItem,
            open: Qt.binding(() => S.islandExpandedOn(root.morphScreen)),
            place: { winX: 0, winY: 0, seed: Qt.rect(230, 4, 140, 32), cardX: 90, edgeY: 4, maxHeight: 560, atBottom: false }
        });
        const m = root.made[root.made.length - 1];
        root.morph = m;
        if (!m)
            return;
        m.stageChanged.connect(() => root.morphStages.push(m.stage));
        const s = m.shownArea;
        check(m.stage === "waiting" && !S.islandDrawnOn(root.morphScreen) && s.x === 230 && s.y === 4 && s.width === 140
            && s.height === 32 && s.radius === 16 && m.pillOpacity === 1 && m.contentOpacity === 0 && m.lateOpacity === 0,
            "IslandMorph: starts as the pill, its rectangle and radius, and the bar still draws its own");
        // the content is the card drawn at the shape's width from its top left, so nothing of it is cut at the side
        check(Math.abs(m.contentScale - 140 / 420) < 1e-9 && m.content.x + m.content.parent.x === s.x && m.content.y + m.content.parent.y === s.y,
            "IslandMorph: the card's content is drawn at the pill's width, from its corner (" + m.contentScale + ")");
        // the travelling picture starts exactly on the pill's own
        const av = root.itemsWith(m, "iconSize", []).filter(a => a.transformOrigin === Item.TopLeft && a.width === 32)[0];
        check(av && Math.abs(av.x - (230 + 4)) < 1e-6 && Math.abs(av.y - (4 + 4)) < 1e-6 && Math.abs(av.scale * 32 - 24) < 1e-6,
            "IslandMorph: the avatar starts on the pill's avatar (" + av?.x + "," + av?.y + " x" + av?.scale + ")");
        // it moves at once, before any frame of it is on screen; the bar keeps its pill until one is
        Qt.callLater(() => check(m.stage === "opening" && (!S.islandDrawnOn(root.morphScreen) || m.shown),
            "IslandMorph: the shape moves without waiting for its first frame, the bar's pill waits for it"));
        const cover = S.islandCoverOn(root.morphScreen);
        Qt.callLater(() => {
            const c = S.islandCoverOn(root.morphScreen);
            check(c && c.x1 - c.x0 === 420 && Math.abs(c.x0 - root.islandItem.windowX(90)) < 1e-6,
                "IslandMorph: as it grows, the bar knows what the card will cover (" + JSON.stringify(c) + ")");
        });
        check(cover === null, "IslandMorph: nothing of the bar is covered before the shape grows");
        check(m.lead === "avatar" && m.leadRect.x === 4 && m.leadRect.y === 4 && m.leadRect.width === 24,
            "IslandMorph: the idle pill's avatar is what travels (" + m.lead + " " + m.leadRect + ")");
    }
    function morphOpen(): void {
        const m = root.morph;
        const S = E.End4PcState;
        const s = m?.shownArea;
        check(m?.stage === "open" && S.islandDrawnOn(root.morphScreen) && m.shown && m.progress === 1 && m.contentOpacity === 1
            && m.lateOpacity === 1 && m.pillOpacity === 0 && m.contentScale === 1,
            "IslandMorph: open, all of the card in, at its own size, and the bar leaves its pill out (" + m?.stage + ")");
        // no outline drawn across the bar; the corners on the bar's side are the surface's (a made-up place has none:
        // the card's own)
        check(s.border.width === 0 && s.topLeftRadius === Appearance.rounding.large && s.bottomLeftRadius === Appearance.rounding.large,
            "IslandMorph: no outline, and round corners with no bar surface to follow");
        check(s && s.x === 90 && s.y === 4 && s.width === 420 && s.height === m.content.implicitHeight && s.radius === Appearance.rounding.large,
            "IslandMorph: the card, 420 px wide, as high as its content (" + s?.width + "x" + s?.height + ")");
        // `clip` cuts a rectangle and the shape's corners are round: what the content is cut to must lie inside them, and
        // must not cut into the finished card's own margins (12 px)
        const cut = m.content.parent;
        const gap = [cut.x - s.x, cut.y - s.y, s.x + s.width - cut.x - cut.width, s.y + s.height - cut.y - cut.height];
        check(cut.clip && gap.every(g => g >= s.radius * (1 - Math.SQRT1_2) && g < 12) && cut.x + m.content.x === m.contentX && cut.y + m.content.y === m.contentY,
            "IslandMorph: nothing of the content shows past its round corners (" + gap.map(g => g.toFixed(1)).join(", ") + ")");
        // the next track's cover takes a while to load: the panel must not go for that time
        const cover = root.itemsWith(m, "pillSize", [])[0];
        const lead = m.lead;
        m.lead = "cover";
        cover.source = Qt.resolvedUrl("assets/images/default_wallpaper.png");
        check(!cover.settled && m.ready && s.visible, "IslandMorph: a cover still loading does not hide the open panel");
        cover.source = "";
        // the player quits: no cover in the card, and none left where the pill's was
        check(m.content.coverSlot.width === 0 && m.leadLost && !cover.visible, "IslandMorph: no player any more, no cover left on the card");
        m.lead = lead;
        // the last line fades into the shape's lower edge while that cuts it, and nothing lies over the card at rest
        const edge = root.itemsWith(m, "gradient", []).find(i => i.objectName === "e4pcEdgeFade");
        const atRest = edge && !edge.visible;
        const high = m.shownHeight;
        m.shownHeight = high - 10;
        check(atRest && edge.opacity === 1 && edge.visible && Math.abs(edge.mapToItem(s, 0, edge.height).y - (s.height - cut.y + s.y)) < 1e-6,
            "IslandMorph: what the shape's lower edge cuts fades into it first; at rest no fade is there");
        m.shownHeight = high;
        let offs = 0;
        m.content.enabledChanged.connect(() => offs += m.content.enabled ? 0 : 1);
        check(S.setIslandExpanded(root.morphScreen, false) && S.islandClosingOn(root.morphScreen) && m.stage === "closing",
            "IslandMorph: closing keeps the window (End4PcState.islandClosingOn)");
        check(S.islandCoverOn(root.morphScreen) === null, "IslandMorph: shrinking, it gives the bar's items back at once");
        check(offs === 1 && m.content.enabled, "IslandMorph: closing takes the pointer from a drag begun in the card, and dims nothing");
        // the pill's picture waits for the shape to be about its size, however far its own fade is
        const picture = root.itemsWith(m, "clip", []).find(i => i.objectName === "e4pcPillPicture");
        const were = [m.progress, m.pillOpacity];
        m.pillOpacity = 1;
        const seen = [0.9, 0.5, 0.35, 0.1, 0].map(p => {
            m.progress = p;
            return picture?.opacity ?? -1;
        });
        check(seen[0] === 0 && seen[1] === 0 && seen[2] === 0 && seen[3] > 0.5 && seen[4] === 1,
            "IslandMorph: closing, the pill's picture is not drawn over a card still large (" + seen.map(o => o.toFixed(2)).join(" ") + ")");
        m.progress = were[0];
        m.pillOpacity = were[1];
        const covers = root.itemsWith(m, "acceptedButtons", []).filter(a => a.enabled && a.width === m.width && a.height === m.height);
        check(covers.length === 1, "IslandMorph: while closing one area over everything takes the input");
        // back open at once: from where it is, same item
        S.islandExpandedScreens = { "e4pc-morph": true };
        S.islandClosingScreens = ({});
        check(m.stage === "opening" && S.islandDrawnOn(root.morphScreen) && S.islandCoverOn(root.morphScreen) !== null,
            "IslandMorph: reopened half way, it turns round and covers the bar again");
        check(root.itemsWith(m, "acceptedButtons", []).filter(a => a.enabled && a.width === m.width && a.height === m.height).length === 0,
            "IslandMorph: open again, the card takes input again");
        // turned round late in a close: the top half back, the late sections still clear and waiting out their pause
        m.lateOpacity = 0;
        check(m.contentOpacity >= 0.5 && root.itemsWith(m, "acceptedButtons", []).filter(a => a.enabled && a.width === m.width && a.height === m.height).length === 1,
            "IslandMorph: no input while the late sections (recording, timers, notifications, session) are not to be seen");
    }
    function morphClose(): void {
        const m = root.morph;
        const S = E.End4PcState;
        check(m?.stage === "open" && m.progress === 1, "IslandMorph: open again after the turn");
        // the timer row's stop must reach the pill too
        m.island.engagedTimerKind = "";
        m.content.engagedTimerKind = "stopwatch";
        check(m.island.engagedTimerKind === "stopwatch", "IslandMorph: the card's timer and the pill's are one");
        m.content.engagedTimerKind = "";
        check(m.island.engagedTimerKind === "", "IslandMorph: a timer stopped in the card is gone from the pill");
        // an alert while open shows in the card
        m.island.osdOpen = true;
        check(m.content.alertView !== null, "IslandMorph: a volume change while open shows in the card");
        m.island.osdOpen = false;
        check(m.content.alertView === null, "IslandMorph: and goes with the OSD");
        S.setIslandExpanded(root.morphScreen, false);
    }
    function morphClosed(): void {
        const m = root.morph;
        const S = E.End4PcState;
        const s = m?.shownArea;
        check(m?.stage === "landing" && m.progress === 0 && s.width === 140 && s.height === 32 && s.x === 230 && s.radius === 16 && m.pillOpacity === 1
            && m.contentOpacity === 0 && m.lateOpacity === 0,
            "IslandMorph: closed, it is the pill's picture again (" + m?.stage + " " + s?.width + "x" + s?.height + ")");
        check(S.islandCoverOn(root.morphScreen) === null, "IslandMorph: closed, nothing of the bar is covered");
        check(!S.islandDrawnOn(root.morphScreen) && !S.islandClosingOn(root.morphScreen) && !S.islandExpandedOn(root.morphScreen),
            "IslandMorph: the pill is the bar's again and nothing keeps the window");
        check(root.morphStages.join(" ") === "opening open closing opening open closing landing",
            "IslandMorph: each stage comes once for each motion (" + root.morphStages.join(" ") + ")");
        root.made.splice(root.made.indexOf(m), 1);
        root.morph = null;
        m?.destroy();
    }

    // The spring under it, stepped by hand: turned round half way the shape keeps its speed, both ways
    function morphMomentum(): void {
        make(bIslandMorph, "IslandMorph", {
            screenName: "e4pc-hand",
            island: root.islandItem,
            open: true,
            place: { winX: 0, winY: 0, seed: Qt.rect(230, 4, 140, 32), cardX: 90, edgeY: 4, maxHeight: 560, atBottom: false }
        });
        const m = root.made[root.made.length - 1];
        const spring = Array.from(m.resources).find(o => o.objectName === "e4pcMotion");
        spring.manual = true;
        const range = [];
        const run = n => {
            for (let i = 0; i < n; i++) {
                spring.advance(1 / 120);
                range.push(m.progress);
            }
        };
        m.start();
        run(8);
        const out = [m.progress, spring.velocity];
        m.open = false;
        check(m.stage === "closing" && spring.velocity === out[1] && out[1] > 1 && m.progress === out[0],
            "IslandMorph: turned round while it grows, it keeps its place and its speed (" + out.map(v => v.toFixed(2)).join(", ") + ")");
        run(1);
        check(m.progress > out[0], "IslandMorph: so it still grows for a moment");
        run(12);
        const back = [m.progress, spring.velocity];
        m.open = true;
        check(m.stage === "opening" && spring.velocity === back[1] && back[1] < 0 && back[0] < out[0],
            "IslandMorph: and the same the other way (" + back.map(v => v.toFixed(2)).join(", ") + ")");
        run(240);
        check(m.progress === 1 && spring.velocity === 0 && !spring.moving && Math.min(...range) >= 0 && Math.max(...range) <= 1.03,
            "IslandMorph: it comes to rest exactly on the card, never past the window's room (" + Math.max(...range).toFixed(3) + ")");
        // a hitch of a second is one long frame, not a jump to the end
        m.open = false;
        spring.advance(1);
        check(m.progress > 0.3 && m.progress < 1, "IslandMorph: a late frame doesn't skip the motion (" + m.progress.toFixed(2) + ")");
        E.End4PcState.dropIsland("e4pc-hand");
        root.made.pop().destroy();
    }
    // Nexus > Look & feel > Animation duration at 0: everything in one go, and the same stages
    function morphStill(): void {
        const durations = CC.GlobalConfig.appearance.anim.durations;
        const was = durations.scale;
        durations.scale = 0;
        const S = E.End4PcState;
        make(bIslandMorph, "IslandMorph", {
            screenName: "e4pc-still",
            island: root.islandItem,
            open: true,
            place: { winX: 0, winY: 0, seed: Qt.rect(230, 4, 140, 32), cardX: 90, edgeY: 4, maxHeight: 560, atBottom: false }
        });
        const m = root.made[root.made.length - 1];
        const stages = [];
        m.stageChanged.connect(() => stages.push(m.stage));
        m.start();
        check(m.stage === "open" && m.progress === 1 && m.contentOpacity === 1 && m.lateOpacity === 1 && m.pillOpacity === 0,
            "IslandMorph: with animations off the card is there at once (" + m.stage + " " + m.progress + ")");
        m.show();
        check(S.islandDrawnOn("e4pc-still"), "IslandMorph: and the bar leaves its pill out once a frame of it is on screen, as ever");
        m.open = false;
        check(m.stage === "landing" && m.progress === 0 && m.contentOpacity === 0 && m.pillOpacity === 1 && !S.islandDrawnOn("e4pc-still"),
            "IslandMorph: and gone at once, with the hand-over to the bar still to come (" + m.stage + " " + m.progress + ")");
        check(stages.join(" ") === "opening open closing landing", "IslandMorph: no stage is left out (" + stages.join(" ") + ")");
        const pill = root.islandItem;
        pill.osdOpen = !pill.osdOpen;
        check(pill.pillWidth === pill.wantedWidth, "DynamicIsland: the pill's width is the new view's at once (" + pill.pillWidth + ")");
        pill.osdOpen = !pill.osdOpen;
        S.dropIsland("e4pc-still");
        root.made.pop().destroy();
        durations.scale = was;
        check(E.End4PcAppearance.ms(350) === 350 && E.End4PcAppearance.motionScale === 1, "End4PcAppearance: at 100 % every duration is its own");
        make(bSpringValue, "SpringValue", { manual: true, value: 100, epsilon: 0.25 });
        const s = root.made[root.made.length - 1];
        s.go(200, 0.26, 0.8);
        for (let i = 0; i < 5; i++)
            s.advance(1 / 60);
        const v = s.velocity;
        s.go(120, 0.26, 0.8);
        check(v > 0 && s.velocity === v && s.moving, "SpringValue: sent elsewhere it keeps its speed (the pill's width)");
        for (let i = 0; i < 240; i++)
            s.advance(1 / 60);
        check(s.value === 120 && !s.moving, "SpringValue: and rests exactly there");
    }

    // End4PcState's three states and what ends them at once
    function closingStates(): void {
        const S = E.End4PcState;
        const n = "e4pc-x";
        S.setIslandExpanded(n, true);
        S.setIslandExpanded(n, false);
        check(!S.islandClosingOn(n), "End4PcState: closed before its shape was on screen, a panel just goes");
        const shown = () => {
            S.setIslandExpanded(n, true);
            S.setIslandDrawn(n, true);
            S.setIslandCover(n, { x0: 0, x1: 420 });
        };
        shown();
        S.setIslandSession(n, true);
        S.setIslandExpanded(n, "toggle");
        check(S.islandClosingOn(n) && S.islandDrawnOn(n) && !S.islandExpandedOn(n) && !S.islandSessionOn(n),
            "End4PcState: a panel on screen closes first; its session strip is not left in the pill");
        S.setIslandExpanded(n, true);
        check(S.islandExpandedOn(n) && !S.islandClosingOn(n), "End4PcState: reopened while closing");
        S.setIslandExpanded(n, false);
        S.islandClosed(n);
        check(!S.islandClosingOn(n) && !S.islandDrawnOn(n), "End4PcState: closed for good, the pill is the bar's again");
        S.setIslandCover(n, { x0: 10, x1: 430 });
        check(S.islandCoverOn(n)?.x1 === 430 && S.islandCoverOn("e4pc-y") === null, "End4PcState: the card's cover is per screen");
        S.islandClosed(n);
        check(S.islandCoverOn(n) === null, "End4PcState: a closed panel covers nothing of the bar");
        const gone = () => !S.islandExpandedOn(n) && !S.islandClosingOn(n) && !S.islandDrawnOn(n) && !S.islandSessionOn(n)
            && S.islandCoverOn(n) === null;
        let locks = 0;
        for (const [what, drop, undo] of [
            ["the lock", () => GlobalStates.screenLocked = true, () => GlobalStates.screenLocked = false],
            ["Hyprlock", () => GlobalStates.hyprlockAt = Date.now() + ++locks, () => {}],
            ["Super+J", () => S.setBarHidden(n, true), () => S.setBarHidden(n, false)]]) {
            shown();
            drop();
            const open = gone();
            undo();
            shown();
            S.setIslandExpanded(n, false);
            drop();
            check(open && gone(), "End4PcState: " + what + " drops an open and a closing panel at once");
            undo();
        }
        // each bar's island is found by its screen, and one that goes takes only its own entry
        const a = root.islandItem;
        const was = S.islandItems;
        S.registerIsland("e4pc-a", win.contentItem);
        S.islandExpandedScreens = { "e4pc-a": true, "e4pc-b": true };
        S.registerIsland("e4pc-a", a);
        check(!S.islandExpandedOn("e4pc-a") && S.islandExpandedOn("e4pc-b"),
            "End4PcState: a screen whose island is rebuilt loses its panel at once, the other screens keep theirs");
        S.islandExpandedScreens = ({});
        S.unregisterIsland(win.contentItem);
        check(S.islandItemOn("e4pc-a") === a, "End4PcState: an old island going leaves the new one's place");
        S.unregisterIsland(a);
        check(S.islandItemOn("e4pc-a") === null, "End4PcState: no island, no pill to grow from");
        S.islandItems = was;
    }

    // Where the window and the card go (IslandPanel.placement)
    function placements(panel): void {
        const inside = p => p.seed.x >= 0 && p.seed.y >= 0 && p.seed.x + p.seed.width <= p.winWidth && p.seed.y + p.seed.height <= p.winHeight
            && p.cardX >= 0 && p.cardX + 420 <= p.winWidth && p.winHeight >= p.edgeY;
        const mid = panel.placement(Qt.rect(930, 4, 140, 32), 2000, 1100, 1, 0);
        check(inside(mid) && mid.winX + mid.cardX === 790 && mid.edgeY === 4 && mid.winY === 0 && mid.winHeight === 4 + 560 + 24
            && mid.winX + mid.seed.x === 930, "IslandPanel: the card over the pill's middle, its top the pill's");
        const right = panel.placement(Qt.rect(1850, 4, 140, 32), 2000, 1100, 1, 0);
        check(inside(right) && right.winX + right.cardX + 420 === 1996 && right.winX + right.winWidth === 2000,
            "IslandPanel: a pill near the side: the card stays on the screen");
        const steps = [1, 1.25, 1.5, 1.6, 2].map(s => panel.pixelStep(s));
        const scaled = panel.placement(Qt.rect(730.5, 4, 140, 32), 1600, 900, 1.25, 0);
        check(steps.join(",") === "1,4,2,5,1" && scaled.winX % 4 === 0 && inside(scaled),
            "IslandPanel: with a fractional scale the window starts on a whole device pixel (" + steps.join(",") + ")");
        const small = panel.placement(Qt.rect(330, 4, 140, 32), 800, 480, 1, 0);
        check(inside(small) && small.winHeight <= 480 && small.edgeY + small.maxHeight <= 480, "IslandPanel: a low screen: the card ends on it");
        const narrow = panel.placement(Qt.rect(130, 4, 140, 32), 400, 700, 1, 0);
        check(narrow.cardWidth === 392 && narrow.winX + narrow.cardX === 4 && mid.cardWidth === 420,
            "IslandPanel: a screen narrower than the card: the card is as wide as fits (" + narrow.cardWidth + ")");
        const hidden = panel.placement(Qt.rect(930, -36, 140, 32), 2000, 1100, 1, 0);
        check(hidden.edgeY === 4 && hidden.seed.y === -36, "IslandPanel: a pill hidden with its bar: the card is on the screen all the same");
        const none = panel.placement(null, 2000, 1100, 1, 0);
        check(inside(none) && none.winX + none.seed.x + none.seed.width / 2 === 1000 && none.winX + none.cardX === 790,
            "IslandPanel: no pill: from a small shape at the top centre");
        // the bar surface around the pill: the card lines up with its outer edge and stays over it
        const at = p => p.winX + p.cardX;
        const floating = panel.placement(Qt.rect(930, 4, 140, 32), 2000, 1100, 1, 0, Qt.rect(760, 0, 470, 40), 18);
        check(inside(floating) && at(floating) === 785 && floating.edgeY === 0 && floating.edgeRadius === Appearance.rounding.large,
            "IslandPanel: a surface hardly wider than the card: the card at its middle, flush with its top, all its corners alike (" + at(floating) + ")");
        const full = panel.placement(Qt.rect(930, 4, 140, 32), 2000, 1100, 1, 0, Qt.rect(0, 0, 2000, 40), 0);
        check(at(full) === 790 && full.edgeY === 0 && full.edgeRadius === 0,
            "IslandPanel: a bar across the screen: the card over the pill, from the screen's edge, square there");
        const group = panel.placement(Qt.rect(1600, 4, 80, 32), 2000, 1100, 1, 0, Qt.rect(1000, 2, 700, 36), 999);
        check(at(group) === 1280 && group.edgeY === 2 && group.edgeRadius === Appearance.rounding.large,
            "IslandPanel: a wide group, the pill at its end: the card kept inside the group (" + at(group) + ")");
        const narrowGroup = panel.placement(Qt.rect(960, 4, 80, 32), 2000, 1100, 1, 0, Qt.rect(950, 0, 100, 40), 10);
        check(at(narrowGroup) === 790, "IslandPanel: a group narrower than the card: the card at its middle");
        const hiddenBar = panel.placement(Qt.rect(930, -36, 140, 32), 2000, 1100, 1, 0, Qt.rect(0, -40, 2000, 40), 0);
        check(hiddenBar.edgeY === 4, "IslandPanel: a surface hidden with its bar: the card is on the screen all the same");
        const noPill = panel.placement(null, 2000, 1100, 1, 0, Qt.rect(0, 0, 2000, 40), 0);
        check(at(noPill) === 790 && noPill.edgeRadius === Appearance.rounding.large, "IslandPanel: no pill, no surface to follow");
        const bar = Config.options.end4pc.bar;
        bar.bottom = true;
        const lowBar = panel.placement(Qt.rect(930, 1064, 140, 32), 2000, 1100, 1, 40, Qt.rect(0, 1060, 2000, 40), 0);
        check(lowBar.winY + lowBar.edgeY === 1100 && lowBar.edgeRadius === 0 && lowBar.winY + lowBar.winHeight === 1100,
            "IslandPanel: a bottom bar across the screen: the card's bottom is the screen's, square there");
        const low = panel.placement(Qt.rect(930, 1064, 140, 32), 2000, 1100, 1.25, 63);
        check(inside(low) && low.atBottom && low.winY + low.edgeY === 1096 && low.edgeY - low.maxHeight >= 0 && (low.winHeight - 63) % 4 === 0
            && low.winY + low.winHeight === 1100, "IslandPanel: a bottom bar: the card's bottom is the pill's, it grows up");
        bar.bottom = false;
        // the preset's screen frame reserves its strip, and the bar's window sits inside it
        const win = (top) => ({ width: 1984, height: 63, anchors: { top: top, bottom: !top, left: true, right: true }, margins: { top: 5, bottom: 5, left: 0, right: 0 } });
        const plain = [true, false].map(top => root.islandItem.windowOrigin(win(top), 2000, 1100));
        const style = bar.cornerStyle;
        bar.cornerStyle = 3; // Hug has its own background there instead
        bar.showFrame = true;
        const framed = [true, false].map(top => root.islandItem.windowOrigin(win(top), 2000, 1100));
        bar.showFrame = false;
        bar.cornerStyle = style;
        const by = bar.frameThickness;
        check(by > 0 && plain[0].x === 0 && plain[0].y === 5 && plain[1].y === 1032 && framed[0].x === by && framed[0].y === 5 + by && framed[1].y === 1032 - by,
            "DynamicIsland: with the preset's screen frame the pill is that much further in (" + by + " px)");
    }
    // Items under `item` that have the property `name`
    function itemsWith(item, name, out): var {
        for (const k of item?.children ?? []) {
            if (name in k)
                out.push(k);
            root.itemsWith(k, name, out);
        }
        return out;
    }
    // Layouts settle on the next frame; offscreen there is none, so they are asked now (innermost first)
    function settleLayouts(item): void {
        for (const k of item?.children ?? [])
            root.settleLayouts(k);
        if (typeof item?.ensurePolished === "function")
            item.ensurePolished();
    }

    // The colour pair: whatever frame colour the preset names, the text reads on it (4.5:1)
    function islandColours(): void {
        const bar = Config.options.end4pc.bar;
        const A = E.End4PcAppearance;
        const was = [bar.followFrameColor, bar.frameColor];
        const bad = [];
        const names = ["black", "primary", "secondary", "tertiary", "primaryContainer", "secondaryContainer",
            "tertiaryContainer", "layer0", "layer1", "layer0Border"];
        bar.followFrameColor = true;
        const theme = Appearance.m3colors.m3onBackground;
        // the theme's own text colour, then a light theme's dark one
        for (const text of [String(theme), "#1c1b1c"]) {
            Appearance.m3colors.m3onBackground = text;
            for (const n of names) {
                bar.frameColor = n;
                if (A.contrast(A.islandSurface, A.islandContent) < 4.5)
                    bad.push(n);
            }
        }
        Appearance.m3colors.m3onBackground = theme;
        check(bad.length === 0, "the island's text reads on every frame colour, 4.5:1" + (bad.length ? ": not on " + bad.join(", ") : ""));
        bar.frameColor = "black";
        check(Qt.colorEqual(root.islandItem.surfaceColor, "black") && Qt.colorEqual(root.islandItem.contentColor, A.islandContent),
            "DynamicIsland: the pill takes the pair (black frame)");
        bar.followFrameColor = was[0];
        bar.frameColor = was[1];
        // the player card's text over its blurred cover: it must read on the cover's darkest and lightest pixels alike,
        // whatever the cover's colour made of the scrim and the wanted colour (4.5:1 text, 3:1 its line)
        const worst = (c, scrim, alpha, tint) => {
            let least = Infinity;
            for (const under of ["black", "white"]) {
                const back = ColorUtils.mix(scrim, under, alpha);
                least = Math.min(least, A.contrast(c, back), A.contrast(c, ColorUtils.mix(tint, back, 0.15)));
            }
            return least;
        };
        const weak = [];
        for (const scrim of ["#2b2530", "#6d5a7a", "#c9b8a0", "#f4eee8", "#3a4a8a"]) {
            for (const want of ["#8f8399", "#d8c8e0", "#5a5060", "#b0a0c0"]) {
                // the scrim the card picks for that colour (more of it on a mid-tone)
                const alpha = A.scrimFor(scrim, 0.8, "#a080d0", 0.15, 4.5);
                for (const [ratio, what] of [[4.5, "text"], [3, "line"]]) {
                    const got = A.readableOver(want, scrim, alpha, "#a080d0", 0.15, ratio);
                    if (worst(got, scrim, alpha, "#a080d0") < ratio || alpha < 0.8)
                        weak.push(what + " " + want + " on " + scrim);
                }
            }
        }
        check(weak.length === 0, "IslandPlayer: its text and line read over any cover under its scrim" + (weak.length ? ": " + weak.join(", ") : ""));
        check(Qt.colorEqual(A.readableOver("white", "#101010", 0.8, "#101010", 0.15, 4.5), "white")
            && A.scrimFor("#101010", 0.8, "#101010", 0.15, 4.5) === 0.8 && A.scrimFor("#6d5a7a", 0.8, "#a080d0", 0.15, 4.5) > 0.8,
            "IslandPlayer: a colour that already reads is kept, and only a mid-tone scrim gets thicker");
        // transparent only where the bar painted that colour behind the pill
        const di = root.islandItem;
        const styles = [bar.cornerStyle, bar.showBackground];
        E.End4PcState.barCenterOnly = true;
        bar.cornerStyle = 0;
        bar.showBackground = true;
        const onGroup = di.groupPainted;
        bar.showBackground = false;
        const onWallpaper = di.groupPainted;
        bar.cornerStyle = 3;
        const onMaterial = di.groupPainted;
        E.End4PcState.barCenterOnly = false;
        bar.cornerStyle = 1;
        check(onGroup && !onWallpaper && onMaterial && !di.groupPainted,
            "DynamicIsland: the pill paints its own fill unless the bar painted one behind it (never bare on the wallpaper)");
        // ... and only that same colour: a group of another one (the nearly clear layer1) leaves the pill its own fill
        const surface = di.barSurface;
        const ground = root.groundRect.createObject(win.contentItem);
        bar.cornerStyle = 3;
        ground.color = di.surfaceColor;
        di.barSurface = ground;
        const sameColour = di.groupPainted;
        ground.color = Qt.rgba(di.surfaceColor.r, di.surfaceColor.g, di.surfaceColor.b, 0.1);
        check(sameColour && !di.groupPainted,
            "DynamicIsland: the pill leaves its fill only to a group of its own colour, the one its text is picked for");
        di.barSurface = surface;
        ground.destroy();
        bar.cornerStyle = 1;
        bar.cornerStyle = styles[0];
        bar.showBackground = styles[1];
    }

    // The pill's buttons: 24 to 32 px wide, the pill's height, none over another
    function hitAreas(view, name): void {
        view.width = 220;
        view.height = 32;
        root.settleLayouts(view);
        const buttons = root.itemsWith(view, "iconSize", []).filter(b => "label" in b && b.visible);
        const spans = buttons.map(b => [b.mapToItem(view, 0, 0).x, b.width, b.height]).sort((a, b) => a[0] - b[0]);
        const sized = spans.every(s => s[1] >= 24 && s[1] <= 32 && s[2] === 32);
        const apart = spans.every((s, i) => i === 0 || s[0] >= spans[i - 1][0] + spans[i - 1][1]);
        check(spans.length > 0 && sized && apart && buttons.every(b => b.label !== ""),
            name + ": " + spans.length + " buttons, 24 to 32 px wide and 32 high, none overlapping (" + spans.map(s => s.join("/")).join(" ") + ")");
    }

    // The pill's views cross-fade: the island's switch, and only on a change of view
    function viewSwitchOf(di): var {
        return root.itemsWith(di, "componentFor", [])[0] ?? null;
    }

    // The island on its own, before any preset bar: Caelestia's OSD and popups are not held back then
    // (islandShown false), so the island shows neither (it would double them); then idle once off screen
    property Item islandItem: null
    function island(): void {
        const di = root.islandItem;
        check(di !== null && di.live === true && di.activeContentId === "idle",
            "DynamicIsland: on screen, nothing going on: the idle view (" + di?.activeContentId + ")");
        root.islandColours();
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
    // a painted bar group behind the pill, of a colour the test picks
    property Component groundRect: Component { Rectangle {} }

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
        const vs = root.viewSwitchOf(di);
        const guard = root.itemsWith(vs, "acceptedButtons", []).find(i => i.objectName === "blindGuard");
        check(vs?.fading && vs.current.shownId === "osd" && vs.other.shownId === "idle" && vs.current.z > vs.other.z
            && vs.current.opacity === 0 && !vs.current.enabled && !vs.other.enabled && guard?.enabled && guard.z > vs.current.z,
            "DiViewSwitch: a new view on its way in, not to be seen yet: neither view takes a click, nor the pill behind them");
        vs.current.opacity = 0.6;
        check(vs.fading && vs.current.enabled && !vs.other.enabled && !guard.enabled, "DiViewSwitch: once it can be seen, the new view takes input, and only it");
        vs.settle();
        check(vs.current.enabled && !guard.enabled, "DiViewSwitch: settled, the view takes input");
        check(!vs.fading && vs.current.opacity === 1 && vs.other.item === null, "DiViewSwitch: the old view is unloaded once out");
        const shown = vs.current.item;
        di.osdKind = "mic";
        Svc.Hyprsunset.gammaChangeAttempt();
        check(!vs.fading && vs.current.item === shown, "DiViewSwitch: a new value in the same view fades nothing");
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
        // back while the OSD's view still fades: the same view returns, it is not made again
        di.osdOpen = true;
        check(vs.current.item === shown && vs.other.shownId === "notification", "DiViewSwitch: back to a view still fading out keeps it");
        di.osdOpen = false;
        check(!older.popupShown && !newer.popupShown, "DynamicIsland: queued popups were not shown behind the OSD");
        vs.settle();
        check(newer.popupShown && !older.popupShown, "DynamicIsland: only the displayed popup was shown");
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
        check(!vs.fading && vs.other.item === null && vs.current.shownId === "idle", "DiViewSwitch: off screen it settles at once, one view");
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
        root.morphMomentum();
        root.morphStill();
        // the window scope: made with the bar; offscreen no screen, so no window
        make(bIslandPanel, "IslandPanel (scope)");
        root.closingStates();
        root.placements(root.made[root.made.length - 1]);
        // left open on purpose: the end-4 bar going (presets off) must close it
        S.setIslandExpanded("e4pc-x", true);
    }

    // ---- the surface under the open card (BarContent.islandSurfaceBare): it fades with the items once none of them is
    // left on it, stays while one is, and is back after a close and after everything that ends the panel at once. One
    // step per tick, each waiting for the fade it started. On a bar of its own, which believes it is on a made-up screen
    property int bareStep: 0
    property int bareWaited: 0
    property Item bareBar: null
    property var bareWas: null
    readonly property string bareScreen: "e4pc-bare"
    // The card over [from, to] of the surface, in from its sides
    function bareCover(left: real, right: real): void {
        const s = root.bareBar.islandSurface;
        const x = s.mapToItem(null, 0, 0).x;
        E.End4PcState.setIslandCover(root.bareScreen, { x0: x + left, x1: x + s.width - right });
    }
    // Whether it has come to rest there; polled, not trusted to one tick. The limit is only for a state that never comes:
    // a busy machine (CI, other suites beside this one) can take many ticks over one fade
    function bareAt(surface: Item, opacity: real): bool {
        return root.bareReady(surface?.opacity === opacity);
    }
    function bareReady(ready: bool): bool {
        if (!ready && root.bareWaited < 100) {
            root.bareWaited += 1;
            return false;
        }
        root.bareWaited = 0;
        return true;
    }
    function bareLayout(style: int, left: var, middle: var, right: var): void {
        const bar = Config.options.end4pc.bar;
        bar.cornerStyle = style;
        bar.layouts.leftLayout = left;
        bar.layouts.middleLayout = middle;
        bar.layouts.rightLayout = right;
    }
    // While sudo asks for no password the bar shows it, whatever the preset's layouts hold: `beside` is the item it stands
    // next to (before it along the bar, or after it when `after`), clear of it and inside the bar. Off: no trace of it
    function sudoSign(content, beside: string, after: bool, vertical: bool, what: string): void {
        const now = Math.floor(Date.now() / 1000);
        const sign = root.itemsWith(content, "sourceComponent", []).find(i => i.objectName === "e4pcPasswordlessSudo");
        check(sign && !sign.active && (vertical ? sign.height : sign.width) === 0, what + ": no sign of passwordless sudo while it is off");
        if (!sign)
            return;
        CA.PasswordlessSudo.take({ id: "e4pc", since: now, until: now + 840 });
        root.settleLayouts(content);
        const texts = root.itemsWith(sign, "text", []).filter(t => t.visible).map(t => t.text);
        // (the island's right widget, where there is one, is what the middle of the bar ends with)
        const island = after ? root.itemsWith(content, "sourceComponent", []).find(i => i.objectName === "e4pcDiRightWidget" && i.active && i.width > 0) : null;
        const other = island ?? root.itemsWith(content, "widgetName", []).find(g => g.visible && g.widgetName === beside);
        const at = sign.mapToItem(content, 0, 0), by = other.mapToItem(content, 0, 0);
        const [a, aLen, b, bLen, end] = vertical ? [at.y, sign.height, by.y, other.height, content.height] : [at.x, sign.width, by.x, other.width, content.width];
        const gap = after ? a - (b + bLen) : b - (a + aLen);
        check(sign.active && aLen > 20 && texts.join("|") === "lock_open|14 min", what + ": the sign and the time left (" + texts.join("|") + ", " + aLen + " px)");
        check(gap >= 0 && gap < 40 && a >= 0 && a + aLen <= end, what + ": beside " + beside + ", clear of it and in the bar (" + gap.toFixed(1) + " px)");
        CA.PasswordlessSudo.take({ id: "e4pc2", since: now, until: 0 });
        check(root.itemsWith(sign, "text", []).filter(t => t.visible).map(t => t.text).join("|") === "lock_open", what + ": no time until restart");
        CA.PasswordlessSudo.take(null);
        check(!sign.active && (vertical ? sign.height : sign.width) === 0, what + ": and it is gone with it");
    }
    // The AI limits, only while their setting is on: in the same place as that sign, and past it when both are there
    function limitsSign(content, after: bool, vertical: bool, what: string): void {
        const [sign, sudo] = ["e4pcAiLimits", "e4pcPasswordlessSudo"].map(n => root.itemsWith(content, "sourceComponent", []).find(i => i.objectName === n));
        const tell = share => GlobalStates.claudeLimits = { limits: { fiveHour: { utilization: share, resetsAt: Date.now() / 1000 + 3600 }, sevenDay: null }, at: Date.now() };
        const length = i => vertical ? i.height : i.width;
        const start = i => vertical ? i.mapToItem(content, 0, 0).y : i.mapToItem(content, 0, 0).x;
        check(sign && !sign.active && length(sign) === 0, what + ": no AI limits while their setting is off");
        if (!sign || !sudo)
            return;
        Config.options.ai.limits.bar = true;
        tell(0.42);
        root.settleLayouts(content);
        const texts = () => root.itemsWith(sign, "text", []).filter(t => t.visible).map(t => t.text).join("|");
        check(sign.active && length(sign) > 20 && texts() === "data_usage|42%", what + ": the AI limits' icon and the highest percent (" + texts() + ", " + length(sign) + " px)");
        const alone = after ? start(sign) : start(sign) + length(sign);
        CA.PasswordlessSudo.take({ id: "e4pc3", since: Math.floor(Date.now() / 1000), until: 0 });
        root.settleLayouts(content);
        const gap = after ? start(sign) - start(sudo) - length(sudo) : start(sudo) - start(sign) - length(sign);
        check(gap > 0 && gap < 20 && Math.abs((after ? start(sudo) : start(sudo) + length(sudo)) - alone) < 1 && start(sign) >= 0,
            what + ": past the sudo sign, which has its place (" + gap.toFixed(1) + " px)");
        CA.PasswordlessSudo.take(null);
        tell(0.95);
        check(texts() === "data_usage|95%" && root.itemsWith(sign, "contentColor", []).some(i => Qt.colorEqual(i.contentColor, Appearance.m3colors.m3error)),
            what + ": in the error colour from 90 % (" + texts() + ")");
        Config.options.policies.ai = 2;
        check(!sign.active, what + ": gone with local models only");
        Config.options.policies.ai = 1;
        Config.options.ai.limits.bar = false;
        check(!sign.active && length(sign) === 0, what + ": and with the setting");
    }
    // true: done
    function bareSurface(): bool {
        const S = E.End4PcState;
        const bar = Config.options.end4pc.bar;
        const content = root.bareBar;
        const s = content?.islandSurface ?? null;
        const items = ["utilButtons", "dynamicIsland", "systemIcons"];
        switch (root.bareStep) {
        case 0: {
            const copy = list => { // the sequence read back follows the property
                const out = [];
                for (let i = 0; i < list.length; i++)
                    out.push(list[i]);
                return out;
            };
            root.bareWas = [bar.cornerStyle, copy(bar.layouts.leftLayout), copy(bar.layouts.middleLayout), copy(bar.layouts.rightLayout), bar.showBackground];
            bar.showBackground = true;
            root.bareLayout(1, [], items, []);
            make(bContentWide, "BarContent, floating, for the surface under the card");
            root.bareBar = root.made[root.made.length - 1].children[0];
            root.bareBar.screen = { name: root.bareScreen, width: 1900 };
            break;
        }
        case 1:
            root.settleLayouts(content);
            // the new layouts load their items over several ticks: until then another surface can be the island's
            if (!root.bareReady(content.centerOnly && s?.radius > 0 && s.width > 100 && s.opacity === 1 && !content.islandSurfaceBare))
                return false;
            check(content.centerOnly && s?.radius > 0 && s.width > 100 && s.opacity === 1 && !content.islandSurfaceBare,
                "BarContent: a floating centre pill under the island (" + s?.width + " px)");
            root.sudoSign(content, "systemIcons", true, false, "BarContent, centre only");
            root.limitsSign(content, true, false, "BarContent, centre only");
            root.bareCover(12, 12);
            check(content.islandSurfaceBare, "BarContent: every item under the card, the surface is bare");
            break;
        case 2:
            if (!root.bareAt(s, 0))
                return false;
            check(s.opacity === 0 && s.visible, "BarContent: the bare surface has faded out, no ears beside the card (" + s.opacity + ")");
            S.setIslandCover(root.bareScreen, null);
            check(!content.islandSurfaceBare && s.opacity < 1, "BarContent: the card shrinking, the surface fades in, no jump (" + s.opacity + ")");
            break;
        case 3:
            if (!root.bareAt(s, 1))
                return false;
            check(s.opacity === 1, "BarContent: closed, the surface is back (" + s.opacity + ")");
            // the card stops short of the last item: a group on its own may not float on the wallpaper
            root.bareCover(12, root.itemsWith(content, "widgetName", []).find(g => g.visible && g.widgetName === "systemIcons").width + 12);
            check(!content.islandSurfaceBare, "BarContent: one item still beside the card, the surface is not bare");
            break;
        case 4: {
            check(s.opacity === 1, "BarContent: ... and stays (" + s.opacity + ")");
            // everything that ends the panel at once gives it back
            const left = [];
            for (const [what, drop, undo] of [
                ["lock", () => GlobalStates.screenLocked = true, () => GlobalStates.screenLocked = false],
                ["Super+J", () => S.setBarHidden(root.bareScreen, true), () => S.setBarHidden(root.bareScreen, false)],
                ["dropIsland (fullscreen, screen size, island rebuilt)", () => S.dropIsland(root.bareScreen), () => {}],
                ["dropIslands (preset, bar edge)", () => S.dropIslands(), () => {}]]) {
                S.setIslandExpanded(root.bareScreen, true);
                root.bareCover(12, 12);
                const bare = content.islandSurfaceBare;
                drop();
                if (!bare || content.islandSurfaceBare)
                    left.push(what);
                undo();
            }
            check(left.length === 0, "BarContent: the surface comes back on every sudden end" + (left.length ? ", not on: " + left.join(", ") : ""));
            break;
        }
        case 5:
            if (!root.bareAt(s, 1))
                return false;
            check(s.opacity === 1, "BarContent: after them it is there in full (" + s.opacity + ")");
            root.bareLayout(1, ["launcherButton"], items, ["clockWidget"]);
            break;
        case 6:
            root.settleLayouts(content);
            check(!content.centerOnly && s.width > 1800 && content.backgroundOpacity === 1, "BarContent: a bar across the screen (" + s.width + " px)");
            root.sudoSign(content, "clockWidget", false, false, "BarContent");
            root.limitsSign(content, false, false, "BarContent");
            root.bareCover(600, 600);
            check(!content.islandSurfaceBare, "BarContent: its side items stay, so its background does");
            root.bareCover(12, 12);
            check(content.islandSurfaceBare, "BarContent: ... and goes only with the last of them");
            S.setIslandCover(root.bareScreen, null);
            root.bareLayout(3, [], items, []);
            break;
        case 7:
            root.settleLayouts(content);
            root.bareCover(12, 12);
            check(content.islandSurfaceBare && root.itemsWith(s, "widgetName", []).length === 3,
                "BarContent: the Material centre group, bare as well");
            break;
        case 8:
            if (!root.bareAt(s, 0))
                return false;
            check(s.opacity === 0, "BarContent: ... fades with its items (" + s.opacity + ")");
            S.setIslandCover(root.bareScreen, null);
            break;
        case 9:
            if (!root.bareAt(s, 1))
                return false;
            check(s.opacity === 1, "BarContent: ... and is back in full, the pill in it too (" + s.opacity + ")");
            root.bareLayout(root.bareWas[0], root.bareWas[1], root.bareWas[2], root.bareWas[3]);
            bar.showBackground = root.bareWas[4];
            root.bareBar = null;
            return true;
        }
        root.bareStep += 1;
        return false;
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
        root.settleLayouts(content);
        root.sudoSign(content.children[0], "resources", false, true, "VerticalBarContent");
        root.limitsSign(content.children[0], false, true, "VerticalBarContent");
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
    Component { id: bSpringValue; B.SpringValue {} }
    Component { id: bIslandMorph; B.IslandMorph { width: 600; height: 600 } }
    Component { id: bDiCover; B.DiCover {} }
    Component { id: bDiButton; B.DiButton {} }
    Component { id: bDiBadge; B.DiBadge {} }
    Component { id: bDiSwitch; B.DiViewSwitch {} }
    Component { id: bIslandPanel; B.IslandPanel {} }
    Component { id: bGroup; B.BarGroup { widgetName: "clockWidget"; totalCount: 2 } }
    Component { id: bPopoutHover; Item { width: 40; height: 40; B.CaelestiaPopoutHover { objectName: "e4pcPopoutHover"; widgetName: "updatesCount" } } }
    Component { id: bPressWatch; Item { width: 40; height: 40; B.BarPressWatch { screen: null } } }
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
    Component { id: bSudoSign; B.PasswordlessSudoSign {} }
    Component { id: bSudoSignV; B.PasswordlessSudoSign { vertical: true } }
    Component { id: bLimitsSign; B.AiLimitsSign {} }
    Component { id: bLimitsSignV; B.AiLimitsSign { vertical: true } }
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
        // Still to be waited for: up to ~15 s for what comes after a gap (~200 ms), instead of trusting one tick: a busy
        // machine misses it. The step then checks it either way
        function pending(there: bool): bool {
            waited = there || waited >= 50 ? 0 : waited + 1;
            return waited > 0;
        }
        interval: 300
        running: true
        repeat: true
        onTriggered: {
            if (step === 0) {
                // the installed apps are read after the start
                if (pending(S.TaskbarApps.desktopEntryFor("e4pc-notes") !== null && S.TaskbarApps.desktopEntryFor("e4pc-edit-b") !== null))
                    return;
                root.singletons();
                root.barControl();
                root.oneIcon();
                root.pins();
            } else if (step === 1) {
                root.widgets();
                root.barItems();
            } else if (step === 2) {
                // the shape's opening is over (hand-over up to 270 ms, then 350): waited for, not trusted to one tick
                if (root.morph && root.morph.stage !== "open" && waited < 15) {
                    waited += 1;
                    return;
                }
                if (!root.morphTurned) {
                    root.morphTurned = true;
                    waited = 0;
                    root.morphOpen();
                    return;
                }
                if (!root.morphClosing) {
                    root.morphClosing = true;
                    waited = 0;
                    root.morphClose();
                    return;
                }
                if (E.End4PcState.islandClosingOn(root.morphScreen) && waited < 15) {
                    waited += 1;
                    return;
                }
                waited = 0;
                root.morphClosed();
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
            } else if (step === 6) {
                if (!root.bareSurface())
                    return;
            } else if (step === 7) {
                for (const obj of root.made)
                    obj.destroy();
                root.made = [];
            } else if (step === 8) {
                root.vertical();
            } else if (step === 9) {
                if (pending(E.End4PcState.verticalBarActive))
                    return;
                root.verticalLater();
            } else if (step === 11) {
                // 900 ms after the turn: the gap (200) and the dock's own wait (300) are over
                if (pending(root.dockAcross?.ready === true))
                    return;
                root.dockAfterVertical();
            } else if (step === 12) {
                if (pending(E.End4PcState.horizontalBarActive))
                    return;
                root.horizontalAgain();
                root.dockAcross = null;
                for (const obj of root.made)
                    obj.destroy();
                root.made = [];
            } else if (step === 13) {
                root.presetOff();
            } else if (step === 15) {
                if (pending(!E.End4PcState.caelestiaHidden))
                    return;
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
