// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/LeftSidebarButton.qml; caelestia4 changes: reads end4pc.bar, PcRippleButton, constant distro icon (no custom icon folder), opens Caelestia's Assistant drawer on this screen
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.end4pc
import qs.modules.end4pc.widgets

// caelestia4: the bar's distro button (layout id "leftSidebarButton"). end-4's left sidebar is this shell's Assistant
// drawer, so the button toggles that drawer on the bar's screen the way a shortcut does (BarControl.toggleDrawer); while
// the Assistant is detached into its own window, it toggles that window (GlobalStates.sidebarLeftOpen) instead. The
// icon is this machine's distro icon: the fork's custom.distroIcon / custom.iconsPath are file names and folders and
// never come from a preset (critique B1, End4PcAppearance).
PcRippleButton {
    id: root
    property bool showPing: false
    // caelestia4: false unless the vertical bar makes this item with vertical: true (BarControl.verticalProps); read
    // from the config it would flip while a switch to a vertical preset is still tearing the horizontal bar down
    property bool vertical: false
    property bool aiChatEnabled: Config.options.policies.ai !== 0
    property bool translatorEnabled: Config.options.sidebar.translator.enable
    property bool animeEnabled: Config.options.policies.weeb !== 0
    property bool isMaterial: Config.options.end4pc.bar.cornerStyle === 3 || Config.options.end4pc.bar.cornerStyle === 4
    property real buttonPadding: 5
    readonly property var barScreen: root.QsWindow?.window?.screen ?? null
    readonly property bool assistantOpen: GlobalStates.assistantDetached
        ? GlobalStates.sidebarLeftOpen : BarControl.drawerOpen(root.barScreen, "assistant")
    readonly property color iconColor: {
        const name = End4PcAppearance.customIconColor || "onLayer0";
        return Appearance.colors[`col${name.charAt(0).toUpperCase()}${name.slice(1)}`] ?? Appearance.colors.colOnLayer0;
    }

    visible: aiChatEnabled || translatorEnabled || animeEnabled

    implicitWidth: Appearance.scaled(32)
    implicitHeight: Appearance.scaled(32)

    buttonRadius: Appearance.rounding.full
    colBackground: isMaterial ? Appearance.colors.colPrimaryContainer : "transparent"
    colBackgroundHover: isMaterial ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active
    colBackgroundToggled: Appearance.colors.colSecondaryContainer
    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
    colRippleToggled: Appearance.colors.colSecondaryContainerActive
    toggled: root.assistantOpen

    onPressed: {
        if (GlobalStates.assistantDetached)
            GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen;
        else
            BarControl.toggleDrawer(root.barScreen, "assistant");
    }

    // A dot when an AI or anime answer came in while the Assistant was closed. Each service is only reached while its
    // page is allowed (policies), so the bar never starts one the Assistant would not show
    Connections {
        target: root.aiChatEnabled ? Ai : null
        function onResponseFinished() {
            if (root.assistantOpen)
                return;
            root.showPing = true;
        }
    }
    Connections {
        target: root.animeEnabled ? Booru : null
        function onResponseFinished() {
            if (root.assistantOpen)
                return;
            root.showPing = true;
        }
    }
    onAssistantOpenChanged: root.showPing = false

    CustomIcon {
        id: distroIcon
        anchors.centerIn: parent
        width: root.isMaterial ? (root.vertical ? Appearance.scaled(24) : Appearance.scaled(22)) : Appearance.scaled(19.5)
        height: root.isMaterial ? (root.vertical ? Appearance.scaled(24) : Appearance.scaled(22)) : Appearance.scaled(19.5)
        source: End4PcAppearance.customDistroIcon || SystemInfo.distroIcon
        colorize: End4PcAppearance.customColorizeIcon
        color: root.iconColor

        Rectangle {
            opacity: root.showPing ? 1 : 0
            visible: opacity > 0
            anchors {
                bottom: parent.bottom
                right: parent.right
                bottomMargin: -Appearance.scaled(2)
                rightMargin: -Appearance.scaled(2)
            }
            implicitWidth: Appearance.scaled(8)
            implicitHeight: Appearance.scaled(8)
            radius: Appearance.rounding.full
            color: Appearance.colors.colTertiary
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
    }
}
