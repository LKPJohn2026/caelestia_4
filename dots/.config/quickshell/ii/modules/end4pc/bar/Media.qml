// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/bar/Media.qml; caelestia4 changes: no shell or curl cover-art download (the image loads the player's URL itself, as Caelestia's CoverArt does), left click opens the dynamic island's expanded panel (its media card) on this screen, no style editor, reads end4pc.bar and End4PcAppearance, track text shown as plain text
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.end4pc
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

// caelestia4: the fork's bar media item (bar id "media"). The player is MprisController's, which follows the owner's
// media.preferredPlayer (never a preset's). Left click toggles the dynamic island's expanded panel on this bar's screen,
// whose first card is the media player, the way Super+M does (the fork opened its media controls card).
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

    // Toggle the dynamic island's expanded panel on this bar's screen (End4PcState.setIslandExpanded; its first card is
    // the media player), the way the fork's media item toggled its media controls card under the bar (its
    // mediaControlsOpen). Not Caelestia's dashboard: the owner's rule is that the dashboard never opens while the end-4
    // bar is up, and this item exists only then. On a vertical bar the panel comes at the top centre of the screen.
    // Nothing opens over a fullscreen window (End4PcState checks it); closing always works.
    function toggleMediaDrawer(): void {
        const screen = root.QsWindow.window?.screen ?? null;
        if (!screen)
            return;
        End4PcState.setIslandExpanded(screen.name ?? "", "toggle");
    }

    Layout.fillHeight: true
    implicitWidth: vertical
        ? End4PcAppearance.verticalBarWidth
        : (isMaterial
            ? materialRow.implicitWidth
            : Math.max(
                Appearance.scaled(root.barConfig.media.minWidth),
                Math.min(rowLayout.implicitWidth + Appearance.scaled(8), Appearance.scaled(root.barConfig.media.maxWidth))
            ))
    implicitHeight: vertical ? (isMaterial ? Appearance.scaled(32) : mediaCircProg.implicitHeight + Appearance.scaled(12)) : End4PcAppearance.barHeight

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
            implicitSize: Appearance.scaled(20)
            lineWidth: Appearance.rounding.unsharpen
            value: (root.activePlayer?.length ?? 0) > 0 ? root.activePlayer.position / root.activePlayer.length : 0
            colPrimary: root.contentColor
            enableAnimation: false
            Item {
                anchors.centerIn: parent
                width: Appearance.scaled(20)
                height: Appearance.scaled(20)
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
        implicitWidth: Appearance.scaled(32)
        implicitHeight: Appearance.scaled(32)
        PlayIcon {}
    }

    // Horizontal default
    Loader {
        id: rowLayout
        active: !root.vertical && !root.isMaterial
        visible: active
        anchors.fill: parent
        sourceComponent: RowLayout {
            spacing: Appearance.scaled(4)
            ClippedFilledCircularProgress {
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: Appearance.scaled(3)
                implicitSize: Appearance.scaled(20)
                lineWidth: Appearance.rounding.unsharpen
                value: (root.activePlayer?.length ?? 0) > 0 ? root.activePlayer.position / root.activePlayer.length : 0
                colPrimary: root.contentColor
                enableAnimation: false
                Item {
                    anchors.centerIn: parent
                    width: Appearance.scaled(20)
                    height: Appearance.scaled(20)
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
            spacing: Appearance.scaled(6)

            // No player: the owner's avatar, name and distro
            Loader {
                active: !root.hasTrack
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: RowLayout {
                    spacing: Appearance.scaled(6)

                    UserAvatar {
                        implicitWidth: Appearance.scaled(26)
                        implicitHeight: Appearance.scaled(26)
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: -Appearance.scaled(2)
                        iconSize: Appearance.font.pixelSize.normal
                    }

                    ColumnLayout {
                        spacing: -Appearance.scaled(3)
                        Layout.alignment: Qt.AlignVCenter
                        Layout.topMargin: Appearance.scaled(2)

                        StyledText {
                            text: Config.options.profile.displayName === "" ? SystemInfo.username : Config.options.profile.displayName
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.contentColor
                            elide: Text.ElideRight
                            Layout.maximumWidth: Appearance.scaled(120)
                        }

                        StyledText {
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.contentColor
                            opacity: 0.7
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            Layout.rightMargin: Appearance.scaled(8)
                            Layout.maximumWidth: Appearance.scaled(120)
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
                    spacing: Appearance.scaled(6)

                    // Art
                    Rectangle {
                        id: artRect
                        implicitWidth: Appearance.scaled(26)
                        implicitHeight: Appearance.scaled(26)
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colSecondaryContainer
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: -Appearance.scaled(2)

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
                            sourceSize: WidgetScale.sourceSize(artImage, artRect.width, artRect.height)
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
                        spacing: -Appearance.scaled(4)
                        Layout.alignment: Qt.AlignVCenter
                        Layout.topMargin: Appearance.scaled(2)

                        StyledText {
                            id: artistText
                            text: root.trackArtist
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.contentColor
                            elide: Text.ElideRight
                            Layout.maximumWidth: Appearance.scaled(120)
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
                            Layout.topMargin: (!root.activePlayer || root.trackArtist.length === 0) ? -Appearance.scaled(13) : 0
                            text: StringUtils.cleanMusicTitle(root.trackTitle) || Translation.tr("No media")
                            textFormat: Text.PlainText
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            color: root.contentColor
                            elide: Text.ElideRight
                            opacity: 0.7
                            Layout.maximumWidth: Appearance.scaled(120)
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
                        implicitWidth: Appearance.scaled(40)
                        implicitHeight: Appearance.scaled(23)
                        buttonRadius: root.isPlaying ? Appearance.rounding.normal : Appearance.scaled(13)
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
                        implicitWidth: Appearance.scaled(26)
                        implicitHeight: Appearance.scaled(26)
                        Layout.leftMargin: -Appearance.scaled(4)
                        Layout.rightMargin: -Appearance.scaled(2)
                        buttonRadius: Appearance.scaled(13)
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
