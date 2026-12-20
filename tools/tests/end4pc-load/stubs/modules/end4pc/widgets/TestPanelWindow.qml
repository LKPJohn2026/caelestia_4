import QtQuick
import Quickshell

// Test-only stand-in for PanelWindow, copied over the shell copy by run.sh: offscreen there is no layer-shell backend,
// and a file that names PanelWindow fails to load at all ("No PanelWindow backend loaded"). run.sh points StyledPopup's
// window, the end-4 bar's window and the frame's strips at this type instead, so the rest of each file is checked. It
// has the PanelWindow members they set; the popup is never shown, and offscreen there is no screen the bar and frame
// are made for, so no such window is made in the test.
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
