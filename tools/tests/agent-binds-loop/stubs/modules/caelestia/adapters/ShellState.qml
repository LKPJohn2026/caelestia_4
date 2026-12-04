pragma Singleton
import QtQuick
import Quickshell

// One screen's drawer state and its components, as KeybindBridge.qml uses them. find("assistantChatInput") gives the
// stub input once `inputExists` is set (the drawer has opened); its focus calls are counted
Singleton {
    id: root

    property bool inputExists: false
    property int focusCalls: 0

    property QtObject state: QtObject {
        property bool assistant: false
        property bool launcher: false
        property bool barHidden: false
        property bool session: false
        property bool sidebar: false
        property bool dashboard: false
        property bool osd: false
    }
    property QtObject input: QtObject {
        function forceActiveFocus() {
            root.focusCalls += 1;
        }
    }
    property QtObject components: QtObject {
        function find(name) {
            return name === "assistantChatInput" && root.inputExists ? root.input : null;
        }
    }

    function forActive() {
        return root.state;
    }
    function componentsForActive() {
        return root.components;
    }
}
