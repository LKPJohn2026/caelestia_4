pragma Singleton
import Quickshell

// Stands in for Quickshell.Wayland's ToplevelManager, which needs a compositor
Singleton {
    property var activeToplevel: ({ "appId": "Fake App $(id) <b>" })
}
