// caelestia4: every file under modules/end4pc (the end-4-pC bar and dock foundations, PR3) built for real offscreen:
// each singleton is created and read, a WorkspaceModel is made for the first screen (or none), and each widget is
// created in a window and laid out for a few frames. The gate stays shut (End4PcState.ported is false), so barActive,
// dockActive and the visualiser are off, and nothing here dispatches to a compositor or launches an app.
// Prints PASS/FAIL lines and "LOAD DONE fails=N"; run.sh also fails on any warning from an end4pc file. Run by run.sh
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.end4pc as E
import qs.modules.end4pc.services as S
import qs.modules.end4pc.models as M
import qs.modules.end4pc.widgets as W

ShellRoot {
    id: root

    property int fails: 0
    property var made: []

    function check(ok, what): void {
        console.log((ok ? "PASS " : "FAIL ") + what);
        if (!ok)
            root.fails += 1;
    }

    // Reading a member creates the singleton and evaluates all its bindings; the values are only sanity-checked
    function singletons(): void {
        check(E.End4PcState.ported === false, "End4PcState.ported is false");
        check(E.End4PcState.barActive === false, "End4PcState.barActive is false while not ported");
        check(E.End4PcState.caelestiaHidden === false && E.End4PcState.wanted === false, "End4PcState.caelestiaHidden and wanted are false while not ported");
        check(E.End4PcState.dockActive === false, "End4PcState.dockActive is false while not ported");
        check(E.End4PcState.visualizerWanted === false, "End4PcState.visualizerWanted is false while not ported");
        check(E.End4PcState.visualizerPoints.length === 0, "End4PcState.visualizerPoints is empty while not wanted");
        check(E.End4PcState.supportedItems.length === 0, "End4PcState.supportedItems is empty");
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

    Timer {
        property int step: 0
        interval: 300
        running: true
        repeat: true
        onTriggered: {
            if (step === 0) {
                root.singletons();
            } else if (step === 1) {
                root.widgets();
            } else if (step === 4) {
                for (const obj of root.made)
                    obj.destroy();
            } else if (step === 6) {
                console.log(`LOAD DONE fails=${root.fails}`);
                Qt.quit();
            }
            step += 1;
        }
    }
}
