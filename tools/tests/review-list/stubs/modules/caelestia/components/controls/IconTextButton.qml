import QtQuick

// Caelestia's IconTextButton, only what the sidebar's tab row sets
Rectangle {
    enum Type { Filled, Tonal, Text }
    property int type: IconTextButton.Filled
    property bool isToggle: false
    property bool checked: false
    property string icon
    property string text
    signal clicked()
}
