import QtQuick

// The chip AiChat.qml uses for suggestions, commands and the agent's actions: clicked() runs downAction, as the real one
Item {
    id: root
    property string buttonText
    property color colBackground
    property bool bounce
    property var downAction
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
