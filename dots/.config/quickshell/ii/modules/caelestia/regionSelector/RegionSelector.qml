pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Caelestia
import Caelestia.I18n
import qs // caelestia4: keep
import qs.modules.common as E4C // caelestia4: keep
import qs.modules.caelestia.adapters // caelestia4: Screens.real
import qs.modules.caelestia.shot // caelestia4: drawing on a screenshot in place

// caelestia4: end-4's region tools (modules/ii/regionSelector/RegionSelector.qml) with the Caelestia-styled
// RegionSelection. Same IPC target ("region") and global shortcuts (regionScreenshot/Search/Ocr/Qr/Record/RecordWithSound).
Scope {
    id: root

    property var action: RegionSelection.SnipAction.Copy
    property var selectionMode: RegionSelection.SelectionMode.RectCorners

    function dismiss(): void {
        GlobalStates.regionSelectorOpen = false;
    }

    function open(action: var, mode: var): void {
        root.action = action;
        root.selectionMode = mode;
        GlobalStates.regionSelectorOpen = true;
    }

    // caelestia4: on the selection, or on a pin. The selection's windows go when the editor is there
    function draw(request: var): void {
        if (editor.open(request))
            return;
        Toaster.toast(Tr.tr("Another drawing is still open"), Tr.tr("Finish or close it first"), "draw");
        root.dismiss();
    }

    function screenshot(): void {
        open(RegionSelection.SnipAction.Copy, RegionSelection.SelectionMode.RectCorners);
    }

    function search(): void {
        open(RegionSelection.SnipAction.Search, E4C.Config.options.search.imageSearch.useCircleSelection ? RegionSelection.SelectionMode.Circle : RegionSelection.SelectionMode.RectCorners);
    }

    function ocr(): void {
        open(RegionSelection.SnipAction.CharRecognition, RegionSelection.SelectionMode.RectCorners);
    }

    function qr(): void {
        open(RegionSelection.SnipAction.ScanQr, RegionSelection.SelectionMode.RectCorners);
    }

    function record(sound: bool): void {
        // Already open: re-trigger, so the selection's recording check runs again (stops a running recording)
        if (GlobalStates.regionSelectorOpen)
            GlobalStates.regionSelectorOpen = false;
        open(sound ? RegionSelection.SnipAction.RecordWithSound : RegionSelection.SnipAction.Record, RegionSelection.SelectionMode.RectCorners);
    }

    Variants {
        model: Screens.real // caelestia4: not Qt's nameless placeholder screen

        delegate: Loader {
            id: loader

            required property var modelData

            active: GlobalStates.regionSelectorOpen

            sourceComponent: RegionSelection {
                screen: loader.modelData
                action: root.action
                selectionMode: root.selectionMode
                onDismiss: root.dismiss()
                onActionPicked: a => root.action = a
                onSelectionModePicked: m => root.selectionMode = m
                onDrawRequested: request => root.draw(request)
            }
        }
    }

    ShotEditor {
        id: editor

        onShown: root.dismiss()
        onFailed: root.dismiss()
    }

    Connections {
        target: Pins

        function onDrawRequested(pin: var, screen: var): void {
            root.draw({
                screen: screen,
                pinId: pin.pinId,
                picture: Pins.pathOf(pin),
                crop: {
                    x: 0,
                    y: 0,
                    w: pin.pxW,
                    h: pin.pxH
                },
                place: {
                    x: pin.x - screen.x,
                    y: pin.y - screen.y
                },
                scale: pin.pxW / (pin.w * pin.zoom)
            });
        }
    }

    IpcHandler {
        target: "region"

        function screenshot(): void {
            root.screenshot();
        }
        function search(): void {
            root.search();
        }
        function ocr(): void {
            root.ocr();
        }
        function qr(): void {
            root.qr();
        }
        function record(): void {
            root.record(false);
        }
        function recordWithSound(): void {
            root.record(true);
        }
    }

    GlobalShortcut {
        name: "regionScreenshot"
        description: "Takes a screenshot of the selected region"
        onPressed: root.screenshot()
    }
    GlobalShortcut {
        name: "regionSearch"
        description: "Searches the selected region"
        onPressed: root.search()
    }
    GlobalShortcut {
        name: "regionOcr"
        description: "Recognizes text in the selected region"
        onPressed: root.ocr()
    }
    GlobalShortcut {
        name: "regionQr"
        description: "Reads a QR code in the selected region"
        onPressed: root.qr()
    }
    GlobalShortcut {
        name: "regionRecord"
        description: "Records the selected region"
        onPressed: root.record(false)
    }
    GlobalShortcut {
        name: "regionRecordWithSound"
        description: "Records the selected region with sound"
        onPressed: root.record(true)
    }
}
