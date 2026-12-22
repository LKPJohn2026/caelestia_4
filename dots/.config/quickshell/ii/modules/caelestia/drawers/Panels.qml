import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.caelestia.components
import qs.modules.caelestia.bar as Bar
import qs.modules.caelestia.dashboard as Dashboard
import qs.modules.caelestia.launcher as Launcher
import qs.modules.caelestia.notifications as Notifications
import qs.modules.caelestia.osd as Osd
import qs.modules.caelestia.session as Session
import qs.modules.caelestia.sidebar as Sidebar
import qs.modules.caelestia.utilities as Utilities
import qs.modules.caelestia.bar.popouts as BarPopouts
import qs.modules.caelestia.utilities.toasts as Toasts
import qs.modules.caelestia.assistant as Assistant // caelestia4

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property Bar.BarWrapper bar
    // caelestia4 (critique E2): where the drawer area starts from each screen edge (ContentWindow's inset*): the frame
    // or the Caelestia bar, plus what the end-4 bar and dock take while they are up
    required property real insetTop
    required property real insetBottom
    required property real insetLeft
    required property real insetRight

    readonly property alias osd: osd
    readonly property alias osdWrapper: osdWrapper
    readonly property alias notifications: notifications
    readonly property alias session: session
    readonly property alias sessionWrapper: sessionWrapper
    readonly property alias launcher: launcher
    readonly property alias dashboard: dashboard
    readonly property alias popouts: popoutsWrapper.content
    readonly property alias popoutsWrapper: popoutsWrapper
    readonly property alias utilities: utilities
    readonly property alias toasts: toasts
    readonly property alias sidebar: sidebar
    readonly property alias assistant: assistant // caelestia4

    anchors.fill: parent
    anchors.topMargin: insetTop
    anchors.bottomMargin: insetBottom
    anchors.leftMargin: insetLeft
    anchors.rightMargin: insetRight

    Item {
        id: osdWrapper

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: sessionWrapper.anchors.rightMargin + session.width * (1 - session.offsetScale)
        clip: sidebar.visible || session.visible

        implicitWidth: osd.implicitWidth * (1 - osd.offsetScale)
        implicitHeight: osd.implicitHeight

        Osd.Wrapper {
            id: osd

            screen: root.screen
            screenState: root.screenState
            sidebarOrSessionVisible: sidebar.visible || session.visible

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }

    Notifications.Wrapper {
        id: notifications

        screenState: root.screenState
        sidebarPanel: sidebar
        osdPanel: osdWrapper
        sessionPanel: sessionWrapper
        utilitiesPanel: utilities

        anchors.top: parent.top
        anchors.right: parent.right
    }

    Item {
        id: sessionWrapper

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: sidebar.width * (1 - sidebar.offsetScale)
        clip: sidebar.visible

        implicitWidth: session.implicitWidth * (1 - session.offsetScale)
        implicitHeight: session.implicitHeight

        Session.Wrapper {
            id: session

            screenState: root.screenState
            sidebarVisible: sidebar.visible

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }

    Launcher.Wrapper {
        id: launcher

        screen: root.screen
        screenState: root.screenState
        panels: root

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
    }

    Dashboard.Wrapper {
        id: dashboard

        screenState: root.screenState

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
    }

    BarPopouts.ClipWrapper {
        id: popoutsWrapper

        screen: root.screen
        borderThickness: root.insetTop // caelestia4: its y is taken from the window's top, so the whole top inset
        // caelestia4: and the other three, for a popout the end-4 bar opens from another edge than the left
        insetLeft: root.insetLeft
        insetRight: root.insetRight
        insetBottom: root.insetBottom
    }

    Utilities.Wrapper {
        id: utilities

        screenState: root.screenState
        sidebar: sidebar
        popouts: popoutsWrapper.content

        anchors.bottom: parent.bottom
        anchors.right: parent.right
    }

    Toasts.Toasts {
        id: toasts

        anchors.bottom: sidebar.visible ? parent.bottom : utilities.top
        anchors.right: sidebar.left
        anchors.margins: Tokens.padding.medium
    }

    Sidebar.Wrapper {
        id: sidebar

        screenState: root.screenState

        anchors.top: notifications.bottom
        anchors.bottom: utilities.top
        anchors.right: parent.right
        anchors.topMargin: -notifications.anchors.topMargin
    }

    // caelestia4: Assistant drawer (end-4 AI chat / translator), slides out next to the bar
    Assistant.Wrapper {
        id: assistant

        screenState: root.screenState

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
    }
}
