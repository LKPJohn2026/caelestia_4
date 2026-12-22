import QtQuick

// Test-only stand-in for nexus/Nexus.qml, copied over the shell copy by run.sh: the popout wrapper names Nexus for its
// detached "any" panel, and the real one pulls in every settings page (and through them windows that need a
// compositor). Only the members bar/popouts/Wrapper.qml sets, and a size, so the detached geometry can be checked.
Item {
    readonly property NexusState nState: NexusState {}

    signal close

    implicitWidth: 640
    implicitHeight: 420
}
