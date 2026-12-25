pragma Singleton
import QtQuick

// The Caelestia plugin's Toaster, as far as KeybindBridge.qml uses it: each toast is noted, none is shown
QtObject {
    property var toasts: []
    function toast(title, message, icon, type) {
        toasts = toasts.concat([{ "title": title, "message": message, "icon": icon, "type": type }]);
    }
}
