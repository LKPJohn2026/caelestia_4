pragma Singleton
import Quickshell

// What KeybindBridge.qml uses of services/team/TeamController.qml: the page word and showReviews(), which refuses
// while Review is off (`allowed`, set by shell.qml)
Singleton {
    property bool allowed: false
    property string page: "chat"
    property var calls: []

    function showReviews(): bool {
        calls.push("showReviews");
        if (!allowed) return false;
        page = "reviews";
        return true;
    }
}
