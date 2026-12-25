pragma Singleton
import Quickshell

// Test-only stand-in for services/Cliphist.qml: a clipboard history of two entries
Singleton {
    property bool favSupported: false
    function fuzzyQuery(search) {
        return ["2\tfirst copied text", "1\tsecond copied text"].map(entry => ({ entry, isFav: false }));
    }
    function entryIsImage(entry) {
        return false;
    }
    function copy(entry) {}
}
