import QtQuick
import Quickshell

// Test-only stand-in for PanelWindow, copied over the shell copy by run.sh: offscreen there is no layer-shell backend,
// and a file that names PanelWindow fails to load at all ("No PanelWindow backend loaded"). run.sh points StyledPopup's
// window at this type instead, so the rest of the file is checked. It has the PanelWindow members StyledPopup sets;
// the popup is never shown in the test, so this window is never made.
FloatingWindow {
    component Edges: QtObject {
        property bool left
        property bool right
        property bool top
        property bool bottom
    }
    component Margins: QtObject {
        property real left
        property real right
        property real top
        property real bottom
    }

    property Edges anchors: Edges {}
    property Margins margins: Margins {}
    property int exclusionMode
    property int exclusiveZone
}
