// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Media.qml; caelestia4 changes: no shell or curl cover-art download (the image loads the player's URL itself, as Caelestia's CoverArt does), left click opens Caelestia's dashboard on its Media tab, no style editor, reads end4pc.bar and End4PcAppearance, track text shown as plain text
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA
import Caelestia.Config as CC
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

// caelestia4: the fork's bar media item (bar id "media"). The player is MprisController's, which follows the owner's
// media.preferredPlayer (never a preset's). Left click toggles Caelestia's dashboard on this bar's screen, opened on its
// Media tab, the way Super+M does (the fork opened its own media controls window, which this shell does not have).
//
// Cover art: the fork downloaded http(s) art through a shell running curl, with the URL pasted into the script, so a
// player could run shell code through its art URL (plan D6). Here no process runs at all: the image is given the
// player's art URL (http, https, file or data) and Qt loads it, as Caelestia's own CoverArt does
// (modules/caelestia/components/widgets/CoverArt.qml, through Players.getArtUrl, which also covers YouTube thumbnails).
Item {
    id: root
    property color contentColor: Appearance.colors.colOnSecondaryContainer
    property bool contentColorOverridden: false

    property bool vertical: false
    readonly property var barConfig: Config.options.end4pc.bar
    property bool isMaterial: root.barConfig.cornerStyle === 3 || root.barConfig.cornerStyle === 4
    readonly property MprisPlayer activePlayer: MprisController.activePlayer

    readonly property string cleanedTitle: StringUtils.cleanMusicTitle(activePlayer?.trackTitle) || Translation.tr("No media")

    property string trackTitle: activePlayer?.trackTitle ?? ""
    property string trackArtist: activePlayer?.trackArtist ?? ""
    property bool isPlaying: activePlayer?.isPlaying ?? false
    property bool hasTrack: trackTitle.length > 0

    // What the image loads: only schemes Qt can load without anything run. A bare path becomes a file URL.
    readonly property string artUrl: root.activePlayer ? CA.Players.getArtUrl(root.activePlayer) : ""
    readonly property string displayedArtFilePath: {
        const u = root.artUrl;
        if (!u)
            return "";
        if (u.startsWith("/"))
            return FileUtils.fileUrl(u);
        if (u.startsWith("file:/") || u.startsWith("data:image/") || u.startsWith("http://") || u.startsWith("https://"))
            return u;
        return "";
    }

    // Toggle Caelestia's dashboard on this bar's screen, on the Media tab, through BarControl (shortcut mode, so the
    // drawers window's stale pointer position neither closes it at once nor keeps it open, critique E1; nothing opens
    // over a fullscreen window, as with the dashboard shortcut in Shortcuts.qml).
    function toggleMediaDrawer(): void {
        const screen = root.QsWindow.window?.screen ?? null;
        if (!screen)
            return;
        if (!BarControl.drawerOpen(screen, "dashboard") && !BarControl.screenHasFullscreen(screen)) {
            // The Media tab is the second tab when the Dashboard tab is shown, else the first (dashboard/Content.qml)
            const dash = CC.GlobalConfig.dashboard;
            if (dash?.showMedia ?? true)
                CA.ShellState.forScreen(screen).dashboardTab = (dash?.showDashboard ?? true) ? 1 : 0;
        }
        BarControl.toggleDrawer(screen, "dashboard");
    }

    Layout.fillHeight: true
    implicitWidth: vertical
        ? End4PcAppearance.verticalBarWidth
        : (isMaterial
            ? materialRow.implicitWidth
            : Math.max(
                root.barConfig.media.minWidth,
                Math.min(rowLayout.implicitWidth + 8, root.barConfig.media.maxWidth)
            ))
    implicitHeight: vertical ? (isMaterial ? 32 : mediaCircProg.implicitHeight + 12) : End4PcAppearance.barHeight

    // Moves the progress ring. Only the plain styles draw one, and only while the bar shows and something plays.
    Timer {
        running: root.visible && !root.isMaterial && root.activePlayer?.playbackState == MprisPlaybackState.Playing
        interval: Config.options.resources.updateInterval
        repeat: true
        onTriggered: root.activePlayer?.positionChanged()
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton | Qt.RightButton | Qt.LeftButton
        hoverEnabled: !root.barConfig.tooltips.clickToShow
        onPressed: (event) => {
            if (event.button === Qt.MiddleButton)       root.activePlayer?.togglePlaying()
            else if (event.button === Qt.BackButton)    root.activePlayer?.previous()
            else if (event.button === Qt.ForwardButton) root.activePlayer?.next()
            else if (event.button === Qt.LeftButton)    root.toggleMediaDrawer()
        }
        onClicked: (event) => {
            if (event.button === Qt.RightButton) root.activePlayer?.next()
        }
    }

    component PlayIcon: MaterialSymbol {
        anchors.centerIn: parent
        fill: 1
        text: root.activePlayer?.isPlaying ? "pause" : "music_note"
        iconSize: Appearance.font.pixelSize.normal
        color: root.contentColor
    }

    // Vertical default
    Loader {
        id: mediaCircProg
        active: root.vertical && !root.isMaterial
        visible: active
        anchors.centerIn: parent
        sourceComponent: ClippedFilledCircularProgress {
            implicitSize: 20
            lineWidth: Appearance.rounding.unsharpen
            value: (root.activePlayer?.length ?? 0) > 0 ? root.activePlayer.position / root.activePlayer.length : 0
            colPrimary: root.contentColor
            enableAnimation: false
            Item {
                anchors.centerIn: parent
                width: 20
                height: 20
                PlayIcon {}
            }
        }
    }

    // Vertical Material
    Rectangle {
        visible: root.vertical && root.isMaterial
        anchors.centerIn: parent
        color: Appearance.colors.colSecondaryContainer
        radius: Appearance.rounding.full
        implicitWidth: 32
        implicitHeight: 32
        PlayIcon {}
    }

    // Horizontal default
    Loader {
        id: rowLayout
        active: !root.vertical && !root.isMaterial
        visible: active
        anchors.fill: parent
        sourceComponent: RowLayout {
            spacing: 4
            ClippedFilledCircularProgress {
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 3
                implicitSize: 20
                lineWidth: Appearance.rounding.unsharpen
                value: (root.activePlayer?.length ?? 0) > 0 ? root.activePlayer.position / root.activePlayer.length : 0
                colPrimary: root.contentColor
                enableAnimation: false
                Item {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    PlayIcon {}
                }
            }
            StyledText {
                visible: root.barConfig.verbose
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                Layout.rightMargin: 0
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText // a player's metadata, never rich text
                color: root.contentColorOverridden ? root.contentColor : Appearance.colors.colOnLayer1
                text: root.barConfig.media.onlyTitle ? root.cleanedTitle : `${root.cleanedTitle}${root.activePlayer?.trackArtist ? ' • ' + root.activePlayer.trackArtist : ''}`
            }
        }
    }

    // Horizontal Material
    Loader {
        id: materialRow
        active: !root.vertical && root.isMaterial
        visible: active
        anchors.centerIn: parent
        sourceComponent: RowLayout {
            id: innerRow
            spacing: 6

            // No player: the owner's avatar, name and distro
            Loader {
                active: !root.hasTrack
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: RowLayout {
                    spacing: 6

                    UserAvatar {
                        implicitWidth: 26
                        implicitHeight: 26
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: -2
                        iconSize: Appearance.font.pixelSize.normal
                    }

                    ColumnLayout {
                        spacing: -3
                        Layout.alignment: Qt.AlignVCenter
                        Layout.topMargin: 2

                        StyledText {
                            text: Config.options.profile.displayName === "" ? SystemInfo.username : Config.options.profile.displayName
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.contentColor
                            elide: Text.ElideRight
                            Layout.maximumWidth: 120
                        }

                        StyledText {
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.contentColor
                            opacity: 0.7
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            Layout.rightMargin: 8
                            Layout.maximumWidth: 120
                            text: SystemInfo.distroName
                        }
                    }
                }
            }

            // Player
            Loader {
                active: root.hasTrack
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: RowLayout {
                    spacing: 6

                    // Art
                    Rectangle {
                        id: artRect
                        implicitWidth: 26
                        implicitHeight: 26
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colSecondaryContainer
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: -2

                        layer.enabled: true
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: artRect.width
                                height: artRect.height
                                radius: artRect.radius
                            }
                        }

                        StyledImage {
                            id: artImage
                            anchors.fill: parent
                            source: root.displayedArtFilePath
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            antialiasing: true
                            sourceSize.width: artRect.width * 2
                            sourceSize.height: artRect.height * 2
                            visible: root.displayedArtFilePath !== "" && status === Image.Ready
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            fill: 1
                            text: "music_note"
                            iconSize: Appearance.font.pixelSize.normal
                            color: root.contentColor
                            visible: !artImage.visible
                        }
                    }

                    // Title + Artist
                    ColumnLayout {
                        spacing: -4
                        Layout.alignment: Qt.AlignVCenter
                        Layout.topMargin: 2

                        StyledText {
                            id: artistText
                            text: root.trackArtist
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.contentColor
                            elide: Text.ElideRight
                            Layout.maximumWidth: 120
                            Behavior on text {
                                SequentialAnimation {
                                    NumberAnimation { target: artistText; property: "x"; to: -artistText.width; duration: 150; easing.type: Easing.InQuad }
                                    PropertyAction { target: artistText; property: "text" }
                                    NumberAnimation { target: artistText; property: "x"; from: artistText.width; to: 0; duration: 150; easing.type: Easing.OutQuad }
                                }
                            }
                        }
                        StyledText {
                            id: titleText
                            Layout.topMargin: (!root.activePlayer || root.trackArtist.length === 0) ? -13 : 0
                            text: StringUtils.cleanMusicTitle(root.trackTitle) || Translation.tr("No media")
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            color: root.contentColor
                            elide: Text.ElideRight
                            opacity: 0.7
                            Layout.maximumWidth: 120
                            Behavior on text {
                                SequentialAnimation {
                                    NumberAnimation { target: titleText; property: "x"; to: -artistText.width; duration: 150; easing.type: Easing.InQuad }
                                    PropertyAction { target: titleText; property: "text" }
                                    NumberAnimation { target: titleText; property: "x"; from: artistText.width; to: 0; duration: 150; easing.type: Easing.OutQuad }
                                }
                            }
                        }
                    }

                    // Play/Pause
                    PcRippleButton {
                        implicitWidth: 40
                        implicitHeight: 23
                        buttonRadius: root.isPlaying ? Appearance.rounding.normal : 13
                        colBackground: root.isPlaying ? Appearance.colors.colPrimary : Appearance.colors.colSurfaceContainerLow
                        colBackgroundHover: root.isPlaying ? Appearance.colors.colPrimaryHover : Appearance.colors.colPrimaryContainerHover
                        colRipple: root.isPlaying ? Appearance.colors.colPrimaryActive : Appearance.colors.colPrimaryContainerActive
                        downAction: () => root.activePlayer?.togglePlaying()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            horizontalAlignment: Text.AlignHCenter
                            text: root.isPlaying ? "pause" : "play_arrow"
                            iconSize: Appearance.font.pixelSize.large
                            fill: 1
                            color: root.isPlaying ? Appearance.colors.colOnPrimary : Appearance.colors.colOnPrimaryContainer
                        }
                    }

                    // Next (right click: previous)
                    PcRippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        Layout.leftMargin: -4
                        Layout.rightMargin: -2
                        buttonRadius: 13
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                        colRipple: Appearance.colors.colPrimaryContainerActive
                        downAction: () => root.activePlayer?.next()
                        altAction: () => root.activePlayer?.previous()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            horizontalAlignment: Text.AlignHCenter
                            text: "skip_next"
                            iconSize: Appearance.font.pixelSize.large
                            fill: 1
                            color: root.contentColor
                        }
                    }
                }
            }
        }
    }
}
