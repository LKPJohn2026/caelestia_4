import QtQuick

// Caelestia's StateLayer: a MouseArea filling its parent, with the properties the assistant's chips set
MouseArea {
    property bool disabled
    property color color
    property real radius
    anchors.fill: parent
    hoverEnabled: true
}
