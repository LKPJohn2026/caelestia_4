import QtQuick

// Caelestia's TextButton, only the properties the approval and permission boxes set (the real one needs the whole
// Caelestia family). A Rectangle for the connected corners; the label is a real Text, so its wrap can be read back
Rectangle {
    enum Type { Filled, Tonal, Text }
    property int type: TextButton.Filled
    property string text
    property bool disabled: false
    property color inactiveColour
    property color inactiveOnColour
    property real horizontalPadding: 8
    property real verticalPadding: 4
    readonly property Text label: Text {
        parent: root
        anchors.centerIn: parent
        text: root.text
    }
    id: root
    signal clicked()
    implicitWidth: label.implicitWidth + horizontalPadding * 2
    implicitHeight: label.implicitHeight + verticalPadding * 2
}
