pragma Singleton
import Quickshell

Singleton {
    property bool loaded: true
    property var keyringData: ({})
    function fetchKeyringData() {}
    function setNestedField(path, value) {}
}
