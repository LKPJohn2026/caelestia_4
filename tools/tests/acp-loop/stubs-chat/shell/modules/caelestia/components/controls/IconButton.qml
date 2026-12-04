import QtQuick

// Caelestia's IconButton, only what AiChat.qml sets (chat.qml clicks it with clicked())
Item {
    id: root
    enum Type { Filled, Tonal, Text }
    property int type: IconButton.Filled
    property string icon
    property bool isRound
    property bool disabled: false
    property color inactiveColour
    property color inactiveOnColour
    property bool hovered: false
    readonly property Text label: Text {
        text: root.icon
    }
    signal clicked()
    implicitWidth: 30
    implicitHeight: 30
}
