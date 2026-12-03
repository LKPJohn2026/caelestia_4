import QtQuick

Item {
    enum Type { Filled, Tonal, Text }
    property int type: TextButton.Filled
    property string text
    signal clicked()
    implicitWidth: 60
    implicitHeight: 24
}
