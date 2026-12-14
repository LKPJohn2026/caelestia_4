import QtQuick

// Caelestia's IconTextButton, only what the sidebar's tab row and Team entry set. Sized by its label, as the real
// one is, so the layout around it can be checked
Rectangle {
    id: root
    enum Type { Filled, Tonal, Text }
    property int type: IconTextButton.Filled
    property bool isToggle: false
    property bool checked: false
    property string icon
    property string text
    signal clicked()
    implicitWidth: label.implicitWidth + 40
    implicitHeight: label.implicitHeight + 8
    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
    }
}
