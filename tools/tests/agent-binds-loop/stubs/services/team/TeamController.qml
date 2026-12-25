pragma Singleton
import Quickshell

// What KeybindBridge.qml uses of services/team/TeamController.qml: the page word and showReviews(), which refuses
// while Review is off (`allowed`, set by shell.qml)
Singleton {
    property bool initialized: false
    function initialize() { initialized = true; }
    property bool allowed: false
    property string page: "chat"
    property var calls: []

    function showChat() {
        page = "chat";
    }
    function showReviews(): bool {
        calls.push("showReviews");
        if (!allowed) return false;
        page = "reviews";
        return true;
    }
}
