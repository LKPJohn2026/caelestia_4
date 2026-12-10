import QtQuick

// Caelestia's IconTextButton, only what AiChat.qml sets
Item {
    enum Type { Filled, Tonal, Text }
    property int type: IconTextButton.Filled
    property string icon
    property string text
    signal clicked()
    implicitWidth: 60
    implicitHeight: 30
}
