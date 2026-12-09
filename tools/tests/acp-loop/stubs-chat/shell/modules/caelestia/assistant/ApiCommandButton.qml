import QtQuick

// The chip AiChat.qml uses for suggestions, menu rows and the safety strips' buttons: clicked() runs downAction, as the
// real one
Rectangle {
    id: root
    property string buttonText
    property color colBackground
    property color colText
    property bool bounce
    property var downAction
    property real maximumLabelWidth: Infinity
    property bool wrap: false
    property Item contentItem: null
    property bool hovered: false
    signal clicked()
    function click() {
        root.downAction?.();
        root.clicked();
    }
    implicitWidth: 60
    implicitHeight: 20
}
