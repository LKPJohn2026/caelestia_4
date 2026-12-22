import QtQuick

// Test-only stand-in for nexus/NexusState.qml (see the Nexus stand-in beside it): the three members the popout
// wrapper sets on a detached panel.
QtObject {
    property var screen
    property bool animatingContainer
    property int currentPageIdx
}
