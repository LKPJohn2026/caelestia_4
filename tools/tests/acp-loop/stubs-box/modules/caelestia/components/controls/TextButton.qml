import QtQuick

// Caelestia's TextButton, only the properties AcpPermissionBox sets (the real one needs the whole Caelestia family)
Item {
    enum Type { Filled, Tonal, Text }
    property int type: TextButton.Filled
    property string text
    property bool disabled: false
    property color inactiveColour
    property color inactiveOnColour
    property Text label: Text {}
    signal clicked()
    implicitWidth: 60
    implicitHeight: 24
}
