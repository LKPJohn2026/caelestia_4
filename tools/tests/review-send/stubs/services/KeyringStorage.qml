pragma Singleton
import Quickshell

// The saved keys, in memory only: the fixture puts a made-up key in, changes it and takes it out
Singleton {
    property bool loaded: true
    property var keyringData: ({})
    function fetchKeyringData() {}
    function setNestedField(path, value) {}
}
