// Ported from pctrade/end4-pC fdbcc08 (GPL-3.0-or-later as upstream), modules/ii/dock/DockMedia.qml (with the colours of modules/common/models/AdaptedMaterialScheme.qml inlined); caelestia4 changes: no shell or curl cover-art download (the image loads the player's URL itself), art colour only from local art, track text shown as plain text
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.end4pc.widgets
import qs.modules.caelestia.adapters as CA
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris

// caelestia4: the dock's media card (end4pc.dock.showMedia): cover art, artist and title, play/pause and next, tinted
// from the cover. The player is MprisController's, which follows the owner's media.preferredPlayer (never a preset's).
//
// Cover art: the fork downloaded http(s) art through a shell running curl, with the URL pasted into the script, so a
// player could run shell code through its art URL (plan D6). Here no process runs at all: the images are given the
// player's art URL (http, https, file or data image) and Qt loads it, as the end-4 bar's Media item and Caelestia's
// CoverArt do (CA.Players.getArtUrl, which also covers YouTube thumbnails). The tint is quantized from local art only
// (a file or data URL): ColorQuantizer reads files, not the network, so with remote art the card takes the theme's
// primary colour.
Item {
    id: root

    property real cardLength:    DockStyle.vertical ? mediaGrid.implicitHeight + Appearance.sizes.hyprlandGapsOut * 2 : DockStyle.mediaLength
    property real buttonPadding: 5
    property real artMargin:     5

    readonly property MprisPlayer player: MprisController.activePlayer

    property string trackTitle:  player?.trackTitle  ?? ""
    property string trackArtist: player?.trackArtist ?? ""
    property bool   isPlaying:   player?.isPlaying   ?? false
    property bool   hasTrack:    trackTitle.length > 0

    // What the images load: only schemes Qt can load without anything run. A bare path becomes a file URL.
    readonly property string artUrl: root.player ? CA.Players.getArtUrl(root.player) : ""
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
    readonly property bool artIsLocal: root.displayedArtFilePath.startsWith("file:/")
        || root.displayedArtFilePath.startsWith("data:image/")

    property color artDominantColor: ColorUtils.mix(
        (root.artIsLocal ? colorQuantizer?.colors[0] : undefined) ?? Appearance.colors.colPrimary,
        Appearance.colors.colPrimaryContainer,
        0.8)

    // The fork's AdaptedMaterialScheme (modules/common/models), only the colours this card uses: the theme's colours
    // mixed toward the cover's
    readonly property QtObject blendedColors: QtObject {
        readonly property color color: root.artDominantColor
        readonly property bool colorIsDark: color.hslLightness < 0.5
        readonly property color colLayer0: ColorUtils.mix(Appearance.colors.colLayer0, color, (colorIsDark && Appearance.m3colors.darkmode) ? 0.6 : 0.5)
        readonly property color colLayer1: ColorUtils.mix(Appearance.colors.colLayer1, color, 0.5)
        readonly property color colOnLayer0: ColorUtils.mix(Appearance.colors.colOnLayer0, color, 0.5)
        readonly property color colSubtext: ColorUtils.mix(Appearance.colors.colOnLayer1, color, 0.5)
        readonly property color colPrimary: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.colors.colPrimary, color), color, 0.5)
        readonly property color colPrimaryHover: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.colors.colPrimaryHover, color), color, 0.3)
        readonly property color colPrimaryActive: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.colors.colPrimaryActive, color), color, 0.3)
        readonly property color colSecondaryContainer: ColorUtils.mix(Appearance.m3colors.m3secondaryContainer, color, 0.15)
        readonly property color colSecondaryContainerHover: ColorUtils.mix(Appearance.colors.colSecondaryContainerHover, color, 0.3)
        readonly property color colSecondaryContainerActive: ColorUtils.mix(Appearance.colors.colSecondaryContainerActive, color, 0.5)
        readonly property color colOnPrimary: ColorUtils.mix(ColorUtils.adaptToAccent(Appearance.m3colors.m3onPrimary, color), color, 0.5)
        readonly property color colOnSecondaryContainer: ColorUtils.mix(Appearance.m3colors.m3onSecondaryContainer, color, 0.5)
    }

    ColorQuantizer {
        id: colorQuantizer
        // Only while the card shows something: no quantizing for a hidden dock card
        source: root.visible && root.artIsLocal ? root.displayedArtFilePath : ""
        depth: 0
        rescaleSize: 1
    }

    visible:        root.hasTrack
    implicitWidth:  DockStyle.vertical ? (parent?.width ?? 46) : (root.hasTrack ? root.cardLength : 0)
    implicitHeight: DockStyle.vertical ? (root.hasTrack ? root.cardLength : 0) : (parent?.height ?? 46)

    Behavior on implicitWidth {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    Behavior on implicitHeight {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    StyledRectangularShadow {
        target: card
        visible: root.hasTrack
    }

    Rectangle {
        id: card
        anchors.fill:         parent
        anchors.topMargin:    Appearance.sizes.hyprlandGapsOut
        anchors.bottomMargin: Appearance.sizes.hyprlandGapsOut
        anchors.leftMargin:   Appearance.sizes.hyprlandGapsOut
        anchors.rightMargin:  Appearance.sizes.hyprlandGapsOut - (DockStyle.vertical ? 0 : 2)
        radius: Appearance.rounding.normal
        color:  "transparent"

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width:  card.width
                height: card.height
                radius: card.radius
            }
        }

        Rectangle {
            anchors.fill: parent
            color: ColorUtils.applyAlpha(root.blendedColors.colLayer0, 1)
            z: 0
        }

        // The cover, blurred, behind the card
        Image {
            id: blurredArt
            anchors.fill: parent
            source: root.displayedArtFilePath
            sourceSize.width: DockStyle.mediaLength // caelestia4: not the whole cover in memory; it is blurred anyway
            fillMode: Image.PreserveAspectCrop
            cache: false
            antialiasing: true
            asynchronous: true
            z: 1
            layer.enabled: true
            layer.effect: StyledBlurEffect {}
        }

        // Overlay
        Rectangle {
            anchors.fill: parent
            color: ColorUtils.transparentize(root.blendedColors.colLayer0, 0.3)
            z: 2
        }

        GridLayout {
            id: mediaGrid
            width:  card.width
            height: card.height
            clip:   true
            columns: DockStyle.vertical ? 1 : -1
            rowSpacing: 8
            columnSpacing: 8
            z: 3

            // Art
            Rectangle {
                id: artRect
                Layout.alignment:  DockStyle.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
                Layout.leftMargin: DockStyle.vertical ? 0 : root.artMargin + 2
                Layout.topMargin:  DockStyle.vertical ? root.artMargin + 2 : 0
                // caelestia4: with the text size, as far as the card has room for it
                implicitWidth:     Math.min(Appearance.scaled(36), Math.max(36, (DockStyle.vertical ? card.width : card.height) - root.artMargin * 2))
                implicitHeight:    implicitWidth
                color:  ColorUtils.transparentize(root.blendedColors.colLayer1, 0.5)
                radius: Appearance.rounding.small

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width:  artRect.width
                        height: artRect.height
                        radius: artRect.radius
                    }
                }

                StyledImage {
                    anchors.fill: parent
                    source: root.displayedArtFilePath
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    antialiasing: true
                }
            }

            // Artist + Title (a player's metadata: plain text, never rich text)
            ColumnLayout {
                visible: !DockStyle.vertical
                Layout.fillWidth:  true
                Layout.fillHeight: true
                spacing: -2

                Item { Layout.fillHeight: true }

                StyledText {
                    Layout.fillWidth: true
                    text: root.trackArtist
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.scaled(13)
                    color: root.blendedColors.colSubtext
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: StringUtils.cleanMusicTitle(root.trackTitle) || Translation.tr("Untitled")
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.scaled(12)
                    color: root.blendedColors.colOnLayer0
                    elide: Text.ElideRight
                    opacity: 0.7
                }

                Item { Layout.fillHeight: true }
            }

            // Buttons
            GridLayout {
                Layout.rightMargin:  DockStyle.vertical ? 0 : 4
                Layout.alignment:    DockStyle.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
                Layout.bottomMargin: DockStyle.vertical ? 4 : 0
                columns: DockStyle.vertical ? 1 : -1
                rowSpacing: 3
                columnSpacing: 3

                // Play / Pause
                PcRippleButton {
                    implicitWidth:  Appearance.scaled(26)
                    implicitHeight: Appearance.scaled(26)
                    buttonRadius: root.isPlaying
                        ? Appearance.rounding.normal
                        : implicitWidth / 2
                    colBackground: root.isPlaying
                        ? root.blendedColors.colPrimary
                        : root.blendedColors.colSecondaryContainer
                    colBackgroundHover: root.isPlaying
                        ? root.blendedColors.colPrimaryHover
                        : root.blendedColors.colSecondaryContainerHover
                    colRipple: root.isPlaying
                        ? root.blendedColors.colPrimaryActive
                        : root.blendedColors.colSecondaryContainerActive
                    downAction: () => root.player?.togglePlaying()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: root.isPlaying ? "pause" : "play_arrow"
                        iconSize: Appearance.font.pixelSize.large
                        fill: 1
                        color: root.isPlaying
                            ? root.blendedColors.colOnPrimary
                            : root.blendedColors.colOnSecondaryContainer
                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }
                    }
                }

                // Next
                PcRippleButton {
                    implicitWidth:  Appearance.scaled(28)
                    implicitHeight: Appearance.scaled(28)
                    colBackground:      ColorUtils.transparentize(root.blendedColors.colSecondaryContainer, 1)
                    colBackgroundHover: root.blendedColors.colSecondaryContainerHover
                    colRipple:          root.blendedColors.colSecondaryContainerActive
                    downAction: () => root.player?.next()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: "skip_next"
                        iconSize: Appearance.font.pixelSize.large
                        fill: 1
                        color: root.blendedColors.colOnSecondaryContainer
                    }
                }
            }
        }
    }
}
