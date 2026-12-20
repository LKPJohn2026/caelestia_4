pragma Singleton
import QtQuick
import Quickshell

// Test-only stand-in for services/Booru.qml, copied over the shell copy by run.sh: the end-4 bar's distro button only
// listens for an answer coming in
Singleton {
    signal responseFinished()
}
