import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    property bool barOpen: true
    property bool crosshairOpen: false
    property bool sidebarLeftOpen: false
    property bool agentStarted: false // caelestia4: the ACP agent was started in this run: the bar keeps showing its state
    // caelestia4: the plan's limits a chat with Claude last told, { limits (acp.js applyUsage), at (epoch ms) }: the bar
    // reads them here and so doesn't make the agent's client (adapters/AiLimits.qml)
    property var claudeLimits: null
    property bool assistantDetached: false // caelestia4: Assistant popped out of its drawer into a window (Ctrl+D, Super+Alt+A)
    property bool sidebarRightOpen: false
    property bool mediaControlsOpen: false
    property bool osdBrightnessOpen: false
    property bool osdVolumeOpen: false
    property bool oskOpen: false
    property bool overlayOpen: false
    property bool overviewOpen: false
    property bool regionSelectorOpen: false
    property bool searchOpen: false
    property bool screenLocked: false
    // caelestia4: when the shell's lock() last started Hyprlock (epoch ms; 0: never). screenLocked stays false under
    // Hyprlock, so AcpClient watches for a running hyprlock from here on
    property real hyprlockAt: 0
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    property bool screenTranslatorOpen: false
    property bool sessionOpen: false
    property bool desktopWidgetKeyboardFocus: false // caelestia4: a desktop widget (world clock's city search) wants typing
    property bool superDown: false
    property bool superReleaseMightTrigger: true
    property bool wallpaperSelectorOpen: false
    property bool workspaceShowNumbers: false

    // caelestia4: end-4's Notifications service is not used any more (Caelestia's Notifs owns the notification server);
    // touching it here would start a second server the first time the sidebar opened

    GlobalShortcut {
        name: "workspaceNumber"
        description: "Hold to show workspace numbers, release to show icons"

        onPressed: {
            // caelestia4: a new press, a new chance: when an interrupted Super's release was cancelled, nothing else resets it.
            // Before superDown: Workspaces stops its timer when this changes
            root.superReleaseMightTrigger = true
            root.superDown = true
        }
        onReleased: {
            root.superDown = false
        }
    }
}